#requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateSet('A1','B1','B2','A2','A3','B3')]
    [string[]] $Rodadas = @('A1','B1','B2','A2'),
    [ValidateSet('WIDE_WAKE','MIPS','BAR','WORKERS','AGUA','LOCALLIGHTS','MAPEAMENTO')]
    [string] $Experimento = 'WIDE_WAKE',
    [Parameter(Mandatory)] [string] $BancadaRoot,
    [Parameter(Mandatory)] [string] $Pasta,
    [switch] $Aquecer,
    [switch] $TrajetoCurto,
    [switch] $Autosave,
    [string] $SlotManual,
    [ValidatePattern('^[a-z0-9-]+$')] [string] $Cena,
    [ValidateRange(5, 295)] [int[]] $SondarAos = @(),
    [ValidateRange(1, 100000)] [int] $DrawsMin = 4000,
    [ValidateRange(1, 100000)] [int] $DrawsMax = 8000,
    [ValidateRange(8, 64)] [int] $AmostrasCena = 42,
    [ValidateRange(21, 300)] [int] $AtrasoCena = 21,
    [ValidateRange(1, 32)] [int] $MapThreads,
    [ValidateSet('0','1')] [string] $MapSame = '0',
    [ValidateSet('0','1')] [string] $MapRuns = '0',
    [switch] $RegistrarStreaming,
    [ValidateSet('Off','Record','Replay')] [string] $TapeMode = 'Off',
    [string] $TapePath,
    [string[]] $TapePulse = @(),
    [string] $GateManifest,
    [string] $GatePython,
    [ValidateRange(5,90)] [int] $GateTimeout = 30,
    [ValidatePattern('^(Enter|Esc|Tab|Back|Up|Down|Left|Right|[A-Z0-9])$')] [string[]] $PreparacaoTeclas = @(),
    [ValidateRange(5, 180)] [int] $Segundos = 24
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $BancadaRoot).Path
if ($MapThreads -eq 1 -and $MapSame -eq '1' -and $MapRuns -eq '0') { throw 'SAME isolado não atua com uma thread.' }
if ($Experimento -ne 'MAPEAMENTO' -and ($MapSame -eq '1' -or $MapRuns -eq '1')) { throw 'Flags de alias pertencem ao experimento MAPEAMENTO.' }
$Pasta = (Resolve-Path -LiteralPath $Pasta).Path
if ($DrawsMin -gt $DrawsMax) { throw 'A faixa de draws está invertida.' }
if ($Autosave -and $TrajetoCurto) { throw 'O roteiro da varanda requer o slot manual.' }
if ($Autosave -and $SlotManual) { throw 'Escolha um autosave ou um slot manual.' }
if ($SondarAos | Where-Object { $_ -ge $AtrasoCena - 2 }) {
    throw 'As sondagens devem anteceder a janela de medição.'
}
if ($TrajetoCurto -and ($Segundos -ne 60 -or $Aquecer)) {
    throw 'O trajeto usa três trechos de 20 segundos com cache previamente aquecido.'
}
if ($TapeMode -eq 'Off' -and ($GateManifest -or $GatePython)) { throw 'Porta visual requer fita.' }
if ($TapeMode -ne 'Off') {
    if (!$GateManifest -or !$GatePython) { throw 'Fita requer -GateManifest e -GatePython (ancora de exploracao verificada). ' }
    $GateManifest = (Resolve-Path -LiteralPath $GateManifest).Path
    $GatePython = (Resolve-Path -LiteralPath $GatePython).Path
    $gateTool = Join-Path $PSScriptRoot 'Porta-Visual.py'
    $gateCheck = & $GatePython -B $gateTool $GateManifest | ConvertFrom-Json -AsHashtable
    if ($LASTEXITCODE -or !$gateCheck.pass -or $gateCheck.size[0] -ne 1560 -or $gateCheck.size[1] -ne 780) { throw 'Ancora visual invalida ou dimensoes diferentes de 1560x780.' }
    if ($Segundos -lt 8) { throw 'Fita com marcos intermediarios requer >=8 s.' }
    if ($Experimento -ne 'MAPEAMENTO' -or $Aquecer -or $TrajetoCurto -or $PreparacaoTeclas.Count -or $SondarAos.Count -or !$TapePath -or $Segundos -ge 179) { throw 'Fita requer rodada fixa MAPEAMENTO, duração <179 s, sem outras entradas.' }
    $TapePath = [IO.Path]::GetFullPath($TapePath)
    if ($TapeMode -eq 'Replay') {
        if ($TapePulse.Count) { throw 'Não enviar pulsos durante replay.' }
        $endLine = Get-Content -LiteralPath $TapePath -Tail 1
        if ($endLine -notmatch '^end (\d+)$') { throw 'Fita incompleta.' }
        if ([int]$Matches[1] -lt $Segundos*1000 -or [int]$Matches[1] -gt ($Segundos+2)*1000) { throw 'Duração da fita incompatível.' }
    } elseif ($Rodadas.Count -ne 1) { throw 'Gravação aceita apenas uma rodada por arquivo.' }
}
$pulses = @($TapePulse | ForEach-Object {
    if ($_ -notmatch '^(\d+):(Enter|Esc|Tab|Back|Up|Down|Left|Right|[A-Z0-9])$') { throw 'Pulso inválido: use segundo:tecla.' }
    $n=[int]$Matches[1];$k=$Matches[2]
    if ($TapeMode -ne 'Record' -or $n -lt 2 -or $n -ge $Segundos-2) { throw 'Pulso fora da gravação.' }
    [pscustomobject]@{at=$n;key=$k}
} | Sort-Object at)
for ($i=1;$i -lt $pulses.Count;$i++){if($pulses[$i].at-$pulses[$i-1].at -lt 2){throw 'Pulsos devem distar >=2 s.'}}
$roundFolder = if ($TrajetoCurto) { 'rodadas-trajeto' } else { 'rodadas' }
$controller = Join-Path $PSScriptRoot 'Testar-Thin.ps1'
$slot = if ($SlotManual) { (Resolve-Path -LiteralPath $SlotManual).Path } else {
    Join-Path $root 'work/thin-ab/saves-candidatos/PlayGround/SARC0000~f3a9b4e1a0576c96'
}
$binary = Join-Path $Pasta 'launcher/target/release/victory.exe'
$shell = (Get-Process -Id $PID).Path

