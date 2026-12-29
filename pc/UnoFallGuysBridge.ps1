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
            @('aerialtableau', 'Cylinder Stumble'),
            @('knockoutfp10squadsopener1', 'BLASTGON'),
            @('knockoutfp10squadsopener6', 'Winter Games'),
            @('knockoutfp10squadsopener7', 'NAUTICAL SHAMBLE'),
            @('knockoutfp10squadsopener8', 'WEBBED HEIGHTS'),
            @('knockoutfp10squadsopener9', 'OBSIDIAN PEAK'),
            @('knockoutfp10squadsopener10', 'Extra-Beanestial'),
            @('knockoutfp10squadsopener11', 'Speed attack'),
            @('knockoutfp10squadsopener12', 'Classico'),
            @('knockoutfp10squadsbigfiller3', 'Eduardo Escapades'),
            @('knockoutfp10squadsbigfiller4', 'Fall Royale'),
            @('knockoutfp10squadsbigfiller5', 'MEOW-FO ROYALE'),
            @('knockoutfp10squadsbigfiller6', "Heat 'n' Balance"),
            @('knockoutfp10squadsbigfiller7', 'Dual Climb'),
            @('knockoutfp10squadsbigfiller8', 'VIRTUAL VISTA'),
            @('knockoutfp10squadsbigfiller9', 'THE JUKEBOX'),
            @('knockoutfp10squadsbigfiller10', 'Space Fall'),
            @('knockoutfp10squadsfiller1', 'Lake in the mountains'),
            @('knockoutfp10squadsfiller2', 'Lava on the Rhino!'),
            @('knockoutfp10squadsfiller3', 'FAN-SIEGE ROTATION'),
            @('knockoutfp10squadsfinal2', "Rollin' Ruins"),
            @('knockoutfp10squadsfinal5', 'Trampillas Tramposas'),
            @('knockoutfp10squadsfinal6', 'Breaking Blast Ball'),
            @('knockoutfp10squadsfinal7', 'Hex-a-spectre'),
            @('knockoutfp10opener1', 'BLASTGON'),
            @('knockoutfp10opener5', 'Eduardo Escapades'),
            @('knockoutfp10opener6', 'Fall Royale'),
            @('knockoutfp10opener10', 'Winter Games'),
            @('knockoutfp10opener11', 'NAUTICAL SHAMBLE'),
            @('knockoutfp10opener12', 'WEBBED HEIGHTS'),
            @('knockoutfp10opener13', 'OBSIDIAN PEAK'),
            @('knockoutfp10opener14', 'Extra-Beanestial'),
            @('knockoutfp10opener15', 'Speed attack'),
            @('knockoutfp10opener16', 'Classico'),
            @('knockoutfp10filler1', 'Lake in the mountains'),
            @('knockoutfp10filler2', 'MEOW-FO ROYALE'),
            @('knockoutfp10filler5', 'Lava on the Rhino!'),
            @('knockoutfp10filler10', "Heat 'n' Balance"),
            @('knockoutfp10filler11', 'Dual Climb'),
            @('knockoutfp10filler12', 'VIRTUAL VISTA'),
            @('knockoutfp10filler13', 'THE JUKEBOX'),
            @('knockoutfp10filler14', 'Space Fall'),
            @('knockoutfp10final4', 'Trampillas Tramposas'),
            @('knockoutfp10final5', "Rollin' Ruins"),
            @('knockoutfp10final6', 'Jigoku Bravo 2'),
            @('knockoutfp10final7', 'Hex-a-spectre'),
            @('knockoutfp10final8', 'FAN-SIEGE ROTATION'),
            @('blastballruins', 'Blastlantis'),
            @('blastlantis', 'Blastlantis'),
            @('ffabuttonbashers', 'Frantic Factory'),
            @('franticfactory', 'Frantic Factory'),
            @('shortcircuit2', 'Speed Circuit'),
            @('speedcircuit', 'Speed Circuit'),
            @('hoverboardsurvival2', 'Hyperdrive Heroes'),
            @('hyperdriveheroes', 'Hyperdrive Heroes'),
            @('hoverboardsurvival', 'Hoverboard Heroes'),
            @('hoverboardheroes', 'Hoverboard Heroes'),
            @('hoopsrevenge', 'Bounce Party'),
            @('bounceparty', 'Bounce Party'),
            @('hoopsblockade', 'Hoopsie Legends'),
            @('hoopsielegends', 'Hoopsie Legends'),
            @('roundhoops', 'Hoopsie Daisy'),
            @('egggrab02', 'Egg Siege'),
            @('slippyslide', 'Hoop Chute'),
            @('hoopchute', 'Hoop Chute'),
            @('spinringsymphony', 'The Swiveller'),
            @('swiveller', 'The Swiveller'),
            @('satellitehoppers', 'Cosmic Highway'),
            @('cosmichighway', 'Cosmic Highway'),
            @('starlink', 'Starchart'),
            @('starchart', 'Starchart'),
            @('fruitpunch', 'Big Shots'),
            @('bigshots', 'Big Shots'),
            @('followtheline', 'Puzzle Path'),
            @('puzzlepath', 'Puzzle Path'),
            @('floorfall', 'Hex-A-Gone'),
            @('royalrumble', 'Royal Fumble'),
            @('bluejay', 'Bean Hill Zone'),
            @('fruitbowl', 'Sum Fruit'),
            @('matchfall', 'Perfect Match'),
            @('ballhogs', 'Hoarders'),
            @('chickenchase', 'Pegwin Pursuit'),
            @('territorycontrol', 'Power Trip'),
            @('powertrip', 'Power Trip'),
            @('conveyorarena', 'Team Tail Tag'),
            @('tiptoefinale', 'Tip Toe Finale'),
            @('bouncytravel', 'Bouncy Travel'),
            @('bubblegumroll', 'Bubble Gum Roll'),
            @('bubblegumbrew', 'Bubblegum Brew'),
            @('bubblingbrook', 'Bubbling Brook'),
            @('zerogzone', 'Zero-G Zone'),
            @('theswirlygig', 'The Swirlygig'),
            @('ineggout', 'In-Egg-Out'),
            @('blunderboat', 'Blunder Boat'),
            @('blunderblocks', 'Blunder Blocks'),
            @('boxparty', 'Box Party'),
            @('castlesiege', 'Castle Siege'),
            @('chickengulch', 'Chicken Gulch'),
            @('circleoslime', 'Circle o'' Slime'),
            @('clumsycarnival', 'Clumsy Carnival'),
            @('clumsycaverns', 'Clumsy Caverns'),
            @('clumsycrusade', 'Clumsy Crusade'),
            @('cylinderstumble', 'Cylinder Stumble'),
            @('dodgedivesurvive', 'Dodge Dive Survive'),
            @('dragondashers', 'Dragon Dashers'),
            @('goldrush', 'Gold Rush'),
            @('gooproperodeo', 'Gooprope Rodeo'),
            @('hightide', 'High Tide'),
            @('magnetmayhem', 'Magnet Mayhem'),
            @('mindthegap', 'Mind The Gap'),
            @('pierpressure', 'Pier Pressure'),
            @('pineclimb', 'Pine Climb'),
            @('reboundrun', 'Rebound Run'),
            @('rollerderby', 'Roller Derby'),
            @('rooftoprush', 'Rooftop Rush'),
            @('rotateandeliminate', 'Rotate & Eliminate'),
            @('rotateeliminate', 'Rotate & Eliminate'),
            @('seasidesprint', 'Seaside Sprint'),
            @('shapeup', 'Shape Up'),
            @('slidensmash', 'Slide N'' Smash'),
            @('slimeballshowdown', 'Slimeball Showdown'),
            @('slimecycle', 'Slime Cycle'),
            @('slimesaloon', 'Slime Saloon'),
            @('slippyslopes', 'Slippy Slopes'),
            @('sortitout', 'Sort It Out'),
            @('spacebouncers', 'Space Bouncers'),
            @('spookyslingers', 'Spooky Slingers'),
            @('teatime', 'Tea Time'),
            @('thehopadrome', 'The Hop-a-Drome'),
            @('topofthetrash', 'Top of the Trash'),
            @('treasuretrove', 'Treasure Trove'),
            @('trickortrapeze', 'Trick or Trapeze'),
            @('wipeoutwaves', 'Wipeout Waves'),
            @('fansiegerotation', 'FAN-SIEGE ROTATION'),
            @('hexaspectre', 'Hex-a-spectre'),
            @('invasionofthebeansnatchers', 'Invasion of the Bean Snatchers'),
            @('floatboatheroes', 'Floatboat Heroes'),
            @('breakingblastball', 'Breaking Blast Ball'),
            @('trampillastramposas', 'Trampillas Tramposas'),
            @('rollinruins', "Rollin' Ruins"),
            @('gardenpardon', 'Garden Pardon'),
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
            @('gauntlet09', 'Track Attack'),
            @('gauntlet10', 'Space Race'),
            @('blunderblocks', 'Blunder Blocks'),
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
        foreach ($pair in @($known | Sort-Object { $_[0].Length } -Descending)) {
            if ($raw.Contains($pair[0])) { return $pair[1] }
        }
    }
    $name = $RoundId
    if ([string]::IsNullOrWhiteSpace($name)) { $name = $SceneName }
    if ([string]::IsNullOrWhiteSpace($name)) { return $null }
    $name = $name -replace '^FallGuy_', ''
    $name = $name -replace '^(round|knockout|ranked|squads|squad|duos|duo|team)_', ''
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

