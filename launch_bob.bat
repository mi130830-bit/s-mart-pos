@echo off
chcp 65001 >nul
title Free Claude Code - Bob (S-Mart POS)
cd /d c:\pos_desktop
set PATH=C:\Users\msiri\.local\bin;%PATH%
set ANTHROPIC_BASE_URL=http://127.0.0.1:8082/v1
set ANTHROPIC_API_KEY=free

echo ========================================================
echo   Starting Free Claude Code (Bob) with NVIDIA NIM
echo ========================================================
echo.

powershell -NoProfile -Command try { (Invoke-WebRequest -Uri 'http://127.0.0.1:8082/admin/api/config' -UseBasicParsing -TimeoutSec 1).StatusCode } catch { exit 1 } >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo [1/2] Starting fcc-server proxy in background...
    start /min FCC Server cmd /c C:\Users\msiri\.local\bin\fcc-server.exe
    timeout /t 3 /nobreak >nul
) else (
    echo [1/2] fcc-server is already active on port 8082!
)

echo [2/2] Launching Bob via Claude Code CLI...
echo.
claude
pause
