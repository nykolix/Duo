$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[Net.ServicePointManager]::Expect100Continue = $false
$hasCurl = [bool](Get-Command curl.exe -ErrorAction SilentlyContinue)

$apiBase = 'https://uno-api-yymr.freemilk.app'
if ($env:UNO_API_BASE) {
    $overrideBase = $env:UNO_API_BASE.Trim()
    if ($overrideBase) { $apiBase = $overrideBase.TrimEnd('/') }
}
$debugOcr = $env:UNO_EVADE_DEBUG -eq '1'
$configDir = Join-Path $env:LOCALAPPDATA 'Uno'
$configFile = Join-Path $configDir 'FallGuysBridgeCode.txt'
$robloxLogsDir = Join-Path $env:LOCALAPPDATA 'Roblox\Logs'

# Evade places: root plus every mode sub-place.
$evadePlaceIds = @{
    '9872472334' = $true
    '10324346056' = $true
    '10324347967' = $true
    '10662542523' = $true
    '10808838353' = $true
    '11353528705' = $true
    '70944249669056' = $true
    '96537472072550' = $true
    '99214917572799' = $true
    '121187466233357' = $true
}

$evadeMapList = @'
Abstract
Acropolis
AF Backrooms
AF Funrooms
AF Poolrooms
AF Room
AF Tunnel
Alien Metropolis
Alleyways
Ampitheater
Arid Ruins
Art Gallery
Atoll
Backrooms
Backrooms Small
Baseplate
Bedroom
BHOP Simplicity
Blood Gulch
Boboception
Borealis
Brick Maze
Brutalist Void
Camp Cliffwood
Campus
Canyon
Catacombs
Cemetery
Chaos Canyon
Citadel
Citadel Small
City
City of Sinners
Cliffshire
Coastal Town
Complex
Complex Small
Construct
Construct Small
Construction Site
Construction Site Small
Coral Reef
Corporation
Crossroads
Cursed Cathedral
Cyber Station
Dark Forest
Death Maze
Depot
Desert Bus
Disco
Drab
Drab Small
DuckHunt Brutalist Void
DuckHunt Minecraft
DuckHunt Minecraft Cavern
Duskenvale
Elysium Laboratory
Elysium Laboratory Small
Elysium Moonbase
Elysium Tower
Elysium Tower Small
Empty
Escalera
Evade Lobby
Facade
Facade Small
Farm
Fazbear Pizzeria
Festive Gathering
Festive Workshop
Field
Flat
FlatGrass
Forest
Four Corners
Frostlight Hollow
Frosty Summit
Frutiger Falls
Funrooms
Garbage Disposal
Garden
Glasshouses
Greenscreen
Gymnasium
Hallow Rails
Hanami
Headquarters
Hedge Maze
Hell Terminal
Hexagonal
Hokkaido
Hole in the Wall
Huge Speedpad
Icebreaker
Ikea
Imperial Palace
Imperial Palace Small
Indoor Courtyard
Indoor Water Park
Industry
Industry Small
Inflatable Park
Insane Asylum
Jenga
Jolly Village
Jungle
Kyoto
Labyrinth
Lakeside Cabin
Legacy Construct
Legacy Crossroads
Legacy Elysium Moonbase
Legacy Elysium Tower
Legacy Facade
Legacy Jungle
Legacy Laboratory
Legacy Library
Legacy Loop
Legacy Mansion
Legacy Mayday
Legacy Neighborhood
Legacy Nuclear Processing
Legacy Poolrooms
Legacy Scorching Outpost
Legacy Station
Library
Line
Loop
Mansion
Mayday
Maze
Mictlan
Military Base
Minecraft Cavern
Minecraft Portals
Moon
Mountain Cottage
Movement Map
Necropolis
Neighborhood
Nemo's Rest
Nightmare Library
NN Camberturn
NN Mall
NN Russia
Ocean Drive
Office
Oil Station
Old Crossroads
Outdoor Zoo
Parkour
Pillars
Pit Stop
Placebo
Poolrooms
Prague Square
PropHunt Campus
PropHunt Chairs
PropHunt Complex
PropHunt Drab
PropHunt Gymnasium
PropHunt Ikea
Pumpkin Emporium
Ramp
Ravaged Galleon
Raven Rock
Research Facility
Retro Maze
Roblox Mansion
Robloxity
Rocket Arena
Rooftops
Rooftops Small
Ruined Citadel
Scorching Outpost
Seraph Research
Seraph Research Small
Sewers
Shire
Silver Mall
Sinister Streets
Space
Speed
Spleef
Station
Summer Slides
Sunken Cavern
Terror Hotel
Terror Hotel Small
Town of Robloxia
Train Terminal
Traprooms
Trimp
Tudor Manor
Tunnel
UEC Military Base
Underground Facility
Valley View Mall
Vibrance
Warehouse
Warped Estate
Water Park
Wild West
Winter City
Winter Palace
Winterfall Kingdom
Work Facility
'@

