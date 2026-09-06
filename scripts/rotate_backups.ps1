# ==============================================================================
# S-Mart POS / S-Link Backup Rotation & Auto-Cleanup Utility
# ==============================================================================
# - Organizes .bak files by date into c:\pos_desktop\backup_archive\yyyy-MM-dd
# - Automatically deletes backups older than 14 days
# - Always preserves at least the 2 newest backup copies per file pattern
# ==============================================================================

param(
    [string[]]$TargetRoots = @('c:\pos_desktop', 'c:\s_link'),
    [string]$ArchiveRoot = 'c:\pos_desktop\backup_archive',
    [int]$RetentionDays = 14,
    [int]$MinKeepCount = 2,
    [switch]$DryRun
)

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " [SmartPOS] Backup Rotation & Cleanup ($RetentionDays-Day Policy)" -ForegroundColor Cyan
Write-Host " Retention: $RetentionDays days | Minimum Kept: $MinKeepCount per file" -ForegroundColor Cyan
if ($DryRun) {
    Write-Host " [DRY-RUN MODE] No files will actually be moved or deleted." -ForegroundColor Yellow
}
Write-Host "==========================================================" -ForegroundColor Cyan

$bakFiles = @()
foreach ($root in $TargetRoots) {
    if (Test-Path $root) {
        $found = Get-ChildItem -Path $root -Recurse -File -Filter "*.bak*" -ErrorAction SilentlyContinue |
            Where-Object {
                $_.FullName -notmatch '[\\/](build|\.git|\.dart_tool|node_modules|backup_archive)[\\/]'
            }
        if ($found) {
            $bakFiles += $found
        }
    }
}

Write-Host "Found $($bakFiles.Count) backup file(s) across workspaces." -ForegroundColor Green

foreach ($file in $bakFiles) {
    $dateFolder = $file.LastWriteTime.ToString("yyyy-MM-dd")
    $targetDir = Join-Path $ArchiveRoot $dateFolder
    $destination = Join-Path $targetDir $file.Name

    if (Test-Path $destination) {
        $uniqueSuffix = [System.IO.Path]::GetRandomFileName().Substring(0, 4)
        $destination = Join-Path $targetDir "$($file.BaseName)_$uniqueSuffix$($file.Extension)"
    }

    Write-Host "-> Archiving: $($file.Name) to [$dateFolder]" -ForegroundColor Gray
    if (-not $DryRun) {
        if (-not (Test-Path $targetDir)) {
            New-Item -Path $targetDir -ItemType Directory -Force | Out-Null
        }
        Move-Item -Path $file.FullName -Destination $destination -Force
    }
}

if (Test-Path $ArchiveRoot) {
    $allArchived = Get-ChildItem -Path $ArchiveRoot -Recurse -File -ErrorAction SilentlyContinue
    Write-Host "`nChecking $($allArchived.Count) file(s) in archive for retention..." -ForegroundColor Cyan

    $grouped = $allArchived | Group-Object {
        $_.Name -replace '\.bak.*$', ''
    }

    $deletedCount = 0
    $cutoffDate = (Get-Date).AddDays(-$RetentionDays)

    foreach ($group in $grouped) {
        $sorted = $group.Group | Sort-Object LastWriteTime -Descending

        for ($i = 0; $i -lt $sorted.Count; $i++) {
            $currentFile = $sorted[$i]
            $isBeyondRetention = $currentFile.LastWriteTime -lt $cutoffDate
            $isSafeToPrune = ($i -ge $MinKeepCount)

            if ($isBeyondRetention -and $isSafeToPrune) {
                Write-Host " [DELETE] $($currentFile.FullName) (Age: $([math]::Round(((Get-Date) - $currentFile.LastWriteTime).TotalDays)) days)" -ForegroundColor DarkRed
                if (-not $DryRun) {
                    Remove-Item -Path $currentFile.FullName -Force
                }
                $deletedCount++
            } elseif ($isBeyondRetention -and -not $isSafeToPrune) {
                Write-Host " [PROTECTED] $($currentFile.FullName) (>14 days but kept as 1 of $MinKeepCount latest)" -ForegroundColor Yellow
            }
        }
    }

    $emptyFolders = Get-ChildItem -Path $ArchiveRoot -Recurse -Directory |
        Where-Object { (Get-ChildItem -Path $_.FullName -Recurse -File).Count -eq 0 }

    foreach ($dir in $emptyFolders) {
        if (-not $DryRun) {
            Remove-Item -Path $dir.FullName -Force -Recurse -ErrorAction SilentlyContinue
        }
    }

    Write-Host "`nSummary:" -ForegroundColor Cyan
    Write-Host "  Files archived: $($bakFiles.Count)" -ForegroundColor Green
    Write-Host "  Files pruned (>14 days): $deletedCount" -ForegroundColor Red
}

Write-Host "Backup rotation completed successfully.`n" -ForegroundColor Green
