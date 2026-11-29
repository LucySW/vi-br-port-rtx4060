#requires -Version 7.2
[CmdletBinding()]
param(
    [string] $DataDir = (Join-Path $PSScriptRoot 'dados'),
    [ValidateRange(1, 168)] [int] $Hours = 48
)

$ErrorActionPreference = 'Stop'
$DataDir = [IO.Path]::GetFullPath($DataDir)
[void] [IO.Directory]::CreateDirectory($DataDir)
$backlog = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'pendencias.json') -Raw | ConvertFrom-Json -AsHashtable
$lastPath = Join-Path $DataDir 'ultima-execucao.json'
$last = if (Test-Path -LiteralPath $lastPath) {
    Get-Content -LiteralPath $lastPath -Raw | ConvertFrom-Json -AsHashtable
}
$since = [DateTime]::UtcNow.AddHours(-$Hours)
$events = @(
    Get-ChildItem -LiteralPath (Join-Path $DataDir 'mudancas') -Filter '*.json' -File -ErrorAction SilentlyContinue |
        Where-Object LastWriteTimeUtc -ge $since |
        ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json -AsHashtable } |
        Where-Object { $_.current } |
        Sort-Object @{ Expression={ $_.priority }; Descending=$true }, @{ Expression={ $_.observedAt }; Descending=$true }
)
$steps = @{
    adaptar='Já existe uma correção útil. Adaptar e testar na nossa árvore.'
    testar='Há uma pista específica. Confirmar se corrige o mesmo defeito neste PC.'
    validar_visual='Tradução local confirmada. Próxima evidência é visual.'
    medir='Medir o gargalo local antes de escolher uma otimização.'
    concluido='Validado neste PC. Seguir para a próxima pendência.'
    descartado='Candidato descartado com evidência. Acompanhar mudanças futuras.'
}
$lines = [Collections.Generic.List[string]]::new()
$lines.Add('# Fila de inteligência externa')
$lines.Add('')
if ($last) {
    $ok = @($last.repositories | Where-Object { $_.status -eq 'ok' }).Count
    $sp = [TimeZoneInfo]::FindSystemTimeZoneById('E. South America Standard Time')
    $finished = if ($last.finishedAt -is [DateTime]) { [DateTimeOffset]::new($last.finishedAt) }
    else { [DateTimeOffset]::Parse([string] $last.finishedAt, [Globalization.CultureInfo]::InvariantCulture) }
    $when = [TimeZoneInfo]::ConvertTime($finished, $sp)
    $changeCount = if ($last.changes -eq 1) { '1 mudança' } else { "$($last.changes) mudanças" }
    $lines.Add("Última coleta em São Paulo às $($when.ToString('HH:mm:ss')) de $($when.ToString('dd/MM/yyyy')). $ok/$($last.repositories.Count) fontes consultadas. $changeCount nessa rodada.")
} else { $lines.Add('A primeira coleta ainda está pendente.') }
$lines.Add('')
$lines.Add("Mudanças recentes de $Hours horas são cruzadas com sintomas, PRs e arquivos. Uma correspondência sinaliza revisão. A validação local decide se a tarefa pode ser encerrada.")
foreach ($task in ($backlog | Sort-Object { $_.order })) {
    $override = Join-Path $DataDir ("decisoes/" + $task.id + '.json')
    if (Test-Path -LiteralPath $override) {
        $review = Get-Content -LiteralPath $override -Raw | ConvertFrom-Json -AsHashtable
        foreach ($k in @('state','evidence','next')) { if ($review[$k]) { $task[$k] = $review[$k] } }
        $task.sources += @($review.sources | Where-Object { $_ })
    }
    $lines.Add('')
    $lines.Add("## $($task.area)")
    $lines.Add('')
    $lines.Add("**Decisão** · $($steps[$task.state])")
    $lines.Add('')
    $lines.Add($task.evidence)
    if ($task.next) { $lines.Add("Próximo teste. $($task.next)") }
    $links = @($task.sources | Sort-Object -Unique | ForEach-Object {
        $url = $_
        $label = $url -replace '^https://github\.com/', ''
        $label = $label -replace '/(pull|issues)/(\d+)$', ' #$2'
        $label = $label -replace '/commit/([a-f0-9]{8})[a-f0-9]*$', ' $1'
        "[$label]($url)"
    })
    if ($links.Count) { $lines.Add(($links -join ' · ')) }
    if ($task.state -eq 'concluido') { continue }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $matchesForTask = @(
        foreach ($event in $events) {
            $keys = @($event.ref) + @($event.commits.subject) + @($event.files)
            if (($event.source -in $task.sources -or ($keys -join ' ') -match $task.pattern) -and $seen.Add([string] $event.current)) { $event }
        }
    )
    if ($matchesForTask.Count) {
        $lines.Add('')
        $lines.Add("**Mudanças que podem afetar esta pendência**")
        $lines.Add('')
        foreach ($event in ($matchesForTask | Select-Object -First 3)) {
            $title = @($event.commits.subject | Where-Object { $_ } | Select-Object -First 1)
            $subject = if ($title) { [string] $title[0] } else { [string] $event.ref }
            $subject = ($subject -replace '[\[\]<>`\x00-\x1F]', ' ').Trim()
            if ($subject.Length -gt 125) { $subject = $subject.Substring(0,125) + '…' }
            $lines.Add("- $($event.repo) · $subject · [Revisão $($event.current.Substring(0,8))]($($event.source))")
        }
    }
}
if ($events.Count) {
    $lines.Add('')
    $lines.Add('## Últimas mudanças coletadas')
    $lines.Add('')
    foreach ($event in ($events | Select-Object -First 12)) {
        $ref = ([string] $event.ref -replace '[\[\]<>`\x00-\x1F]', ' ').Trim()
        $lines.Add("- $($event.repo) · $ref · [Revisão $($event.current.Substring(0,8))]($($event.source))")
    }
}
$path = Join-Path $DataDir 'AGORA.md'
$temp = "$path.$PID.tmp"
[IO.File]::WriteAllLines($temp, $lines)
[IO.File]::Move($temp,$path,$true)
$path