Add-Type -AssemblyName System.Drawing
if (!('VictoryBenchmarkWindow' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class VictoryBenchmarkWindow {
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)]
    public struct Point { public int X, Y; }
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr window, int command);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, IntPtr processId);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    [DllImport("user32.dll")] static extern bool AttachThreadInput(uint from, uint to, bool attach);
    public static bool ActivateBenchmarkWindow(IntPtr window) {
        var current = GetCurrentThreadId();
        var foreground = GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero);
        if (foreground == 0 || foreground == current) return SetForegroundWindow(window);
        if (!AttachThreadInput(current, foreground, true)) return false;
        try { return SetForegroundWindow(window); }
        finally { AttachThreadInput(current, foreground, false); }
    }
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr window, ref Point point);
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(Point point);
    public static bool VisibleArea(uint expected, int x, int y, int width, int height) {
        foreach (var point in new[] {
            new Point { X = x + width / 4, Y = y + height / 4 },
            new Point { X = x + width / 2, Y = y + height / 2 },
            new Point { X = x + width / 4, Y = y + 3 * height / 4 }
        }) {
            GetWindowThreadProcessId(WindowFromPoint(point), out var found);
            if (found != expected) return false;
        }
        return true;
    }
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr window, uint message, UIntPtr w, IntPtr l);
}
'@
}
[void][VictoryBenchmarkWindow]::SetProcessDPIAware()

function Set-GameForeground([Diagnostics.Process] $Game) {
    $Game.Refresh()
    $handle = $Game.MainWindowHandle
    if ($handle -eq [IntPtr]::Zero) { return $false }
    if ([VictoryBenchmarkWindow]::GetForegroundWindow() -eq $handle) { return $true }
    if ([VictoryBenchmarkWindow]::IsIconic($handle)) {
        [void][VictoryBenchmarkWindow]::ShowWindowAsync($handle, 9)
    }
    $activation = New-Object -ComObject WScript.Shell
    try {
        [void]$activation.AppActivate($Game.Id)
        [void][VictoryBenchmarkWindow]::SetForegroundWindow($handle)
        Start-Sleep -Milliseconds 250
        if ([VictoryBenchmarkWindow]::GetForegroundWindow() -ne $handle) {
            [void][VictoryBenchmarkWindow]::ActivateBenchmarkWindow($handle)
            Start-Sleep -Milliseconds 250
        }
        return ([VictoryBenchmarkWindow]::GetForegroundWindow() -eq $handle)
    } finally {
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($activation)
    }
}

