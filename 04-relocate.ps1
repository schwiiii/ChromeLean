#Requires -RunAsAdministrator
<#
    04-relocate.ps1

    Moves Chrome's Application folder to the path configured in config.ps1
    and leaves an NTFS directory junction behind at the original location.

    Why a junction instead of rewriting the registry: Chrome's install path is
    baked into dozens of registry values (App Paths, StartMenuInternet, the
    ProgID open/shell verbs, protocol handlers). Rewriting them all is
    error-prone; redirecting one directory is not.

    This is only safe BECAUSE 03-strip-updater.ps1 already ran. With the
    updater alive, it periodically writes to the original path and gets
    confused by the redirect.

    Because the junction is transparent, future Chrome installers write
    straight through it to the relocated directory. update.ps1 relies on this.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$ScriptDir\config.ps1"

$Source = "$env:ProgramFiles\Google\Chrome\Application"
$Target = $ChromeLeanConfig.InstallPath

# --- Preconditions --------------------------------------------------------

if (-not (Test-Path $Source)) {
    throw "Nothing at $Source -- run 02-install.ps1 first."
}

# Already a junction? Then we've run before; nothing to do.
$srcItem = Get-Item $Source -Force
if ($srcItem.LinkType -eq 'Junction') {
    Write-Host "$Source is already a junction -> $($srcItem.Target)" -ForegroundColor Yellow
    return
}

# Junctions cannot span to network/removable volumes.
$targetDrive = Split-Path -Qualifier $Target
$vol = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$targetDrive'" -ErrorAction SilentlyContinue
if (-not $vol) { throw "Drive $targetDrive not found (target: $Target)." }
if ($vol.DriveType -ne 3) {
    throw "$targetDrive is DriveType $($vol.DriveType); a junction target must be a local disk (3)."
}

if (Test-Path $Target) {
    $existing = Get-ChildItem $Target -Force -ErrorAction SilentlyContinue
    if ($existing) {
        throw "$Target already exists and is not empty. Move it aside first."
    }
    Remove-Item $Target -Force
}

# --- Make sure nothing is holding the files -------------------------------

$running = Get-Process chrome -ErrorAction SilentlyContinue
if ($running) {
    Write-Host "Stopping $($running.Count) chrome process(es)..." -ForegroundColor Yellow
    $running | Stop-Process -Force
    Start-Sleep -Seconds 2
}

# --- Move -----------------------------------------------------------------

$sizeMB = [math]::Round(((Get-ChildItem $Source -Recurse -Force -ErrorAction SilentlyContinue |
            Measure-Object -Property Length -Sum).Sum / 1MB), 1)
Write-Host "Moving $sizeMB MB: $Source -> $Target" -ForegroundColor Cyan

New-Item -ItemType Directory -Path (Split-Path $Target -Parent) -Force | Out-Null
Move-Item -Path $Source -Destination $Target -Force

if (-not (Test-Path "$Target\chrome.exe")) {
    throw "Move finished but $Target\chrome.exe is missing. Do not create the junction; investigate."
}

# --- Junction -------------------------------------------------------------

New-Item -ItemType Junction -Path $Source -Target $Target | Out-Null

$check = Get-Item $Source -Force
if ($check.LinkType -ne 'Junction') {
    throw "Junction creation did not take at $Source."
}

# Prove the redirect actually resolves.
if (-not (Test-Path "$Source\chrome.exe")) {
    throw "Junction exists but $Source\chrome.exe does not resolve."
}

$ver = (Get-Item "$Target\chrome.exe").VersionInfo.ProductVersion
Write-Host "`nChrome $ver now lives at $Target" -ForegroundColor Green
Write-Host "  $Source -> junction -> $Target" -ForegroundColor Green
