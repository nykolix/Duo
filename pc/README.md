# Uno Fall Guys bridge (Windows PC)

Fall Guys launched from Epic Games has no public presence API, so Uno reads your PC through a small bridge script. The bridge watches for the Fall Guys game window every few seconds and reports your status to Uno API. It also reads Fall Guys' own `Player.log` (in `%USERPROFILE%\AppData\LocalLow\Mediatonic\FallGuys_client`) to follow each show: in the lobby, matchmaking, loading a map, playing a round (map, players alive, qualifying count, live qualified progress, your own qualified or eliminated status, round countdown), the leaderboard, picking the next map and the results screen. Uno on your phone polls that status and shows the matching Fall Guys rich presence.

## Setup

1. Open Uno on your phone, go to Account, and copy the PC bridge code under **Fall Guys on PC**.
2. On your PC, download [UnoFallGuysBridge.bat](https://github.com/nykolix/Uno/blob/main/pc/UnoFallGuysBridge.bat) and open it. If Windows asks for permission or shows a security warning, choose to run it anyway.
3. Paste the code into the window and press Enter. The bridge saves the code and remembers it next time.
4. Keep the bridge window open while you play. It prints when Fall Guys is detected. Press Ctrl+C or close it to stop.

You can also run the bridge from PowerShell without downloading the `.bat` file:

```powershell
curl.exe -4 --http1.1 -fsSL https://raw.githubusercontent.com/nykolix/Uno/main/pc/UnoFallGuysBridge.ps1 -o "$env:TEMP\UnoFallGuysBridge.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:TEMP\UnoFallGuysBridge.ps1"
```

If PowerShell's `Invoke-RestMethod` fails to connect to `raw.githubusercontent.com`, use the `.bat` file or the `curl.exe` commands above; the `.bat` also tries a CDN copy of the script.

To change the code later, delete `%LOCALAPPDATA%\Uno\FallGuysBridgeCode.txt` and run the bridge again.

# Uno Evade bridge (Windows PC)

Roblox's public APIs don't expose Evade's map vote, current map, round timer or round result, so a second bridge reads your Roblox client log to detect when you join Evade and uses Windows' built-in OCR on the Roblox window to read the Evade UI. It tracks the round countdown from the gamemode's round length and patches it whenever the Evade Timer utility is visible on screen. Uno on your phone polls that status and adds it to your Roblox rich presence, showing map voting options, the current map, the round countdown and whether you survived or were downed.

## Setup

1. Open Uno on your phone, go to Account and copy the PC bridge code under **Fall Guys on PC** (the same code is used for both bridges).
2. On your PC, download [UnoEvadeBridge.bat](https://github.com/nykolix/Uno/blob/main/pc/UnoEvadeBridge.bat) and open it. If Windows asks for permission or shows a security warning, choose to run it anyway.
3. Paste the code into the window and press Enter. The bridge saves the code and remembers it next time.
4. Keep the bridge window open while you play Evade. It updates while the Roblox window is in front; press Ctrl+C or close it to stop.

You need the Evade bridge running on the same PC as Roblox and an English OCR language installed in Windows (Settings → Time & language → Language & region). OCR won't work in PowerShell 7, so use the `.bat` file or Windows PowerShell 5.1.

You can also run the bridge from Windows PowerShell without downloading the `.bat` file:

```powershell
curl.exe -4 --http1.1 -fsSL https://raw.githubusercontent.com/nykolix/Uno/main/pc/UnoEvadeBridge.ps1 -o "$env:TEMP\UnoEvadeBridge.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:TEMP\UnoEvadeBridge.ps1"
```

If Evade is running in front but the bridge still says "Waiting for Evade...", check that Uno API is published and reachable, and run the bridge from a terminal with `set UNO_EVADE_DEBUG=1` to print the OCR text it reads from the Roblox window.

