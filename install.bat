@echo off
setlocal
title Encosted Menu installer
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\install.ps1" -InstallMissing %*
set "RESULT=%ERRORLEVEL%"
echo.
pause
exit /b %RESULT%
