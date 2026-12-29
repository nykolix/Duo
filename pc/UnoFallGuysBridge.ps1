$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[Net.ServicePointManager]::Expect100Continue = $false
$hasCurl = [bool](Get-Command curl.exe -ErrorAction SilentlyContinue)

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
            @('gauntlet01', 'Hit Parade'),
            @('gauntlet02', 'Dizzy Heights'),
            @('gauntlet03', 'The Whirlygig'),
            @('gauntlet04', 'Knight Fever'),
            @('gauntlet05', 'Tundra Run'),
            @('gauntlet06', 'Skyline Stumble'),
            @('gauntlet07', 'Treetop Tumble'),
            @('gauntlet08', 'Party Promenade'),
            @('hexaterrestrial', 'Hex-A-Terrestrial'),
            @('hexsnake', 'Hex-A-Terrestrial'),
            @('hexaring', 'Hex-A-Ring'),
            @('hexagone', 'Hex-A-Gone'),
            @('fallmountain', 'Fall Mountain'),
            @('losttemple', 'Lost Temple'),
            @('crownmaze', 'Lost Temple'),
            @('thinice', 'Thin Ice'),
            @('jumpshowdown', 'Jump Showdown'),
            @('rollout', 'Roll Out'),
            @('rolloff', 'Roll Off'),
            @('blockparty', 'Block Party'),
            @('slimeclimb2', 'The Slimescraper'),
            @('slimeclimb', 'Slime Climb'),
            @('lava', 'Slime Climb'),
            @('tiptoe', 'Tip Toe'),
            @('gatecrasher', 'Gate Crasher'),
            @('gatecrash', 'Gate Crash'),
            @('chompchomp', 'Gate Crash'),
            @('doordash', 'Door Dash'),
            @('seesaw360', 'Full Tilt'),
            @('seesaw', 'See Saw'),
            @('wallguys', 'Wall Guys'),
            @('perfectmatch', 'Perfect Match'),
            @('hoarders', 'Hoarders'),
            @('egggrab', 'Egg Scramble'),
            @('eggscramble', 'Egg Scramble'),
            @('eggsiege', 'Egg Siege'),
            @('fallball', 'Fall Ball'),
            @('blastball', 'Blast Ball'),
            @('buttonbasher', 'Button Bashers'),
            @('fruitchute', 'Fruit Chute'),
            @('dodgefall', 'Fruit Chute'),
            @('hitparade', 'Hit Parade'),
            @('dizzyheights', 'Dizzy Heights'),
            @('whirlygig', 'The Whirlygig'),
            @('tundrarun', 'Tundra Run'),
            @('freezypeak', 'Freezy Peak'),
            @('iceclimb', 'Freezy Peak'),
            @('skifall', 'Ski Fall'),
            @('skeefall', 'Ski Fall'),
            @('snowyscrap', 'Snowy Scrap'),
            @('snowballsurvival', 'Snowball Survival'),
            @('bigfans', 'Big Fans'),
            @('biggestfan', 'Big Fans'),
            @('knightfever', 'Knight Fever'),
            @('fulltilt', 'Full Tilt'),
            @('hoverboardheroes', 'Hoverboard Heroes'),
            @('pegwinpoolparty', 'Pegwin Pool Party'),
            @('penguinsolos', 'Pegwin Pool Party'),
            @('pegwinpursuit', 'Pegwin Pursuit'),
            @('basketfall', 'Basketfall'),
            @('volleyfall', 'Volleyfall'),
            @('hoopsiedaisy', 'Hoopsie Daisy'),
            @('hoopsblockade', 'Hoopsie Legends'),
            @('hoopsielegends', 'Hoopsie Legends'),
            @('jinxed', 'Jinxed'),
            @('royalfumble', 'Royal Fumble'),
            @('rocknroll', "Rock 'n' Roll"),
            @('bounceparty', 'Bounce Party'),
            @('pixelperfect', 'Pixel Painters'),
            @('pixelpainters', 'Pixel Painters'),
            @('krakenslam', 'Kraken Slam'),
            @('krakenattack', 'Kraken Slam'),
            @('beanhillzone', 'Bean Hill Zone'),
            @('leadinglight', 'Leading Light'),
            @('sumfruit', 'Sum Fruit'),
            @('robotrampage', "Stompin' Ground"),
            @('stompingground', "Stompin' Ground"),
            @('shortcircuit', 'Short Circuit'),
            @('pipedup', 'Pipe Dream'),
            @('pipedream', 'Pipe Dream'),
            @('invisibeans', 'Invisibeans'),
            @('tunnelfinal', 'Roll Off'),
            @('tunnelrace', 'Roll On'),
            @('tunnel', 'Roll Out'),
            @('drumtop', 'Lily Leapers'),
            @('slidechute', 'Speed Slider'),
            @('kingofthehill', 'Bubble Trouble')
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