function Get-FallGuysShareCodeName {
    param([string]$Code)
    if (-not $Code) { return $null }
    $normalized = ($Code.ToUpperInvariant() -replace '[^0-9A-Z]', '')
    if ($normalized -notmatch '^[0-9]{12}$') { return $null }
    $names = @{
        '815720064895' = 'Blunder Boat'
        '854152530290' = 'Circle o'' Slime'
        '966383559205' = 'Magnet Mayhem'
        '108002621923' = 'Mind The Gap'
        '100754958724' = 'Box Party'
        '065607412282' = 'Chicken Gulch'
        '384839632097' = 'Clumsy Carnival'
        '805865424380' = 'Bubblegum Brew'
        '324744332280' = 'Clumsy Caverns'
        '244781300769' = 'Gold Rush'
        '361347979449' = 'Gooprope Rodeo'
        '057537713041' = 'Castle Siege'
        '995334021607' = 'Dragon Dashers'
        '396981923044' = 'Bubbling Brook'
        '417355722924' = 'Clumsy Crusade'
        '413020568814' = 'Dodge Dive Survive'
        '563338209483' = 'Blunder Blocks'
        '734126339896' = 'Cylinder Stumble'
        '546075370756' = 'Pier Pressure'
        '329097920888' = 'High Tide'
        '736963275989' = 'Rotate & Eliminate'
        '961703926848' = 'Slime Cycle'
        '654318178151' = 'Space Bouncers'
        '856551696669' = 'Tea Time'
        '287526750032' = 'Shape Up'
        '658129802261' = 'Slide N'' Smash'
        '957613667102' = 'Sort It Out'
        '725267877802' = 'Top of the Trash'
        '073116389053' = 'Trick or Trapeze'
        '720889289739' = 'Spooky Slingers'
        '526298258649' = 'Roller Derby'
        '057956794945' = 'Slime Saloon'
        '329867264118' = 'Slimeball Showdown'
        '027589670239' = 'Slippy Slopes'
        '242620771977' = 'The Hop-a-Drome'
        '524179783592' = 'Treasure Trove'
        '571323088529' = 'Pine Climb'
        '862234991900' = 'Rebound Run'
        '819380866716' = 'Rooftop Rush'
        '436125998293' = 'Seaside Sprint'
        '413195120855' = 'Rollin'' Ruins'
        '103763786667' = 'Eduardo Escapades'
        '897137554404' = 'NAUTICAL SHAMBLE'
        '055623361236' = 'WEBBED HEIGHTS'
        '651183343856' = 'Fall Royale'
        '485110754536' = 'Winter Games'
        '278901416815' = 'BLASTGON'
        '335963767570' = 'Hex-a-spectre'
        '779241995269' = 'Breaking Blast Ball'
        '145982674305' = 'FAN-SIEGE ROTATION'
        '877361766758' = 'Trampillas Tramposas'
        '495928875234' = 'Floatboat Heroes'
        '300851347218' = 'Wipeout Waves'
        '425032891615' = 'Invasion of the Bean Snatchers'
        '539942029792' = 'Bouncy Travel'
        '390410454784' = 'The Swirlygig'
        '810518350724' = 'Bubble Gum Roll'
        '462238645825' = 'Zero-G Zone'
        '813725953209' = 'In-Egg-Out'
        '507462681076' = 'Lake in the mountains'
        '000133989703' = 'Speed attack'
        '046415415306' = 'MEOW-FO ROYALE'
        '618928623683' = 'Space Fall'
        '890092533418' = 'Classico'
        '911720384168' = 'Dual Climb'
        '629667088109' = 'Extra-Beanestial'
        '617771142813' = 'Heat ''n'' Balance'
        '975220190960' = 'Lava on the Rhino!'
        '281945032969' = 'OBSIDIAN PEAK'
        '542567565615' = 'THE JUKEBOX'
        '970082493134' = 'VIRTUAL VISTA'
    }
    if ($names.ContainsKey($normalized)) { return $names[$normalized] }
    return $null
}

