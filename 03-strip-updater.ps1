#Requires -RunAsAdministrator
<#
    03-strip-updater.ps1

    Removes Google's updater surface: services, scheduled tasks, and the
    on-disk updater itself. Also disables the Chrome Elevation Service, which
    exists only so the updater can elevate.

    This script is IDEMPOTENT and is re-run by update.ps1, because installing
    a new Chrome build puts the updater back every single time.

    NOTE: this is the step that ends auto-patching. check-update.ps1 exists to
    cover the gap -- use it.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$removed = [System.Collections.Generic.List[string]]::new()

# --- Services -------------------------------------------------------------
# Matches both the legacy Omaha names (gupdate/gupdatem) and the current
# versioned GoogleUpdaterService<version> / GoogleUpdaterInternalService<version>.
Write-Host "`n=== Services ===" -ForegroundColor Cyan
$svcPattern = '^(gupdate|gupdatem|GoogleUpdaterService|GoogleUpdaterInternalService)'
$services = Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $svcPattern }

if (-not $services) { Write-Host '  none found' }
foreach ($svc in $services) {
    Write-Host ("  {0} [{1}]" -f $svc.Name, $svc.Status)
    try { Stop-Service -Name $svc.Name -Force -ErrorAction Stop } catch { }
    # sc.exe delete is used because Remove-Service needs PS7+ and is fussier here.
    $out = & sc.exe delete $svc.Name 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host '    deleted' -ForegroundColor Green
        $removed.Add("service:$($svc.Name)")
    } else {
        Write-Host "    delete failed: $out" -ForegroundColor Yellow
    }
}

# The Elevation Service is disabled rather than deleted -- Chrome re-registers
# it on every install and a missing service is noisier than a disabled one.
$elev = Get-Service -Name 'GoogleChromeElevationService' -ErrorAction SilentlyContinue
if ($elev) {
    Stop-Service -Name $elev.Name -Force -ErrorAction SilentlyContinue
    Set-Service  -Name $elev.Name -StartupType Disabled
    Write-Host '  GoogleChromeElevationService -> Disabled' -ForegroundColor Green
    $removed.Add('service:GoogleChromeElevationService (disabled)')
}

# --- Scheduled tasks ------------------------------------------------------
Write-Host "`n=== Scheduled tasks ===" -ForegroundColor Cyan
$tasks = Get-ScheduledTask -ErrorAction SilentlyContinue |
         Where-Object { $_.TaskName -match 'GoogleUpdate' }

if (-not $tasks) { Write-Host '  none found' }
foreach ($t in $tasks) {
    Write-Host ("  {0}{1}" -f $t.TaskPath, $t.TaskName)
    try {
        Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false -ErrorAction Stop
        Write-Host '    removed' -ForegroundColor Green
        $removed.Add("task:$($t.TaskName)")
    } catch {
        Write-Host "    remove failed: $_" -ForegroundColor Yellow
    }
}

# --- On-disk updater ------------------------------------------------------
Write-Host "`n=== Updater directories ===" -ForegroundColor Cyan
$updaterDirs = @(
    "${env:ProgramFiles(x86)}\Google\GoogleUpdater"
    "${env:ProgramFiles(x86)}\Google\Update"
    "$env:ProgramFiles\Google\GoogleUpdater"
    "$env:ProgramFiles\Google\Update"
    "$env:LOCALAPPDATA\Google\GoogleUpdater"
    "$env:LOCALAPPDATA\Google\Update"
)
$found = $false
foreach ($d in $updaterDirs) {
    if (Test-Path $d) {
        $found = $true
        Write-Host "  $d"
        # Any updater process still holding files will block removal.
        # .Path raises Access Denied on protected system processes, which
        # $ErrorActionPreference='Stop' would promote to terminating -- hence
        # the per-process try instead of a plain Where-Object filter.
        Get-Process -ErrorAction SilentlyContinue | ForEach-Object {
            $procPath = $null
            try { $procPath = $_.Path } catch { }
            if ($procPath -and $procPath.StartsWith($d, [StringComparison]::OrdinalIgnoreCase)) {
                Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
            }
        }
        try {
            Remove-Item -Path $d -Recurse -Force -ErrorAction Stop
            Write-Host '    deleted' -ForegroundColor Green
            $removed.Add("dir:$d")
        } catch {
            Write-Host "    delete failed (likely in use): $_" -ForegroundColor Yellow
        }
    }
}
if (-not $found) { Write-Host '  none found' }

# --- Run keys -------------------------------------------------------------
Write-Host "`n=== Run keys ===" -ForegroundColor Cyan
$runKeys = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
)
$hitRun = $false
foreach ($rk in $runKeys) {
    if (-not (Test-Path $rk)) { continue }
    # GetValueNames() rather than Get-ItemProperty: the latter returns $null
    # for a key with no values (which StrictMode then trips over) and pads
    # results with PSPath/PSParentPath/PSDrive pseudo-properties.
    $key = Get-Item -Path $rk
    foreach ($name in $key.GetValueNames()) {
        if ($name -match 'GoogleUpdate|GoogleChromeAutoLaunch') {
            $hitRun = $true
            Remove-ItemProperty -Path $rk -Name $name -Force
            Write-Host "  removed $rk\$name" -ForegroundColor Green
            $removed.Add("run:$name")
        }
    }
}
if (-not $hitRun) { Write-Host '  none found' }

Write-Host "`n--- Stripped $($removed.Count) item(s) ---" -ForegroundColor Green
$removed | ForEach-Object { "  $_" }
