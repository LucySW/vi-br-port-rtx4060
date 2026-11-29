#requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateSet('Preparar','Status','Abrir','Player','Capturar','Resumir','ResumirRuntime')] [string] $Acao = 'Status',
    [ValidateSet('A1','B1','B2','A2','A3','B3')] [string] $Rodada,
    [ValidateSet('THIN','E5','WIDE_WAKE','MIPS','BAR','WORKERS','AGUA','LOCALLIGHTS','MAPEAMENTO')] [string] $Experimento = 'THIN',
    [Parameter(Mandatory)] [string] $BancadaRoot,
    [Parameter(Mandatory)] [string] $Pasta,
    [string] $Fonte,
    [string] $Executavel,
    [string] $PresentMon,
    [string] $Jogo,
    [string] $SlotAdicional,
    [switch] $TrajetoCurto,
    [switch] $SomenteSlotManual,
    [ValidateRange(1, 32)] [int] $MapThreads,
    [ValidateSet('0','1')] [string] $MapSame = '0',
    [ValidateSet('0','1')] [string] $MapRuns = '0',
    [switch] $RegistrarStreaming,
    [ValidateSet('Off','Record','Replay')] [string] $TapeMode = 'Off',
    [string] $TapePath,
    [ValidateRange(5, 180)] [int] $Segundos = 75,
    [DateTimeOffset] $Inicio
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$Pasta = [IO.Path]::GetFullPath($Pasta)
$workRoot = [IO.Path]::GetFullPath((Join-Path $BancadaRoot 'work'))
$prefix = $workRoot.TrimEnd('\') + [IO.Path]::DirectorySeparatorChar
if (!$Pasta.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'A pasta experimental deve ficar sob work.'
}
$launcher = Join-Path $Pasta 'launcher'
$play = Join-Path $launcher 'scripts/play.ps1'
$binary = Join-Path $launcher 'target/release/victory.exe'
$seed = Join-Path $Pasta 'seed'
$cache = Join-Path $Pasta 'cache'
$rounds = Join-Path $Pasta 'rodadas'
if ($TrajetoCurto) { $rounds = Join-Path $Pasta 'rodadas-trajeto' }
$configFile = Join-Path $Pasta 'config.json'
$titleId = '7952987A'
$slotParent = "$titleId/saves/0009000000000001/00000000-0000-0000-0000-00007952987a"
$slot = 'SARC0015~f3ad35e1a05a7da0'
$order = [ordered]@{ A1='0'; B1='1'; B2='1'; A2='0'; A3='0'; B3='1' }

function Get-Hash([string] $Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Write-Json([string] $Path, $Value) {
    $tmp = "$Path.$PID.tmp"
    [IO.File]::WriteAllText($tmp, ($Value | ConvertTo-Json -Depth 8) + "`n")
    [IO.File]::Move($tmp,$Path,$true)
}

function Measure-Intervals([double[]] $Intervals) {
    $times = @($Intervals | Sort-Object)
    if (!$times.Count) { throw 'A swap chain principal não tem intervalos válidos.' }
    $mid = [int][Math]::Floor($times.Count / 2)
    $median = if ($times.Count % 2) { $times[$mid] } else { ($times[$mid - 1] + $times[$mid]) / 2 }
    $elapsed = ($times | Measure-Object -Sum).Sum
    [ordered]@{
        presents=$times.Count; seconds=[Math]::Round($elapsed / 1000, 3)
        medianMs=[Math]::Round($median, 3); p95Ms=[Math]::Round($times[[int][Math]::Ceiling($times.Count * 0.95) - 1], 3)
        fpsFromPresents=[Math]::Round(1000 * $times.Count / $elapsed, 2)
        over100Ms=@($times | Where-Object { $_ -gt 100 }).Count
    }
}

function Measure-Frames([string] $Csv) {
    $rows = @(Import-Csv -LiteralPath $Csv)
    if (!$rows.Count -or 'MsBetweenPresents' -notin $rows[0].PSObject.Properties.Name) {
        throw 'CSV sem intervalos por quadro. A captura deve usar --v1_metrics.'
    }
    $group = $rows | Group-Object -Property ProcessID, SwapChainAddress |
        Sort-Object Count -Descending | Select-Object -First 1
    $times = @($group.Group | Select-Object -Skip 1 | ForEach-Object {
        $value = 0.0
        if ([double]::TryParse($_.MsBetweenPresents, [Globalization.NumberStyles]::Float,
            [Globalization.CultureInfo]::InvariantCulture, [ref] $value) -and
            [double]::IsFinite($value) -and $value -gt 0) { $value }
    })
    $summary = Measure-Intervals $times
    $summary.swapChainGroup = $group.Name
    $summary
}

if ($Acao -eq 'Preparar') {
    if (!$Fonte -or !$Executavel -or !$Jogo -or !$PresentMon) { throw 'Preparar requer Fonte, Executavel, Jogo e PresentMon explícitos.' }
    if (Test-Path -LiteralPath $Pasta) { throw "A pasta $Pasta já existe. Use Status ou escolha outra pasta experimental." }
    foreach ($path in @($Executavel,(Join-Path $Fonte 'scripts/play.ps1'),$Jogo,$PresentMon)) {
        if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Entrada ausente: $path" }
    }
    $commit = git -C $Fonte rev-parse HEAD
    if ($LASTEXITCODE -or @(git -C $Fonte status --porcelain).Count) { throw 'A fonte da referência deve estar limpa.' }
    $save = Join-Path $BancadaRoot 'outputs/VI-BR-PORT-handoff/estado-local/GTA-VI-autosave-local.zip'
    $original = Join-Path $env:LOCALAPPDATA "victory/data/$titleId"
    $shaderSeed = Join-Path $workRoot 'resume-20261127/corpus-cache/shaders'
    $needed = @('0','1','manifest')
    $archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $save).Path)
    try {
        $expected = @($needed | ForEach-Object { "$slot/v2/$_" } | Sort-Object)
        if (Compare-Object $expected @($archive.Entries.FullName | Sort-Object) -CaseSensitive) {
            throw 'O backup não tem o layout de autosave esperado.'
        }
        foreach ($dir in @((Split-Path -Parent $play),(Split-Path -Parent $binary),$seed,$cache,$rounds)) {
            [void] [IO.Directory]::CreateDirectory($dir)
        }
        Copy-Item -LiteralPath (Join-Path $Fonte 'scripts/play.ps1') -Destination $play
        Copy-Item -LiteralPath $Executavel -Destination $binary
        if (Test-Path -LiteralPath (Join-Path $Fonte '.victory-root')) {
            Copy-Item -LiteralPath (Join-Path $Fonte '.victory-root') -Destination $launcher
        }
        if (Test-Path -LiteralPath $original -PathType Container) {
            Copy-Item -LiteralPath $original -Destination (Join-Path $seed $titleId) -Recurse
        }
        $dst = Join-Path $seed "$slotParent/$slot/v2"
        [void] [IO.Directory]::CreateDirectory($dst)
        foreach ($entry in $archive.Entries) {
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,(Join-Path $dst $entry.Name),$true)
        }
        $seedHashes = [ordered]@{}
        foreach ($name in $needed) { $seedHashes[$name] = Get-Hash (Join-Path $dst $name) }
        if (Test-Path -LiteralPath $shaderSeed -PathType Container) {
            Copy-Item -LiteralPath $shaderSeed -Destination (Join-Path $cache 'shaders') -Recurse
        }
        Write-Json $configFile ([ordered]@{
            commit=$commit; binaryHash=(Get-Hash $binary); launcherHash=(Get-Hash $play)
            saveArchiveHash=(Get-Hash $save); seedHashes=$seedHashes
            presentMon=(Resolve-Path -LiteralPath $PresentMon).Path; presentMonHash=(Get-Hash $PresentMon)
            game=(Resolve-Path -LiteralPath $Jogo).Path; profile='series-s'; output='1920x1080'
            shaderSeedFiles=@(Get-ChildItem -LiteralPath $cache -Recurse -File).Count
            order=$order; preparedAt=[DateTimeOffset]::UtcNow.ToString('o')
        })
    } finally { $archive.Dispose() }
    Get-Content -LiteralPath $configFile -Raw
    return
}

