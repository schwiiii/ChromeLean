#Requires -RunAsAdministrator
<#
    run-all.ps1

    Runs steps 01-04 in order. Stops at the first failure rather than
    ploughing on -- a half-applied relocation is worse than none.

    Run from an ELEVATED PowerShell, with this folder as the working directory:
        .\run-all.ps1

    Path-independent: every step resolves its own location, so this folder can
    live anywhere and be renamed freely.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

$steps = @(
    @{ Name = 'Policies';           Script = '01-policies.ps1' }
    @{ Name = 'Install Chrome';     Script = '02-install.ps1' }
    @{ Name = 'Strip updater';      Script = '03-strip-updater.ps1' }
    @{ Name = 'Relocate to A:';     Script = '04-relocate.ps1' }
)

$i = 0
foreach ($step in $steps) {
    $i++
    Write-Host ''
    Write-Host ('=' * 70) -ForegroundColor DarkCyan
    Write-Host (" STEP {0}/{1}: {2}" -f $i, $steps.Count, $step.Name) -ForegroundColor White
    Write-Host ('=' * 70) -ForegroundColor DarkCyan

    $path = Join-Path $ScriptDir $step.Script
    if (-not (Test-Path $path)) { throw "Missing script: $path" }

    try {
        & $path
    } catch {
        Write-Host ''
        Write-Host "STEP FAILED: $($step.Name)" -ForegroundColor Red
        Write-Host "  $_" -ForegroundColor Red
        Write-Host ''
        Write-Host 'Stopping here. Nothing further has run.' -ForegroundColor Yellow
        exit 1
    }
}

Write-Host ''
Write-Host ('=' * 70) -ForegroundColor DarkCyan
Write-Host ' All steps complete.' -ForegroundColor Green
Write-Host ('=' * 70) -ForegroundColor DarkCyan
Write-Host ''
Write-Host 'Next:' -ForegroundColor White
Write-Host '  1. Launch Chrome, open chrome://settings/system, turn OFF "Startup boost".'
Write-Host '     (No reliable policy key for that one -- it has to be the UI toggle.)'
Write-Host '  2. Check chrome://policy to see the applied set.'
Write-Host '  3. Close Chrome completely, then run:  .\verify.ps1'
Write-Host ''
