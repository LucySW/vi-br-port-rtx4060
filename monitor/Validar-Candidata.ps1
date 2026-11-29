#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Executable,
    [ValidateSet(0,195)] [int] $MinimoGeometria = 195,
    [Parameter(Mandatory)] [string] $CaseRoot,
    [Parameter(Mandatory)] [string] $Bvh,
    [string] $OutputRoot = (Join-Path $PSScriptRoot 'dados/testes')
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$Executable = (Resolve-Path -LiteralPath $Executable).Path
$inputs = @{
    Shadow = (Resolve-Path -LiteralPath (Join-Path $CaseRoot 'shadow-cases')).Path
    Water = (Resolve-Path -LiteralPath (Join-Path $CaseRoot 'water-case')).Path
    Geometry = (Resolve-Path -LiteralPath (Join-Path $CaseRoot 'geometry-cases')).Path
    Bvh = (Resolve-Path -LiteralPath $Bvh).Path
}
if (Get-Process | Where-Object { $_.ProcessName -in 'game_scarlett_master','victory','kelvaroq' }) {
    throw 'Há um processo do projeto em andamento. Feche a sessão ou aguarde a execução anterior.'
}
$sha = (Get-FileHash -LiteralPath $Executable -Algorithm SHA256).Hash.ToLowerInvariant()
$runName = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffffff') + '-' + $sha.Substring(0,12)
$run = Join-Path ([IO.Path]::GetFullPath($OutputRoot)) $runName
[void] [IO.Directory]::CreateDirectory($run)

$options = @(
    @{ Name='shadow-padrao-rt0'; Input=$inputs.Shadow; Count=5; Minimum=5; Rt='0' }
    @{ Name='shadow-padrao-rt1'; Input=$inputs.Shadow; Count=5; Minimum=5; Rt='1' }
    @{ Name='shadow-idiom-rt0'; Input=$inputs.Shadow; Count=5; Minimum=5; Rt='0'; Wave='idiom' }
    @{ Name='shadow-idiom-rt1'; Input=$inputs.Shadow; Count=5; Minimum=5; Rt='1'; Wave='idiom' }
    @{ Name='water-on'; Input=$inputs.Water; Count=1; Minimum=1; Rt='1'; Water='1'; FirstAttempt=$true }
    @{ Name='water-off'; Input=$inputs.Water; Count=1; Minimum=1; Rt='1'; Water='0' }
    @{ Name='bvh'; Input=$inputs.Bvh; Count=52; Minimum=52; Rt='0' }
    @{ Name='geometry'; Input=$inputs.Geometry; Count=195; Minimum=$MinimoGeometria; Rt='0'; Geometry=$true }
)
$envNames = @(
    'VICTORY_HOST_MAX_WAVE','VICTORY_HOST_WAVE','VICTORY_WAVE_LOCAL','VICTORY_WAVE_WHY',
    'VICTORY_RT_MISS','VICTORY_WATER_TILE_SLOTS','VICTORY_CACHE_DIR','VICTORY_DATA_DIR','RUST_LOG'
)
$saved = @{}
foreach ($name in $envNames) { $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
try {
    $env:VICTORY_HOST_MAX_WAVE = '32'
    $env:VICTORY_HOST_WAVE = '32'
    $env:VICTORY_WAVE_WHY = '1'
    $env:VICTORY_CACHE_DIR = Join-Path $run 'cache'
    $env:VICTORY_DATA_DIR = Join-Path $run 'data'
    $env:RUST_LOG = 'warn'
    $results = foreach ($test in $options) {
        $env:VICTORY_RT_MISS = $test.Rt
        [Environment]::SetEnvironmentVariable('VICTORY_WAVE_LOCAL', $test.Wave, 'Process')
        [Environment]::SetEnvironmentVariable('VICTORY_WATER_TILE_SLOTS', $test.Water, 'Process')
        $log = Join-Path $run ($test.Name + '.log')
        & $Executable translate --validate --pipelines --list --jobs 2 $test.Input *> $log
        $code = $LASTEXITCODE
        $text = Get-Content -LiteralPath $log -Raw
        $stage = if ($test.Geometry) {'vertex, geometry and pixel'} else {'compute'}
        $pattern = "(\d+) emitted of (\d+) $stage programs; (\d+) validated, (\d+) pipelines"
        if ($text -match $pattern) {
            $emitted = [int] $Matches[1]
            $count = [int] $Matches[2]
            $validated = [int] $Matches[3]
            $pipelines = [int] $Matches[4]
        } elseif ($test.Geometry -and $text -match 'containers\s+195 \(0 duplicates skipped\)') {
            $count = 195
            $emitted = 0
            $validated = 0
            $pipelines = 0
        } else {
            $emitted = $null
            $count = $null
            $validated = $null
            $pipelines = $null
        }
        $retry = $text -match 'WAVE64-RETRY'
        [ordered]@{
            name=$test.Name; emitted=$emitted; inputs=$count; validated=$validated; pipelines=$pipelines
            floor=$test.Minimum; nativeExit=$code; retestTriggered=$retry; log=$log
            pass=($code -eq 0 -and $count -eq $test.Count -and $pipelines -ge $test.Minimum -and
                  $validated -ge $test.Minimum -and (!$test.FirstAttempt -or !$retry))
        }
    }
    $summary = [ordered]@{
        binary=$Executable; sha256=$sha; deviceProfile='D3D12 Wave32'; output=$run; results=@($results)
        regressions=@($results | Where-Object { !$_.pass } | ForEach-Object { $_.name })
    }
    $json = $summary | ConvertTo-Json -Depth 8
    $json | Set-Content -LiteralPath (Join-Path $run 'resumo.json') -Encoding utf8
    $json
    if ($summary.regressions.Count) { exit 1 }
} finally {
    foreach ($name in $envNames) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
}
