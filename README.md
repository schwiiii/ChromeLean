# chrome-lean

Installs Google Chrome to a chosen directory with its background components
removed: no updater services, no scheduled tasks, no tray process, and no
telemetry. Chrome runs when launched and exits completely when closed.

Windows only. PowerShell 5.1 or 7+.

## What it does

Chrome normally installs to `C:\Program Files\Google\Chrome` and registers a
persistent updater — two services, a scheduled task, an elevation service, and
a tray process that can outlive the browser window. chrome-lean removes all of
that and relocates the install.

Specifically:

- **Relocates** Chrome to a configurable directory, leaving an NTFS junction at
  the original path so file associations and protocol handlers keep working.
- **Removes the updater** — `GoogleUpdater` services, `GoogleUpdate` scheduled
  tasks, updater directories, and related `Run` keys. Disables the Chrome
  Elevation Service.
- **Disables background mode**, so closing the last window ends the process
  tree rather than leaving a tray process running.
- **Disables telemetry and network chatter** via enterprise policy: metrics
  reporting, URL-keyed data collection, search suggestions, network
  prediction/prefetch, Cast discovery, browser sign-in, sync, promotional tabs,
  the default-browser prompt, and Privacy Sandbox ad topics/measurement.

Policies are written as plain registry values under
`HKLM\SOFTWARE\Policies\Google\`. Chrome reads them directly, so this works on
Windows Home — no Group Policy editor or Pro edition required.

## The trade-off

**Removing the updater means updates become manual.** Chrome ships fixes for
actively-exploited vulnerabilities regularly, and with the updater gone nothing
will prompt you. `chrome://settings/help` will report an error instead of
checking for updates.

