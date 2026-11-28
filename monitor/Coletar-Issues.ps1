#requires -Version 7.2
[CmdletBinding()]
param([Parameter(Mandatory)] [string[]] $Repositories, [Parameter(Mandatory)] [string] $DataDir)
# Monitor.ps1 holds the collection lock. The GitHub issues endpoint includes pull requests.
$ErrorActionPreference = 'Stop'
$folder = Join-Path $DataDir 'issues'
[void][IO.Directory]::CreateDirectory($folder)
foreach ($repo in $Repositories) {
    if ($repo -notmatch '^[\w.-]+/[\w.-]+$') { throw 'Nome de repositório inválido.' }
    $path = Join-Path $folder ($repo.Replace('/','--') + '.json')
    $cursor = [DateTimeOffset]::UtcNow
    $old = if (Test-Path $path) { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable }
    $items = if ($old) { $old.items } else { [ordered]@{} }
    $since = if ($old) { ([DateTimeOffset]$old.checked).ToUniversalTime().AddMinutes(-2) } else { $cursor.AddHours(-6) }
    $added = 0
    try {
        $page = 1
        do {
            $uri = 'https://api.github.com/repos/{0}/issues?state=all&sort=updated&direction=desc&per_page=100&since={1}&page={2}' -f $repo,$since.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ'),$page
            $response = Invoke-WebRequest -Uri $uri -Headers @{'User-Agent'='VI-BR-PORT-monitor'} -TimeoutSec 15
            $rows = ConvertFrom-Json -InputObject $response.Content -AsHashtable -NoEnumerate
            foreach ($row in $rows) {
                $id = [string]$row.number
                $updated = ([DateTimeOffset]$row.updated_at).ToUniversalTime().ToString('o')
                if ($items[$id] -and ([DateTimeOffset]$items[$id].updated) -ge ([DateTimeOffset]$updated)) { continue }
                $items[$id] = [ordered]@{updated=$updated; title=$row.title; url=$row.html_url; state=$row.state; kind=if ($row.pull_request){'pr'}else{'issue'}}
                $added++
            }
            $page++
        } while ($rows.Count -eq 100)
        $out = [ordered]@{checked=$cursor.ToString('o'); repo=$repo; items=$items}
        [IO.File]::WriteAllText("$path.$PID.tmp", ($out | ConvertTo-Json -Depth 6))
        [IO.File]::Move("$path.$PID.tmp", $path, $true)
        [ordered]@{repo=$repo; updated=$added; status='ok'}
    } catch {
        # Keep the previous on-disk cursor. Git capture remains usable during API rate limits.
        [ordered]@{repo=$repo; status='erro'; error=$_.Exception.Message}
    }
}
