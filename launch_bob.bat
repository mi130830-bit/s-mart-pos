@echo off
chcp 65001 >nul
title Free Claude Code - Bob (S-Mart POS)
cd /d c:\pos_desktop
set "PATH=C:\Users\msiri\.local\bin;%PATH%"

echo ========================================================
echo   Starting Free Claude Code (Bob) with NVIDIA NIM
echo ========================================================
echo.

powershell -NoProfile -Command "try { (Invoke-WebRequest -Uri 'http://127.0.0.1:8082/health' -UseBasicParsing -TimeoutSec 1).StatusCode } catch { exit 1 }" >nul 2>&1
if %errorlevel% neq 0 (
    echo [1/2] Starting fcc-server proxy in background...
    start "FCC_Server" /min "C:\Users\msiri\.local\bin\fcc-server.exe"
    powershell -NoProfile -Command "$ready = $false; for ($i=0; $i -lt 10; $i++) { try { if ((Invoke-WebRequest -Uri 'http://127.0.0.1:8082/health' -UseBasicParsing -TimeoutSec 1).StatusCode -eq 200) { $ready = $true; break } } catch { Start-Sleep -Seconds 1 } }; if (-not $ready) { exit 1 }"
) else (
    echo [1/2] fcc-server proxy is already active on port 8082!
)

echo [2/2] Launching Bob via Free Claude Code (fcc-claude)...
echo.
call fcc-claude %*
pause
