#Requires -RunAsAdministrator
<#
    update.ps1

    Manual Chrome update. Run from an elevated PowerShell whenever
    check-update.ps1 says you're behind.

    How it works: the junction at "Program Files\Google\Chrome\Application"
    points at the configured install path, so the installer writes straight
    through to it without knowing anything about the relocation. Then we strip the updater
    again, because every install puts it back.

    Your profile lives in %LOCALAPPDATA%\Google\Chrome\User Data and is never
    touched by this -- tabs, extensions and settings survive.

    NOTE: this pulls Google's *enterprise* MSI, which runs behind the consumer
    stable channel (often by a full major version). If it reports "already at
    the newest enterprise build" while check-update.ps1 still says you're
    behind, that gap is the enterprise channel lagging, not a failure.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$ScriptDir\config.ps1"
. "$ScriptDir\lib-chrome.ps1"

$Target   = $ChromeLeanConfig.InstallPath
$Junction = "$env:ProgramFiles\Google\Chrome\Application"

# --- Sanity: is the junction still intact? --------------------------------

if (-not (Test-Path $Target)) { throw "$Target not found -- has Chrome been moved?" }

$link = Get-Item $Junction -Force -ErrorAction SilentlyContinue
if (-not $link -or $link.LinkType -ne 'Junction') {
    throw "Expected a junction at $Junction. Without it the installer will write to C:. Re-run 04-relocate.ps1."
}

$before = (Get-Item "$Target\chrome.exe").VersionInfo.ProductVersion
Write-Host "Current: $before" -ForegroundColor Cyan

# --- Fetch a verified installer BEFORE closing the browser ----------------
# Force a fresh download: a cached MSI is by definition the one you already
# installed, so reusing it would be a no-op.

$msi = Get-VerifiedChromeMsi -ForceDownload
$available = Get-MsiProductVersion -Path $msi

if ($available -and ([version]$available -le [version]$before)) {
    Write-Host "`nEnterprise MSI is at $available; you already have $before. Nothing to do." -ForegroundColor Yellow
    Write-Host 'The enterprise channel lags consumer stable -- check back later.' -ForegroundColor DarkGray
    return
}

Write-Host "`nUpdating $before -> $available" -ForegroundColor Cyan

# --- Close Chrome ---------------------------------------------------------

$running = Get-Process chrome -ErrorAction SilentlyContinue
if ($running) {
    Write-Host "Closing $($running.Count) chrome process(es)..." -ForegroundColor Yellow
    $running | Stop-Process -Force
    Start-Sleep -Seconds 2
}

# --- Install over the top -------------------------------------------------

$msiLog = Join-Path $env:TEMP 'chrome-lean-msi-update.log'
$proc = Start-Process msiexec.exe -Wait -PassThru -ArgumentList @(
    '/i', "`"$msi`""
    '/qn'
    '/norestart'
    '/l*v', "`"$msiLog`""
)
if ($proc.ExitCode -notin 0, 1641, 3010) {
    throw "msiexec failed with exit code $($proc.ExitCode). See $msiLog"
}

Start-Sleep -Seconds 2
Get-Process chrome -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

# --- Confirm it landed on A: ---------------------------------------------

$link = Get-Item $Junction -Force -ErrorAction SilentlyContinue
if (-not $link -or $link.LinkType -ne 'Junction') {
    Write-Host 'WARNING: the junction is gone -- the installer may have replaced it with a real folder.' -ForegroundColor Red
    Write-Host 'Check both paths before launching Chrome.' -ForegroundColor Red
}

$after = (Get-Item "$Target\chrome.exe").VersionInfo.ProductVersion
if ($after -eq $before) {
    Write-Host "Version unchanged ($after) -- the MSI did not take. Check $msiLog" -ForegroundColor Yellow
} else {
    Write-Host "Updated: $before -> $after" -ForegroundColor Green
}

# --- Re-strip: the installer always puts the updater back -----------------

Write-Host "`nRe-stripping updater..." -ForegroundColor Cyan
& "$ScriptDir\03-strip-updater.ps1"

Write-Host "`nDone. Run verify.ps1 to confirm nothing is left running." -ForegroundColor Green
