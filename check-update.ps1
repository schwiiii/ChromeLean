<#
    check-update.ps1

    Compares your installed Chrome against Google's published stable release.
    Does NOT need admin, does NOT install anything, does NOT leave a process
    behind -- it makes one HTTPS request and exits.

    This is the thing standing in for the updater you removed. Run it
    occasionally, or wire it into your Chrome shortcut (see README).

    Exit codes:  0 = up to date   10 = behind   1 = couldn't determine
#>

[CmdletBinding()]
param(
    # Skip the "you are behind" prompt and just report.
    [switch] $Quiet
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$ScriptDir\config.ps1"

$ChromePath = Join-Path $ChromeLeanConfig.InstallPath 'chrome.exe'
$ApiUrl = 'https://versionhistory.googleapis.com/v1/chrome/platforms/win64/channels/stable/versions?order_by=version%20desc'

# --- Local version --------------------------------------------------------

if (-not (Test-Path $ChromePath)) {
    Write-Host "Chrome not found at $ChromePath" -ForegroundColor Red
    exit 1
}
$localRaw = (Get-Item $ChromePath).VersionInfo.ProductVersion
$local = [version]$localRaw

# --- Latest published version --------------------------------------------

try {
    $resp = Invoke-RestMethod -Uri $ApiUrl -TimeoutSec 20 -UseBasicParsing
} catch {
    Write-Host "Could not reach Google's version history API: $_" -ForegroundColor Red
    Write-Host "Local version is $localRaw" -ForegroundColor Yellow
    exit 1
}

# Fail loudly on a schema change rather than silently reporting "up to date".
if (-not $resp.PSObject.Properties.Name.Contains('versions') -or -not $resp.versions) {
    Write-Host 'API responded but contained no "versions" array -- schema may have changed.' -ForegroundColor Red
    Write-Host "Check manually: https://chromereleases.googleblog.com/" -ForegroundColor Yellow
    exit 1
}

$latestRaw = $resp.versions[0].version
try { $latest = [version]$latestRaw } catch {
    Write-Host "API returned an unparseable version string: '$latestRaw'" -ForegroundColor Red
    exit 1
}

# --- Compare -------------------------------------------------------------

Write-Host ''
Write-Host ('  installed : {0}' -f $localRaw)
Write-Host ('  latest    : {0}' -f $latestRaw)
Write-Host ''

if ($local -ge $latest) {
    Write-Host 'Up to date.' -ForegroundColor Green
    exit 0
}

Write-Host 'BEHIND. Chrome ships fixes for actively-exploited bugs; do not sit on this.' -ForegroundColor Red
Write-Host 'Run update.ps1 from an elevated PowerShell to update in place.' -ForegroundColor Yellow
Write-Host ''

if (-not $Quiet) {
    Write-Host 'Release notes: https://chromereleases.googleblog.com/' -ForegroundColor DarkGray
}
exit 10
