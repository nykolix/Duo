@echo off
title Uno Fall Guys Bridge
echo Starting the Uno Fall Guys bridge...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-RestMethod 'https://raw.githubusercontent.com/nykolix/Uno/main/pc/UnoFallGuysBridge.ps1' | Invoke-Expression"
echo.
echo The bridge stopped.
pause