if (!(Test-Path -LiteralPath $configFile)) { throw 'Execute Preparar para criar a referência e a cópia do save.' }
$config = Get-Content -LiteralPath $configFile -Raw | ConvertFrom-Json -AsHashtable
if ($Acao -eq 'Status') {
    [ordered]@{ pasta=$Pasta; config=$config
        tentativas=@(Get-ChildItem -LiteralPath $rounds -Filter rodada.json -Recurse -File | Select-Object -ExpandProperty FullName)
    } | ConvertTo-Json -Depth 8
    return
}
if (!$Rodada) { throw 'Informe -Rodada A1, B1, B2, A2, A3 ou B3.' }

if ($Acao -eq 'Abrir') {
    if ($TapeMode -ne 'Off') {
        if ($Experimento -ne 'MAPEAMENTO' -or !$TapePath -or $TrajetoCurto) { throw 'Fita requer MAPEAMENTO, caminho explícito e rodada fixa.' }
        $TapePath = [IO.Path]::GetFullPath($TapePath)
        if (!$TapePath.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Fita deve ficar sob work.' }
        if ($TapeMode -eq 'Record' -and (Test-Path -LiteralPath $TapePath)) { throw 'A fita já existe.' }
        if ($TapeMode -eq 'Replay' -and !(Test-Path -LiteralPath $TapePath -PathType Leaf)) { throw 'Fita inexistente.' }
    }
    if ($SomenteSlotManual -and !$SlotAdicional) { throw 'Informe -SlotAdicional para usar -SomenteSlotManual.' }
    if (Get-Process -Name victory,game_scarlett_master -ErrorAction SilentlyContinue) {
        throw 'Já há uma sessão do jogo ou do runtime em andamento.'
    }
    if ((Get-Hash $binary) -ne $config.binaryHash -or (Get-Hash $play) -ne $config.launcherHash) {
        throw 'O executável ou o launcher experimental mudou após a preparação.'
    }
    $thin = $order[$Rodada]
    $e5 = $null
    $wideWake = $null
    if ($Experimento -eq 'E5') {
        $thin = '1'
        if ($order[$Rodada] -eq '1') {
            $e5 = 'r11g11b10'
            $cache = Join-Path $Pasta 'cache-r11g11b10'
        }
        if (!(Test-Path -LiteralPath $cache -PathType Container)) {
            throw 'Prepare o cache dedicado para o formato do alvo de renderização.'
        }
    }
    if ($Experimento -eq 'WIDE_WAKE') {
        $thin = '1'
        $wideWake = $order[$Rodada]
    }
    $barMB = $null
    $threads = $null
    if ($Experimento -in 'MIPS','BAR','WORKERS','AGUA','LOCALLIGHTS') {
        $thin = '1'
        $wideWake = '1'
        $barMB = if ($Experimento -eq 'BAR' -and $order[$Rodada] -eq '1') { '1024' } else { '0' }
        $threads = if ($Experimento -eq 'WORKERS' -and $order[$Rodada] -eq '1') { '6' } else { '8' }
    }
    $wavePairedFor = $null
    if ($Experimento -eq 'AGUA') {
        $barMB = '1024'
        if ($order[$Rodada] -eq '1') {
            $wavePairedFor = '5dc3b25986622949'
            $cache = Join-Path $Pasta 'cache-agua-pareada'
            if (!(Test-Path -LiteralPath $cache -PathType Container)) {
                throw 'Prepare o cache dedicado da onda pareada.'
            }
        }
    }
    if ($Experimento -eq 'MAPEAMENTO') {
        $thin = '1'
        $wideWake = '1'
        $barMB = '1024'
        $threads = '8'
        $wavePairedFor = '5dc3b25986622949'
        if (!$MapThreads) { throw 'Especifique -MapThreads para a medição de mapeamento.' }
        if ($MapThreads -eq 1 -and $MapSame -eq '1' -and $MapRuns -eq '0') { throw 'SAME isolado não atua com uma thread.' }
        if (!(Test-Path -LiteralPath (Join-Path $cache 'pipelines') -PathType Container)) {
            throw 'Prepare o cache da referência com a água pareada.'
        }
    }
    if ($Experimento -eq 'LOCALLIGHTS') {
        $barMB = '1024'
        $wavePairedFor = '5dc3b25986622949'
        if ($order[$Rodada] -eq '1') {
            $wavePairedFor += ',6f225b641c5b0708'
            $cache = Join-Path $Pasta 'cache-locallights-pareada'
        }
        if (!(Test-Path -LiteralPath (Join-Path $cache 'pipelines') -PathType Container)) {
            throw 'Prepare o cache separado de pipelines para o braço do LocalLights.'
        }
    }
    $now = [DateTimeOffset]::UtcNow
    $attempt = Join-Path $rounds "$Rodada/$($now.UtcDateTime.ToString('yyyyMMddTHHmmssfffffff'))"
    $data = Join-Path $attempt 'data'
    [void] [IO.Directory]::CreateDirectory($attempt)
    Copy-Item -LiteralPath $seed -Destination $data -Recurse
    foreach ($name in $config.seedHashes.Keys) {
        if ((Get-Hash (Join-Path $data "$slotParent/$slot/v2/$name")) -ne $config.seedHashes[$name]) {
            throw 'A cópia do autosave diverge da referência.'
        }
    }
    $manualSlot = $null
    if ($SlotAdicional) {
        $manual = Get-Item -LiteralPath $SlotAdicional
        if (!$manual.PSIsContainer -or $manual.Name -cnotmatch '^SARC00(?:0[0-9]|1[0-4])~[a-f0-9]{16}$') {
            throw 'Informe a pasta de um slot manual SARC0000 a SARC0014.'
        }
        $versions = @(Get-ChildItem -LiteralPath $manual.FullName -Force)
        if ($versions.Count -ne 1 -or !$versions[0].PSIsContainer -or $versions[0].Name -cnotmatch '^v[1-9]\d*$') {
            throw 'O slot manual precisa conter uma única versão.'
        }
        $version = $versions[0]
        $files = @(Get-ChildItem -LiteralPath $version.FullName -Force)
        if (($files | Where-Object { $_.PSIsContainer -or $_.Attributes -band [IO.FileAttributes]::ReparsePoint }) -or
            (Compare-Object @('0','1','manifest') @($files.Name | Sort-Object) -CaseSensitive)) {
            throw 'A versão do slot manual deve conter somente 0, 1 e manifest.'
        }
        $target = Join-Path $data "$slotParent/$($manual.Name)"
        if (Test-Path -LiteralPath $target) { throw 'Esse slot manual já existe na cópia de referência.' }
        [void] [IO.Directory]::CreateDirectory((Join-Path $target $version.Name))
        $hashes = [ordered]@{}
        foreach ($file in $files) {
            $dest = Join-Path $target "$($version.Name)/$($file.Name)"
            Copy-Item -LiteralPath $file.FullName -Destination $dest
            $hashes[$file.Name] = Get-Hash $dest
        }
        $manualSlot = [ordered]@{ slot=$manual.Name; version=$version.Name; hashes=$hashes }
        if ($SomenteSlotManual) {
            Move-Item -LiteralPath (Join-Path $data "$slotParent/$slot") -Destination (Join-Path $attempt 'autosave-reserva')
        }
    }
    $inputFile = Join-Path $attempt 'entrada-victory.txt'
    $runtimeCsv = Join-Path $attempt 'presents-runtime.csv'
    $tapeControl = $null
    if ($TapeMode -ne 'Off') {
        $tapeControl = Join-Path $attempt 'input-tape-control'
        [void][IO.Directory]::CreateDirectory($tapeControl)
    }
    Write-Json (Join-Path $attempt 'rodada.json') ([ordered]@{
        rodada=$Rodada; experimento=$Experimento; thin=$thin; e5=$e5; wideWake=$wideWake; barMB=$barMB; workers=$threads; binaryHash=$config.binaryHash
        wavePairedFor=$wavePairedFor; launcherHash=$config.launcherHash
        mapThreads=if ($MapThreads) { $MapThreads } else { 1 }
        mapSame=$MapSame; mapRuns=$MapRuns
        wrapperPid=$PID; startedAt=$now.ToString('o'); data=$data; cache=$cache
        tapeMode=$TapeMode; tapePath=$TapePath; tapeControl=$tapeControl
        tapeHash=if ($TapeMode -eq 'Replay') { Get-Hash $TapePath } else { $null }
        manualSlot=$manualSlot; manualOnly=$SomenteSlotManual.IsPresent; inputFile=$inputFile; runtimeCsv=$runtimeCsv
    })
    $oldSettings = @{}
    Get-ChildItem Env:VICTORY_* | ForEach-Object { $oldSettings[$_.Name]=$_.Value }
    try {
        Remove-Item -LiteralPath Env:VICTORY_CONFIG -ErrorAction SilentlyContinue
        $env:VICTORY_GAME_DIR = Split-Path -Parent $config.game
        $env:VICTORY_DATA_DIR = $data
        $env:VICTORY_CACHE_DIR = $cache
        $params = @{ Exe=$config.game; Build='release'; Console='series-s'; More=@{
            VICTORY_THIN=$thin; VICTORY_LOG='warn,victory_gpu::host=info,victory_hle::modules::xgamesave=info'
            VICTORY_KEYS_FILE=$inputFile
            VICTORY_PRESENT_CSV=$runtimeCsv
        } }
        if ($Experimento -ne 'THIN') {
            $params.More.VICTORY_LOG += ',victory_gpu::resource=info'
        }
        if ($null -ne $barMB) { $params.More.VICTORY_WINDOWS_BAR_MB = $barMB }
        if ($null -ne $threads) { $params.More.VICTORY_THIN_THREADS = $threads }
        if ($e5) { $params.More.VICTORY_E5_TARGETS = $e5 }
        if ($null -ne $wideWake) { $params.More.VICTORY_WIDE_WAKE = $wideWake }
        if ($wavePairedFor) { $params.More.VICTORY_WAVE_PAIRED_FOR = $wavePairedFor }
        $params.More.VICTORY_MAP_THREADS = [string] $(if ($MapThreads) { $MapThreads } else { 1 })
        $params.More.VICTORY_MAP_SAME = $MapSame
        $params.More.VICTORY_MAP_RUNS = $MapRuns
        if ($TapeMode -ne 'Off') {
            $params.More.VICTORY_ONE_PAD = '1'
            $params.More.VICTORY_INPUT_CONTROL = $tapeControl
            if ($TapeMode -eq 'Record') { $params.More.VICTORY_INPUT_RECORD = $TapePath }
            else { $params.More.VICTORY_INPUT_REPLAY = $TapePath }
        }
        if ($RegistrarStreaming) { $params.More.VICTORY_DSTORAGE_LOG = Join-Path $attempt 'streaming.tsv' }
        if ($Experimento -in 'LOCALLIGHTS','MAPEAMENTO') {
            $params.More.VICTORY_BENCHMARK_SETTINGS_JSON = Join-Path $attempt 'configuracao-efetiva.json'
        }
        $global:LASTEXITCODE=0
        & $play @params 1> (Join-Path $attempt 'stdout.log') 2> (Join-Path $attempt 'stderr.log')
        $code=$LASTEXITCODE
        Write-Json (Join-Path $attempt 'fim.json') ([ordered]@{ finishedAt=[DateTimeOffset]::UtcNow.ToString('o'); exitCode=$code })
        if ($code) { throw "Victory terminou com código $code. Veja os logs em $attempt." }
    } finally {
        Get-ChildItem Env:VICTORY_* | ForEach-Object { Remove-Item -LiteralPath "Env:$($_.Name)" }
        foreach ($name in $oldSettings.Keys) { Set-Item -LiteralPath "Env:$name" -Value $oldSettings[$name] }
    }
    return
}

$entry = Get-ChildItem -LiteralPath (Join-Path $rounds $Rodada) -Directory -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1
if (!$entry) { throw "Nenhuma tentativa na rodada $Rodada." }
$attempt = $entry.FullName
$csv = Join-Path $attempt 'frames.csv'
if ($Acao -eq 'ResumirRuntime') {
    if (!$PSBoundParameters.ContainsKey('Inicio')) { throw 'Informe -Inicio com data, hora e fuso da cena.' }
    $start = $Inicio.ToUnixTimeMilliseconds()
    $end = $Inicio.AddSeconds($Segundos).ToUnixTimeMilliseconds()
    $all = @(Import-Csv -LiteralPath (Join-Path $attempt 'presents-runtime.csv'))
    if (!$all.Count -or [long]$all[-1].EpochMs -lt $end) {
        throw 'O fim da janela ainda não consta no CSV. Aguarde o runtime gravar os últimos quadros.'
    }
    $rows = @($all | Where-Object { [long]$_.EpochMs -ge $start -and [long]$_.EpochMs -lt $end -and [long]$_.IntervalUs -gt 0 } |
        Select-Object -Skip 1)
    if (!$rows.Count) { throw 'Nenhum intervalo completo na janela.' }
    $summary = Measure-Intervals @($rows | ForEach-Object { [long]$_.IntervalUs / 1000.0 })
    if ($summary.seconds -lt $Segundos * 0.9) { throw 'Menos de 90% da janela ficou coberta pelo CSV.' }
    $summary.source = 'DXGI Present (runtime)'
    $summary.rodada = $Rodada
    $summary.path = $attempt
    $summary.start = $Inicio.ToString('o')
    $summary.drawsMean = [Math]::Round(($rows | ForEach-Object { [long]$_.Draws } | Measure-Object -Average).Average, 1)
    $summary.distinctTitleFrames = @($rows.Frame | Sort-Object -Unique).Count
    $name = 'runtime-{0}.json' -f $Inicio.UtcDateTime.ToString('yyyyMMddTHHmmss')
    Write-Json (Join-Path $attempt $name) $summary
    $summary | ConvertTo-Json -Depth 5
    return
}
if ($Acao -in 'Player','Capturar') {
    $run = Get-Content -LiteralPath (Join-Path $attempt 'rodada.json') -Raw | ConvertFrom-Json
    $game = @(Get-Process -Name victory -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $binary })
    if ($game.Count -ne 1) { throw 'A rodada experimental precisa estar aberta.' }
    $gamePid = $game[0].Id
    $parent = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $gamePid"
    if ($parent.ParentProcessId -ne $run.wrapperPid) { throw 'O processo aberto pertence a outra tentativa.' }
}
if ($Acao -eq 'Player') {
    if ($run.inputFile -ne (Join-Path $attempt 'entrada-victory.txt')) { throw 'A rodada não tem entrada por arquivo.' }
    [IO.File]::WriteAllText($run.inputFile, 'Enter')
    return
}
if ($Acao -eq 'Capturar') {
    if (Test-Path -LiteralPath $csv) { throw 'A tentativa já tem uma captura.' }
    if ((Get-Hash $config.presentMon) -ne $config.presentMonHash) { throw 'A versão do PresentMon mudou.' }
    $args = @('--process_id',$gamePid,'--session_name',"VI-BR-THIN-$gamePid",'--timed',$Segundos,
        '--terminate_after_timed','--terminate_on_proc_exit','--no_console_stats','--v1_metrics','--output_file',$csv)
    & $config.presentMon @args 2> (Join-Path $attempt 'presentmon.stderr.log')
    if ($LASTEXITCODE -or !(Test-Path -LiteralPath $csv)) { throw 'Falha de captura. Confira presentmon.stderr.log.' }
}
$summary = Measure-Frames $csv
$summary.rodada = $Rodada
$summary.path = $attempt
Write-Json (Join-Path $attempt 'frames-resumo.json') $summary
$summary | ConvertTo-Json -Depth 5
