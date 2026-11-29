#requires -Version 7.2
[CmdletBinding()]
param(
    [string] $DataDir = (Join-Path $PSScriptRoot 'dados'),
    [string[]] $Only,
    [switch] $Agendada,
    [ValidateRange(0, 720)] [int] $ReportHours = 0
)

$ErrorActionPreference = 'Stop'
if ($Agendada -and (Get-Process victory -ErrorAction SilentlyContinue)) {
    Write-Output 'Coleta adiada durante a execução do runtime.'
    return
}
$config = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'projetos.json') -Raw | ConvertFrom-Json -AsHashtable
$repos = @($config.repositories | Where-Object { !$Only -or $_.repo -in $Only })
$DataDir = [IO.Path]::GetFullPath($DataDir)
$statePath = Join-Path $DataDir 'estado.json'
$latestPath = Join-Path $DataDir 'ultima-execucao.json'
$eventsPath = Join-Path $DataDir 'mudancas'
$patchesPath = Join-Path $DataDir 'patches'

function Save-Json([string] $Path, $Value) {
    $tmp = "$Path.tmp"
    [IO.File]::WriteAllText($tmp, ($Value | ConvertTo-Json -Depth 12) + "`n")
    [IO.File]::Move($tmp, $Path, $true)
}

if ($ReportHours) {
    $since = [DateTime]::UtcNow.AddHours(-$ReportHours)
    $items = @(
        Get-ChildItem -LiteralPath $eventsPath -Filter '*.json' -File -ErrorAction SilentlyContinue |
            Where-Object LastWriteTimeUtc -ge $since |
            ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json -AsHashtable } |
            Sort-Object @{ Expression = { $_.priority }; Descending = $true }, @{ Expression = { $_.observedAt }; Descending = $true }
    )
    $last = if (Test-Path -LiteralPath $latestPath) {
        Get-Content -LiteralPath $latestPath -Raw | ConvertFrom-Json -AsHashtable
    }
    [ordered]@{ lastPoll = $last; events = $items } | ConvertTo-Json -Depth 12
    exit
}

if (!$repos.Count) { throw 'Nenhum repositório corresponde ao filtro.' }
foreach ($dir in @($DataDir, $eventsPath, $patchesPath, (Join-Path $DataDir 'git'))) {
    [void] [IO.Directory]::CreateDirectory($dir)
}

$git = (Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (!$git) { $git = Join-Path $PSHOME '../git/cmd/git.exe' }
if (!(Test-Path -LiteralPath $git)) { throw 'Git não encontrado.' }

function Run-Git([string[]] $Arguments, [int] $TimeoutSeconds = 35) {
    $start = [Diagnostics.ProcessStartInfo]::new($git)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $start.StandardErrorEncoding = [Text.Encoding]::UTF8
    $start.Environment['GIT_TERMINAL_PROMPT'] = '0'
    $start.Environment['GCM_INTERACTIVE'] = 'never'
    $start.Environment['GIT_CONFIG_NOSYSTEM'] = '1'
    $start.Environment['GIT_CONFIG_GLOBAL'] = 'NUL'
    foreach ($arg in (@('-c','credential.helper=','-c','http.lowSpeedLimit=1024','-c','http.lowSpeedTime=12') + $Arguments)) {
        $start.ArgumentList.Add($arg)
    }
    $process = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit(1000 * $TimeoutSeconds)) {
            $process.Kill($true)
            throw "Git excedeu ${TimeoutSeconds}s."
        }
        if ($process.ExitCode -ne 0) { throw ($stderr.GetAwaiter().GetResult().Trim() -replace '(?i)https://[^/\s]+@','https://') }
        $stdout.GetAwaiter().GetResult()
    } finally {
        $process.Dispose()
    }
}

function Get-Changes([string] $ObjectDir, [string] $Old, [string] $New) {
    $args = @("--git-dir=$ObjectDir",'log','--topo-order','--max-count=101','--format=%H%x09%cI%x09%s',"$Old..$New")
    $lines = @( (Run-Git $args) -split '\r?\n' | Where-Object { $_ } )
    foreach ($line in ($lines | Select-Object -First 100)) {
        $fields = $line.Split("`t", 3)
        [ordered]@{ sha = $fields[0]; time = $fields[1]; subject = $fields[2] }
    }
    if ($lines.Count -gt 100) { [ordered]@{ detail = 'Mais de 100 commits. Use o intervalo entre os SHAs registrados.' } }
}

function Classify([string] $Value, [int] $Tier) {
    if ($Value -match '(?i)\b(bvh|gpurt|wave32|wave64|dispatchx|lds|geometry|descriptors?|shadows?|bc7|bcpack|vram|frametime|residency|textur\w*|lighting|read.?back|shader\w*)\b') {
        if ($Tier -eq 1) { return 3 }
        return 2
    }
    if ($Value -match '(?i)\b(perf|pacing|submit|draw|pipeline|replay|benchmark|device loss|device removed|crash)\b') { return 2 }
    return 1
}

