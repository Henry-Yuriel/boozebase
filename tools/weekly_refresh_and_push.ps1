# weekly_refresh_and_push.ps1 - Local Korean-IP weekly price/stock refresh + automatic git push to trigger GitHub Actions Netlify deploy
# Registered in Windows Task Scheduler (BoozeBase_WeeklyPriceRefresh) for every Monday 09:00 KST with StartWhenAvailable.
param(
    [int]$TargetCount = 5000
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$logFile = Join-Path $root "weekly_refresh.log"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-RefreshLog([string]$msg) {
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$ts] $msg`r`n"
    [System.IO.File]::AppendAllText($logFile, $line, $utf8NoBom)
    Write-Host $line.TrimEnd()
}

try {
    Set-Location -LiteralPath $root
    Write-RefreshLog "=== Starting weekly Booze Base price & stock refresh (TargetCount=$TargetCount) ==="

    & git -C $root pull --rebase --autostash origin main 2>&1 | Out-String | ForEach-Object { if ($_.Trim()) { Write-RefreshLog $_.Trim() } }

    $refreshScript = Join-Path $PSScriptRoot "refresh_prices.ps1"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $refreshScript -TargetCount $TargetCount -SkipBuild 2>&1 | Out-String | ForEach-Object { if ($_.Trim()) { Write-RefreshLog $_.Trim() } }
    if ($LASTEXITCODE -ne 0) {
        throw "refresh_prices.ps1 exited with code $LASTEXITCODE"
    }

    & git -C $root add liquor_data.json ASSET_SOURCES.md assets/images
    $staged = & git -C $root status --porcelain -- liquor_data.json ASSET_SOURCES.md assets/images
    if ($staged) {
        $today = Get-Date -Format "yyyy-MM-dd"
        & git -C $root commit -m "chore: weekly liquor price & stock refresh ($today)" 2>&1 | Out-String | ForEach-Object { if ($_.Trim()) { Write-RefreshLog $_.Trim() } }
        & git -C $root push origin main 2>&1 | Out-String | ForEach-Object { if ($_.Trim()) { Write-RefreshLog $_.Trim() } }
        Write-RefreshLog "=== Pushed updated catalog to origin/main (GitHub Actions will build & deploy to Netlify) ==="
    } else {
        Write-RefreshLog "=== No price or stock changes detected; nothing to commit ==="
    }
} catch {
    Write-RefreshLog ("ERROR: " + $_.Exception.Message)
    exit 1
}
