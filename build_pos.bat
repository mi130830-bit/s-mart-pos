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
echo [3/3] Syncing to All Desktop Locations...
set "D1=%USERPROFILE%\Desktop\SmartPOS_Builds"
set "D2=%USERPROFILE%\OneDrive\Desktop\SmartPOS_Builds"
if not exist "%D1%" mkdir "%D1%"
if exist "%USERPROFILE%\OneDrive\Desktop" if not exist "%D2%" mkdir "%D2%"

if exist "%D1%\S_MartPOS_Setup_*.exe" (
    if exist "%D2%" copy /y "%D1%\S_MartPOS_Setup_*.exe" "%D2%\" >nul
)
if exist "C:\pos_desktop\Output_Installer\*.exe" (
    copy /y "C:\pos_desktop\Output_Installer\*.exe" "%D1%\" >nul
    if exist "%D2%" copy /y "C:\pos_desktop\Output_Installer\*.exe" "%D2%\" >nul
)

echo ========================================================
echo   SUCCESS! S-Mart POS Setup Installer is on Desktop!
echo ========================================================
explorer.exe "%D1%"
pause