function Get-FallGuysSceneToken {
    param([string]$Line)
    $markers = @('Game level to load: ', 'Loading game level scene ', 'LoadGameLevelSceneASync COMPLETE for scene ')
    foreach ($marker in $markers) {
        $idx = $Line.IndexOf($marker)
        if ($idx -lt 0) { continue }
        $rest = $Line.Substring($idx + $marker.Length).Trim()
        if (-not $rest) { continue }
        $m = [regex]::Match($rest, '^([^\s,]+)')
        if ($m.Success) {
            $token = $m.Groups[1].Value.Trim()
            if ($token) { return $token }
        }
    }
    return ''
}

function Test-FallGuysFinalRound {
    param([string]$RoundId, [string]$MapName)
    if ($RoundId -and $RoundId -match '(?i)(^|_)(final|fn)($|_)') { return $true }
    if ($MapName) {
        $finals = @(
            'Blast Ball', 'Blunder Blocks', 'Breaking Blast Ball', 'Castle Siege',
            'Circle o'' Slime', 'Dodge Dive Survive',
            'Fall Mountain', 'Floatboat Heroes', 'Gooprope Rodeo', 'Hex-A-Gone',
            'Hex-A-Ring', 'Hex-A-Terrestrial', 'Hex-a-spectre', 'Invasion of the Bean Snatchers',
            'Jump Showdown', 'Kraken Slam', 'Lost Temple', 'Pier Pressure', 'Pine Climb',
            'Roller Derby', 'Rollin'' Ruins', 'Roll Off', 'Rotate & Eliminate', 'Royal Fumble',
            'Slimeball Showdown', 'The Hop-a-Drome', 'Thin Ice', 'Tip Toe Finale',
            'Trampillas Tramposas', 'Trick or Trapeze'
        )
        if ($finals -contains $MapName) { return $true }
    }
    return $false
}

