<#
    config.ps1

    Settings shared by every script. Edit the values here before running
    run-all.ps1; nothing else needs changing.
#>

$ChromeLeanConfig = @{

    # Where Chrome will live after relocation. Must be on a local NTFS
    # volume -- 04-relocate.ps1 creates a directory junction pointing here,
    # and junctions cannot target network or removable drives.
    InstallPath = 'C:\Apps\Chrome'

    # Where verified installers are cached between runs. Keeping this
    # outside InstallPath matters: 04-relocate.ps1 refuses to overwrite a
    # non-empty install directory.
    InstallerCache = 'C:\Apps\_chrome-installers'
}

# Optional machine-specific overrides. Create config.local.ps1 alongside this
# file to change paths without editing tracked settings -- useful when your
# layout differs from the defaults above. It is gitignored.
#
#     $ChromeLeanConfig.InstallPath    = 'D:\Apps\Chrome'
#     $ChromeLeanConfig.InstallerCache = 'D:\Apps\_chrome-installers'
#
$localConfig = Join-Path (Split-Path -Parent $PSCommandPath) 'config.local.ps1'
if (Test-Path $localConfig) { . $localConfig }
