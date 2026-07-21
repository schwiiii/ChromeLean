#Requires -RunAsAdministrator
<#
    99-undo.ps1

    Reverses the policy side of this setup and puts Chrome back on C:, so a
    normal Chrome install (with working auto-update) can take over.

    What it does NOT do: reinstall the updater. After running this, reinstall
    Chrome normally -- the installer brings its own updater back.

    Use -PoliciesOnly to just drop the policy keys and leave the relocation
    alone.
#>

[CmdletBinding()]
param(
    [switch] $PoliciesOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$ScriptDir\config.ps1"

$Target   = $ChromeLeanConfig.InstallPath
$Junction = "$env:ProgramFiles\Google\Chrome\Application"

# --- Policies -------------------------------------------------------------

Write-Host "`n=== Removing policy keys ===" -ForegroundColor Cyan
foreach ($k in 'HKLM:\SOFTWARE\Policies\Google\Chrome', 'HKLM:\SOFTWARE\Policies\Google\Update') {
    if (Test-Path $k) {
        Remove-Item -Path $k -Recurse -Force
        Write-Host "  removed $k" -ForegroundColor Green
    } else {
        Write-Host "  $k (already absent)" -ForegroundColor DarkGray
    }
}

# --- Elevation service back to manual ------------------------------------

$elev = Get-Service -Name 'GoogleChromeElevationService' -ErrorAction SilentlyContinue
if ($elev) {
    Set-Service -Name $elev.Name -StartupType Manual
    Write-Host '  GoogleChromeElevationService -> Manual' -ForegroundColor Green
}

if ($PoliciesOnly) {
    Write-Host "`nPolicies reverted. Relocation left in place." -ForegroundColor Green
    return
}

# --- Un-relocate ----------------------------------------------------------

Write-Host "`n=== Moving Chrome back to C: ===" -ForegroundColor Cyan

$link = Get-Item $Junction -Force -ErrorAction SilentlyContinue
if (-not $link -or $link.LinkType -ne 'Junction') {
    Write-Host '  No junction found -- nothing to undo.' -ForegroundColor Yellow
    return
}

Get-Process chrome -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2

# Remove the junction itself. Remove-Item on a junction deletes the link,
# not the target -- but we use the .NET Directory.Delete to be unambiguous.
[System.IO.Directory]::Delete($Junction, $false)
Write-Host '  junction removed' -ForegroundColor Green

if (Test-Path $Target) {
    Move-Item -Path $Target -Destination $Junction -Force
    Write-Host "  moved $Target -> $Junction" -ForegroundColor Green
}

Write-Host "`nReverted. Now reinstall Chrome normally to restore auto-update:" -ForegroundColor Green
Write-Host '  choco upgrade googlechrome -y --force' -ForegroundColor White
Write-Host ''
