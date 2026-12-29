# Uno Fall Guys bridge (Windows PC)

Fall Guys launched from Epic Games has no public presence API, so Uno reads your PC through a small bridge script. The bridge watches for the Fall Guys game window every few seconds and reports your status to Uno API. It also reads Fall Guys' own `Player.log` (in `%USERPROFILE%\AppData\LocalLow\Mediatonic\FallGuys_client`) to follow each show: in the lobby, matchmaking, loading a map, playing a round (map, players alive, qualifying count, live qualified progress, your own qualified or eliminated status, round countdown), the leaderboard, picking the next map and the results screen. Uno on your phone polls that status and shows the matching Fall Guys rich presence.

## Setup

1. Open Uno on your phone, go to Account, and copy the PC bridge code under **Fall Guys on PC**.
2. On your PC, download [UnoFallGuysBridge.bat](https://github.com/nykolix/Uno/blob/main/pc/UnoFallGuysBridge.bat) and open it. If Windows asks for permission or shows a security warning, choose to run it anyway.
3. Paste the code into the window and press Enter. The bridge saves the code and remembers it next time.
4. Keep the bridge window open while you play. It prints when Fall Guys is detected. Press Ctrl+C or close it to stop.

You can also run the bridge from PowerShell without downloading anything:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-RestMethod 'https://raw.githubusercontent.com/nykolix/Uno/main/pc/UnoFallGuysBridge.ps1' | Invoke-Expression"
```

To change the code later, delete `%LOCALAPPDATA%\Uno\FallGuysBridgeCode.txt` and run the bridge again.
