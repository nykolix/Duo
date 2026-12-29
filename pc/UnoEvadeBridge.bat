@echo off
title Uno Evade Bridge
echo Starting the Uno Evade bridge...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-RestMethod 'https://raw.githubusercontent.com/nykolix/Uno/main/pc/UnoEvadeBridge.ps1' | Invoke-Expression"
echo.
echo The bridge stopped.
pause
