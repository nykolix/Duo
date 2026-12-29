$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$apiBase = 'https://uno-api-yymr.freemilk.app'
$configDir = Join-Path $env:LOCALAPPDATA 'Uno'
$configFile = Join-Path $configDir 'FallGuysBridgeCode.txt'
$logCandidates = @(
    (Join-Path $env:USERPROFILE 'AppData\LocalLow\Mediatonic\FallGuys_client\Player.log'),
    (Join-Path $env:USERPROFILE 'AppData\LocalLow\Mediatonic\FallGuys\Player.log')
)
$mediatonicDir = Join-Path $env:USERPROFILE 'AppData\LocalLow\Mediatonic'
if (Test-Path -LiteralPath $mediatonicDir) {
    $foundLog = Get-ChildItem -LiteralPath $mediatonicDir -Filter 'Player.log' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($foundLog) {
        $logCandidates = @($foundLog.FullName) + $logCandidates
    }
}

function Get-BridgeCode {
    if ($env:UNO_PC_CODE) { return $env:UNO_PC_CODE.Trim().ToUpper() }
    if (Test-Path -LiteralPath $configFile) {
        $saved = Get-Content -LiteralPath $configFile -Raw -ErrorAction SilentlyContinue
        if ($saved) {
            $saved = $saved.Trim().ToUpper()
            if ($saved) { return $saved }
        }
    }
    $entered = Read-Host 'Enter the PC bridge code shown in Uno (Account - Fall Guys on PC)'
    if (-not $entered) { return '' }
    $entered = $entered.Trim().ToUpper()
    if (-not (Test-Path -LiteralPath $configDir)) {
        New-Item -ItemType Directory -Force -Path $configDir | Out-Null
    }
    Set-Content -LiteralPath $configFile -Value $entered -NoNewline
    return $entered
}

