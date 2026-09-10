Add-Type -AssemblyName presentationCore

Write-Host "=== S-Mart POS: Voice Notification Test ===" -ForegroundColor Cyan
Write-Host "1. Testing System Beep..."
[console]::beep(800, 200)

# URL-encoded Thai text: "ได้รับยอดเงิน 150 บาท แล้วค่ะ"
$url = "http://192.168.1.202:8080/api/v1/cashier-feed/tts?text=%E0%B9%84%E0%B8%94%E0%B9%89%E0%B8%A3%E0%B8%B1%E0%B8%9A%E0%B8%A2%E0%B8%AD%E0%B8%94%E0%B8%87%E0%B8%B4%E0%B8%99%20150%20%E0%B8%9A%E0%B8%B2%E0%B8%97%20%E0%B9%81%E0%B8%A5%E0%B9%89%E0%B8%A7%E0%B8%84%E0%B9%88%E0%B8%B2"
$tempFile = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "pos_test_voice.mp3")

Write-Host "2. Downloading Thai TTS from Server ($url)..."
try {
    Invoke-WebRequest -Uri $url -OutFile $tempFile -TimeoutSec 5 -UseBasicParsing
    $size = (Get-Item $tempFile).Length
    Write-Host "   Downloaded successfully! Size: $size bytes" -ForegroundColor Green
    
    Write-Host "3. Playing audio via MediaPlayer..."
    $player = New-Object System.Windows.Media.MediaPlayer
    $player.Volume = 1.0
    $player.Open([System.Uri]$tempFile)
    Start-Sleep -Milliseconds 600
    $player.Play()
    Start-Sleep -Seconds 4
    Write-Host "=== Test Complete! If you heard the voice, sound is 100% working. ===" -ForegroundColor Green
} catch {
    Write-Host "   Error: $_" -ForegroundColor Red
}
