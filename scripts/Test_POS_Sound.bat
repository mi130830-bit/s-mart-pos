@echo off
chcp 65001 >nul
title POS Voice Test
cls
echo ======================================================================
echo    S-Mart POS - ทดสอบระบบเสียงและการเชื่อมต่อ TTS หน้าร้าน
echo ======================================================================
echo.
echo [1/3] ทดสอบเสียง Beep ของลำโพงเครื่อง...
powershell -NoProfile -Command "[console]::beep(900, 250)"

echo.
echo [2/3] ดาวน์โหลดเสียงภาษาไทยจากเซิร์ฟเวอร์ POS (192.168.1.202)...
powershell -NoProfile -ExecutionPolicy Bypass -Command "& { $text = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String('4LmE4LiU4LmJ4Lij4Lix4Lia4Lii4Lit4LiU4LmA4LiH4Li04LiZIDE1MCDguJrguLLguJcg4LmB4Lil4LmJ4Lin4LiE4LmI')); $url = 'http://192.168.1.202:8080/api/v1/cashier-feed/tts?text=' + [System.Uri]::EscapeDataString($text); $out = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'pos_test_voice.mp3'); try { Invoke-WebRequest -Uri $url -OutFile $out -TimeoutSec 5 -UseBasicParsing; Write-Host '   -> ดาวน์โหลดสำเร็จ! กำลังส่งเสียงพูด...' -ForegroundColor Green; Add-Type -AssemblyName presentationCore; $p = New-Object System.Windows.Media.MediaPlayer; $p.Volume = 1.0; $p.Open([System.Uri]$out); Start-Sleep -Milliseconds 600; $p.Play(); Start-Sleep -Seconds 4; Write-Host '   -> เล่นเสียงเรียบร้อยแล้ว!' -ForegroundColor Green } catch { Write-Host '   -> ข้อผิดพลาด:' $_ -ForegroundColor Red } }"

echo.
echo ======================================================================
echo หากได้ยินเสียงพูด "ได้รับยอดเงิน 150 บาท แล้วค่ะ" แสดงว่าระบบเสียงพร้อม 100%%
echo ======================================================================
echo.
pause