function Start-FallGuysRound {
    param($S, [string]$RoundId, [string]$SceneName, [bool]$FromScene)
    Reset-FallGuysRound $S
    $S.roundNumber = [int]$S.roundNumber + 1
    $S.roundId = $RoundId
    $S.sceneName = $SceneName
    $S.sceneRoundStarted = $FromScene
    $S.map = Get-FallGuysMapName -RoundId $RoundId -SceneName $SceneName
    $shareName = Get-FallGuysShareCodeName -Code $S.shareCode
    if ($shareName) { $S.map = $shareName }
    $S.showCompleted = $false
    if (Test-FallGuysFinalRound -RoundId $RoundId -MapName $S.map) {
        $S.final = $true
    }
}

function New-FallGuysState {
    return @{
        phase = 'lobby'
        roundId = ''
        map = $null
        roundNumber = 0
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
        roundEnded = $false
        sceneName = ''
        sceneRoundStarted = $false
        roundPendingLoad = $false
        hadOptions = $false
        shareCode = ''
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
    $S.roundEnded = $false
    $S.sceneName = ''
    $S.sceneRoundStarted = $false
    $S.roundPendingLoad = $false
    $S.hadOptions = $false
}

function Reset-FallGuysShow($S) {
    Reset-FallGuysRound $S
    $S.roundNumber = 0
    $S.shareCode = ''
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
$lastPostedBody = ''
$lastPostedAt = [datetime]::MinValue
$nextPostAt = [datetime]::MinValue

$logPath = $null
$logFileKey = ''
$logOffset = [long]0
$tailBytes = [long](8 * 1024 * 1024)
$St = New-FallGuysState

while ($true) {
    $playing = $false
    try {
        $processes = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like '*FallGuys*' })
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
                                                'StatePrivateLobby' {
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
                                                    if ($St.phase -eq 'matchmaking' -or $statePrev -eq 'StatePrivateLobby' -or -not $St.phase) { $St.phase = 'joining' }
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
                                                    $St.roundEnded = $true
                                                    $St.shareCode = ''
                                                    if (-not $St.finishedMap) { $St.finishedMap = $St.map }
                                                    if (-not $St.finishedLocalResult) { $St.finishedLocalResult = $St.localResult }
                                                }
                                                'StateVictoryScreen' {
                                                    $St.phase = 'results'
                                                    $St.roundEnded = $true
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
                                        } elseif ($line.Contains('roundID=') -and ($line.Contains('qualificationPercentage=') -or $line.Contains('durationInSeconds='))) {
                                            $roundIdMatch = [regex]::Match($line, 'roundID=([^\s,]+)')
                                            if ($roundIdMatch.Success) {
                                                $rid = $roundIdMatch.Groups[1].Value
                                                if ($rid -and $rid -ne 'Default') {
                                                    $startedFromOptions = $false
                                                    if ($St.roundId -ne $rid) {
                                                        $ridMap = Get-FallGuysMapName -RoundId $rid -SceneName ''
                                                        if ($St.sceneRoundStarted -and -not $St.roundId -and $ridMap -and $St.map -and $ridMap -eq $St.map) {
                                                            $St.roundId = $rid
                                                            $St.sceneRoundStarted = $false
                                                        } else {
                                                            Start-FallGuysRound $St -RoundId $rid -SceneName '' -FromScene $false
                                                            $startedFromOptions = $true
                                                        }
                                                    }
                                                    if ($startedFromOptions) { $St.roundPendingLoad = $true }
                                                    $St.hadOptions = $true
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
                                                        if ($n -gt $St.roundNumber) { $St.roundNumber = $n }
                                                    }
                                                }
                                            }
                                        } elseif ($line.Contains('[RoundLoader] Load UGC via share code: ')) {
                                            $shareMatch = [regex]::Match($line, 'Load UGC via share code:\s*([0-9]{4}-[0-9]{4}-[0-9]{4})')
                                            if ($shareMatch.Success) {
                                                $St.shareCode = $shareMatch.Groups[1].Value.Trim().ToUpperInvariant()
                                                $shareName = Get-FallGuysShareCodeName -Code $St.shareCode
                                                if ($shareName) { $St.map = $shareName }
                                            }
                                        } elseif ($line.Contains('Loading game level scene ') -or
                                                  $line.Contains('Game level to load: ') -or
                                                  $line.Contains('LoadGameLevelSceneASync COMPLETE for scene ')) {
                                            $scene = Get-FallGuysSceneToken -Line $line
                                            if ($scene) {
                                                $sceneMap = Get-FallGuysMapName -RoundId '' -SceneName $scene
                                                $newSceneRound = $false
                                                if (-not $St.roundPendingLoad -and ($St.roundEnded -or $St.phase -eq 'picking' -or $St.phase -eq 'leaderboard' -or $St.phase -eq 'results')) {
                                                    $newSceneRound = $true
                                                } elseif (-not $St.roundId -and -not $St.sceneRoundStarted -and (-not $St.map -or $St.phase -eq 'preparing')) {
                                                    $newSceneRound = $true
                                                }
                                                if ($newSceneRound) {
                                                    Start-FallGuysRound $St -RoundId '' -SceneName $scene -FromScene $true
                                                    $St.roundPendingLoad = $false
                                                    $St.phase = 'preparing'
                                                } else {
                                                    if (-not $St.sceneName) { $St.sceneName = $scene }
                                                    if (-not $St.map -and $sceneMap) { $St.map = $sceneMap }
                                                }
                                            }
                                        } elseif ($line.Contains('Finished loading game level')) {
                                            $rid = ''
                                            $marker = 'assumed to be '
                                            $idx = $line.IndexOf($marker)
                                            if ($idx -ge 0) {
                                                $rest = $line.Substring($idx + $marker.Length)
                                                $end = $rest.IndexOf('.')
                                                if ($end -ge 0) { $rest = $rest.Substring(0, $end) }
                                                $rid = $rest.Trim()
                                            }
                                            $ridMap = Get-FallGuysMapName -RoundId $rid -SceneName $St.sceneName
                                            if ($St.sceneRoundStarted -and -not $St.roundId) {
                                                if ($rid) { $St.roundId = $rid }
                                                if ($ridMap) { $St.map = $ridMap }
                                                $St.sceneRoundStarted = $false
                                                if (-not $St.hadOptions -and (Test-FallGuysFinalRound -RoundId $St.roundId -MapName $St.map)) { $St.final = $true }
                                            } else {
                                                $isNewRound = (-not $St.roundId) -or ($rid -and $rid -ne $St.roundId) -or ($St.roundEnded -and -not $St.roundPendingLoad)
                                                if ($isNewRound) {
                                                    Start-FallGuysRound $St -RoundId $rid -SceneName $St.sceneName -FromScene $false
                                                } else {
                                                    if ($rid) { $St.roundId = $rid }
                                                    if ($ridMap) { $St.map = $ridMap }
                                                    if (-not $St.hadOptions -and (Test-FallGuysFinalRound -RoundId $St.roundId -MapName $St.map)) { $St.final = $true }
                                                }
                                            }
                                            $shareName = Get-FallGuysShareCodeName -Code $St.shareCode
                                            if ($shareName) {
                                                $St.map = $shareName
                                                if (-not $St.hadOptions -and (Test-FallGuysFinalRound -RoundId $St.roundId -MapName $St.map)) { $St.final = $true }
                                            }
                                            $St.phase = 'preparing'
                                            $St.prepared = $true
                                            $St.roundEnded = $false
                                            $St.roundPendingLoad = $false
                                            $St.shareCode = ''
                                            $St.finishedMap = $null
                                            $St.finishedLocalResult = ''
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
                                                $St.roundEnded = $true
                                                $St.shareCode = ''
                                                if (-not $St.finishedMap) { $St.finishedMap = $St.map }
                                                if (-not $St.finishedLocalResult) { $St.finishedLocalResult = $St.localResult }
                                                $St.roundStartedAt = $null
                                            }
                                        } elseif ($line.Contains('[GameSession] Changing state from GameOver to Results')) {
                                            if ($St.phase -ne 'results' -and $St.phase -ne 'picking') {
                                                $St.phase = 'leaderboard'
                                                $St.roundEnded = $true
                                            }
                                        } elseif ($line.Contains('[StateQualificationScreen] Reloading for next round')) {
                                            $St.roundEnded = $true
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
                if ($St.roundNumber -gt 0) { $payload['round'] = $St.roundNumber }
            }
            'playing' {
                if ($St.map) { $payload['map'] = $St.map }
                if ($St.final) { $payload['final'] = $true }
                if ($St.roundNumber -gt 0) { $payload['round'] = $St.roundNumber }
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
                } elseif ($players -gt 0) {
                    $pct = $St.qualifyPct
                    if ($St.teamMode -and $St.teamMode -ne 'Solo' -and $St.squadsPct -ge 0) {
                        $pct = $St.squadsPct
                    }
                    if ($pct -gt 0) {
                        $target = [int][Math]::Floor(($players * $pct) / 100)
                    } elseif (-not $St.hadOptions) {
                        $pct = 60
                        if ($St.roundNumber -le 1) { $pct = 70 }
                        $target = [int][Math]::Ceiling(($players * $pct) / 100)
                    }
                    if ($target -gt $players) { $target = $players }
                    if ($target -lt 0) { $target = 0 }
                }
                if ($target -gt 0) { $payload['qualify'] = $target }
                if ($St.roundId) { $payload['roundId'] = $St.roundId }
                if ($St.duration -gt 0) { $payload['duration'] = $St.duration }
                if ($St.roundStartedAt) {
                    $elapsed = [int][Math]::Floor(((Get-Date) - $St.roundStartedAt).TotalSeconds)
                    if ($elapsed -lt 0) { $elapsed = 0 }
                    $payload['elapsed'] = $elapsed
                }
                if ($St.localResult) { $payload['localResult'] = $St.localResult }
            }
            'leaderboard' {
                if ($St.finishedMap) { $payload['map'] = $St.finishedMap }
                elseif ($St.map) { $payload['map'] = $St.map }
                if ($St.finishedLocalResult) { $payload['localResult'] = $St.finishedLocalResult }
                elseif ($St.localResult) { $payload['localResult'] = $St.localResult }
                if ($St.final) { $payload['final'] = $true }
                if ($St.roundNumber -gt 0) { $payload['round'] = $St.roundNumber }
            }
            'picking' {
                if ($St.roundNumber -gt 0) {
                    $nextRound = $St.roundNumber + 1
                    if ($St.roundPendingLoad) { $nextRound = $St.roundNumber }
                    $payload['round'] = $nextRound
                }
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
    $now = Get-Date
    $bodyChanged = $body -ne $lastPostedBody
    $heartbeatDue = ($now - $lastPostedAt).TotalSeconds -ge 5
    $postDue = ($first -or $bodyChanged -or $heartbeatDue) -and ($now -ge $nextPostAt)
    if ($postDue) {
        $post = Send-BridgeStatus -Url "$apiBase/v1/pc/presence" -Body $body -HasCurl $hasCurl
        if ($post.Ok) {
            $lastError = ''
            $lastPostedBody = $body
            $lastPostedAt = Get-Date
            $nextPostAt = [datetime]::MinValue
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
            $nextPostAt = $now.AddSeconds(2)
            $message = "Cannot reach Uno API ($($post.Error)). Retrying..."
            if ($lastError -ne $message) {
                Write-Host (Get-Date -Format 'HH:mm:ss') $message
                $lastError = $message
            }
        }
    }

    Start-Sleep -Milliseconds 500
}
