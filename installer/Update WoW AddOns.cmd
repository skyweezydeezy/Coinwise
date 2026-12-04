@echo off
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Update-WoWAddOns.ps1"
set "update_exit=%ERRORLEVEL%"
echo.
pause
exit /b %update_exit%
