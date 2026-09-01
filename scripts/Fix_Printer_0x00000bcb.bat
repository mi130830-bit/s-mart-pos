@echo off
echo ========================================================
echo   Fixing Windows Printer Sharing Error 0x00000bcb
echo ========================================================
echo.
echo 1. Applying Registry Fixes...
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Print" /v RpcAuthnLevelEx /t REG_DWORD /d 0 /f
reg add "HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows NT\Printers\PointAndPrint" /v RestrictDriverInstallationToAdministrators /t REG_DWORD /d 0 /f
reg add "HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows NT\Printers\PointAndPrint" /v UpdatePromptSettings /t REG_DWORD /d 0 /f
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters" /v AllowInsecureGuestAuth /t REG_DWORD /d 1 /f

echo.
echo 2. Restarting Print Spooler Service...
net stop spooler
net start spooler

echo.
echo ========================================================
echo   SUCCESS! Registry applied and Print Spooler restarted.
echo ========================================================
pause