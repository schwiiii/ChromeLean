<#
    verify.ps1

    Proves the setup actually did what was claimed, rather than trusting that
    the policy keys mean what we think they mean.

    Run this with Chrome CLOSED. If it reports leftover chrome.exe processes,
    that is the real answer to "does it close completely" -- not the settings
    page.
#>

Set-StrictMode -Version Latest

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$ScriptDir\config.ps1"

$Target   = $ChromeLeanConfig.InstallPath
$Junction = "$env:ProgramFiles\Google\Chrome\Application"
$fail = 0

function Check {
    param([string]$Label, [bool]$Pass, [string]$Detail = '')
    $script:fail += if ($Pass) { 0 } else { 1 }
    $mark  = if ($Pass) { 'PASS' } else { 'FAIL' }
    $color = if ($Pass) { 'Green' } else { 'Red' }
    Write-Host ('  [{0}] {1}' -f $mark, $Label) -ForegroundColor $color
    if ($Detail) { Write-Host "         $Detail" -ForegroundColor DarkGray }
}

Write-Host "`n=== Location ===" -ForegroundColor Cyan
$onA = Test-Path "$Target\chrome.exe"
Check 'chrome.exe is at the configured install path' $onA $Target
if ($onA) {
    Write-Host ('         version {0}' -f (Get-Item "$Target\chrome.exe").VersionInfo.ProductVersion) -ForegroundColor DarkGray
}
$link = Get-Item $Junction -Force -ErrorAction SilentlyContinue
Check 'junction intact at Program Files' ($null -ne $link -and $link.LinkType -eq 'Junction') `
      $(if ($link) { "LinkType=$($link.LinkType)" } else { 'path missing' })

Write-Host "`n=== No leftover processes (run with Chrome closed) ===" -ForegroundColor Cyan
$procs = Get-Process -ErrorAction SilentlyContinue |
         Where-Object { $_.Name -match '^(chrome|GoogleUpdate|updater|elevation_service|software_reporter_tool)' }
Check 'no chrome/updater processes running' (-not $procs)
if ($procs) { $procs | Select-Object Name, Id, Path | Format-Table -AutoSize | Out-String | Write-Host }

Write-Host "`n=== No services ===" -ForegroundColor Cyan
$svcs = Get-Service -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^(gupdate|gupdatem|GoogleUpdaterService|GoogleUpdaterInternalService)' }
Check 'no Google updater services registered' (-not $svcs)
if ($svcs) { $svcs | Select-Object Name, Status, StartType | Format-Table -AutoSize | Out-String | Write-Host }

$elev = Get-Service -Name 'GoogleChromeElevationService' -ErrorAction SilentlyContinue
if ($elev) {
    Check 'elevation service disabled' ($elev.StartType -eq 'Disabled') "StartType=$($elev.StartType), Status=$($elev.Status)"
} else {
    Write-Host '  [ -- ] elevation service not registered' -ForegroundColor DarkGray
}

Write-Host "`n=== No scheduled tasks ===" -ForegroundColor Cyan
$tasks = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match 'GoogleUpdate' }
Check 'no GoogleUpdate scheduled tasks' (-not $tasks)
if ($tasks) { $tasks | Select-Object TaskName, State | Format-Table -AutoSize | Out-String | Write-Host }

Write-Host "`n=== Key policies ===" -ForegroundColor Cyan
$ck = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
$uk = 'HKLM:\SOFTWARE\Policies\Google\Update'

function Get-Pol { param($Key, $Name)
    try { (Get-ItemProperty -Path $Key -Name $Name -ErrorAction Stop).$Name } catch { $null }
}

$bg = Get-Pol $ck 'BackgroundModeEnabled'
Check 'BackgroundModeEnabled = 0  (closes completely)' ($bg -eq 0) "actual: $bg"

$ud = Get-Pol $uk 'UpdateDefault'
Check 'UpdateDefault = 0  (no auto-update)' ($ud -eq 0) "actual: $ud"

$mr = Get-Pol $ck 'MetricsReportingEnabled'
Check 'MetricsReportingEnabled = 0' ($mr -eq 0) "actual: $mr"

$sb = Get-Pol $ck 'SafeBrowsingProtectionLevel'
Check 'SafeBrowsingProtectionLevel = 1  (kept on deliberately)' ($sb -eq 1) "actual: $sb"

Write-Host ''
if ($fail -eq 0) {
    Write-Host 'All checks passed.' -ForegroundColor Green
} else {
    Write-Host "$fail check(s) failed -- see above." -ForegroundColor Red
}
Write-Host 'Also worth eyeballing chrome://policy in the browser itself.' -ForegroundColor DarkGray
Write-Host ''