try {
    $lock = [IO.File]::Open((Join-Path $DataDir 'coleta.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
} catch [IO.IOException] {
    Write-Output 'Já há uma coleta em andamento.'
    exit
}

try {
    $run = [DateTimeOffset]::UtcNow
    $state = if (Test-Path -LiteralPath $statePath) {
        Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json -AsHashtable
    } else { [ordered]@{} }
    $results = foreach ($item in $repos) {
        $repo = [string] $item.repo
        try {
            if ($repo -notmatch '^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$') { throw 'Nome de repositório inválido.' }
            $url = "https://github.com/$repo"
            $extra = @($item.pulls | Where-Object { $_ } | ForEach-Object { "refs/pull/$_/head" })
            $listing = Run-Git (@('ls-remote','--symref',"$url.git",'HEAD','refs/heads/*','refs/tags/*') + $extra)
            $refs = [ordered]@{}
            $peeled = @{}
            $default = $null
            foreach ($line in $listing -split '\r?\n') {
                if ($line -match '^ref: (refs/heads/[^\t]+)\tHEAD$') { $default = $Matches[1]; continue }
                if ($line -notmatch '^([a-f0-9]{40})\t(refs/[^\s]+)$') { continue }
                $sha = $Matches[1]
                $ref = $Matches[2]
                if ($ref.EndsWith('^{}')) { $peeled[$ref.Substring(0, $ref.Length - 3)] = $sha }
                else { $refs[$ref] = $sha }
            }
            if (!$default -or !$refs.Contains($default)) { throw 'HEAD padrão não encontrado.' }
            foreach ($ref in $peeled.Keys) { $refs[$ref] = $peeled[$ref] }
            $previous = $state[$repo]
            $beforeRefs = if ($previous) { $previous.refs } else { [ordered]@{} }
            $tracked = @($default) + $extra
            if ($previous) {
                $secondary = @($refs.Keys | Where-Object {
                    $_ -notin $tracked -and $refs[$_] -ne $beforeRefs[$_] -and
                    ($_ -like 'refs/tags/*' -or $_ -match '(?i)shader|bvh|wave|texture|memory|perf|submit|render|lighting|shadow|geometry|nvidia')
                } | Select-Object -First 12)
                $tracked += $secondary
            }
            $objectDir = Join-Path $DataDir ("git/" + $repo.Replace('/','--') + '.git')
            if (!(Test-Path -LiteralPath (Join-Path $objectDir 'config'))) {
                $null = Run-Git @('init','--bare',$objectDir)
                foreach ($entry in @{
                    'remote.origin.url' = "$url.git"; 'remote.origin.promisor' = 'true'
                    'remote.origin.partialclonefilter' = 'blob:none'; 'maintenance.auto' = 'false'
                    'gc.auto' = '0'; 'extensions.partialclone' = 'origin'
                }.GetEnumerator()) {
                    $null = Run-Git @("--git-dir=$objectDir",'config',$entry.Key,$entry.Value)
                }
            }
            $pin = foreach ($ref in $tracked) {
                if ($refs.Contains($ref) -and $refs[$ref] -ne $beforeRefs[$ref]) { [string] $refs[$ref] }
            }
            $pin = @($pin | Sort-Object -Unique)
            if ($pin.Count) {
                # Preserve the new tips under immutable local refs. A force-push can
                # change what is observed next without deleting these earlier tips.
                $specs = @($pin | ForEach-Object { "${_}:refs/observadas/$_" })
                $null = Run-Git (@("--git-dir=$objectDir",'fetch','--quiet','--no-tags','--no-recurse-submodules','--filter=blob:none','origin') + $specs) 100
            }
            $changed = 0
            if ($previous) {
                foreach ($ref in (@($refs.Keys) + @($beforeRefs.Keys) | Sort-Object -Unique -CaseSensitive)) {
                    $old = $beforeRefs[$ref]
                    $new = $refs[$ref]
                    if ($old -ceq $new) { continue }
                    $key = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData(
                        [Text.Encoding]::UTF8.GetBytes("$repo/${ref}/$old/$new/$($previous.observedAt)")
                    )).Substring(0,20).ToLowerInvariant()
                    $patchFile = $null
                    $patchError = $null
                    $inspectionError = $null
                    $commits = @()
                    $files = @()
                    if ($new -and $ref -in $tracked) {
                        try {
                            $commits = if ($old) { @(Get-Changes $objectDir $old $new) }
                            else {
                                @([ordered]@{ sha=$new; subject=(Run-Git @("--git-dir=$objectDir",'show','-s','--format=%s',$new)).Trim() })
                            }
                            if ($old) {
                                $files = @((Run-Git @("--git-dir=$objectDir",'diff','--no-renames','--name-only',$old,$new)) -split '\r?\n' |
                                    Where-Object { $_ } | Select-Object -First 100)
                            }
                        } catch {
                            $inspectionError = $_.Exception.Message
                            $commits = @([ordered]@{ sha=$new; subject=(Run-Git @("--git-dir=$objectDir",'show','-s','--format=%s',$new)).Trim() })
                        }
                        if ($old -and !$inspectionError) {
                            if ($item.tier -eq 1 -and $files.Count -gt 0 -and $files.Count -lt 100) {
                                $patchFile = Join-Path $patchesPath "$key.patch"
                                $sourceTypes = @('*.rs','*.toml','*.hlsl','*.wgsl','*.c','*.cpp','*.h','*.hpp','*.md','Cargo.lock','LICENSE*')
                                try {
                                    $null = Run-Git (@("--git-dir=$objectDir",'diff','--no-renames','--no-ext-diff','--no-textconv',"--output=$patchFile.tmp",$old,$new,'--') + $sourceTypes) 65
                                    $patchInfo = Get-Item -LiteralPath "$patchFile.tmp"
                                    if ($patchInfo.Length -gt 0 -and $patchInfo.Length -le 2MB) {
                                        [IO.File]::Move("$patchFile.tmp",$patchFile,$true)
                                    } else { $patchFile = $null }
                                } catch { $patchError = $_.Exception.Message; $patchFile = $null }
                                finally { [IO.File]::Delete((Join-Path $patchesPath "$key.patch.tmp")) }
                            }
                        }
                    }
                    $priority = if ($ref -in $tracked -or $ref.StartsWith('refs/tags/')) {
                        Classify ("$ref " + (($commits.subject + $files) -join ' ')) $item.tier
                    } else { 0 }
                    $source = if ($ref -match '^refs/pull/(\d+)/head$') { "$url/pull/$($Matches[1])" }
                    elseif ($ref.StartsWith('refs/tags/')) { "$url/releases/tag/$($ref.Substring(10))" }
                    elseif ($new) { "$url/commit/$new" }
                    else { $url }
                    Save-Json (Join-Path $eventsPath "$key.json") ([ordered]@{
                        id=$key; observedAt=$run.ToString('o'); repo=$repo; focus=$item.focus; ref=$ref
                        previous=$old; current=$new; commits=@($commits); files=@($files); source=$source
                        priority=$priority; patch=$patchFile; patchError=$patchError; inspectionError=$inspectionError
                        objectsPinned=($new -and $ref -in $tracked)
                    })
                    $changed++
                }
            }
            $state[$repo] = [ordered]@{ observedAt=$run.ToString('o'); defaultRef=$default; refs=$refs }
            Save-Json $statePath $state
            [ordered]@{ repo=$repo; status='ok'; sha=$refs[$default]; refs=$refs.Count; baseline=(!$previous); changes=$changed }
        } catch {
            [ordered]@{ repo=$repo; status='erro'; error=$_.Exception.Message }
        }
    }
    $feeds = @($config.issueFeeds | Where-Object { $_ -in $repos.repo })
    $discovery = if ($feeds.Count) {
        & (Join-Path $PSScriptRoot 'Coletar-Issues.ps1') -Repositories $feeds -DataDir $DataDir
    }
    $summary = [ordered]@{
        startedAt=$run.ToString('o'); finishedAt=[DateTimeOffset]::UtcNow.ToString('o')
        repositories=@($results); issueFeeds=@($discovery)
        changes=[int] (($results | Where-Object { $_.status -eq 'ok' } | ForEach-Object { [int] $_.changes } | Measure-Object -Sum).Sum)
    }
    Save-Json $latestPath $summary
    $null = & (Join-Path $PSScriptRoot 'Cruzar-Pendencias.ps1') -DataDir $DataDir
    if ($PSVersionTable.PSVersion -ge [version] '7.5') {
        try {
            $queue = & (Join-Path $PSScriptRoot 'Fila-Triagem.ps1') -DataDir $DataDir |
                ConvertFrom-Json -AsHashtable -DateKind String
            Save-Json (Join-Path $DataDir 'fila-triagem.json') $queue
        } catch {
            Write-Warning "Não foi possível atualizar a fila de triagem. $($_.Exception.Message)"
        }
    }
    $summary | ConvertTo-Json -Depth 8
    if (@($results | Where-Object status -eq 'ok').Count -eq 0) { exit 2 }
} finally {
    $lock.Dispose()
}
