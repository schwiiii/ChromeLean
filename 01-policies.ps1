#Requires -RunAsAdministrator
<#
    01-policies.ps1

    Writes Chrome enterprise policies straight to the registry. Chrome reads
    these keys directly, so this works on Windows Home -- no gpedit, no
    Group Policy templates required.

    Run this BEFORE installing Chrome so the updater never fully activates
    and the first-run promo/sign-in flow never appears.

    Everything here is reversible: see 99-undo.ps1
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ChromeKey  = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
$UpdateKey  = 'HKLM:\SOFTWARE\Policies\Google\Update'
$ChromeGuid = '{8A69D345-D564-463C-AFF1-A69D9E530F96}'   # Chrome Stable app id (Omaha)

function Set-Policy {
    param(
        [Parameter(Mandatory)][string] $Key,
        [Parameter(Mandatory)][string] $Name,
        [Parameter(Mandatory)]         $Value,
        [string] $Type = 'DWord',
        [string] $Note = ''
    )
    if (-not (Test-Path $Key)) { New-Item -Path $Key -Force | Out-Null }
    New-ItemProperty -Path $Key -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
    '  {0,-44} {1,-3}  {2}' -f $Name, $Value, $Note
}

Write-Host "`n=== Google Update policies (kill auto-update) ===" -ForegroundColor Cyan

# Install must stay PERMITTED or the installer itself can refuse to run.
# We only block the *update* side.
Set-Policy $UpdateKey 'InstallDefault'                  1 -Note 'installs allowed (needed for setup)'
Set-Policy $UpdateKey "Install$ChromeGuid"              1 -Note 'Chrome install allowed'
Set-Policy $UpdateKey 'UpdateDefault'                   0 -Note 'no auto-update for any Google app'
Set-Policy $UpdateKey "Update$ChromeGuid"               0 -Note 'no auto-update for Chrome specifically'
Set-Policy $UpdateKey 'AutoUpdateCheckPeriodMinutes'    0 -Note 'never poll'
Set-Policy $UpdateKey 'DisableAutoUpdateChecksCheckboxValue' 1
Set-Policy $UpdateKey 'UpdateSuppressedDurationMin'   1440 -Note 'belt-and-braces'

Write-Host "`n=== The one that matters for 'closes completely' ===" -ForegroundColor Cyan
Set-Policy $ChromeKey 'BackgroundModeEnabled'           0 -Note '<-- no tray process after close'

Write-Host "`n=== Telemetry / phone-home ===" -ForegroundColor Cyan
Set-Policy $ChromeKey 'MetricsReportingEnabled'               0
Set-Policy $ChromeKey 'UrlKeyedAnonymizedDataCollectionEnabled' 0
Set-Policy $ChromeKey 'SafeBrowsingExtendedReportingEnabled'  0 -Note 'extended reporting only; SB itself stays on'
Set-Policy $ChromeKey 'FeedbackSurveysEnabled'                0
Set-Policy $ChromeKey 'SpellcheckServiceEnabled'              0 -Note 'cloud spellcheck; local dictionary unaffected'

Write-Host "`n=== Network chatter ===" -ForegroundColor Cyan
Set-Policy $ChromeKey 'SearchSuggestEnabled'                  0
Set-Policy $ChromeKey 'NetworkPredictionOptions'              2 -Note '2 = never preconnect/prefetch'
Set-Policy $ChromeKey 'MediaRouterEnable'                     0 -Note 'Cast discovery off (was an mDNS chatterbox)'

Write-Host "`n=== Account / sync ===" -ForegroundColor Cyan
Set-Policy $ChromeKey 'BrowserSignin'                         0 -Note '0 = sign-in disabled'
Set-Policy $ChromeKey 'SyncDisabled'                          1

Write-Host "`n=== Nags and first-run noise ===" -ForegroundColor Cyan
Set-Policy $ChromeKey 'PromotionalTabsEnabled'                0
Set-Policy $ChromeKey 'WelcomePageOnOSUpgradeEnabled'         0
Set-Policy $ChromeKey 'DefaultBrowserSettingEnabled'          0 -Note 'stops the "make Chrome default" pester'
Set-Policy $ChromeKey 'ShoppingListEnabled'                   0

Write-Host "`n=== Privacy Sandbox / ad topics ===" -ForegroundColor Cyan
Set-Policy $ChromeKey 'PrivacySandboxAdTopicsEnabled'         0
Set-Policy $ChromeKey 'PrivacySandboxSiteEnabledAdsEnabled'   0
Set-Policy $ChromeKey 'PrivacySandboxAdMeasurementEnabled'    0

Write-Host "`n=== Deliberately LEFT ON (not bloat) ===" -ForegroundColor Yellow
Set-Policy $ChromeKey 'SafeBrowsingProtectionLevel'           1 -Note 'standard protection; no resident process'
Write-Host '  ComponentUpdatesEnabled                      -    left at default (ships CRLSets = cert revocation)'
Write-Host '  PasswordManagerEnabled                       -    left at default (set to 0 if an external manager covers you)'

Write-Host "`nPolicies written. Verify later at chrome://policy`n" -ForegroundColor Green
