param([switch]$DeleteApprovedReports, [switch]$IncludeApprovedStockAlerts)
$ErrorActionPreference = 'Stop'
$project = 'fir-link-a8266'
$base = "https://firestore.googleapis.com/v1/projects/$project/databases/(default)/documents"
$prefsPath = 'C:\Users\msiri\AppData\Roaming\com.example\S_MartPOS\shared_preferences.json'
$prefs = Get-Content -LiteralPath $prefsPath -Raw | ConvertFrom-Json -AsHashtable
$email = $prefs['flutter.firebase_auth_email']
$password = $prefs['flutter.firebase_auth_password']
if (!$email) { $email = $prefs['firebase_auth_email'] }
if (!$password) { $password = $prefs['firebase_auth_password'] }
if (!$email -or !$password) { throw 'Configured POS Firebase credentials are unavailable' }
$options = Get-Content -LiteralPath 'C:\pos_desktop\lib\firebase_options.dart' -Raw
$apiKey = [regex]::Match($options, "apiKey: '([^']+)'").Groups[1].Value
try {
  $login = Invoke-RestMethod -Method Post -Uri "https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$apiKey" -ContentType 'application/json' -Body (@{email=$email;password=$password;returnSecureToken=$true}|ConvertTo-Json)
} catch { throw 'Configured POS Firebase sign-in failed; credentials were not printed' }
$headers = @{ Authorization = "Bearer $($login.idToken)" }
$start = [DateTimeOffset]::Parse('2026-01-01T00:00:00+07:00')
$end = [DateTimeOffset]::Parse('2026-08-01T00:00:00+07:00')
$archive = 'C:\pos_desktop\backup_archive\2026-10-15\firebase_sql_inventory'
New-Item -ItemType Directory -Path $archive -Force | Out-Null
$summaries = @()
$candidates = @()
foreach ($collection in @('users','deliverers','cars','customers','jobs','shop_work_logs','holiday_logs','attendance_logs','advance_money_requests','stock_alerts','commands','config','app_settings')) {
  $documents = @()
  $pageToken = ''
  do {
    $uri = "$base/${collection}?pageSize=300"
    if ($pageToken) { $uri += '&pageToken=' + [uri]::EscapeDataString($pageToken) }
    $page = Invoke-RestMethod -Uri $uri -Headers $headers
    if ($page.documents) { $documents += $page.documents }
    $pageToken = $page.nextPageToken
  } while ($pageToken)
  $oldCount = 0
  $eligible = @()
  foreach ($doc in $documents) {
    $rawDate = $null
    $keys = if ($collection -eq 'jobs') { @('completed_at','created_at') } else { @('logged_at','date','created_at','createdAt') }
    foreach ($key in $keys) {
      $field = $doc.fields.$key
      if ($field.timestampValue) { $rawDate = $field.timestampValue; break }
      if ($field.stringValue) { $rawDate = $field.stringValue; break }
    }
    $date = [DateTimeOffset]::MinValue
    if (!$rawDate -or ![DateTimeOffset]::TryParse($rawDate, [ref]$date)) { continue }
    if ($date -lt $start -or $date -ge $end) { continue }
    $oldCount++
    # Authorization: old reports only. Master data, HR/financial records,
    # commands, pending jobs and August onward are never deletion candidates.
    if (($collection -eq 'jobs' -and $doc.fields.status.stringValue -eq 'completed') -or $collection -eq 'shop_work_logs' -or ($IncludeApprovedStockAlerts -and $collection -eq 'stock_alerts')) {
      $eligible += $doc
    }
  }
  $summaries += [pscustomobject]@{collection=$collection;total=$documents.Count;jan_jul_2026=$oldCount;deletion_candidates=$eligible.Count}
  if ($collection -in @('cars','deliverers','users','customers','stock_alerts','config','app_settings')) {
    ConvertTo-Json -InputObject @($documents) -Depth 100 | Set-Content -LiteralPath (Join-Path $archive "$collection.json") -Encoding utf8NoBOM
  }
  if ($collection -eq 'stock_alerts') {
    $documents | Group-Object { $_.fields.status.stringValue } | Select-Object Name,Count | Format-Table -AutoSize
  }
  $candidates += $eligible
}
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$backupPath = Join-Path $archive "approved_report_candidates_$stamp.json"
ConvertTo-Json -InputObject @($candidates) -Depth 100 | Set-Content -LiteralPath $backupPath -Encoding utf8NoBOM
$summaries | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $archive "inventory_$stamp.json") -Encoding utf8NoBOM
# Verify backup round-trip before permitting any delete.
$saved = @(Get-Content -LiteralPath $backupPath -Raw | ConvertFrom-Json -DateKind String)
if ($saved.Count -ne $candidates.Count) { throw 'Backup verification failed' }
$summaries | Format-Table -AutoSize
Write-Output "Verified backup: $backupPath"
if ($DeleteApprovedReports) {
  if ($IncludeApprovedStockAlerts -and @($saved | Where-Object { $_.name -match '/stock_alerts/' }).Count -ne 426) {
    throw 'Stock alert count changed from the approved 426; deletion stopped'
  }
  $deleted = @()
  foreach ($doc in $saved) {
    $allowed = if ($IncludeApprovedStockAlerts) { 'jobs|shop_work_logs|stock_alerts' } else { 'jobs|shop_work_logs' }
    if ($doc.name -notmatch "^projects/fir-link-a8266/databases/\(default\)/documents/($allowed)/[^/]+`$") { throw 'Unexpected document path' }
    if (!$doc.updateTime) { throw 'Missing concurrency precondition' }
    $uri = 'https://firestore.googleapis.com/v1/' + $doc.name + '?currentDocument.updateTime=' + [uri]::EscapeDataString($doc.updateTime)
    Invoke-RestMethod -Method Delete -Uri $uri -Headers $headers | Out-Null
    $deleted += $doc.name
    ConvertTo-Json -InputObject @($deleted) | Set-Content -LiteralPath (Join-Path $archive "deleted_$stamp.json") -Encoding utf8NoBOM
  }
  Write-Output "Deleted approved old reports: $($deleted.Count)"
}
