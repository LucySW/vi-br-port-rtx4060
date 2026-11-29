#requires -Version 7.5
[CmdletBinding()]
param(
    [string] $DataDir = (Join-Path $PSScriptRoot 'dados'),
    [ValidateRange(1, 100)] [int] $Limite = 20
)

$ErrorActionPreference = 'Stop'
function Read-Json([string] $File) {
    Get-Content -LiteralPath $File -Raw | ConvertFrom-Json -AsHashtable -DateKind String
}

$cursorPath = Join-Path $DataDir 'triagem.json'
$cursor = if (Test-Path -LiteralPath $cursorPath) { Read-Json $cursorPath } else { @{} }
$reviewed = [Collections.Generic.HashSet[string]]::new([string[]] @($cursor.reviewedIds | Where-Object { $_ }))
$issueVersions = @{}
foreach ($item in $cursor.itensTecnicos) {
    $version = [datetimeoffset]::Parse($item.updated)
    if (!$issueVersions.ContainsKey($item.url) -or $version -gt $issueVersions[$item.url]) {
        $issueVersions[$item.url] = $version
    }
}
$refs = @(Get-ChildItem -LiteralPath (Join-Path $DataDir 'mudancas') -File -Filter '*.json' -ErrorAction SilentlyContinue |
    ForEach-Object { Read-Json $_.FullName } |
    Where-Object { !$reviewed.Contains($_.id) } |
    Sort-Object @{Expression = { $_.priority }; Descending = $true},
                @{Expression = { [bool]($_.ref -match '^refs/heads/(main|master)$') }; Descending = $true},
                @{Expression = { $_.observedAt }; Descending = $true})
$issues = @(foreach ($file in Get-ChildItem -LiteralPath (Join-Path $DataDir 'issues') -File -Filter '*.json' -ErrorAction SilentlyContinue) {
    $feed = Read-Json $file.FullName
    foreach ($item in $feed.items.Values) {
        $updated = [datetimeoffset]::Parse($item.updated)
        if (!$issueVersions.ContainsKey($item.url) -or $updated -gt $issueVersions[$item.url]) {
            [pscustomobject]@{ repo=$feed.repo; url=$item.url; updated=$updated; title=$item.title; kind=$item.kind }
        }
    }
})
[ordered]@{
    lastTechnicalReview = $cursor.lastReviewedAt
    lastDiscovery = $cursor.lastDiscoveryAt
    pendingRefs = $refs.Count
    pendingIssues = $issues.Count
    refs = @($refs | Select-Object -First $Limite | ForEach-Object {
        [ordered]@{id=$_.id; repo=$_.repo; ref=$_.ref; old=$_.previous; sha=$_.current; priority=$_.priority; source=$_.source}
    })
    issues = @($issues | Sort-Object updated -Descending | Select-Object -First $Limite)
} | ConvertTo-Json -Depth 6
