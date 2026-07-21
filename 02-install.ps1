#Requires -RunAsAdministrator
<#
    02-install.ps1

    Installs Chrome from Google's enterprise MSI, to its normal location.
    We relocate it afterwards in 04-relocate.ps1 -- installing normally first
    is what gets us proper file associations, protocol handlers and
    default-browser registration, which a hand-extracted copy would not have.

    Chocolatey was the original source here and was dropped: its pinned SHA256
    goes stale whenever Google rolls the MSI, and the package metadata can run
    ahead of what the URL actually serves. See lib-chrome.ps1 for the
    reasoning behind verifying the Authenticode signature instead.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$ScriptDir\lib-chrome.ps1"

$ChromeExe = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"

if (Test-Path $ChromeExe) {
    $v = (Get-Item $ChromeExe).VersionInfo.ProductVersion
    Write-Host "Chrome already present ($v) at $ChromeExe -- skipping install." -ForegroundColor Yellow
    return
}

# --- Obtain a verified installer -----------------------------------------

$msi = Get-VerifiedChromeMsi

# --- Install --------------------------------------------------------------

$msiLog = Join-Path $env:TEMP 'chrome-lean-msi.log'
Write-Host "`nInstalling silently (msiexec)..." -ForegroundColor Cyan
Write-Host "  msi log: $msiLog" -ForegroundColor DarkGray

$proc = Start-Process msiexec.exe -Wait -PassThru -ArgumentList @(
    '/i', "`"$msi`""
    '/qn'
    '/norestart'
    '/l*v', "`"$msiLog`""
)

# 0 = ok, 3010 = success but reboot advised, 1641 = reboot initiated
if ($proc.ExitCode -notin 0, 1641, 3010) {
    throw "msiexec failed with exit code $($proc.ExitCode). See $msiLog"
}
if ($proc.ExitCode -in 1641, 3010) {
    Write-Host "  msiexec reports a reboot is advised (exit $($proc.ExitCode))" -ForegroundColor Yellow
}

# Chrome sometimes launches itself post-install. Shut it down so the
# relocation step isn't fighting a running process.
Start-Sleep -Seconds 2
Get-Process chrome -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

if (-not (Test-Path $ChromeExe)) {
    throw "Install reported success but $ChromeExe is missing. Stop and investigate before relocating."
}

$ver = (Get-Item $ChromeExe).VersionInfo.ProductVersion
Write-Host "`nInstalled Chrome $ver" -ForegroundColor Green