function Save-Scene([Diagnostics.Process] $Game, [string] $Destination, [int] $MaxWidth = 1560, [int] $MaxHeight = 780) {
    $Game.Refresh()
    $handle = $Game.MainWindowHandle
    if ($handle -eq [IntPtr]::Zero) { throw 'A janela experimental não está visível.' }
    if (!(Set-GameForeground $Game)) {
        $note = [IO.Path]::ChangeExtension($Destination, '.txt')
        [IO.File]::WriteAllText($note, 'Captura omitida: a janela não estava em primeiro plano.')
        return
    }
    $area = [VictoryBenchmarkWindow+Rect]::new()
    $corner = [VictoryBenchmarkWindow+Point]::new()
    if (![VictoryBenchmarkWindow]::GetClientRect($handle, [ref] $area) -or
        ![VictoryBenchmarkWindow]::ClientToScreen($handle, [ref] $corner)) {
        throw 'Falha ao localizar a área de jogo.'
    }
    # Keep the wall, porch and water in view and exclude the desktop's
    # always-on-top panel at the lower right.
    $width = [Math]::Min($area.Right, $MaxWidth)
    $height = [Math]::Min($area.Bottom, $MaxHeight)
    if (![VictoryBenchmarkWindow]::VisibleArea([uint32] $Game.Id, $corner.X, $corner.Y, $width, $height)) {
        [IO.File]::WriteAllText([IO.Path]::ChangeExtension($Destination, '.txt'), 'Captura omitida: outra janela cobre a área medida.')
        return
    }
    $bitmap = [Drawing.Bitmap]::new($width, $height)
    try {
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        try {
            $graphics.CopyFromScreen($corner.X, $corner.Y, 0, 0, $bitmap.Size)
        } finally { $graphics.Dispose() }
        if ([VictoryBenchmarkWindow]::GetForegroundWindow() -ne $handle -or
            ![VictoryBenchmarkWindow]::VisibleArea([uint32] $Game.Id, $corner.X, $corner.Y, $width, $height)) {
            [IO.File]::WriteAllText([IO.Path]::ChangeExtension($Destination, '.txt'), 'Captura omitida: a janela mudou durante a leitura.')
            return
        }
        $bitmap.Save($Destination, [Drawing.Imaging.ImageFormat]::Png)
    } finally { $bitmap.Dispose() }
}

