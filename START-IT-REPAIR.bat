@echo off
setlocal
cd /d "%~dp0"
where powershell.exe >nul 2>&1 || (echo Windows PowerShell was not found.& pause & exit /b 1)
start "WCPS IT Repair Station Server v6" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1"
exit /b
