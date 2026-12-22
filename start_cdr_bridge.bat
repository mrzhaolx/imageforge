@echo off
chcp 65001 >nul
cd /d "%~dp0"
set URL=http://127.0.0.1:17865/status
powershell -NoProfile -Command "try{[void](Invoke-WebRequest -Uri '%URL%' -UseBasicParsing -TimeoutSec 1)}catch{exit 1}" >nul 2>&1
if not errorlevel 1 goto OPEN
start "" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0ImageForge.Server.ps1"
set /a N=0
:WAIT
powershell -NoProfile -Command "Start-Sleep -Milliseconds 800"
powershell -NoProfile -Command "try{[void](Invoke-WebRequest -Uri '%URL%' -UseBasicParsing -TimeoutSec 2)}catch{exit 1}" >nul 2>&1
if not errorlevel 1 goto OPEN
set /a N+=1
if %N% LSS 20 goto WAIT
:OPEN
start "" "http://127.0.0.1:17865/"