foreach ($round in $Rodadas) {
    $argsList = @('-NoProfile','-File',('"{0}"' -f $controller),'-Acao','Abrir',
        '-Experimento',$Experimento,'-Rodada',$round,'-Pasta',('"{0}"' -f $Pasta),'-BancadaRoot',('"{0}"' -f $root),'-MapSame',$MapSame,'-MapRuns',$MapRuns)
    if (!$Autosave) { $argsList += @('-SlotAdicional',('"{0}"' -f $slot),'-SomenteSlotManual') }
    if ($MapThreads) { $argsList += @('-MapThreads', $MapThreads.ToString()) }
    if ($RegistrarStreaming) { $argsList += '-RegistrarStreaming' }
    if ($TapeMode -ne 'Off') { $argsList += @('-TapeMode',$TapeMode,'-TapePath',('"{0}"' -f $TapePath)) }
    if ($TrajetoCurto) { $argsList += '-TrajetoCurto' }
    $wrapper = Start-Process -FilePath $shell -ArgumentList $argsList -WorkingDirectory $root -WindowStyle Hidden -PassThru
    $game = $null
    $attempt = $null
    $run = $null
    $sceneAt = $null
    $inputCount = 0
    $lastPress = [DateTimeOffset]::MinValue
    $minutes = if ($Aquecer) { 8 } else { 3 }
    $limit = [DateTimeOffset]::UtcNow.AddMinutes($minutes)
    try {
        while ([DateTimeOffset]::UtcNow -lt $limit) {
            if ($wrapper.HasExited) { throw "O launcher da rodada $round saiu com código $($wrapper.ExitCode)." }
            if (!$attempt) {
                $entry = Get-ChildItem -Directory -LiteralPath (Join-Path $Pasta "$roundFolder/$round") -ErrorAction SilentlyContinue |
                    Sort-Object Name -Descending | Select-Object -First 1
                if ($entry -and (Test-Path -LiteralPath (Join-Path $entry.FullName 'rodada.json'))) {
                    $run = Get-Content -Raw -LiteralPath (Join-Path $entry.FullName 'rodada.json') | ConvertFrom-Json
                    if ($run.wrapperPid -eq $wrapper.Id) { $attempt = $entry.FullName }
                }
            }
            if (!$game) {
                $candidate = Get-Process -Name victory -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $binary } | Select-Object -First 1
                if ($candidate) {
                    $owner = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId=$($candidate.Id)"
                    if ($owner.ParentProcessId -eq $wrapper.Id) { $game = $candidate }
                }
            }
            if ($attempt -and $game -and (Test-Path -LiteralPath $run.runtimeCsv)) {
                $rows = @(Get-Content -LiteralPath $run.runtimeCsv -Tail 64 | ForEach-Object {
                    if ($_ -match '^(\d+),\d+,\d+,(\d+)$') {
                        [pscustomobject]@{ time=[long]$Matches[1]; draws=[int]$Matches[2] }
                    }
                })
                $stationary = @($rows | Where-Object { $_.draws -ge $DrawsMin -and $_.draws -le $DrawsMax })
                if ($stationary.Count -ge $AmostrasCena) {
                    $sceneAt = [DateTimeOffset]::FromUnixTimeMilliseconds($stationary[0].time)
                    break
                }
                $last = @($rows | Select-Object -Last 20)
                if ($last.Count -eq 20 -and @($last | Where-Object { $_.draws -eq 11 }).Count -ge 16 -and
                    $inputCount -lt 3 -and ([DateTimeOffset]::UtcNow - $lastPress).TotalSeconds -gt 15) {
                    & $controller -Acao Player -BancadaRoot $root -Experimento $Experimento -Pasta $Pasta -Rodada $round -TrajetoCurto:$TrajetoCurto
                    $inputCount++
                    $lastPress = [DateTimeOffset]::UtcNow
                    Write-Output "$round PLAYER $inputCount"
                }
            }
            Start-Sleep -Milliseconds 850
        }
        if (!$sceneAt) { throw "Nenhuma janela estacionária na rodada $round." }
        if ($Aquecer) {
            $warmLimit = [DateTimeOffset]::UtcNow.AddMinutes(6)
            $pending = $null
            do {
                if ($game.HasExited) { throw "O jogo encerrou durante o aquecimento de $round." }
                $queueLine = Get-Content -LiteralPath (Join-Path $attempt 'stderr.log') -Tail 250 |
                    Where-Object { $_ -match '\d+ being made' } | Select-Object -Last 1
                if ($queueLine -match '(\d+) being made') {
                    $newPending = [int]$Matches[1]
                    if ($newPending -ne $pending -and ($null -eq $pending -or $newPending -eq 0 -or [math]::Abs($newPending - $pending) -ge 50)) {
                        $pending = $newPending
                        Write-Output "$round aquecimento em jogo: $pending PSOs pendentes"
                    }
                    if ($newPending -eq 0) { break }
                }
                Start-Sleep -Seconds 3
            } while ([DateTimeOffset]::UtcNow -lt $warmLimit)
            if ($pending -ne 0) { throw 'A fila de pipelines ainda não zerou.' }
            [IO.File]::WriteAllText((Join-Path $attempt 'aquecimento.json'), '{"pipelinesEmCompilacao":0}' + "`n")
            continue
        }
        $start = $sceneAt.AddSeconds($AtrasoCena)
        $focusedAtScene = Set-GameForeground $game
        $preparation = @()
        if ($PreparacaoTeclas.Count) {
            Save-Scene $game (Join-Path $attempt 'preparacao-inicio.png')
            foreach ($key in $PreparacaoTeclas) {
                if (Test-Path -LiteralPath $run.inputFile) { throw 'A entrada anterior ainda está pendente.' }
                $sent = [DateTimeOffset]::UtcNow
                [IO.File]::WriteAllText($run.inputFile + '.tmp', $key)
                [IO.File]::Move($run.inputFile + '.tmp', $run.inputFile)
                Start-Sleep -Milliseconds 380
                if (Test-Path -LiteralPath $run.inputFile) { throw "A tecla $key não foi consumida." }
                $preparation += [ordered]@{key=$key; sent=$sent.ToString('o')}
            }
            if (($start - [DateTimeOffset]::UtcNow).TotalSeconds -lt 2) {
                throw 'A preparação excedeu o tempo disponível antes da janela.'
            }
        }
        [IO.File]::WriteAllText((Join-Path $attempt 'janela.json'), ([ordered]@{
            sceneAnchor=$sceneAt.ToString('o'); start=$start.ToString('o'); seconds=$Segundos; focusedAtScene=$focusedAtScene
            checkpoint = if ($Cena) { $Cena } elseif ($Autosave) { 'autosave' } else { 'varanda' }
            anchorDraws = @($DrawsMin, $DrawsMax)
            preparation=$preparation
        } | ConvertTo-Json) + "`n")
        foreach ($offset in $SondarAos | Sort-Object -Unique) {
            $untilShot = ($sceneAt.AddSeconds($offset) - [DateTimeOffset]::UtcNow).TotalMilliseconds
            if ($untilShot -gt 0) { Start-Sleep -Milliseconds ([int] $untilShot) }
            if ($game.HasExited) { throw 'O runtime encerrou antes da sondagem.' }
            Save-Scene $game (Join-Path $attempt ('sondagem-{0:D3}.png' -f $offset)) 1560 1080
        }
        $waitMs = [math]::Max(0, [int](($start - [DateTimeOffset]::UtcNow).TotalMilliseconds) - 900)
        Start-Sleep -Milliseconds $waitMs
        $captureWidth = if ($Experimento -in 'AGUA','LOCALLIGHTS') { 1920 } else { 1560 }
        $gateEvidence = $null
        if ($TapeMode -eq 'Off') { Save-Scene $game (Join-Path $attempt 'varanda-antes.png') $captureWidth }
        else {
            $gateDir = Join-Path $attempt 'visual-gate'
            [void][IO.Directory]::CreateDirectory($gateDir)
            $limit = [DateTimeOffset]::UtcNow.AddSeconds($GateTimeout)
            $samples = [Collections.Generic.List[object]]::new()
            $consecutive = 0
            $previousAt = [DateTimeOffset]::MinValue
            $approved = $null
            while ([DateTimeOffset]::UtcNow -lt $limit -and !$game.HasExited) {
                if ([VictoryBenchmarkWindow]::GetForegroundWindow() -ne $game.MainWindowHandle) {
                    $consecutive=0; Start-Sleep -Milliseconds 250; continue
                }
                $shot = Join-Path $gateDir ('sample-{0:D3}.png' -f ($samples.Count+1))
                Save-Scene $game $shot 1560 780
                $captured=[DateTimeOffset]::UtcNow
                $report = $null
                if (Test-Path -LiteralPath $shot) {
                    $report = & $GatePython -B $gateTool $GateManifest $shot | ConvertFrom-Json -AsHashtable
                    $gateExit=$LASTEXITCODE
                    if ($gateExit -gt 1) { throw "Erro da porta visual: $($report.error)" }
                }
                $fresh = ([DateTimeOffset]::UtcNow-$captured).TotalMilliseconds -le 1200
                $sameManifest = $report -and $report.anchorManifestSha256 -eq $gateCheck.anchorManifestSha256
                $good = $report -and $report.pass -and $fresh -and $sameManifest -and ([VictoryBenchmarkWindow]::GetForegroundWindow() -eq $game.MainWindowHandle)
                if ($good) {
                    if (($captured-$previousAt).TotalMilliseconds -gt 2500) { $consecutive=0 }
                    $consecutive++
                    $previousAt=$captured
                } else { $consecutive=0 }
                $samples.Add([ordered]@{file=[IO.Path]::GetFileName($shot);capturedAt=$captured.ToString('o');report=$report;accepted=[bool]$good})
                if ($consecutive -ge 2) {
                    $approved=$shot
                    Copy-Item -LiteralPath $approved -Destination (Join-Path $attempt 'varanda-antes.png')
                    break
                }
                Start-Sleep -Milliseconds 200
            }
            $gateEvidence=[ordered]@{schema=1;passed=[bool]$approved;manifestPath=$GateManifest;anchorManifestSha256=$gateCheck.anchorManifestSha256;anchorImageSha256=$gateCheck.anchorImageSha256;approvedFile=if($approved){[IO.Path]::GetFileName($approved)}else{$null};samples=@($samples.ToArray())}
            [IO.File]::WriteAllText((Join-Path $attempt 'porta-visual.json'),($gateEvidence|ConvertTo-Json -Depth 10)+[char]10)
            if (!$approved) { throw 'Porta visual rejeitada: fita nao iniciou; preserve esta tentativa.' }
        }
        $tapeSummary = $null
        $pulseIndex = 0
        if ($TapeMode -ne 'Off') {
            if (!$focusedAtScene -or !(Test-Path -LiteralPath (Join-Path $run.tapeControl 'ready')) -or (Test-Path -LiteralPath (Join-Path $run.tapeControl 'error')) -or (Test-Path -LiteralPath $run.inputFile)) { throw 'Fita não está pronta, foco ausente ou entrada pendente.' }
            $waitMs = [math]::Max(0,[int](($start-[DateTimeOffset]::UtcNow).TotalMilliseconds))
            if($waitMs){Start-Sleep -Milliseconds $waitMs}
            $lastSample=$gateEvidence.samples[-1]
            if (([DateTimeOffset]::UtcNow-[DateTimeOffset]::Parse($lastSample.capturedAt)).TotalMilliseconds -gt 1500 -or
                [VictoryBenchmarkWindow]::GetForegroundWindow() -ne $game.MainWindowHandle) { throw 'Ultimo marco visual expirou ou perdeu foco.' }
            [IO.File]::WriteAllText((Join-Path $run.tapeControl 'go.tmp'),'')
            [IO.File]::Move((Join-Path $run.tapeControl 'go.tmp'),(Join-Path $run.tapeControl 'go'))
            $gateLimit = [DateTimeOffset]::UtcNow.AddSeconds(5)
            while (!(Test-Path -LiteralPath (Join-Path $run.tapeControl 'active'))) {
                if ($game.HasExited -or [DateTimeOffset]::UtcNow -gt $gateLimit -or (Test-Path -LiteralPath (Join-Path $run.tapeControl 'error'))) { throw 'Fita não iniciou.' }
                Start-Sleep -Milliseconds 20
            }
            $active = Get-Content -LiteralPath (Join-Path $run.tapeControl 'active') -Raw
            if ($active -notmatch 'epoch_ms=(\d+)') { throw 'Marco da fita inválido.' }
            $start = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$Matches[1])
            $windowPath = Join-Path $attempt 'janela.json'
            $window = Get-Content -LiteralPath $windowPath -Raw | ConvertFrom-Json -AsHashtable
            $window.start = $start.ToString('o')
            $window.tapeMode = $TapeMode
            $window.gateManifestSha256 = $gateEvidence.anchorManifestSha256
            $gateEvidence.activeAt = $start.ToString('o')
            $gateEvidence.approvedToActiveMs=($start-[DateTimeOffset]::Parse($gateEvidence.samples[-1].capturedAt)).TotalMilliseconds
            [IO.File]::WriteAllText((Join-Path $attempt 'porta-visual.json'),($gateEvidence|ConvertTo-Json -Depth 10)+[char]10)
            [IO.File]::WriteAllText($windowPath,($window|ConvertTo-Json -Depth 6)+[char]10)
        }
        $focusSamples = 0
        $foregroundMisses = 0
        $focusLosses = [Collections.Generic.List[object]]::new()
        $until = $start.AddSeconds($Segundos)
        $events = [Collections.Generic.List[object]]::new()
        $nextPulse = 20
        $milestones = [Collections.Generic.List[object]]::new()
        $milestoneOffsets=@([math]::Floor($Segundos/3),[math]::Floor($Segundos*2/3))
        $milestoneIndex=0
        while ([DateTimeOffset]::UtcNow -lt $until -and !$game.HasExited) {
            if ([DateTimeOffset]::UtcNow -ge $start) {
                $focusSamples++
                $foreground = [VictoryBenchmarkWindow]::GetForegroundWindow()
                if ($foreground -ne $game.MainWindowHandle) {
                    $foregroundMisses++
                    [uint32] $foregroundPid = 0
                    [void][VictoryBenchmarkWindow]::GetWindowThreadProcessId($foreground, [ref] $foregroundPid)
                    $focusLosses.Add([ordered]@{
                        at = [DateTimeOffset]::UtcNow.ToString('o')
                        process = (Get-Process -Id $foregroundPid -ErrorAction SilentlyContinue).ProcessName
                        sameProcess = $foregroundPid -eq $game.Id
                    })
                }
                if ($TapeMode -ne 'Off' -and $milestoneIndex -lt $milestoneOffsets.Count -and
                    ([DateTimeOffset]::UtcNow-$start).TotalSeconds -ge $milestoneOffsets[$milestoneIndex]) {
                    $offset=$milestoneOffsets[$milestoneIndex]
                    $name='marco-{0:D3}.png' -f [int]$offset
                    $before=[DateTimeOffset]::UtcNow
                    if ($foreground -eq $game.MainWindowHandle) {
                        Save-Scene $game (Join-Path $attempt $name) 1560 780
                    }
                    $after=[DateTimeOffset]::UtcNow
                    $milestones.Add([ordered]@{file=$name;targetSeconds=$offset;beforeMs=($before-$start).TotalMilliseconds;afterMs=($after-$start).TotalMilliseconds})
                    $milestoneIndex++
                }
                if ($TapeMode -eq 'Record' -and $pulseIndex -lt $pulses.Count -and ([DateTimeOffset]::UtcNow-$start).TotalSeconds -ge $pulses[$pulseIndex].at) {
                    if (Test-Path -LiteralPath $run.inputFile) { throw 'Entrada de gravação pendente.' }
                    [IO.File]::WriteAllText($run.inputFile+'.tmp',$pulses[$pulseIndex].key)
                    [IO.File]::Move($run.inputFile+'.tmp',$run.inputFile)
                    $pulseIndex++
                }
                if ($TrajetoCurto -and ([DateTimeOffset]::UtcNow - $start).TotalSeconds -ge $nextPulse -and $nextPulse -lt 60) {
                    $key = if ($nextPulse -lt 40) { 'L' } else { 'W' }
                    if (Test-Path -LiteralPath $run.inputFile) { throw 'A entrada anterior ainda está pendente.' }
                    $sent = [DateTimeOffset]::UtcNow
                    [IO.File]::WriteAllText($run.inputFile + '.tmp', $key)
                    [IO.File]::Move($run.inputFile + '.tmp', $run.inputFile)
                    $events.Add([ordered]@{offset=$nextPulse; key=$key; sent=$sent.ToString('o')})
                    $nextPulse += if ($nextPulse -lt 40) { 2 } else { 1 }
                }
            }
            Start-Sleep -Milliseconds 500
        }
        if ($TapeMode -ne 'Off') {
            if ($TapeMode -eq 'Record') {
                if ($pulseIndex -ne $pulses.Count -or (Test-Path -LiteralPath $run.inputFile)) { throw 'Pulsos de gravação incompletos.' }
                [IO.File]::WriteAllText((Join-Path $run.tapeControl 'stop.tmp'),'')
                [IO.File]::Move((Join-Path $run.tapeControl 'stop.tmp'),(Join-Path $run.tapeControl 'stop'))
            }
            $doneLimit=[DateTimeOffset]::UtcNow.AddSeconds(5)
            while (!(Test-Path -LiteralPath (Join-Path $run.tapeControl 'done'))) {
                if($game.HasExited -or [DateTimeOffset]::UtcNow -gt $doneLimit -or (Test-Path -LiteralPath (Join-Path $run.tapeControl 'error'))){throw 'Fita não terminou corretamente.'}
                Start-Sleep -Milliseconds 20
            }
            [IO.File]::WriteAllText((Join-Path $attempt 'marcos-fita.json'),($milestones.ToArray()|ConvertTo-Json -Depth 5)+[char]10)
            $tapeSummary = [ordered]@{}
            Get-Content -LiteralPath (Join-Path $run.tapeControl 'done') | ForEach-Object { $k,$v=$_ -split '=',2; $tapeSummary[$k]=$v }
            $tapeSummary.sha256=(Get-FileHash -LiteralPath $TapePath).Hash.ToLowerInvariant()
            if ($TapeMode -eq 'Replay' -and $tapeSummary.sha256 -ne $run.tapeHash) { throw 'Fita mudou durante replay.' }
            [IO.File]::WriteAllText((Join-Path $attempt 'fita.json'),($tapeSummary|ConvertTo-Json)+[char]10)
        }
        Start-Sleep -Seconds 1
        if ($TrajetoCurto) {
            if ($events.Count -ne 30 -or (Test-Path -LiteralPath $run.inputFile)) { throw 'Sequência de entrada incompleta.' }
            [IO.File]::WriteAllText((Join-Path $attempt 'trajeto.json'), ($events | ConvertTo-Json))
        }
        Save-Scene $game (Join-Path $attempt 'varanda-depois.png') $captureWidth
        $cameraCommandConsumed = $null
        if ($Experimento -eq 'AGUA' -and !$TrajetoCurto -and !$game.HasExited) {
            [IO.File]::WriteAllText($run.inputFile, 'L')
            $inputLimit = [DateTimeOffset]::UtcNow.AddSeconds(2)
            while ((Test-Path -LiteralPath $run.inputFile) -and [DateTimeOffset]::UtcNow -lt $inputLimit) {
                Start-Sleep -Milliseconds 100
            }
            $cameraCommandConsumed = !(Test-Path -LiteralPath $run.inputFile)
            if ($cameraCommandConsumed) {
                Start-Sleep -Milliseconds 750
                Save-Scene $game (Join-Path $attempt 'varanda-giro.png') $captureWidth
            }
        }
        $end = $until.ToUnixTimeMilliseconds()
        $flushLimit = [DateTimeOffset]::UtcNow.AddSeconds(25)
        do {
            $tail = Get-Content -LiteralPath $run.runtimeCsv -Tail 2 | Select-Object -Last 1
            if ($tail -match '^(\d+),' -and [long]$Matches[1] -ge $end) { break }
            Start-Sleep -Milliseconds 700
        } while ([DateTimeOffset]::UtcNow -lt $flushLimit -and !$game.HasExited)
        $metrics = & $controller -Acao ResumirRuntime -BancadaRoot $root -Experimento $Experimento -Pasta $Pasta -Rodada $round -Inicio $start -Segundos $Segundos -TrajetoCurto:$TrajetoCurto | ConvertFrom-Json -AsHashtable
        $metrics['focusSamples'] = $focusSamples
        $metrics['foregroundMisses'] = $foregroundMisses
        $metrics['focusLosses'] = @($focusLosses.ToArray())
        $metrics['sceneAnchor'] = $sceneAt.ToString('o')
        $metrics['wideWake'] = $run.wideWake
        $metrics['wavePairedFor'] = $run.wavePairedFor
        $metrics['cameraCommandConsumed'] = $cameraCommandConsumed
        $metrics['binaryHash'] = $run.binaryHash
        $metrics['manualSlotHashes'] = $run.manualSlot.hashes
        if ($Autosave) {
            $metrics['autosaveHashes'] = (Get-Content -Raw -LiteralPath (Join-Path $Pasta 'config.json') | ConvertFrom-Json -AsHashtable).seedHashes
        }
        $metrics['fixedCameraDrawsMedian'] = ($stationary | Sort-Object draws | Select-Object -Skip ([int][math]::Floor($stationary.Count / 2)) -First 1).draws
        $hostLog = Join-Path $attempt 'stderr.log'
        $hostWindows = @(Select-String -LiteralPath $hostLog -Pattern '^(.{19}).* (\d+) draws/frame, dropped (\d+) without a host pipeline \((\d+) being made\)' |
            ForEach-Object {
                $groups = $_.Matches[0].Groups
                $at = [DateTimeOffset]::ParseExact($groups[1].Value, 'dd/MM/yyyy HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
                if ($at -gt $start -and $at -lt $until) {
                    [ordered]@{ at=$at.ToString('o'); draws=[int]$groups[2].Value; dropped=[int]$groups[3].Value; compiling=[int]$groups[4].Value }
                }
            })
        $metrics['hostWindows'] = $hostWindows
        [IO.File]::WriteAllText((Join-Path $attempt 'resultado.json'), ($metrics | ConvertTo-Json -Depth 6) + "`n")
        Write-Output ($metrics | ConvertTo-Json -Depth 6 -Compress)
    } finally {
        if ($game -and !$game.HasExited) {
            $game.Refresh()
            if ($game.MainWindowHandle -ne [IntPtr]::Zero) {
                [void][VictoryBenchmarkWindow]::PostMessageW($game.MainWindowHandle, 0x0112, [UIntPtr]::new(0xF060), [IntPtr]::Zero)
            }
            if (!$game.WaitForExit(30000)) { Stop-Process -Id $game.Id }
        }
        if (!$wrapper.WaitForExit(12000)) { Stop-Process -Id $wrapper.Id }
    }
    if ($Experimento -eq 'LOCALLIGHTS' -and $TrajetoCurto) {
        $validation = & (Join-Path $PSScriptRoot 'Medir-Trajeto.ps1') -Tentativa $attempt | ConvertFrom-Json -AsHashtable
        $validationPath = Join-Path $attempt 'qualificacao.json'
        [IO.File]::WriteAllText($validationPath, ($validation | ConvertTo-Json -Depth 8) + [char]10)
        if (!$validation.accepted) {
            throw "Rodada $round excluída. $($validation.reasons -join ' / '). Arquivo: $validationPath"
        }
    }
    Start-Sleep -Seconds 3
}