$evadeMapMatchers = @()
foreach ($line in ($evadeMapList -split "`r?`n")) {
    $name = $line.Trim()
    if (-not $name) { continue }
    $norm = (($name.ToLowerInvariant() -replace '[^a-z0-9]+', ' ')).Trim()
    if (-not $norm) { continue }
    $words = @()
    foreach ($word in ($norm -split ' ')) {
        if ($word) { $words += [regex]::Escape($word) }
    }
    $pattern = '(?<![a-z0-9])' + ($words -join '[^a-z0-9]+') + '(?![a-z0-9])'
    $evadeMapMatchers += [pscustomobject]@{
        Name = $name
        Norm = $norm
        Len = $norm.Length
        Regex = $pattern
    }
}
$evadeMapMatchers = @($evadeMapMatchers | Sort-Object Len -Descending)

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

function New-EvadeState {
    return @{
        detected = $false
        otherPlace = $false
        serverId = ''
        placeId = ''
        phase = ''
        pendingPhase = ''
        pendingPhaseCount = 0
        map = $null
        mapOptions = @()
        roundDuration = 180
        roundStartedAt = $null
        timeLeft = $null
        timeLeftMisses = 0
        result = $null
        round = 0
    }
}

function Reset-EvadeState($St) {
    $St.detected = $false
    $St.otherPlace = $false
    $St.serverId = ''
    $St.placeId = ''
    $St.phase = ''
    $St.pendingPhase = ''
    $St.pendingPhaseCount = 0
    $St.map = $null
    $St.mapOptions = @()
    $St.roundDuration = 180
    $St.roundStartedAt = $null
    $St.timeLeft = $null
    $St.timeLeftMisses = 0
    $St.result = $null
    $St.round = 0
}

function Get-EvadeRoundSeconds {
    param([string]$PlaceId)
    if ($PlaceId -eq '10662542523') { return 240 }
    if ($PlaceId -eq '10324347967') { return 360 }
    return 180
}

function Set-EvadeJoin {
    param($St, [string]$ServerId, [string]$PlaceId)
    $isEvadePlace = $evadePlaceIds.ContainsKey($PlaceId)
    if ($isEvadePlace) {
        if (-not $St.detected -or $St.serverId -ne $ServerId -or $St.placeId -ne $PlaceId) {
            Reset-EvadeState $St
            $St.detected = $true
            $St.serverId = $ServerId
            $St.placeId = $PlaceId
            $St.phase = 'playing'
            $St.roundDuration = Get-EvadeRoundSeconds $PlaceId
            $St.roundStartedAt = Get-Date
        }
    } else {
        Reset-EvadeState $St
        $St.otherPlace = $true
        $St.serverId = $ServerId
        $St.placeId = $PlaceId
    }
}

function Find-EvadeMapsInLines {
    param([string[]]$Lines)
    $found = @()
    $candidates = @()
    foreach ($line in $Lines) {
        if (-not $line) { continue }
        $trim = $line.Trim()
        if (-not $trim) { continue }
        $norm = (($trim.ToLowerInvariant() -replace '[^a-z0-9]+', ' ')).Trim()
        if (-not $norm) { continue }
        $candidates += [pscustomobject]@{ Norm = $norm; Raw = $trim }
    }

    $used = @{}
    for ($i = 0; $i -lt ($candidates.Count - 1); $i++) {
        if ($used.ContainsKey($i)) { continue }
        if ($candidates[$i].Norm.Length -gt 30 -or $candidates[$i + 1].Norm.Length -gt 30) { continue }
        if ($candidates[$i].Raw -match ':' -or $candidates[$i + 1].Raw -match ':') { continue }
        $pair = ($candidates[$i].Norm + ' ' + $candidates[$i + 1].Norm).Trim()
        foreach ($m in $evadeMapMatchers) {
            if ($pair -eq $m.Norm) {
                if ($found -notcontains $m.Name) { $found += $m.Name }
                $used[$i] = $true
                $used[$i + 1] = $true
                break
            }
        }
    }

    for ($i = 0; $i -lt $candidates.Count; $i++) {
        if ($used.ContainsKey($i)) { continue }
        $cand = $candidates[$i]
        $exact = $false
        foreach ($m in $evadeMapMatchers) {
            if ($cand.Norm -eq $m.Norm) {
                if ($found -notcontains $m.Name) { $found += $m.Name }
                $exact = $true
            }
        }
        if ($exact) { continue }
        if ($cand.Raw -match ':' -or $cand.Raw.Length -gt 60) { continue }
        $tokens = @()
        foreach ($tok in ($cand.Norm -split ' ')) {
            if (-not $tok) { continue }
            if ($tok -match '^(easy|medium|hard|expert|insane|extreme|brutal|normal)$') { continue }
            if ($tok -match '^[0-9]+$') { continue }
            if ($tok -match '^[0-9]+[a-z]+$') { continue }
            $tokens += $tok
        }
        $cleaned = ($tokens -join ' ').Trim()
        if (-not $cleaned) { continue }
        foreach ($m in $evadeMapMatchers) {
            if ($cleaned -eq $m.Norm) {
                if ($found -notcontains $m.Name) { $found += $m.Name }
                break
            }
        }
    }
    return $found
}