function New-FallGuysState {
    return @{
        phase = $null
        roundId = ''
        map = $null
        roundIndex = 0
        final = $false
        duration = 0
        qualifyPct = -1
        squadsPct = -1
        teamMode = ''
        participants = 0
        spawnCount = 0
        prepared = $false
        eliminated = @{}
        qualified = @{}
        localId = ''
        localResult = ''
        roundStartedAt = $null
        finishedMap = $null
        finishedLocalResult = ''
        showCompleted = $false
        showFinalQualified = $null
        showPosition = $null
        inDto = $false
        dtoQualified = $null
        dtoPosition = $null
    }
}

function Reset-FallGuysRound($S) {
    $S.roundId = ''
    $S.map = $null
    $S.roundIndex = 0
    $S.final = $false
    $S.duration = 0
    $S.qualifyPct = -1
    $S.squadsPct = -1
    $S.teamMode = ''
    $S.participants = 0
    $S.spawnCount = 0
    $S.prepared = $false
    $S.eliminated = @{}
    $S.qualified = @{}
    $S.localId = ''
    $S.localResult = ''
    $S.roundStartedAt = $null
}

function Reset-FallGuysShow($S) {
    Reset-FallGuysRound $S
    $S.finishedMap = $null
    $S.finishedLocalResult = ''
    $S.showCompleted = $false
    $S.showFinalQualified = $null
    $S.showPosition = $null
    $S.inDto = $false
    $S.dtoQualified = $null
    $S.dtoPosition = $null
}

