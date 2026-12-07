@echo off
chcp 65001 >nul
title Building S-Mart POS Windows Installer
cd /d "C:\pos_desktop"

echo ========================================================
echo   Building S-Mart POS Windows App & Setup Installer
echo ========================================================
echo.

echo [1/3] Building Flutter Windows App (Release)...
call flutter build windows --release
if %errorlevel% neq 0 (
    echo.
    echo [INFO] Stale CMake cache detected. Auto-cleaning build\windows and retrying...
    if exist "build\windows" rmdir /s /q "build\windows"
    call flutter pub get
    call flutter build windows --release
    if %errorlevel% neq 0 (
        echo [ERROR] Flutter build failed!
        pause
        exit /b %errorlevel%
    )
)

echo.
echo [2/3] Flutter build successful. Packaging with Inno Setup...

if exist "C:\Users\msiri\AppData\Local\Programs\Inno Setup 6\ISCC.exe" (
    "C:\Users\msiri\AppData\Local\Programs\Inno Setup 6\ISCC.exe" "C:\pos_desktop\pos_desktop.iss"
) else if exist "%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe" (
    "%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe" "C:\pos_desktop\pos_desktop.iss"
) else if exist "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" (
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" "C:\pos_desktop\pos_desktop.iss"
) else if exist "C:\Program Files\Inno Setup 6\ISCC.exe" (
    "C:\Program Files\Inno Setup 6\ISCC.exe" "C:\pos_desktop\pos_desktop.iss"
) else (
    echo [ERROR] Inno Setup 6 (ISCC.exe) not found!
    pause
    exit /b 1
)

if %errorlevel% neq 0 (
    echo [ERROR] Inno Setup packaging failed!
    pause
    exit /b %errorlevel%
)

echo.
echo [3/3] Syncing to C:\SmartPOS_Builds...
set "D0=C:\SmartPOS_Builds"
if not exist "%D0%" mkdir "%D0%"
if exist "C:\pos_desktop\Output_Installer\*.exe" (
    copy /y "C:\pos_desktop\Output_Installer\*.exe" "%D0%\" >nul
)

echo ========================================================
echo   SUCCESS! S-Mart POS Setup Installer is in C:\SmartPOS_Builds!
echo ========================================================
explorer.exe "%D0%"
pause