function Find-VoteTimer {
    param([string]$Text)
    if (-not $Text) { return $null }
    $m = [regex]::Match($Text, '\b([0-9]{1,2})\s*S\b')
    if ($m.Success) {
        $value = [int]$m.Groups[1].Value
        if ($value -ge 0 -and $value -le 60) { return $value }
    }
    $m2 = [regex]::Match($Text, '\b([0-9]{1,2})\s*[:.]\s*([0-5][0-9])\b')
    if ($m2.Success) {
        $value = ([int]$m2.Groups[1].Value * 60) + [int]$m2.Groups[2].Value
        if ($value -ge 0 -and $value -le 120) { return $value }
    }
    return $null
}

function Find-RoundTimer {
    param([string]$Text)
    if (-not $Text) { return $null }
    $best = $null
    foreach ($m in [regex]::Matches($Text, '\b([0-9]{1,2})\s*[:.]\s*([0-5][0-9])\b')) {
        $value = ([int]$m.Groups[1].Value * 60) + [int]$m.Groups[2].Value
        if ($value -gt 0 -and $value -le 600) {
            if ($null -eq $best -or $value -gt $best) { $best = $value }
        }
    }
    if ($null -eq $best) {
        foreach ($m in [regex]::Matches($Text, '\b([0-9]{1,2})\s*M\s*([0-5]?[0-9])\s*S\b')) {
            $value = ([int]$m.Groups[1].Value * 60) + [int]$m.Groups[2].Value
            if ($value -gt 0 -and $value -le 600) {
                if ($null -eq $best -or $value -gt $best) { $best = $value }
            }
        }
    }
    if ($null -eq $best) {
        foreach ($m in [regex]::Matches($Text, '\b([0-9]{1,3})\s*S\b')) {
            $value = [int]$m.Groups[1].Value
            if ($value -gt 0 -and $value -le 600) {
                if ($null -eq $best -or $value -gt $best) { $best = $value }
            }
        }
    }
    return $best
}

