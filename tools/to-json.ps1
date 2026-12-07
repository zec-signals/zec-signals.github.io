# Checks the CSVs and writes data.json at the top of the repository.
$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding($false)
$market = @(Import-Csv "$PSScriptRoot\zec-daily.csv")
$followers = @(Import-Csv "$PSScriptRoot\followers.csv")

# Only dates, numbers and the known source names may reach the published file
$date = '^\d{4}-\d{2}-\d{2}$'
foreach ($r in $market) {
  if ($r.date -notmatch $date) { throw "Bad date in zec-daily.csv: $($r.date)" }
  foreach ($c in 'zec_usd', 'zec_btc', 'shielded_zec', 'circulating_zec', 'shielded_pct') {
    if ($r.$c -notmatch '^[0-9]*\.?[0-9]*$') { throw "Bad $c on $($r.date)" }
  }
}
foreach ($r in $followers) {
  if ($r.date -notmatch $date -or $r.followers -notmatch '^\d+$' -or @('x.com', 'fxtwitter.com', 'web.archive.org') -notcontains $r.source) { throw "Bad follower row: $($r.date)" }
}

$data = @{ market = $market; followers = $followers } | ConvertTo-Json -Depth 4 -Compress
[IO.File]::WriteAllText((Join-Path (Split-Path $PSScriptRoot) 'data.json'), $data, $utf8)
"data.json written: $($market.Count) price rows, $($followers.Count) follower rows"
