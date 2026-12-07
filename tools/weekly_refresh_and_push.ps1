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

function Invoke-LoggedNative {
    param(
        [Parameter(Mandatory = $true)][string]$Exe,
        [Parameter(Mandatory = $true)][string[]]$ArgList,
        [Parameter(Mandatory = $true)][string]$StepName
    )
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $out = (& $Exe @ArgList 2>&1 | Out-String)
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEap
    }
    if ($out -and $out.Trim()) {
        foreach ($ln in ($out.Trim() -split "\r?\n")) {
            if ($ln.Trim()) { Write-RefreshLog $ln.Trim() }
        }
    }
    if ($code -ne 0) {
        throw "$StepName exited with code $code"
    }
}

try {
    Set-Location -LiteralPath $root
    Write-RefreshLog "=== Starting weekly Booze Base price & stock refresh (TargetCount=$TargetCount) ==="

    Invoke-LoggedNative -Exe "git" -ArgList @("-C", $root, "pull", "--rebase", "--autostash", "origin", "main") -StepName "git pull"

    $refreshScript = Join-Path $PSScriptRoot "refresh_prices.ps1"
    Invoke-LoggedNative -Exe "powershell.exe" -ArgList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $refreshScript, "-TargetCount", "$TargetCount", "-SkipBuild") -StepName "refresh_prices.ps1"

    Invoke-LoggedNative -Exe "git" -ArgList @("-C", $root, "add", "liquor_data.json", "ASSET_SOURCES.md", "assets/images") -StepName "git add"
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $staged = (& git -C $root status --porcelain -- liquor_data.json ASSET_SOURCES.md assets/images 2>&1 | Out-String).Trim()
        $statusCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEap
    }
    if ($statusCode -ne 0) {
        throw "git status exited with code $statusCode"
    }
    if ($staged) {
        $today = Get-Date -Format "yyyy-MM-dd"
        Invoke-LoggedNative -Exe "git" -ArgList @("-C", $root, "commit", "-m", "chore: weekly liquor price & stock refresh ($today)") -StepName "git commit"
        Invoke-LoggedNative -Exe "git" -ArgList @("-C", $root, "push", "origin", "main") -StepName "git push"
        Write-RefreshLog "=== Pushed updated catalog to origin/main (GitHub Actions will build & deploy to Netlify) ==="
    } else {
        Write-RefreshLog "=== No price or stock changes detected; nothing to commit ==="
    }
} catch {
    Write-RefreshLog ("ERROR: " + $_.Exception.Message)
    exit 1
}