function Apply-EvadeOcr {
    param($St, [string[]]$Lines)
    if (-not $Lines -or $Lines.Count -eq 0) { return $false }
    $text = ($Lines -join "`n")
    $flat = (($text.ToUpperInvariant() -replace '\s+', ' ')).Trim()
    if (-not $flat) { return $false }

    $foundMaps = @(Find-EvadeMapsInLines $Lines)
    $shortLines = @()
    $uiLines = @()
    $timerLines = @()
    foreach ($line in $Lines) {
        $trim = $line.Trim()
        if (-not $trim) { continue }
        if ($trim.Length -le 24) {
            $shortLines += $trim
            if ($trim -notmatch ':' -and $trim -notmatch '^\[\(]') {
                $uiLines += $trim
            }
            if ($trim -notmatch ':' -or $trim -match '^[0-9]{1,2}\s*[:.]\s*[0-5][0-9]$') {
                $timerLines += $trim
            }
        }
    }
    $shortText = (($timerLines -join ' ').ToUpperInvariant() -replace '\s+', ' ').Trim()
    if (-not $shortText) { $shortText = $flat }
    $uiText = (($uiLines -join ' ').ToUpperInvariant() -replace '\s+', ' ').Trim()
    $uiCompact = $uiText -replace '[^A-Z0-9]', ''
    $fullCompact = $flat -replace '[^A-Z0-9]', ''

    $voteTimer = Find-VoteTimer $shortText
    if ($null -eq $voteTimer) { $voteTimer = Find-VoteTimer $flat }
    $roundTimer = Find-RoundTimer $shortText
    if ($null -eq $roundTimer) { $roundTimer = Find-RoundTimer $flat }

    $hasEvadeBrand = ($uiCompact -match 'EVADE') -or ($fullCompact -match 'EVADE')
    $hasOverview = $uiCompact -match 'OVERVIEW'
    $hasRewards = $uiCompact -match 'REWARDS'
    $hasExit = $uiCompact -match 'EXIT'
    $hasLeaderboard = $uiCompact -match 'LEADERBOARD'
    $hasBestTime = $uiCompact -match 'BESTTIME'
    $hasRevives = $uiCompact -match 'REVIVES'
    $survived = $uiCompact -match 'SURVIVED'
    $downed = ($uiCompact -match 'DOWNED') -or ($uiCompact -match 'ELIMINATED') -or ($uiCompact -match 'DEFEATED')
    $hasResultsUi = $hasOverview -or ($hasRewards -and ($hasLeaderboard -or $hasExit)) -or ($hasLeaderboard -and $hasExit) -or ($hasBestTime -and $hasRevives)
    $isResults = $hasResultsUi -and ($survived -or $downed -or $hasOverview -or $hasRewards -or $hasLeaderboard -or $hasBestTime)
    $isVoting = (-not $isResults) -and (
        ($uiCompact -match 'VOTINGACTIVE') -or
        ($fullCompact -match 'VOTINGACTIVE') -or
        (($uiCompact -match 'VOTING') -and ($foundMaps.Count -ge 1)) -or
        ($foundMaps.Count -ge 2)
    )
    $isMenu = (-not $isResults) -and (-not $isVoting) -and ($foundMaps.Count -eq 0) -and ($null -eq $roundTimer) -and ($uiCompact -match 'PLAY') -and (($uiCompact -match 'SHOP') -or ($uiCompact -match 'SETTINGS') -or ($uiCompact -match 'CREDITS') -or ($uiCompact -match 'INVENTORY'))

    if (-not $St.detected) {
        $strongEvidence = $hasEvadeBrand -or $isVoting -or ($foundMaps.Count -ge 2) -or $isResults
        if (-not $strongEvidence) { return $false }
    }

    $candidatePhase = ''
    if ($isResults) { $candidatePhase = 'results' }
    elseif ($isVoting) { $candidatePhase = 'voting' }
    elseif ($isMenu) { $candidatePhase = 'menu' }
    else {
        if (-not $St.detected -and $foundMaps.Count -eq 0 -and $null -eq $roundTimer) { return $false }
        $candidatePhase = 'playing'
    }

    if ($St.detected -and $St.phase -and $candidatePhase -ne $St.phase) {
        if ($St.pendingPhase -eq $candidatePhase) {
            $St.pendingPhaseCount = $St.pendingPhaseCount + 1
        } else {
            $St.pendingPhase = $candidatePhase
            $St.pendingPhaseCount = 1
        }
        if ($St.pendingPhaseCount -lt 2) {
            return $true
        }
    }
    $St.pendingPhase = ''
    $St.pendingPhaseCount = 0

    $oldPhase = $St.phase
    if ($candidatePhase -eq 'results') {
        if ($foundMaps.Count -gt 0) {
            if (-not ($St.map -and ($foundMaps -contains $St.map))) {
                $St.map = $foundMaps[0]
            }
        }
        $St.phase = 'results'
        if ($survived) { $St.result = 'survived' }
        elseif ($downed) { $St.result = 'downed' }
        else { $St.result = $null }
        $St.timeLeft = $null
        $St.timeLeftMisses = 0
        $St.roundStartedAt = $null
        $St.mapOptions = @()
    } elseif ($candidatePhase -eq 'voting') {
        if ($oldPhase -ne 'voting') {
            $St.map = $null
            $St.mapOptions = @()
            $St.timeLeft = $null
            $St.timeLeftMisses = 0
        }
        if ($foundMaps.Count -gt 0) {
            $St.mapOptions = @($foundMaps | Select-Object -First 6)
        }
        if ($null -ne $voteTimer) {
            $St.timeLeft = $voteTimer
            $St.timeLeftMisses = 0
        } elseif ($oldPhase -eq 'voting' -and $null -ne $St.timeLeft) {
            $St.timeLeftMisses = $St.timeLeftMisses + 1
            if ($St.timeLeftMisses -ge 3) {
                $St.timeLeft = $null
                $St.timeLeftMisses = 0
            }
        } else {
            $St.timeLeft = $null
            $St.timeLeftMisses = 0
        }
        $St.phase = 'voting'
        $St.result = $null
        $St.roundStartedAt = $null
    } elseif ($candidatePhase -eq 'menu') {
        $St.phase = 'menu'
        $St.map = $null
        $St.mapOptions = @()
        $St.timeLeft = $null
        $St.timeLeftMisses = 0
        $St.result = $null
        $St.roundStartedAt = $null
    } else {
        if ($oldPhase -ne 'playing') {
            if ($oldPhase -eq 'voting' -or $oldPhase -eq 'results' -or $oldPhase -eq 'menu' -or -not $oldPhase) {
                if ($St.round -lt 1) { $St.round = 1 } else { $St.round = $St.round + 1 }
            }
            $St.roundDuration = Get-EvadeRoundSeconds $St.placeId
            $St.roundStartedAt = Get-Date
        } elseif ($St.round -lt 1) {
            $St.round = 1
        }
        $St.phase = 'playing'
        if ($foundMaps.Count -gt 0) {
            if (-not ($St.map -and ($foundMaps -contains $St.map))) {
                $St.map = $foundMaps[0]
            }
        }
        $nowPlaying = Get-Date
        if ($null -eq $St.roundStartedAt) {
            $St.roundStartedAt = $nowPlaying
        }
        if ($St.roundDuration -le 0) {
            $St.roundDuration = 180
        }
        if ($null -ne $roundTimer) {
            $timerValue = [int]$roundTimer
            if ($timerValue -gt $St.roundDuration) {
                $St.roundDuration = $timerValue
            }
            $elapsed = $St.roundDuration - $timerValue
            if ($elapsed -lt 0) { $elapsed = 0 }
            if ($elapsed -gt $St.roundDuration) { $elapsed = $St.roundDuration }
            $St.roundStartedAt = $nowPlaying.AddSeconds(-$elapsed)
            $St.timeLeft = [int][Math]::Max(1, $timerValue)
            $St.timeLeftMisses = 0
        } else {
            $elapsedNow = [int][Math]::Floor(($nowPlaying - $St.roundStartedAt).TotalSeconds)
            if ($elapsedNow -lt 0) { $elapsedNow = 0 }
            $remaining = [int]($St.roundDuration - $elapsedNow)
            if ($remaining -lt 1) { $remaining = 1 }
            $St.timeLeft = $remaining
            $St.timeLeftMisses = 0
        }
        $St.mapOptions = @()
        $St.result = $null
    }
    return $true
}

