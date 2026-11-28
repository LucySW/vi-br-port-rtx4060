#requires -Version 7.2
[CmdletBinding()]
param(
    [string] $Destino = (Join-Path (Split-Path -Parent $PSScriptRoot) 'vi-br-port-fonte'),
    [string] $Origem = 'https://github.com/edsuuu/VI-BR-PORT.git',
    [switch] $SomenteFonte
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$base = '2954325320735fa8b56a15e7f3e9654965e3462e'
$destinoCompleto = [IO.Path]::GetFullPath($Destino)
if (Test-Path -LiteralPath $destinoCompleto) {
    throw "Escolha uma pasta de destino nova: $destinoCompleto"
}

git init --quiet -- $destinoCompleto
git -C $destinoCompleto config core.autocrlf false
git -C $destinoCompleto fetch --quiet --depth=1 --no-tags -- $Origem $base
git -C $destinoCompleto -c advice.detachedHead=false checkout --quiet --detach FETCH_HEAD
if ((git -C $destinoCompleto rev-parse HEAD) -ne $base) {
    throw 'A revisão da fonte diverge da base registrada.'
}

$patches = Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'patches') -File -Filter '*.patch' | Sort-Object Name
foreach ($patch in $patches) {
    git -C $destinoCompleto apply --check -- $patch.FullName
    git -C $destinoCompleto apply -- $patch.FullName
}

if (!$SomenteFonte) {
    Push-Location $destinoCompleto
    try {
        cargo build --locked --release -p victory
    } finally {
        Pop-Location
    }
}
