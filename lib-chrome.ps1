<#
    lib-chrome.ps1

    Shared helpers for obtaining a trustworthy Chrome installer.

    Why Authenticode instead of a pinned SHA256:

    Package managers pin the hash of the MSI as it existed when the package
    was built. Google serves a rolling "latest" URL, and its enterprise MSI
    channel moves on its own cadence -- so the pin goes stale on every release
    and the install fails with a checksum mismatch, even though the file is
    perfectly genuine.

    A hash pin answers "is this the same bytes the packager saw?".
    An Authenticode check answers "did Google sign this?" -- which is the
    question we actually care about, and it never goes stale.
#>

Set-StrictMode -Version Latest

# Google's enterprise MSI. Rolling URL: always the current enterprise build.
$script:ChromeMsiUrl = 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi'

function Test-GoogleSignature {
    <#
        Returns $true only if the file carries a valid Authenticode signature
        chaining to a trusted root AND the signer is Google LLC.
    #>
    param([Parameter(Mandatory)][string] $Path)

    $sig = Get-AuthenticodeSignature -FilePath $Path

    Write-Host "  signature status : $($sig.Status)"
    if ($sig.SignerCertificate) {
        Write-Host "  signer           : $($sig.SignerCertificate.Subject.Split(',')[0])"
        Write-Host "  issuer           : $($sig.SignerCertificate.Issuer.Split(',')[0])"
    }

    if ($sig.Status -ne 'Valid') {
        Write-Host "  REJECTED: signature is not Valid ($($sig.StatusMessage))" -ForegroundColor Red
        return $false
    }
    if (-not $sig.SignerCertificate -or $sig.SignerCertificate.Subject -notmatch 'CN=Google LLC') {
        Write-Host '  REJECTED: signed, but not by Google LLC' -ForegroundColor Red
        return $false
    }

    Write-Host '  signature OK (Google LLC)' -ForegroundColor Green
    return $true
}

function Get-MsiProductVersion {
    <# Reads ProductVersion out of an MSI's Property table. #>
    param([Parameter(Mandatory)][string] $Path)

    try {
        $wi = New-Object -ComObject WindowsInstaller.Installer
        $db = $wi.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $wi, @($Path, 0))
        $vw = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db,
                  @("SELECT Value FROM Property WHERE Property='ProductVersion'"))
        $vw.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $vw, $null)
        $rec = $vw.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $vw, $null)
        if (-not $rec) { return $null }
        return $rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, 1)
    } catch {
        Write-Host "  could not read MSI ProductVersion: $_" -ForegroundColor Yellow
        return $null
    }
}

function Get-VerifiedChromeMsi {
    <#
        Returns the path to a signature-verified Chrome MSI, downloading it
        only if the cached copy is missing or fails verification.

        Throws if verification fails -- callers must not install unverified.
    #>
    param(
        [string] $CacheDir,
        [switch] $ForceDownload
    )

    if (-not $CacheDir) {
        . (Join-Path (Split-Path -Parent $PSCommandPath) 'config.ps1')
        $CacheDir = $ChromeLeanConfig.InstallerCache
    }

    if (-not (Test-Path $CacheDir)) {
        New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null
    }
    $msi = Join-Path $CacheDir 'googlechromestandaloneenterprise64.msi'

    # Re-verify any cached copy rather than trusting it blindly.
    if ((Test-Path $msi) -and -not $ForceDownload) {
        Write-Host "Cached installer found: $msi" -ForegroundColor Cyan
        if (Test-GoogleSignature -Path $msi) {
            $v = Get-MsiProductVersion -Path $msi
            Write-Host "  ProductVersion   : $v" -ForegroundColor Green
            return $msi
        }
        Write-Host '  cached copy failed verification -- re-downloading' -ForegroundColor Yellow
        Remove-Item $msi -Force
    }

    Write-Host "Downloading Chrome enterprise MSI (~150 MB)..." -ForegroundColor Cyan
    Write-Host "  from $script:ChromeMsiUrl"
    $tmp = "$msi.partial"
    if (Test-Path $tmp) { Remove-Item $tmp -Force }

    # Invoke-WebRequest's progress bar makes large downloads crawl.
    $oldProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $script:ChromeMsiUrl -OutFile $tmp -TimeoutSec 600 -UseBasicParsing
    } finally {
        $ProgressPreference = $oldProgress
    }

    $sizeMB = [math]::Round((Get-Item $tmp).Length / 1MB, 1)
    Write-Host "  downloaded $sizeMB MB"
    if ($sizeMB -lt 50) {
        Remove-Item $tmp -Force
        throw "Download is only $sizeMB MB -- expected ~150 MB. Aborting rather than installing a truncated file."
    }

    Write-Host 'Verifying signature...' -ForegroundColor Cyan
    if (-not (Test-GoogleSignature -Path $tmp)) {
        Remove-Item $tmp -Force
        throw 'Downloaded MSI failed Authenticode verification. Nothing installed. Do not bypass this.'
    }

    Move-Item -Path $tmp -Destination $msi -Force
    $v = Get-MsiProductVersion -Path $msi
    Write-Host "  ProductVersion   : $v" -ForegroundColor Green
    Write-Host "  sha256           : $((Get-FileHash $msi -Algorithm SHA256).Hash)" -ForegroundColor DarkGray

    return $msi
}
