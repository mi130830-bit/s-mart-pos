# Sync latest MySQL database backup from LXC 100 to Standby Machine (ms)
$backupDir = "c:\pos_desktop\backup_standby"
if (!(Test-Path $backupDir)) { New-Item -ItemType Directory -Path $backupDir -Force }

Write-Host "Syncing latest MySQL backup from LXC 100 (192.168.1.201) to Standby Machine (ms)..."
scp -o StrictHostKeyChecking=no -o ConnectTimeout=5 root@192.168.1.201:/backup/sorborikan_latest.sql.gz "$backupDir\sorborikan_latest.sql.gz"

if (Test-Path "$backupDir\sorborikan_latest.sql.gz") {
    $item = Get-Item "$backupDir\sorborikan_latest.sql.gz"
    Write-Host "✅ Standby Sync Success! Latest backup size: $([math]::Round($item.Length/1MB, 2)) MB (Timestamp: $($item.LastWriteTime))" -ForegroundColor Green
} else {
    Write-Host "❌ Standby Sync Failed." -ForegroundColor Red
}