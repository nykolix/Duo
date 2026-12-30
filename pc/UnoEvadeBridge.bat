@echo off
setlocal
title Uno Evade Bridge
echo Starting the Uno Evade bridge...
echo.
set "SCRIPT=%TEMP%\UnoEvadeBridge.ps1"
set "TMPFILE=%SCRIPT%.tmp"
set "RAW=https://raw.githubusercontent.com/nykolix/Uno/main/pc/UnoEvadeBridge.ps1"
set "MIRROR=https://cdn.jsdelivr.net/gh/nykolix/Uno@main/pc/UnoEvadeBridge.ps1"
del /f /q "%SCRIPT%" >nul 2>nul
del /f /q "%TMPFILE%" >nul 2>nul

where curl.exe >nul 2>nul
if errorlevel 1 goto download_powershell
curl.exe -4 --http1.1 -fsSL --max-time 25 "%RAW%" -o "%TMPFILE%" 2>nul
if not errorlevel 1 if exist "%TMPFILE%" goto have_script
curl.exe -4 --http1.1 -fsSL --max-time 25 "%MIRROR%" -o "%TMPFILE%" 2>nul
if not errorlevel 1 if exist "%TMPFILE%" goto have_script
curl.exe -fsSL --max-time 25 "%RAW%" -o "%TMPFILE%" 2>nul
if not errorlevel 1 if exist "%TMPFILE%" goto have_script
curl.exe -fsSL --max-time 25 "%MIRROR%" -o "%TMPFILE%" 2>nul
if not errorlevel 1 if exist "%TMPFILE%" goto have_script

:download_powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; [Net.ServicePointManager]::Expect100Continue=$false; $script=Join-Path $env:TEMP 'UnoEvadeBridge.ps1'; Remove-Item -LiteralPath $script -ErrorAction SilentlyContinue; foreach ($url in @('https://raw.githubusercontent.com/nykolix/Uno/main/pc/UnoEvadeBridge.ps1','https://cdn.jsdelivr.net/gh/nykolix/Uno@main/pc/UnoEvadeBridge.ps1')) { try { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $script -TimeoutSec 25; if ((Test-Path -LiteralPath $script) -and ((Get-Item -LiteralPath $script).Length -gt 100)) { exit 0 } } catch {} }; exit 1"
if errorlevel 1 goto download_failed

:have_script
if not exist "%SCRIPT%" if exist "%TMPFILE%" move /y "%TMPFILE%" "%SCRIPT%" >nul
if not exist "%SCRIPT%" goto download_powershell
for %%I in ("%SCRIPT%") do if %%~zI LSS 100 goto download_powershell
for %%I in ("%SCRIPT%") do if %%~zI LSS 100 goto download_failed
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
echo.
echo The bridge stopped.
pause
exit /b 0

:download_failed
echo.
echo Could not download the Uno Evade bridge script.
echo Check your internet connection and try again.
echo.
pause
exit /b 1
