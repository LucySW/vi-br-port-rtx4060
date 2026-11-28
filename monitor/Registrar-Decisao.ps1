#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Task,
    [Parameter(Mandatory)] [ValidateSet('adaptar','testar','validar_visual','medir','concluido','descartado')] [string] $State,
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $Evidence,
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $Next,
    [string[]] $Sources,
    [string[]] $EventIds,
    [string] $DataDir = (Join-Path $PSScriptRoot 'dados')
)

$ErrorActionPreference = 'Stop'
$backlog = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'pendencias.json') -Raw | ConvertFrom-Json
if ($Task -notin $backlog.id) { throw 'Identificador de pendência desconhecido.' }
if ([string]::IsNullOrWhiteSpace($Evidence) -or [string]::IsNullOrWhiteSpace($Next)) {
    throw 'Informe a evidência e o próximo passo.'
}
$DataDir = [IO.Path]::GetFullPath($DataDir)
foreach ($id in $EventIds) {
    if ($id -notmatch '^[a-f0-9]{20}$' -or !(Test-Path -LiteralPath (Join-Path $DataDir "mudancas/$id.json"))) {
        throw "Evento desconhecido: $id"
    }
}
foreach ($url in $Sources) {
    $uri = $null
    if (![Uri]::TryCreate($url,[UriKind]::Absolute,[ref] $uri) -or $uri.Scheme -ne 'https' -or $url -match '\s|[()]') {
        throw "Use um link HTTPS válido: $url"
    }
}
$root = Join-Path $DataDir 'decisoes'
$history = Join-Path $root 'historico'
[void] [IO.Directory]::CreateDirectory($history)
$now = [DateTimeOffset]::UtcNow
$decision = [ordered]@{
    id=$Task; state=$State; evidence=$Evidence; next=$Next; sources=@($Sources)
    eventIds=@($EventIds); reviewedAt=$now.ToString('o')
}
$json = ($decision | ConvertTo-Json -Depth 6) + "`n"
$path = Join-Path $root "$Task.json"
$tmp = "$path.$PID.tmp"
$stamp = $now.UtcDateTime.ToString('yyyyMMddTHHmmssfffffff')
[IO.File]::WriteAllText((Join-Path $history "$stamp-$Task.json"), $json)
[IO.File]::WriteAllText($tmp, $json)
[IO.File]::Move($tmp, $path, $true)
& (Join-Path $PSScriptRoot 'Cruzar-Pendencias.ps1') -DataDir $DataDir