function Get-FallGuysMapName {
    param([string]$RoundId, [string]$SceneName)
    $raw = (($RoundId + ' ' + $SceneName).ToLowerInvariant()) -replace '[^a-z0-9]', ''
    if ($raw) {
        $known = @(
            @('teamtailtag', 'Team Tail Tag'),
            @('tailtag', 'Tail Tag'),
            @('hexaterrestrial', 'Hex-A-Terrestrial'),
            @('hexaring', 'Hex-A-Ring'),
            @('hexagone', 'Hex-A-Gone'),
            @('fallmountain', 'Fall Mountain'),
            @('losttemple', 'Lost Temple'),
            @('thinice', 'Thin Ice'),
            @('jumpshowdown', 'Jump Showdown'),
            @('rollout', 'Roll Out'),
            @('rolloff', 'Roll Off'),
            @('blockparty', 'Block Party'),
            @('slimeclimb', 'Slime Climb'),
            @('tiptoe', 'Tip Toe'),
            @('gatecrasher', 'Gate Crasher'),
            @('doordash', 'Door Dash'),
            @('seesaw', 'See Saw'),
            @('wallguys', 'Wall Guys'),
            @('perfectmatch', 'Perfect Match'),
            @('hoarders', 'Hoarders'),
            @('eggscramble', 'Egg Scramble'),
            @('eggsiege', 'Egg Siege'),
            @('fallball', 'Fall Ball'),
            @('blastball', 'Blast Ball'),
            @('buttonbasher', 'Button Basher'),
            @('fruitchute', 'Fruit Chute'),
            @('hitparade', 'Hit Parade'),
            @('dizzyheights', 'Dizzy Heights'),
            @('whirlygig', 'The Whirlygig'),
            @('tundrarun', 'Tundra Run'),
            @('freezypeak', 'Freezy Peak'),
            @('skifall', 'Ski Fall'),
            @('snowyscrap', 'Snowy Scrap'),
            @('bigfans', 'Big Fans'),
            @('knightfever', 'Knight Fever'),
            @('fulltilt', 'Full Tilt'),
            @('hoverboardheroes', 'Hoverboard Heroes'),
            @('pegwinpoolparty', 'Pegwin Pool Party'),
            @('pegwinpursuit', 'Pegwin Pursuit'),
            @('basketfall', 'Basketfall'),
            @('volleyfall', 'Volleyfall'),
            @('hoopsiedaisy', 'Hoopsie Daisy'),
            @('hoopsielegends', 'Hoopsie Legends'),
            @('jinxed', 'Jinxed'),
            @('royalfumble', 'Royal Fumble'),
            @('rocknroll', "Rock 'n' Roll"),
            @('bounceparty', 'Bounce Party'),
            @('pixelpainters', 'Pixel Painters'),
            @('krakenslam', 'Kraken Slam'),
            @('beanhillzone', 'Bean Hill Zone'),
            @('leadinglight', 'Leading Light'),
            @('sumfruit', 'Sum Fruit'),
            @('stompingground', 'Stomping Ground'),
            @('shortcircuit', 'Short Circuit'),
            @('pipedream', 'Pipe Dream')
        )
        foreach ($pair in $known) {
            if ($raw.Contains($pair[0])) { return $pair[1] }
        }
    }
    $name = $RoundId
    if ([string]::IsNullOrWhiteSpace($name)) { $name = $SceneName }
    if ([string]::IsNullOrWhiteSpace($name)) { return $null }
    $name = $name -replace '^FallGuy_', ''
    $name = $name -replace '^(round|knockout)_', ''
    $name = $name -replace '(?i)_(solo|duos|squads|final|fn|srs|non_final|teamgames|ranked|launch|ss\d+.*)$', ''
    $name = $name -replace '(?i)_ss\d+.*$', ''
    $name = $name -replace '(?i)_(solo|duos|squads|final|fn|srs|teamgames|ranked|launch)$', ''
    $name = $name -replace '[_\-]+', ' '
    $name = [regex]::Replace($name, '(?<=[a-z0-9])([A-Z])', ' $1')
    $name = ($name.Trim() -replace '\s+', ' ')
    if ($name.Length -gt 48) { $name = $name.Substring(0, 48).Trim() }
    if (-not $name) { return $null }
    $pretty = @()
    foreach ($word in ($name -split ' ')) {
        if ($word.Length -eq 0) { continue }
        if ($word.Length -eq 1) { $pretty += $word.ToUpper() }
        else { $pretty += ($word.Substring(0, 1).ToUpper() + $word.Substring(1)) }
    }
    $result = ($pretty -join ' ').Trim()
    if ($result) { return $result }
    return $null
}

$code = Get-BridgeCode
if (-not $code) {
    Write-Host 'No code entered. Run this again and enter the code from Uno.'
    exit 1
}

Write-Host ''
Write-Host "Uno Fall Guys bridge is running with code $code."
Write-Host 'Keep this window open while you play. Press Ctrl+C to stop.'
Write-Host ''

$lastPlaying = $false
$first = $true
$lastError = ''

$logPath = $null
$logFileKey = ''
$logOffset = [long]0
$sceneName = ''
$roundMap = $null
$roundActive = $false
$roundCounting = $false
$roundTotal = 0
$roundEliminated = @{}
$roundQualified = @{}
$lastPrintedRound = ''
$tailBytes = [long](4 * 1024 * 1024)