function Send-BridgeStatus {
    param([string]$Url, [string]$Body, [bool]$HasCurl)
    $result = @{ Ok = $false; Error = '' }
    if ($HasCurl) {
        $tmpFile = Join-Path ([System.IO.Path]::GetTempPath()) 'uno-evade-status.json'
        try {
            [System.IO.File]::WriteAllText($tmpFile, $Body, [System.Text.Encoding]::ASCII)
            $attempts = @(
                @('-4'),
                @('-4', '--http1.1'),
                @('--http1.1'),
                @()
            )
            foreach ($flags in $attempts) {
                $null = & curl.exe @flags -sS -f --max-time 12 -A 'UnoEvadeBridge/1.0' -X POST -H 'Content-Type: application/json' -H 'Accept: application/json' --data-binary "@$tmpFile" $Url 2>$null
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

# Window capture and Windows Runtime OCR setup (Windows PowerShell 5.1).
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Runtime.WindowsRuntime
try {
    [void][UnoEvadeNative]
} catch {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public struct UnoEvadeRect {
    public int Left;
    public int Top;
    public int Right;
    public int Bottom;
}
public static class UnoEvadeNative {
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out UnoEvadeRect rect);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern int GetSystemMetrics(int nIndex);
}
"@
}
try { [void][UnoEvadeNative]::SetProcessDPIAware() } catch { }

$ocrReady = $false
$ocrEngine = $null
$getAwaiterBaseMethod = $null
try {
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Foundation.IAsyncOperation`1, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Storage.Streams.RandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $null = [Windows.Globalization.Language, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrResult, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages
    $getAwaiterBaseMethod = [WindowsRuntimeSystemExtensions].GetMember('GetAwaiter').
        Where({ $PSItem.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' }, 'First')[0]
    $ocrEngine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    if (-not $ocrEngine) {
        try {
            $enLanguage = [Windows.Globalization.Language]::new('en-US')
            $ocrEngine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($enLanguage)
        } catch {
            try {
                $enLanguage = New-Object -TypeName 'Windows.Globalization.Language' -ArgumentList 'en-US'
                $ocrEngine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($enLanguage)
            } catch { }
        }
    }
    if ($ocrEngine) { $ocrReady = $true }
} catch {
    $ocrReady = $false
}

function Await-WinRt {
    param($AsyncTask, $ResultType)
    $getAwaiterBaseMethod.MakeGenericMethod($ResultType).Invoke($null, @($AsyncTask)).GetResult()
}

function Get-RobloxOcrLines {
    param([IntPtr]$WindowHandle)
    $out = @{ Ok = $false; Lines = @(); Error = '' }
    if (-not $ocrReady -or -not $ocrEngine) {
        $out.Error = 'OCR is unavailable.'
        return $out
    }

    $rect = New-Object UnoEvadeRect
    if (-not [UnoEvadeNative]::GetWindowRect($WindowHandle, [ref]$rect)) {
        $out.Error = 'Could not read the Roblox window.'
        return $out
    }
    $left = $rect.Left
    $top = $rect.Top
    $right = $rect.Right
    $bottom = $rect.Bottom
    if ($right - $left -lt 200 -or $bottom - $top -lt 150) {
        $out.Error = 'The Roblox window is too small.'
        return $out
    }

    try {
        $virtualLeft = [int][UnoEvadeNative]::GetSystemMetrics(76)
        $virtualTop = [int][UnoEvadeNative]::GetSystemMetrics(77)
        $virtualWidth = [int][UnoEvadeNative]::GetSystemMetrics(78)
        $virtualHeight = [int][UnoEvadeNative]::GetSystemMetrics(79)
        if ($virtualWidth -gt 0 -and $virtualHeight -gt 0) {
            $virtualRight = $virtualLeft + $virtualWidth
            $virtualBottom = $virtualTop + $virtualHeight
            if ($left -lt $virtualLeft) { $left = $virtualLeft }
            if ($top -lt $virtualTop) { $top = $virtualTop }
            if ($right -gt $virtualRight) { $right = $virtualRight }
            if ($bottom -gt $virtualBottom) { $bottom = $virtualBottom }
        }
        $width = $right - $left
        $height = $bottom - $top
        if ($width -lt 200 -or $height -lt 150) {
            $out.Error = 'The Roblox window is off screen.'
            return $out
        }

        $bitmap = [System.Drawing.Bitmap]::new($width, $height)
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        try {
            $graphics.CopyFromScreen($left, $top, 0, 0, [System.Drawing.Size]::new($width, $height))
        } finally {
            $graphics.Dispose()
        }

        $source = $bitmap
        try {
            $maxDim = 1800
            if ($width -gt $maxDim -or $height -gt $maxDim) {
                $scale = [Math]::Min($maxDim / $width, $maxDim / $height)
                $newWidth = [int][Math]::Max(1, [Math]::Round($width * $scale))
                $newHeight = [int][Math]::Max(1, [Math]::Round($height * $scale))
                $scaled = [System.Drawing.Bitmap]::new($newWidth, $newHeight)
                $scaledGraphics = [System.Drawing.Graphics]::FromImage($scaled)
                try {
                    $scaledGraphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                    $scaledGraphics.DrawImage($bitmap, 0, 0, $newWidth, $newHeight)
                } finally {
                    $scaledGraphics.Dispose()
                }
                $source = $scaled
            }

            $memory = [System.IO.MemoryStream]::new()
            $stream = $null
            $softwareBitmap = $null
            try {
                $source.Save($memory, [System.Drawing.Imaging.ImageFormat]::Bmp)
                $memory.Position = 0
                $stream = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($memory)
                $decoder = Await-WinRt ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
                $softwareBitmap = Await-WinRt ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
                $ocrResult = Await-WinRt ($ocrEngine.RecognizeAsync($softwareBitmap)) ([Windows.Media.Ocr.OcrResult])
                $lines = @()
                foreach ($line in $ocrResult.Lines) {
                    $lineText = $line.Text
                    if ($lineText) { $lines += $lineText }
                }
                $out.Ok = $true
                $out.Lines = $lines
                $out.Error = ''
            } finally {
                try { if ($softwareBitmap) { $softwareBitmap.Dispose() } } catch { }
                try { if ($stream) { $stream.Dispose() } } catch { }
                try { $memory.Dispose() } catch { }
            }
        } finally {
            if (-not [object]::ReferenceEquals($source, $bitmap)) {
                try { $source.Dispose() } catch { }
            }
            try { $bitmap.Dispose() } catch { }
        }
    } catch {
        $out.Error = ($_.Exception.Message -replace '\s+', ' ').Trim()
    }
    return $out
}

$code = Get-BridgeCode
if (-not $code) {
    Write-Host 'No code entered. Run this again and enter the code from Uno.'
    exit 1
}

Write-Host ''
Write-Host "Uno Evade bridge is running with code $code."
Write-Host 'Keep this window open while you play Evade on PC. Press Ctrl+C to stop.'
Write-Host ''

$St = New-EvadeState
$logPath = $null
$logFileKey = ''
$logOffset = [long]0
$tailBytes = [long](4 * 1024 * 1024)

$lastPlaying = $false
$first = $true
$lastError = ''
$lastPostedBody = ''
$lastPostedAt = [datetime]::MinValue
$nextPostAt = [datetime]::MinValue
$lastSummary = ''
$printedOcrWarning = $false
$lastOcrError = ''
$lastOcrErrorAt = [datetime]::MinValue
$lastLoopError = ''
$lastLoopErrorAt = [datetime]::MinValue

while ($true) {
    try {
    $robloxProcesses = @(Get-Process -Name 'RobloxPlayerBeta' -ErrorAction SilentlyContinue)
    $robloxRunning = $robloxProcesses.Count -gt 0

    if (-not $robloxRunning) {
        $St = New-EvadeState
        $logPath = $null
        $logFileKey = ''
        $logOffset = [long]0
    } else {
        # Follow the newest Roblox Player log for place/server joins.
        $newestLog = $null
        try {
            $logs = @(Get-ChildItem -LiteralPath $robloxLogsDir -Filter '*_Player_*_last.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
            if ($logs.Count -eq 0) {
                $logs = @(Get-ChildItem -LiteralPath $robloxLogsDir -Filter '*_Player_*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
            }
            if ($logs.Count -gt 0) { $newestLog = $logs[0] }
        } catch {
            $newestLog = $null
        }

        if ($newestLog) {
            $fileKey = "$($newestLog.FullName)|$($newestLog.CreationTimeUtc.Ticks)"
            if ($fileKey -ne $logFileKey) {
                if ($logFileKey -eq '') {
                    $start = [long]$newestLog.Length - $tailBytes
                    if ($start -lt 0) { $start = [long]0 }
                    $logOffset = $start
                } else {
                    $logOffset = [long]0
                    $St = New-EvadeState
                }
                $logPath = $newestLog.FullName
                $logFileKey = $fileKey
            }
            $item = Get-Item -LiteralPath $logPath -ErrorAction SilentlyContinue
            if ($item) {
                if ($item.Length -lt $logOffset) {
                    $logOffset = [long]0
                    $St = New-EvadeState
                }
                if ($item.Length -gt $logOffset) {
                    $fs = $null
                    try {
                        $fs = [System.IO.File]::Open($logPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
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
                                    foreach ($line in ($text -split "`n")) {
                                        $cleanLine = $line.TrimEnd("`r")
                                        if (-not $cleanLine) { continue }
                                        $joinMatch = [regex]::Match($cleanLine, "Joining game ['""]([^'""]+)['""] place (\d+)")
                                        if ($joinMatch.Success) {
                                            Set-EvadeJoin $St $joinMatch.Groups[1].Value $joinMatch.Groups[2].Value
                                        }
                                    }
                                }
                            }
                        }
                    } catch {
                        # Ignore log read errors; OCR still works on its own.
                    } finally {
                        if ($fs) { $fs.Dispose() }
                    }
                }
            }
        }

        # Only read OCR while the Roblox window is in front so other windows
        # cannot cover the game screen.
        $foregroundIsRoblox = $false
        $foregroundHandle = [IntPtr]::Zero
        try {
            $foregroundHandle = [UnoEvadeNative]::GetForegroundWindow()
            if ($foregroundHandle -ne [IntPtr]::Zero) {
                $fgPid = [uint32]0
                [void][UnoEvadeNative]::GetWindowThreadProcessId($foregroundHandle, [ref]$fgPid)
                if ($fgPid -gt 0) {
                    $fgProc = Get-Process -Id $fgPid -ErrorAction SilentlyContinue
                    if ($fgProc -and $fgProc.ProcessName -eq 'RobloxPlayerBeta') { $foregroundIsRoblox = $true }
                }
            }
        } catch {
            $foregroundIsRoblox = $false
        }

        if ($foregroundIsRoblox -and -not $St.otherPlace) {
            if (-not $ocrReady) {
                if (-not $printedOcrWarning) {
                    $printedOcrWarning = $true
                    Write-Host (Get-Date -Format 'HH:mm:ss') 'Windows OCR is unavailable. Install an English OCR language in Windows Settings to read the Evade screen; showing Evade server state only.'
                }
            } else {
                $ocr = Get-RobloxOcrLines $foregroundHandle
                if ($ocr.Ok) {
                    if ($debugOcr) {
                        $debugText = ($ocr.Lines -join ' | ')
                        if ($debugText.Length -gt 300) { $debugText = $debugText.Substring(0, 300) }
                        Write-Host (Get-Date -Format 'HH:mm:ss') "OCR: $debugText"
                    }
                    if (-not $St.detected) {
                        if (Apply-EvadeOcr $St $ocr.Lines) {
                            $St.detected = $true
                            if (-not $St.phase) { $St.phase = 'playing' }
                        }
                    } else {
                        [void](Apply-EvadeOcr $St $ocr.Lines)
                    }
                    $lastOcrError = ''
                } else {
                    $message = "OCR: $($ocr.Error)"
                    $nowOcr = Get-Date
                    if ($message -ne $lastOcrError -or ($nowOcr - $lastOcrErrorAt).TotalSeconds -ge 15) {
                        $lastOcrError = $message
                        $lastOcrErrorAt = $nowOcr
                        Write-Host (Get-Date -Format 'HH:mm:ss') $message
                    }
                }
            }
        }
    }

    $playing = $robloxRunning -and ($St.detected -or $St.phase -eq 'playing' -or $St.phase -eq 'voting' -or $St.phase -eq 'results' -or $St.phase -eq 'menu') -and (-not $St.otherPlace)

    $payload = @{ code = $code; app = 'evade'; playing = $playing }
    if ($playing) {
        if ($St.phase) { $payload['phase'] = $St.phase }
        if ($St.map) { $payload['map'] = $St.map }
        if ($St.mapOptions.Count -gt 0) { $payload['mapOptions'] = [string[]]@($St.mapOptions) }
        if ($null -ne $St.timeLeft) { $payload['timeLeft'] = [int]$St.timeLeft }
        if ($St.result) { $payload['result'] = $St.result }
        if ($St.round -gt 0) { $payload['round'] = [int]$St.round }
        if ($St.placeId) { $payload['placeId'] = $St.placeId }
        if ($St.serverId) { $payload['serverId'] = $St.serverId }
    }

    $body = $payload | ConvertTo-Json -Compress -Depth 5
    $now = Get-Date
    $bodyChanged = $body -ne $lastPostedBody
    $heartbeatDue = ($now - $lastPostedAt).TotalSeconds -ge 5
    $postDue = ($first -or $bodyChanged -or $heartbeatDue) -and ($now -ge $nextPostAt)
    if ($postDue) {
        $post = Send-BridgeStatus -Url "$apiBase/v1/pc/roblox" -Body $body -HasCurl $hasCurl
        if ($post.Ok) {
            $lastError = ''
            $lastPostedBody = $body
            $lastPostedAt = Get-Date
            $nextPostAt = [datetime]::MinValue
            if ($first -or $playing -ne $lastPlaying) {
                $stamp = Get-Date -Format 'HH:mm:ss'
                if ($playing) {
                    Write-Host "$stamp Evade is running - Uno is showing your presence."
                } else {
                    Write-Host "$stamp Waiting for Evade..."
                }
                $first = $false
                $lastPlaying = $playing
            }
            if ($playing) {
                $summaryParts = @()
                if ($St.phase) { $summaryParts += $St.phase }
                if ($St.map) { $summaryParts += $St.map }
                if ($St.mapOptions.Count -gt 0) { $summaryParts += ($St.mapOptions -join ', ') }
                if ($St.result) { $summaryParts += $St.result }
                if ($St.round -gt 0) { $summaryParts += "round $($St.round)" }
                $summary = ($summaryParts -join ' | ')
                if ($summary -and $summary -ne $lastSummary) {
                    $lastSummary = $summary
                    Write-Host (Get-Date -Format 'HH:mm:ss') $summary
                }
            } else {
                $lastSummary = ''
            }
        } else {
            $nextPostAt = $now.AddSeconds(2)
            $message = "Cannot reach Uno API ($($post.Error)). Retrying..."
            if ($lastError -ne $message) {
                Write-Host (Get-Date -Format 'HH:mm:ss') $message
                $lastError = $message
            }
        }
    }
    } catch {
        $nowLoop = Get-Date
        $message = "Bridge error: $($_.Exception.Message)"
        if ($message -ne $lastLoopError -or ($nowLoop - $lastLoopErrorAt).TotalSeconds -ge 15) {
            $lastLoopError = $message
            $lastLoopErrorAt = $nowLoop
            Write-Host (Get-Date -Format 'HH:mm:ss') $message
        }
    }

    Start-Sleep -Milliseconds 600
}
