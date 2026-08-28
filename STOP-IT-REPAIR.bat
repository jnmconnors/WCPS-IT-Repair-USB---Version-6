@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$f=Join-Path '%~dp0' 'ACTIVE-SERVER.txt'; if(Test-Path -LiteralPath $f){$p=(Select-String -LiteralPath $f -Pattern '^PID=(\d+)$').Matches.Groups[1].Value; if($p){try{Stop-Process -Id ([int]$p) -Force -ErrorAction Stop; Write-Host ('Stopped WCPS IT Repair Station process '+$p) -ForegroundColor Green}catch{Write-Host 'The recorded WCPS server is no longer running.' -ForegroundColor Yellow}}}else{Write-Host 'No ACTIVE-SERVER.txt was found for this copy.' -ForegroundColor Yellow}"
pause