while ($true) {
    $playing = $false
    try {
        $processes = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like '*FallGuys*' -and $_.MainWindowHandle -ne 0 })
        $playing = $processes.Count -gt 0
    } catch {
        $playing = $false
    }

    if (-not $playing) {
        $sceneName = ''
        $roundMap = $null
        $roundActive = $false
        $roundCounting = $false
        $roundTotal = 0
        $roundEliminated = @{}
        $roundQualified = @{}
        $logPath = $null
        $logFileKey = ''
        $logOffset = [long]0
        $lastPrintedRound = ''
    } else {
        $candidate = $null
        foreach ($path in $logCandidates) {
            if (Test-Path -LiteralPath $path) { $candidate = $path; break }
        }
        if ($candidate) {
            $item = Get-Item -LiteralPath $candidate -ErrorAction SilentlyContinue
            if ($item) {
                $fileKey = "$candidate|$($item.CreationTimeUtc.Ticks)"
                if ($candidate -ne $logPath -or $fileKey -ne $logFileKey) {
                    if ($logFileKey -eq '') {
                        $tailStart = [long]$item.Length - $tailBytes
                        if ($tailStart -lt 0) { $tailStart = [long]0 }
                        $logOffset = $tailStart
                    } else {
                        $logOffset = [long]0
                        $sceneName = ''
                        $roundMap = $null
                        $roundActive = $false
                        $roundCounting = $false
                        $roundTotal = 0
                        $roundEliminated = @{}
                        $roundQualified = @{}
                        $lastPrintedRound = ''
                    }
                    $logPath = $candidate
                    $logFileKey = $fileKey
                }
                if ($item.Length -lt $logOffset) {
                    $logOffset = [long]0
                    $sceneName = ''
                    $roundMap = $null
                    $roundActive = $false
                    $roundCounting = $false
                    $roundTotal = 0
                    $roundEliminated = @{}
                    $roundQualified = @{}
                    $lastPrintedRound = ''
                }
                if ($item.Length -gt $logOffset) {
                    $fs = $null
                    try {
                        $fs = [System.IO.File]::Open($candidate, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                        if ($fs.Length -gt $logOffset) {
                            [void]$fs.Seek($logOffset, [System.IO.SeekOrigin]::Begin)
                            $count = [int]($fs.Length - $logOffset)
                            $buffer = [byte[]]::new($count)
                            $read = 0
                            while ($read -lt $count) {
                                $n = $fs.Read($buffer, $read, $count - $read)
                                if ($n -le 0) { break }
                                $read += $n
                            }
                            if ($read -gt 0) {
                                $lastNewline = -1
                                for ($i = $read - 1; $i -ge 0; $i--) {
                                    if ($buffer[$i] -eq 10) { $lastNewline = $i; break }
                                }
                                if ($lastNewline -ge 0) {
                                    $text = [System.Text.Encoding]::UTF8.GetString($buffer, 0, $lastNewline)
                                    $logOffset += ($lastNewline + 1)
                                    $lines = $text -split "`n"
                                    foreach ($line in $lines) {
                                        $line = $line.TrimEnd("`r")
                                        if (-not $line) { continue }
                                        $lower = $line.ToLowerInvariant()
                                        if ($lower.Contains('[roundloader] loadgamelevelsceneasync complete for scene')) {
                                            $idx = $lower.IndexOf('complete for scene')
                                            if ($idx -ge 0) {
                                                $start = $idx + 19
                                                if ($start -lt $line.Length) {
                                                    $scene = $line.Substring($start).Trim()
                                                    $frameIdx = $scene.IndexOf(' on frame ')
                                                    if ($frameIdx -ge 0) { $scene = $scene.Substring(0, $frameIdx) }
                                                    $sceneName = $scene.Trim()
                                                }
                                            }
                                        } elseif ($lower.Contains('[roundloader] not loading game scene')) {
                                            $idx = $lower.IndexOf('not loading game scene')
                                            if ($idx -ge 0) {
                                                $start = $idx + 23
                                                if ($start -lt $line.Length) {
                                                    $scene = $line.Substring($start).Trim()
                                                    $activeIdx = $scene.IndexOf(' as it is already loaded')
                                                    if ($activeIdx -ge 0) { $scene = $scene.Substring(0, $activeIdx) }
                                                    $sceneName = $scene.Trim()
                                                }
                                            }
                                        } elseif ($lower.Contains('[stategameloading] finished loading game level')) {
                                            $roundId = ''
                                            $marker = 'assumed to be '
                                            $idx = $lower.IndexOf($marker)
                                            if ($idx -ge 0) {
                                                $rest = $line.Substring($idx + $marker.Length)
                                                $end = $rest.IndexOf('.')
                                                if ($end -ge 0) { $rest = $rest.Substring(0, $end) }
                                                $roundId = $rest.Trim()
                                            }
                                            $roundMap = Get-FallGuysMapName -RoundId $roundId -SceneName $sceneName
                                            $roundTotal = 0
                                            $roundEliminated = @{}
                                            $roundQualified = @{}
                                            $roundCounting = $true
                                            $roundActive = $true
                                            if ($roundMap -and $roundMap -ne $lastPrintedRound) {
                                                $lastPrintedRound = $roundMap
                                                Write-Host ("{0} Round detected: {1}" -f (Get-Date -Format 'HH:mm:ss'), $roundMap)
                                            }
                                        } elseif ($lower.Contains('[clientgamemanager] finalising spawn') -or $lower.Contains('[clientgamemanager] added player ')) {
                                            if ($roundActive -and $roundCounting) { $roundTotal++ }
                                        } elseif ($lower.Contains('[gamesession] changing state from countdown to playing')) {
                                            if ($roundActive) { $roundCounting = $false }
                                        } elseif ($lower.Contains('handleserverplayerprogress playerid=') -and $lower.Contains('succeeded=')) {
                                            if ($roundActive) {
                                                $m = [regex]::Match($line, '(?i)PlayerId=(\d+).*?succeeded=(True|False)')
                                                if ($m.Success) {
                                                    $playerId = $m.Groups[1].Value
                                                    if ($m.Groups[2].Value -ieq 'True') { $roundQualified[$playerId] = $true }
                                                    else { $roundEliminated[$playerId] = $true }
                                                }
                                            }
                                        } elseif ($lower.Contains('[statemainmenu] loading scene mainmenu') -or
                                                  $lower.Contains('[statedisconnectingfromserver] shutting down game and resetting scene to reconnect') -or
                                                  $lower.Contains('[gamestatemachine] replacing fgclient.statedisconnectingfromserver with fgclient.statemainmenu') -or
                                                  $lower.Contains('[eospartyplatformservice.base] reset, reason: shutdown')) {
                                            if ($roundActive -or $roundMap) {
                                                $sceneName = ''
                                                $roundMap = $null
                                                $roundActive = $false
                                                $roundCounting = $false
                                                $roundTotal = 0
                                                $roundEliminated = @{}
                                                $roundQualified = @{}
                                                $lastPrintedRound = ''
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } catch {
                        # Ignore log read errors; presence still works without match stats.
                    } finally {
                        if ($fs) { $fs.Dispose() }
                    }
                }
            }
        }
    }

    $payload = @{ code = $code; app = 'fallguys'; playing = $playing }
    if ($playing -and $roundActive) {
        if ($roundMap) { $payload['map'] = $roundMap }
        if ($roundTotal -gt 0) {
            $payload['players'] = $roundTotal
            $alive = $roundTotal - $roundEliminated.Count
            if ($alive -lt 0) { $alive = 0 }
            $payload['alive'] = $alive
        }
        $qualifiedCount = $roundQualified.Count
        if ($qualifiedCount -gt 0) { $payload['qualified'] = $qualifiedCount }
    }
    $body = $payload | ConvertTo-Json -Compress
    try {
        Invoke-RestMethod -Uri "$apiBase/v1/pc/presence" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 8 | Out-Null
        $lastError = ''
        if ($first -or $playing -ne $lastPlaying) {
            $stamp = Get-Date -Format 'HH:mm:ss'
            if ($playing) {
                Write-Host "$stamp Fall Guys is running - Uno is showing your presence."
            } else {
                Write-Host "$stamp Waiting for Fall Guys..."
            }
            $first = $false
            $lastPlaying = $playing
        }
    } catch {
        $message = 'Cannot reach Uno API. Retrying...'
        if ($lastError -ne $message) {
            Write-Host (Get-Date -Format 'HH:mm:ss') $message
            $lastError = $message
        }
    }

    Start-Sleep -Seconds 4
}
