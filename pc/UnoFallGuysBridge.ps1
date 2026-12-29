$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$apiBase = 'https://uno-api-yymr.freemilk.app'
$configDir = Join-Path $env:LOCALAPPDATA 'Uno'
$configFile = Join-Path $configDir 'FallGuysBridgeCode.txt'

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

while ($true) {
    $playing = $false
    try {
        $processes = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like '*FallGuys*' -and $_.MainWindowHandle -ne 0 })
        $playing = $processes.Count -gt 0
    } catch {
        $playing = $false
    }

    $body = @{ code = $code; app = 'fallguys'; playing = $playing } | ConvertTo-Json -Compress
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
