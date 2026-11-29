#requires -Version 7.5
[CmdletBinding()]
param([Parameter(Mandatory)] [string] $Tentativa)
$ErrorActionPreference = 'Stop'
$Tentativa = (Resolve-Path -LiteralPath $Tentativa).Path
function Read-Record([string] $file) {
    Get-Content -LiteralPath (Join-Path $Tentativa $file) -Raw | ConvertFrom-Json -DateKind String
}
$window = Read-Record 'janela.json'
$result = Read-Record 'resultado.json'
$run = Read-Record 'rodada.json'
$end = Read-Record 'fim.json'
$pulses = @(Read-Record 'trajeto.json')
$start = [DateTimeOffset]::Parse($window.start)
$frames = @(Import-Csv -LiteralPath (Join-Path $Tentativa 'presents-runtime.csv'))
$issues = [Collections.Generic.List[string]]::new()
if ($window.seconds -ne 60 -or $end.exitCode -ne 0) { $issues.Add('janela ou encerramento inválido') }
if ($result.foregroundMisses -gt 0 -or $result.focusSamples -lt 100) { $issues.Add('foco insuficiente') }
if ($run.binaryHash -ne $result.binaryHash) { $issues.Add('build divergente') }
if ($run.experimento -eq 'LOCALLIGHTS') {
    $settings = Read-Record 'configuracao-efetiva.json'
    $expectedWave = if ($run.rodada.StartsWith('B')) { '5dc3b25986622949,6f225b641c5b0708' } else { '5dc3b25986622949' }
    if ($settings.wave -ne $expectedWave -or $settings.wave -ne $run.wavePairedFor -or
        $settings.cache -ne $run.cache -or $settings.launcherHash -ne $run.launcherHash -or
        $settings.barMB -ne $run.barMB -or $settings.workers -ne $run.workers -or
        $settings.thin -ne $run.thin -or $settings.wideWake -ne $run.wideWake -or
        $settings.upscaler -ne '6' -or
        $settings.profile -ne 'series-s' -or $settings.output -ne '1920x1080') {
        $issues.Add('configuração efetiva divergente')
    }
    foreach ($image in 'varanda-antes.png','varanda-depois.png') {
        if (!(Test-Path -LiteralPath (Join-Path $Tentativa $image) -PathType Leaf)) { $issues.Add("captura ausente $image") }
    }
}
$expected = @(20..39 | Where-Object { $_ % 2 -eq 0 }) + @(40..59)
if ($pulses.Count -ne $expected.Count) { $issues.Add('quantidade de entradas divergente') }
else {
    for ($i = 0; $i -lt $expected.Count; $i++) {
        $key = if ($i -lt 10) { 'L' } else { 'W' }
        $lag = ([DateTimeOffset]::Parse($pulses[$i].sent) - $start).TotalSeconds - $expected[$i]
        if ($pulses[$i].key -ne $key -or $pulses[$i].offset -ne $expected[$i] -or $lag -lt 0 -or $lag -gt 1) {
            $issues.Add('sequência de entrada divergente')
            break
        }
    }
}
$hostLines = @(Select-String -LiteralPath (Join-Path $Tentativa 'stderr.log') -Pattern 'ms/frame \((?<prep>[\d.]+) preparing: copies (?<copy>[\d.]+) ms (?<mb>[\d.]+) MB, textures .*?; (?<wait>[\d.]+) on the GPU; (?<back>[\d.]+) copying back .*?\((?<comp>\d+) being made\)' | ForEach-Object {
    $stamp = [DateTime]::ParseExact($_.Line.Substring(0,19),'dd/MM/yyyy HH:mm:ss',[CultureInfo]::InvariantCulture)
    $at = [DateTimeOffset]::new($stamp, $start.ToLocalTime().Offset)
    $groups = $_.Matches[0].Groups
    [pscustomobject]@{epoch=$at.ToUnixTimeMilliseconds(); preparing=[double]$groups['prep'].Value; uploads=[double]$groups['copy'].Value; uploadMB=[double]$groups['mb'].Value; wait=[double]$groups['wait'].Value; copyingBack=[double]$groups['back'].Value; compiling=[int]$groups['comp'].Value}
})
$flightLines = @(Select-String -LiteralPath (Join-Path $Tentativa 'stderr.log') -Pattern '([\d.]+) submissions refused and waited' | ForEach-Object {
    $stamp = [DateTime]::ParseExact($_.Line.Substring(0,19),'dd/MM/yyyy HH:mm:ss',[CultureInfo]::InvariantCulture)
    $at = [DateTimeOffset]::new($stamp, $start.ToLocalTime().Offset)
    [pscustomobject]@{epoch=$at.ToUnixTimeMilliseconds(); perFrame=[double]$_.Matches[0].Groups[1].Value}
})
$memory = @(Select-String -LiteralPath (Join-Path $Tentativa 'stderr.log') -Pattern "card's own: budget (\d+) MB, in use (\d+) MB.*?shared with the card: budget (\d+) MB, in use (\d+) MB" | ForEach-Object {
    $groups = $_.Matches[0].Groups
    [pscustomobject]@{localTime=$_.Line.Substring(0,19); localBudgetMB=[int]$groups[1].Value; localUseMB=[int]$groups[2].Value; sharedBudgetMB=[int]$groups[3].Value; sharedUseMB=[int]$groups[4].Value}
})
$settles = @(Select-String -LiteralPath (Join-Path $Tentativa 'stderr.log') -Pattern '([\d.]+) ms waiting for the card in them; settled for: .*?title memory read ([\d.]+) \(by a buffer copy ([\d.]+), a fill of upload memory ([\d.]+), a texture ([\d.]+)\)' | ForEach-Object {
    $stamp = [DateTime]::ParseExact($_.Line.Substring(0,19),'dd/MM/yyyy HH:mm:ss',[CultureInfo]::InvariantCulture)
    $at = [DateTimeOffset]::new($stamp, $start.ToLocalTime().Offset)
    $g = $_.Matches[0].Groups
    [pscustomobject]@{epoch=$at.ToUnixTimeMilliseconds(); waitMs=[double]$g[1].Value; readsPerFrame=[double]$g[2].Value; copyPerFrame=[double]$g[3].Value; fillPerFrame=[double]$g[4].Value; texturePerFrame=[double]$g[5].Value}
})
$allIds = [Collections.Generic.HashSet[long]]::new()
$segments = @(foreach ($offset in 0,20,40) {
    $from = $start.AddSeconds($offset).ToUnixTimeMilliseconds()
    $until = $from + 20000
    $slice = @($frames | Where-Object { [long]$_.EpochMs -ge $from -and [long]$_.EpochMs -lt $until })
    foreach ($frame in $slice) {
        if (!$allIds.Add([long]$frame.Frame) -or [long]$frame.IntervalUs -le 0) { $issues.Add('quadro repetido ou intervalo inválido'); break }
    }
    $intervals = @($slice | Select-Object -Skip 1 | ForEach-Object { [double]$_.IntervalUs / 1000 } | Sort-Object)
    $n = $intervals.Count
    if (!$n) { throw "Trecho sem intervalos no segundo $offset." }
    $ms = ($intervals | Measure-Object -Sum).Sum
    if ($ms -lt 18000) { $issues.Add("cobertura insuficiente no segundo $offset") }
    $tail = $intervals | Select-Object -Last ([int][math]::Ceiling($n * .01)) | Measure-Object -Average
    # The host logs averages about every five seconds. Use only samples fully inside this segment.
    $samples = @($hostLines | Where-Object { $_.epoch -ge $from+5000 -and $_.epoch -lt $until })
    if ($samples.Count -lt 2) { $issues.Add("telemetria insuficiente no segundo $offset") }
    $compiling = @($samples | Where-Object compiling -gt 0).Count
    if ($run.experimento -eq 'LOCALLIGHTS' -and $compiling) { $issues.Add("PSO em compilação no segundo $offset") }
    $over100 = @($intervals | Where-Object { $_ -gt 100 }).Count
    [ordered]@{
        offset=$offset; frames=$n; seconds=$ms/1000; fps=1000*$n/$ms; meanMs=$ms/$n
        p95Ms=$intervals[[int][math]::Ceiling(.95*$n)-1]; p99Ms=$intervals[[int][math]::Ceiling(.99*$n)-1]
        low1Fps=1000/$tail.Average; maxMs=$intervals[-1]; over100=$over100
        drawsMean=($slice | Measure-Object -Property Draws -Average).Average
        hostSamples=$samples; samplesCompiling=$compiling
        refusedPerFrame=@($flightLines | Where-Object { $_.epoch -ge $from+1000 -and $_.epoch -lt $until } | ForEach-Object perFrame)
        settleSamples=@($settles | Where-Object { $_.epoch -ge $from+1000 -and $_.epoch -lt $until })
    }
})
[ordered]@{run=(Split-Path $Tentativa -Leaf); build=$run.binaryHash; reasons=@($issues); accepted=($issues.Count -eq 0); segments=$segments; memoryObservations=$memory} | ConvertTo-Json -Depth 5
