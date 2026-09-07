# ============================================================
# migrate_to_ms.ps1 — S.บริการ POS Migration Tool
# โอนย้าย pos_desktop + s_link + Keystore ไปยัง MS.local (192.168.1.120)
# วิธีรัน: powershell -ExecutionPolicy Bypass -File C:\pos_desktop\scripts\migrate_to_ms.ps1
# ============================================================

$TARGET_IP   = "192.168.1.120"
$TIMESTAMP   = Get-Date -Format "yyyyMMdd_HHmm"
$LOG_FILE    = "C:\pos_desktop\scripts\migrate_log_$TIMESTAMP.txt"
$netPath     = "\\$TARGET_IP\c$"

function Log($msg) {
    $line = "[$(Get-Date -Format 'HH:mm:ss')] $msg"
    Write-Host $line
    Add-Content -Path $LOG_FILE -Value $line -Encoding UTF8
}

function Get-FolderSizeMB($path) {
    $sum = (Get-ChildItem $path -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    return [math]::Round($sum / 1MB, 1)
}

Log "================================================================"
Log "  S.บริการ POS Migration Tool"
Log "  จาก: Miti (192.168.1.117) ---> MS.local (192.168.1.120)"
Log "  เวลา: $(Get-Date)"
Log "================================================================"
Log ""

# ----- STEP 0: Ping -----
Log "[0/6] ตรวจสอบการเชื่อมต่อ $TARGET_IP ..."
if (-not (Test-Connection -ComputerName $TARGET_IP -Count 2 -Quiet)) {
    Log "❌ ไม่สามารถ Ping $TARGET_IP ได้ — ยกเลิก"
    exit 1
}
Log "✅ เชื่อมต่อ $TARGET_IP ได้แล้ว"
Log ""

# ----- STEP 1: เชื่อม Share -----
Log "[1/6] เชื่อม Network Share $netPath ..."
if (-not (Test-Path $netPath)) {
    Write-Host ""
    Write-Host "⚠️  ต้องใส่ Username/Password ของเครื่อง MS.local" -ForegroundColor Yellow
    $cred = Get-Credential -Message "ล็อกอินเครื่อง MS.local (192.168.1.120)"
    New-PSDrive -Name MSDEST -PSProvider FileSystem -Root $netPath -Credential $cred | Out-Null
    $destRoot = "MSDEST:"
} else {
    $destRoot = $netPath
}
Log "✅ Share พร้อมใช้งาน: $destRoot"
Log ""

# ----- STEP 2: เช็คขนาด + พื้นที่ -----
Log "[2/6] วัดขนาดไฟล์และเช็คพื้นที่ ..."

$posMB   = Get-FolderSizeMB "c:\pos_desktop"
$slinkMB = Get-FolderSizeMB "c:\s_link"
$totalMB = $posMB + $slinkMB
$totalGB = [math]::Round($totalMB / 1024, 2)

Log "  📁 pos_desktop : $posMB MB ($([math]::Round($posMB/1024,1)) GB)"
Log "  📁 s_link      : $slinkMB MB ($([math]::Round($slinkMB/1024,1)) GB)"
Log "  📦 รวมต้องการ   : $totalMB MB ($totalGB GB)"

try {
    $disk = Get-WmiObject Win32_LogicalDisk -ComputerName $TARGET_IP -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
    if ($disk) {
        $freeMB = [math]::Round($disk.FreeSpace / 1MB, 1)
        $freeGB = [math]::Round($freeMB / 1024, 2)
        Log "  💾 พื้นที่ว่าง C: ที่ MS.local : $freeMB MB ($freeGB GB)"
        if ($freeMB -lt ($totalMB + 3000)) {
            Log "  ⚠️  พื้นที่เหลือน้อย! ควรมีอย่างน้อย $([math]::Round(($totalMB+3000)/1024,1)) GB"
        } else {
            Log "  ✅ พื้นที่เพียงพอ"
        }
    }
} catch {
    Log "  ℹ️  ตรวจพื้นที่ปลายทางไม่ได้ผ่าน WMI (ไม่ block การ copy)"
}
Log ""

# ----- STEP 3: Copy pos_desktop -----
Log "[3/6] Copy c:\pos_desktop --> $destRoot\pos_desktop ..."
Log "  (ข้าม .git, *.log — ใช้ robocopy)"
$roboPOS = & robocopy "c:\pos_desktop" "$destRoot\pos_desktop" /E /XD ".git" /XF "*.log" /R:2 /W:3 /NFL /NDL /NJH /NJS
if ($LASTEXITCODE -le 3) {
    Log "✅ Copy pos_desktop สำเร็จ"
} else {
    Log "⚠️  Copy pos_desktop — robocopy exit: $LASTEXITCODE (ตรวจ log)"
}
Log ""

# ----- STEP 4: Copy s_link -----
Log "[4/6] Copy c:\s_link --> $destRoot\s_link ..."
$roboSL = & robocopy "c:\s_link" "$destRoot\s_link" /E /XD ".git" /XF "*.log" /R:2 /W:3 /NFL /NDL /NJH /NJS
if ($LASTEXITCODE -le 3) {
    Log "✅ Copy s_link สำเร็จ"
} else {
    Log "⚠️  Copy s_link — robocopy exit: $LASTEXITCODE (ตรวจ log)"
}
Log ""

# ----- STEP 5: Verify Keystore -----
Log "[5/6] ตรวจสอบ Keystore (Play Console Signing Key) ..."

$srcKS   = "c:\s_link\android\app\upload-keystore.jks"
$destKS  = "$destRoot\s_link\android\app\upload-keystore.jks"
$srcProp = "c:\s_link\android\key.properties"
$dstProp = "$destRoot\s_link\android\key.properties"

if (Test-Path $destKS) {
    $hSrc  = (Get-FileHash $srcKS  -Algorithm SHA256).Hash
    $hDest = (Get-FileHash $destKS -Algorithm SHA256).Hash
    if ($hSrc -eq $hDest) {
        Log "✅ upload-keystore.jks: SHA256 ตรง 100%"
        Log "   SHA256: $hSrc"
    } else {
        Log "❌ SHA256 ไม่ตรง! ส่ง keystore ซ้ำด้วยตนเอง"
        Log "   SRC : $hSrc"
        Log "   DEST: $hDest"
    }
} else {
    Log "❌ ไม่พบ keystore ที่ปลายทาง!"
}

if (Test-Path $dstProp) {
    Log "✅ key.properties: อยู่ครบ"
} else {
    Log "⚠️  key.properties: ไม่พบที่ปลายทาง"
}
Log ""

# ----- STEP 6: สรุป -----
Log "[6/6] สรุปผลการโอนย้าย"
Log ""
Log "================================================================"
Log "  ✅ Migration เสร็จสิ้น!"
Log ""
Log "  📋 ขั้นตอนถัดไปบนเครื่อง MS.local (192.168.1.120):"
Log "  1. ติดตั้ง Flutter SDK  : https://flutter.dev/docs/get-started/install"
Log "  2. ติดตั้ง Android Studio + JDK 17"
Log "  3. เปิด CMD แล้วรัน:"
Log "       cd c:\s_link && flutter pub get"
Log "       cd c:\pos_desktop && flutter pub get"
Log "  4. ตรวจสอบ: flutter analyze"
Log ""
Log "  🔑 Keystore SHA256 (เก็บไว้เพื่อ verify):"
$hFinal = (Get-FileHash $srcKS -Algorithm SHA256).Hash
Log "     $hFinal"
Log ""
Log "  📄 Log บันทึกที่: $LOG_FILE"
Log "================================================================"