`check-update.ps1` and `update.ps1` exist to cover this — see
[Staying patched](#staying-patched). If you would rather not manage that,
use a stock Chrome install instead.

## What is deliberately left enabled

These are not bloat and cost no resident process:

- **Safe Browsing** (standard level) — phishing and malicious-download
  protection.
- **Component updates** — how CRLSets ship. CRLSets carry certificate
  revocation data; disabling them means continuing to trust revoked
  certificates.
- **Password manager** — left at default. Set `PasswordManagerEnabled` to `0`
  in `01-policies.ps1` if an external manager covers you.

## Requirements

- Windows 10/11
- An elevated PowerShell session
- The target directory on a **local NTFS volume** — directory junctions cannot
  target network or removable drives. This is checked before anything moves.

## Configuration

Edit `config.ps1`:

```powershell
$ChromeLeanConfig = @{
    InstallPath    = 'C:\Apps\Chrome'
    InstallerCache = 'C:\Apps\_chrome-installers'
}
```

`InstallPath` is where Chrome ends up. `InstallerCache` holds verified
installers between runs and must sit outside `InstallPath`, because the
relocation step refuses to overwrite a non-empty install directory.

No other file needs editing. The scripts resolve their own location at runtime,
so this folder can live anywhere and be renamed freely.

## Installation

From an elevated PowerShell, with this folder as the working directory:

```powershell
.\run-all.ps1
```

This runs four steps in order, stopping at the first failure:

| Step | Script | What it does |
|---|---|---|
| 1 | `01-policies.ps1` | Writes Chrome policy keys to HKLM. Runs *before* install so the updater never fully activates and no first-run promo appears. |
| 2 | `02-install.ps1` | Downloads and installs Google's enterprise MSI to the default location. |
| 3 | `03-strip-updater.ps1` | Removes updater services, scheduled tasks, directories and `Run` keys. Disables the Elevation Service. |
| 4 | `04-relocate.ps1` | Moves `Application\` to `InstallPath` and creates the junction. |

`config.ps1` and `lib-chrome.ps1` are shared helpers, not steps.

Then, manually:

1. Launch Chrome, open `chrome://settings/system` and turn **Startup boost**
   off. No policy key reliably covers this one, so it must be the UI toggle.
2. Check `chrome://policy` to confirm the applied set.
3. Close Chrome, then run `.\verify.ps1`.

## Verifying

```powershell
.\verify.ps1
```

Checks actual system state rather than assuming the policies did what the
documentation says: running processes, registered services, scheduled tasks,
junction integrity, and the key policy values.

Run it **with Chrome closed**. If it reports leftover `chrome.exe` processes,
that is the real answer to whether Chrome exits cleanly, regardless of what the
settings page claims.

## Staying patched

Check whether a newer Chrome exists:

```powershell
.\check-update.ps1
```

No admin required. It queries Google's public version history API and compares
the result against the installed build.

Exit codes: `0` up to date, `10` a newer version is available, `1` could not
determine.

To install a newer version, from an elevated shell:

```powershell
.\update.ps1
```

This downloads the current enterprise MSI, verifies it, and installs it over
the existing copy. Because the junction is transparent, the installer writes to
`C:\Program Files\Google\Chrome\Application` and the files land at
`InstallPath`. It then re-runs `03-strip-updater.ps1`, because **every Chrome
install restores the updater**.

Your profile (`%LOCALAPPDATA%\Google\Chrome\User Data`) is never touched —
tabs, extensions, passwords and settings survive updates.

### Release channel caveat

`update.ps1` pulls Google's **enterprise** MSI, which follows its own release
cadence and can sit behind the consumer stable channel, sometimes by a full
major version.

`check-update.ps1` queries the **consumer** version history API. As a result it
can report that a newer version is available while `update.ps1` correctly finds
nothing newer to install. That gap is the channel difference, not a fault.

For the current consumer build, the online stub installer at
`https://dl.google.com/chrome/install/latest/chrome_installer.exe` always
fetches the latest stable — but it installs *through* Google Update, so it
brings the updater back for `03-strip-updater.ps1` to remove again.

### Checking without a scheduled task

To avoid adding a scheduled task, wire the check into launching Chrome.
Create a shortcut to the following, substituting `<SCRIPTS>` with the full path
to this folder and `<CHROME>` with your configured `InstallPath`:

```
powershell.exe -NoProfile -WindowStyle Hidden -Command "& { & '<SCRIPTS>\check-update.ps1' -Quiet; if ($LASTEXITCODE -eq 10) { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show('Chrome update available - run update.ps1') } ; Start-Process '<CHROME>\chrome.exe' }"
```

Or run `check-update.ps1` manually when convenient.

## How installers are verified

Installers are validated by **Authenticode signature**, not by a pinned hash.
The signature must be `Valid` and the signer must be `CN=Google LLC`. If either
check fails, the download is deleted and the script throws.

Package managers pin the SHA256 of the MSI as it existed when their package was
built. Google serves a rolling "latest" URL whose contents change on every
release, so a pinned hash goes stale and installs fail with a checksum mismatch
even when the file is perfectly genuine. The usual workaround — disabling
checksum validation — removes integrity checking altogether.

A hash pin answers *"are these the bytes the packager saw?"* and expires. A
signature check answers *"did Google sign this?"* and does not.

## Uninstalling / reverting

```powershell
.\99-undo.ps1                # revert policies and move Chrome back
.\99-undo.ps1 -PoliciesOnly  # drop the policy keys only
```

Afterwards, reinstall Chrome normally from google.com/chrome to restore the
updater, services and scheduled tasks, and resume automatic patching.

The installer cache can be deleted at any time; it is re-downloaded and
re-verified on demand.

## Design notes

- A junction is used rather than rewriting the registry because Chrome's
  install path is referenced by many registry values (App Paths,
  StartMenuInternet, ProgID shell verbs, protocol handlers). Redirecting one
  directory is considerably less fragile than rewriting all of them.
- The junction is only safe because the updater is gone. An active updater
  writes to the original path periodically and does not handle the redirect
  well. This is why step 3 must run before step 4.
- `03-strip-updater.ps1` is idempotent and is re-run by `update.ps1`.
- Chrome is installed to its default location first, then moved. Installing
  normally is what registers file associations, protocol handlers and
  default-browser support, which a manually extracted copy would lack.
- `software_reporter_tool.exe`, historically a notable CPU consumer, is not
  addressed here — Google removed the Chrome Cleanup Tool in Chrome 111.

## Files

| File | Purpose |
|---|---|
| `run-all.ps1` | Runs steps 1–4 in order, halting on first failure |
| `config.ps1` | Install path and cache location |
| `01-policies.ps1` | Chrome and Google Update policy keys |
| `02-install.ps1` | Downloads, verifies and installs the MSI |
| `03-strip-updater.ps1` | Removes updater services, tasks, directories, Run keys |
| `04-relocate.ps1` | Moves the install and creates the junction |
| `lib-chrome.ps1` | Installer download and signature verification |
| `verify.ps1` | Confirms the resulting system state |
| `check-update.ps1` | Reports whether a newer Chrome is available |
| `update.ps1` | Installs a newer Chrome and re-strips the updater |
| `99-undo.ps1` | Reverts everything |