function Send-BridgeStatus {
    param([string]$Url, [string]$Body, [bool]$HasCurl)
    $result = @{ Ok = $false; Error = '' }
    if ($HasCurl) {
        $tmpFile = Join-Path ([System.IO.Path]::GetTempPath()) 'uno-fallguys-status.json'
        try {
            [System.IO.File]::WriteAllText($tmpFile, $Body, [System.Text.Encoding]::ASCII)
            $attempts = @(
                @('-4'),
                @('-4', '--http1.1'),
                @('--http1.1'),
                @()
            )
            foreach ($flags in $attempts) {
                $null = & curl.exe @flags -sS -f --max-time 12 -A 'UnoFallGuysBridge/1.0' -X POST -H 'Content-Type: application/json' -H 'Accept: application/json' --data-binary "@$tmpFile" $Url 2>$null
                $code = $LASTEXITCODE
                if ($code -eq 0) {
                    $result.Ok = $true
                    $result.Error = ''
                    return $result
                }
                $result.Error = "curl exit $code"
            }
        } catch {
            $result.Error = ($_.Exception.Message -replace '\s+', ' ').Trim()
        } finally {
            Remove-Item -LiteralPath $tmpFile -ErrorAction SilentlyContinue
        }
    }
    try {
        Invoke-RestMethod -Uri $Url -Method Post -ContentType 'application/json' -Headers @{ Accept = 'application/json' } -Body $Body -TimeoutSec 12 | Out-Null
        $result.Ok = $true
        $result.Error = ''
        return $result
    } catch {
        $exceptionMessage = ($_.Exception.Message -replace '\s+', ' ').Trim()
        if ($result.Error) {
            $result.Error = "$($result.Error); $exceptionMessage"
        } else {
            $result.Error = $exceptionMessage
        }
        return $result
    }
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
$tailBytes = [long](8 * 1024 * 1024)
$St = New-FallGuysState

while ($true) {
    $playing = $false
    try {
        $processes = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like '*FallGuys*' -and $_.MainWindowHandle -ne 0 })
        $playing = $processes.Count -gt 0
    } catch {
        $playing = $false
    }

    if (-not $playing) {
        $St = New-FallGuysState
        $logPath = $null
        $logFileKey = ''
        $logOffset = [long]0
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
                        $St = New-FallGuysState
                    }
                    $logPath = $candidate
                    $logFileKey = $fileKey
                }
                if ($item.Length -lt $logOffset) {
                    $logOffset = [long]0
                    $St = New-FallGuysState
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
                                        if (-not $line.Trim()) { continue }

                                        if ($St.inDto) {
                                            $dtoLine = $line.Trim()
                                            if ($dtoLine.StartsWith('>')) {
                                                if ($dtoLine -match '^> Qualified:\s*(True|False)') {
                                                    $q = ($matches[1] -eq 'True')
                                                    $St.showFinalQualified = $q
                                                    if ($q) {
                                                        $St.localResult = 'qualified'
                                                        $St.finishedLocalResult = 'qualified'
                                                    } else {
                                                        $St.localResult = 'eliminated'
                                                        $St.finishedLocalResult = 'eliminated'
                                                    }
                                                } elseif ($dtoLine -match '^> Position:\s*(\d+)') {
                                                    $St.showPosition = [int]$matches[1]
                                                }
                                                continue
                                            }
                                            if ($dtoLine.StartsWith('[Round ')) { continue }
                                            $St.inDto = $false
                                        }

                                        if ($line.Contains('== [CompletedEpisodeDto] ==')) {
                                            $St.inDto = $true
                                            $St.showCompleted = $true
                                            $St.dtoQualified = $null
                                            $St.dtoPosition = $null
                                            continue
                                        }

                                        $statePrev = ''
                                        $stateNext = ''
                                        $stateMatch = [regex]::Match($line, 'Replacing FGClient\.(\w+) with FGClient\.(\w+)')
                                        if ($stateMatch.Success) {
                                            $statePrev = $stateMatch.Groups[1].Value
                                            $stateNext = $stateMatch.Groups[2].Value
                                        } else {
                                            $initialMatch = [regex]::Match($line, 'Setting initial state to FGClient\.(\w+)')
                                            if ($initialMatch.Success) {
                                                $stateNext = $initialMatch.Groups[1].Value
                                            }
                                        }

                                        if ($stateNext) {
                                            switch ($stateNext) {
                                                'StateMainMenu' {
                                                    $St.phase = 'lobby'
                                                    Reset-FallGuysShow $St
                                                }
                                                'StateMatchmaking' {
                                                    $St.phase = 'matchmaking'
                                                    Reset-FallGuysShow $St
                                                }
                                                'StateFNMMSMatchmaking' {
                                                    $St.phase = 'matchmaking'
                                                    Reset-FallGuysShow $St
                                                }
                                                'StateConnectToGame' {
                                                    if ($St.phase -eq 'matchmaking' -or -not $St.phase) { $St.phase = 'joining' }
                                                }
                                                'StateConnectionAuthentication' {
                                                    if ($St.phase -eq 'matchmaking' -or $St.phase -eq 'joining' -or -not $St.phase) {
                                                        $St.phase = 'joining'
                                                    }
                                                }
                                                'StateWaitingForGameToStart' {
                                                    if ($statePrev -eq 'StateQualificationScreen') {
                                                        $St.phase = 'picking'
                                                    } elseif ($St.phase -ne 'results') {
                                                        $St.phase = 'preparing'
                                                    }
                                                }
                                                'StateGameLoading' {
                                                    $St.phase = 'preparing'
                                                }
                                                'StateGameInProgress' {
                                                    if ($St.phase -ne 'playing') { $St.phase = 'preparing' }
                                                }
                                                'StateQualificationScreen' {
                                                    $St.phase = 'leaderboard'
                                                    if (-not $St.finishedMap) { $St.finishedMap = $St.map }
                                                    if (-not $St.finishedLocalResult) { $St.finishedLocalResult = $St.localResult }
                                                }
                                                'StateVictoryScreen' {
                                                    $St.phase = 'results'
                                                }
                                                'StateWaitingForRewards' {
                                                    if ($St.showCompleted -or $St.phase -eq 'leaderboard' -or $St.phase -eq 'results' -or $St.phase -eq 'picking') {
                                                        $St.phase = 'results'
                                                    }
                                                }
                                                'StateRewardScreen' {
                                                    $St.phase = 'results'
                                                }
                                                'StateDisconnectingFromServer' {
                                                    if ($St.phase -eq 'leaderboard' -and $St.showCompleted) { $St.phase = 'results' }
                                                }
                                                'StateReloadingToMainMenu' {
                                                    $St.phase = 'results'
                                                }
                                            }
                                        } elseif ($line.Contains('[StateMainMenu] Loading scene MainMenu') -or
                                                  $line.Contains('[EOSPartyPlatformService.Base] Reset, reason: Shutdown')) {
                                            $St.phase = 'lobby'
                                            Reset-FallGuysShow $St
                                        } elseif ($line.Contains('Received NetworkGameOptions') -and $line.Contains('roundID=')) {
                                            $roundIdMatch = [regex]::Match($line, 'roundID=([^\s,]+)')
                                            if ($roundIdMatch.Success) {
                                                $rid = $roundIdMatch.Groups[1].Value
                                                if ($rid -and $rid -ne 'Default') {
                                                    if ($St.roundId -ne $rid) {
                                                        Reset-FallGuysRound $St
                                                        $St.roundId = $rid
                                                        $St.map = Get-FallGuysMapName -RoundId $rid -SceneName ''
                                                        $St.showCompleted = $false
                                                        $St.finishedMap = $null
                                                        $St.finishedLocalResult = ''
                                                    }
                                                    $durM = [regex]::Match($line, 'durationInSeconds=(\d+)')
                                                    if ($durM.Success) { $St.duration = [int]$durM.Groups[1].Value }
                                                    $partM = [regex]::Match($line, 'currentParticipantCount=(\d+)')
                                                    if ($partM.Success) {
                                                        $n = [int]$partM.Groups[1].Value
                                                        if ($n -gt $St.participants) { $St.participants = $n }
                                                    }
                                                    $pctM = [regex]::Match($line, 'qualificationPercentage=(-?\d+)')
                                                    if ($pctM.Success) { $St.qualifyPct = [int]$pctM.Groups[1].Value }
                                                    $squadsM = [regex]::Match($line, 'squadsQualificationPercentage=(-?\d+)')
                                                    if ($squadsM.Success) { $St.squadsPct = [int]$squadsM.Groups[1].Value }
                                                    $teamM = [regex]::Match($line, 'TeamMode=(\w+)')
                                                    if ($teamM.Success) { $St.teamMode = $teamM.Groups[1].Value }
                                                    $finalM = [regex]::Match($line, 'isFinalRound=(True|False)')
                                                    if ($finalM.Success) { $St.final = ($finalM.Groups[1].Value -eq 'True') }
                                                    $roundM = [regex]::Match($line, 'RoundIndex=(\d+)')
                                                    if ($roundM.Success) {
                                                        $n = [int]$roundM.Groups[1].Value
                                                        if ($n -gt 0) { $St.roundIndex = $n }
                                                    }
                                                }
                                            }
                                        } elseif ($line.Contains('Loading game level scene ')) {
                                            $scene = $line.Substring($line.IndexOf('Loading game level scene ') + 26).Trim()
                                            $frameIdx = $scene.IndexOf(' - frame ')
                                            if ($frameIdx -ge 0) { $scene = $scene.Substring(0, $frameIdx) }
                                            if (-not $St.map) {
                                                $St.map = Get-FallGuysMapName -RoundId '' -SceneName $scene.Trim()
                                            }
                                        } elseif ($line.Contains('Finished loading game level')) {
                                            $St.phase = 'preparing'
                                            if (-not $St.prepared) {
                                                $St.eliminated = @{}
                                                $St.qualified = @{}
                                                $St.localResult = ''
                                                $St.spawnCount = 0
                                                $St.prepared = $true
                                            }
                                            if (-not $St.roundId -or -not $St.map) {
                                                $rid = ''
                                                $marker = 'assumed to be '
                                                $idx = $line.IndexOf($marker)
                                                if ($idx -ge 0) {
                                                    $rest = $line.Substring($idx + $marker.Length)
                                                    $end = $rest.IndexOf('.')
                                                    if ($end -ge 0) { $rest = $rest.Substring(0, $end) }
                                                    $rid = $rest.Trim()
                                                }
                                                if ($rid) { $St.roundId = $rid }
                                                if (-not $St.map) {
                                                    $St.map = Get-FallGuysMapName -RoundId $rid -SceneName ''
                                                }
                                                if ($rid -and $rid -match '(?i)(^|_)final($|_)') {
                                                    $St.final = $true
                                                }
                                            }
                                        } elseif ($line.Contains('[GameSession] Changing state from Countdown to Playing')) {
                                            $St.phase = 'playing'
                                            if (-not $St.roundStartedAt) { $St.roundStartedAt = Get-Date }
                                        } elseif ($line.Contains('Finalising spawn') -or $line.Contains('Added player ')) {
                                            if ($St.phase -eq 'preparing' -or $St.phase -eq 'joining') {
                                                $St.spawnCount++
                                            }
                                        } elseif ($line.Contains('Handling bootstrap for local player')) {
                                            $localM = [regex]::Match($line, 'playerID = (\d+)')
                                            if ($localM.Success) { $St.localId = $localM.Groups[1].Value }
                                        } elseif ($line.Contains('HandleServerPlayerProgress PlayerId=')) {
                                            $progM = [regex]::Match($line, 'PlayerId=(\d+).*?succeeded=(True|False)')
                                            if ($progM.Success) {
                                                $pidValue = $progM.Groups[1].Value
                                                $succeeded = ($progM.Groups[2].Value -eq 'True')
                                                if ($succeeded) { $St.qualified[$pidValue] = $true }
                                                else { $St.eliminated[$pidValue] = $true }
                                                if ($St.localId -and $pidValue -eq $St.localId) {
                                                    if ($succeeded) { $St.localResult = 'qualified' } else { $St.localResult = 'eliminated' }
                                                }
                                            }
                                        } elseif ($line.Contains('Server notifying that the round is over') -or
                                                  $line.Contains('[GameSession] Changing state from Playing to GameOver')) {
                                            if ($St.phase -eq 'playing' -or $St.phase -eq 'preparing') {
                                                $St.phase = 'leaderboard'
                                                if (-not $St.finishedMap) { $St.finishedMap = $St.map }
                                                if (-not $St.finishedLocalResult) { $St.finishedLocalResult = $St.localResult }
                                                $St.roundStartedAt = $null
                                            }
                                        } elseif ($line.Contains('[GameSession] Changing state from GameOver to Results')) {
                                            if ($St.phase -ne 'results' -and $St.phase -ne 'picking') {
                                                $St.phase = 'leaderboard'
                                            }
                                        } elseif ($line.Contains('[StateQualificationScreen] Reloading for next round')) {
                                            if (-not $St.finishedMap) { $St.finishedMap = $St.map }
                                            if (-not $St.finishedLocalResult) { $St.finishedLocalResult = $St.localResult }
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
    if ($playing -and $St.phase) {
        $payload['phase'] = $St.phase
        $players = 0
        if ($St.participants -gt 0) { $players = $St.participants }
        elseif ($St.spawnCount -gt 0) { $players = $St.spawnCount }

        switch ($St.phase) {
            'preparing' {
                if ($St.map) { $payload['map'] = $St.map }
                if ($St.final) { $payload['final'] = $true }
                if ($St.roundIndex -gt 0) { $payload['round'] = $St.roundIndex }
            }
            'playing' {
                if ($St.map) { $payload['map'] = $St.map }
                if ($St.final) { $payload['final'] = $true }
                if ($St.roundIndex -gt 0) { $payload['round'] = $St.roundIndex }
                if ($players -gt 0) {
                    $payload['players'] = $players
                    $alive = $players - $St.eliminated.Count - $St.qualified.Count
                    if ($alive -lt 0) { $alive = 0 }
                    $payload['alive'] = $alive
                }
                $qualifiedCount = $St.qualified.Count
                if ($qualifiedCount -gt 0) { $payload['qualified'] = $qualifiedCount }
                $target = 0
                if ($St.final) {
                    $target = 1
                } else {
                    $pct = $St.qualifyPct
                    if ($St.teamMode -and $St.teamMode -ne 'Solo' -and $St.squadsPct -ge 0) {
                        $pct = $St.squadsPct
                    }
                    if ($pct -gt 0 -and $players -gt 0) {
                        $target = [int][Math]::Floor(($players * $pct) / 100)
                    }
                }
                if ($target -gt 0) { $payload['qualify'] = $target }
                if ($St.roundId) { $payload['roundId'] = $St.roundId }
                if ($St.duration -gt 0) { $payload['duration'] = $St.duration }
                if ($St.roundStartedAt) {
                    $elapsed = [int][Math]::Floor(((Get-Date) - $St.roundStartedAt).TotalSeconds)
                    if ($elapsed -lt 0) { $elapsed = 0 }
                    $payload['elapsed'] = $elapsed
                }
            }
            'leaderboard' {
                if ($St.finishedMap) { $payload['map'] = $St.finishedMap }
                elseif ($St.map) { $payload['map'] = $St.map }
                if ($St.finishedLocalResult) { $payload['localResult'] = $St.finishedLocalResult }
                elseif ($St.localResult) { $payload['localResult'] = $St.localResult }
            }
            'picking' {
                if ($St.roundIndex -gt 0) { $payload['round'] = $St.roundIndex }
                if ($St.final) { $payload['final'] = $true }
            }
            'results' {
                if ($St.localResult) { $payload['localResult'] = $St.localResult }
                elseif ($St.finishedLocalResult) { $payload['localResult'] = $St.finishedLocalResult }
                if ($St.final) { $payload['final'] = $true }
                if ($St.showPosition -ne $null) { $payload['position'] = $St.showPosition }
            }
            default { }
        }
    }

    $body = $payload | ConvertTo-Json -Compress
    $post = Send-BridgeStatus -Url "$apiBase/v1/pc/presence" -Body $body -HasCurl $hasCurl
    if ($post.Ok) {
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
    } else {
        $message = "Cannot reach Uno API ($($post.Error)). Retrying..."
        if ($lastError -ne $message) {
            Write-Host (Get-Date -Format 'HH:mm:ss') $message
            $lastError = $message
        }
    }

    Start-Sleep -Seconds 2
}
