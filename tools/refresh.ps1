# Pulls ZEC dashboard data and writes zec-daily.csv and followers.csv next to this script.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$inv = [Globalization.CultureInfo]::InvariantCulture
$dir = $PSScriptRoot
$utf8 = New-Object Text.UTF8Encoding($false)
$todayUtc = [DateTime]::UtcNow.Date
$start = $todayUtc.AddDays(-790)
$startMs = [DateTimeOffset]::new($start, [TimeSpan]::Zero).ToUnixTimeMilliseconds()

function Get-Body($url) {
  (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 60 -UserAgent 'Mozilla/5.0 (compatible; dashboard-refresh)').Content
}

# Daily closes, closed candles only
function Get-Closes($symbol) {
  $rows = (Get-Body "https://data-api.binance.vision/api/v3/klines?symbol=$symbol&interval=1d&startTime=$startMs&limit=1000") | ConvertFrom-Json
  $map = [ordered]@{}
  foreach ($r in $rows) {
    $d = [DateTimeOffset]::FromUnixTimeMilliseconds([int64]$r[0]).UtcDateTime.Date
    if ($d -lt $todayUtc) { $map[$d.ToString('yyyy-MM-dd')] = $r[4] }
  }
  $map
}

$usd = Get-Closes 'ZECUSDT'
$btc = Get-Closes 'ZECBTC'

$shield = @{}
foreach ($r in ((Get-Body 'https://zechub.wiki/data/zcash/shielded_supply.json') | ConvertFrom-Json)) {
  $d = [DateTime]::ParseExact($r.close, 'MM/dd/yyyy', $inv)
  $shield[$d.ToString('yyyy-MM-dd')] = $r.supply   # later duplicate wins
}

$supply = @{}
$url = "https://community-api.coinmetrics.io/v4/timeseries/asset-metrics?assets=zec&metrics=SplyCur&frequency=1d&start_time=$($start.ToString('yyyy-MM-dd'))&page_size=1000"
while ($url) {
  $j = (Get-Body $url) | ConvertFrom-Json
  foreach ($r in $j.data) { $supply[([string]$r.time).Substring(0, 10)] = [double]::Parse($r.SplyCur, $inv) }
  $url = $j.next_page_url
}

$lines = New-Object Collections.Generic.List[string]
$lines.Add('date,zec_usd,zec_btc,shielded_zec,circulating_zec,shielded_pct')
$lastSupply = $null
foreach ($d in $usd.Keys) {
  if ($supply.ContainsKey($d)) { $lastSupply = $supply[$d] }
  $s = ''; $pct = ''; $circ = ''
  if ($lastSupply) { $circ = [Math]::Round($lastSupply).ToString($inv) }
  if ($shield.ContainsKey($d) -and $lastSupply) {
    $s = ([double]$shield[$d]).ToString($inv)
    $pct = [Math]::Round(100.0 * $shield[$d] / $lastSupply, 3).ToString($inv)
  }
  $lines.Add("$d,$($usd[$d]),$($btc[$d]),$s,$circ,$pct")
}
if ($lines.Count -lt 700) { throw "Only $($lines.Count) price rows; not writing." }
if ($shield.Count -lt 1000 -or $supply.Count -lt 700) { throw "Supply data looks short (shielded $($shield.Count), circulating $($supply.Count))." }
[IO.File]::WriteAllLines("$dir\zec-daily.csv", $lines, $utf8)

# Follower log: one row per day, kept forever
$logPath = "$dir\followers.csv"
$log = [ordered]@{}
if (Test-Path $logPath) { foreach ($r in (Import-Csv $logPath)) { $log[$r.date] = "$($r.followers),$($r.source)" } }
$followerNote = ''
if ($log.Contains((Get-Date).ToString('yyyy-MM-dd'))) {
  $followerNote = 'followers already logged today'
} else { try {
  $html = Get-Body 'https://x.com/TachyonZcash'
  $m = [regex]::Match($html, 'Encrypted Money at Planetary Scale",followers:(\d+),')
  if (-not $m.Success) { $m = [regex]::Match($html, 'screen_name:"TachyonZcash"[^{}]{0,600}?followers:(\d+),') }
  if (-not $m.Success) { throw 'follower count not found in page' }
  $log[(Get-Date).ToString('yyyy-MM-dd')] = "$($m.Groups[1].Value),x.com"
  $followerNote = "followers today: $($m.Groups[1].Value)"
} catch {
  # X refuses requests from some servers (GitHub's included), so read the same public count through FxTwitter
  $xError = $_.Exception.Message
  try {
    $u = ((Get-Body 'https://api.fxtwitter.com/TachyonZcash') | ConvertFrom-Json).user
    if ($u.screen_name -ne 'TachyonZcash' -or "$($u.followers)" -notmatch '^[1-9]\d*$') { throw 'unexpected answer' }
    $log[(Get-Date).ToString('yyyy-MM-dd')] = "$($u.followers),fxtwitter.com"
    $followerNote = "followers today: $($u.followers) (via fxtwitter.com; x.com said: $xError)"
  } catch {
    $followerNote = "FOLLOWERS NOT LOGGED: x.com: $xError; fxtwitter.com: $($_.Exception.Message)"
  }
} }
$out = New-Object Collections.Generic.List[string]
$out.Add('date,followers,source')
foreach ($k in ($log.Keys | Sort-Object)) { $out.Add("$k,$($log[$k])") }
[IO.File]::WriteAllLines($logPath, $out, $utf8)

$last = $lines[$lines.Count - 1]
$lastShield = ($shield.Keys | Sort-Object | Select-Object -Last 1)
"price rows: $($lines.Count - 1)"
"last row: $last"
"shielded data through: $lastShield"
$followerNote
"updated_at: $([DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))"
