# VM-Pilot

[![PowerShell Gallery](https://img.shields.io/powershellgallery/v/VM-Pilot?label=PowerShell%20Gallery&labelColor=555&color=0078D4)](https://www.powershellgallery.com/packages/VM-Pilot)
[![downloads](https://img.shields.io/powershellgallery/dt/VM-Pilot?label=downloads&labelColor=555&color=blue)](https://www.powershellgallery.com/packages/VM-Pilot)
[![PowerShell](https://img.shields.io/badge/PowerShell-7%2B-5391FE?labelColor=555)](https://aka.ms/powershell)
[![License](https://img.shields.io/badge/License-MIT-brightgreen?labelColor=555)](LICENSE)

> Published on the [PowerShell Gallery](https://www.powershellgallery.com/packages/VM-Pilot).
> Install with `Install-Module -Name VM-Pilot`.

WPF GUI for spinning up disposable Hyper-V VMs and collecting AutoPilot hardware
hashes — either as a CSV on disk (Offline) or imported directly into Intune
AutoPilot from inside the VM via the `Get-WindowsAutopilotImportGUICommunity`
GUI, which fronts Andrew Taylor's community script (Online).

<p align="center">
  <img src="docs/images/online-v1-02-vm-created.png" alt="The VM-Pilot main window after a completed Online run" width="420">
</p>

## What it does

> **New to VM-Pilot?** The **[walkthrough](docs/walkthrough/)** takes you
> through setup and your first device screen by screen, for every route:
> [Offline v1](docs/walkthrough/offline-v1/),
> [Offline v2](docs/walkthrough/offline-v2/),
> [Online v1](docs/walkthrough/online-v1/) and
> [Online v2](docs/walkthrough/online-v2/).

On first launch, VM-Pilot checks Hyper-V is enabled (and offers to enable
it + reboot if not). Then a single button-click in the host GUI:

1. **Builds** a Windows parent VHDX — Windows 11 26H2 / 25H2 / 24H2 or
   Windows 10 22H2, in any of Microsoft's 38 languages (one-time, cached) — via
   the bundled `Get-Win11VHDX.ps1` so you don't supply or maintain a template.
2. **Creates** a differencing-disk child VM in Hyper-V — Gen 2, Secure Boot,
   vTPM, on the network switch from Settings (Default Switch unless you pick
   another; see [Selecting the right switch](#selecting-the-right-switch)) —
   using the built-in Hyper-V cmdlets (no extra module).
3. **Injects** mode-specific payload into the child VHDX *before* first boot.
4. **Boots** the VM and opens vmconnect.

What happens next depends on mode:

### Offline mode (CSV)

An **AUTOPILOT VERSION** toggle picks what gets collected. Both formats come
from WMI only, so neither needs network access inside the VM.

| Toggle | File written in the VM | Contents |
| ------ | ---------------------- | -------- |
| **v1 Hash** (default) | `C:\HWID\AutoPilotHWID-<serial>.csv` | `Device Serial Number,Windows Product ID,Hardware Hash`, plus a **`Group Tag`** column when you fill the host field in |
| **v2 Identifier** | `C:\HWID\AutoPilotID-<serial>.csv` | One headerless line: `Manufacturer,Model,Serial` |

- `VMPilotCollect.ps1` runs as `SetupComplete.cmd` (specialize pass, SYSTEM
  context, before OOBE) — with `-Identifier` appended for v2.
- v1 queries `Win32_BIOS` + `MDM_DevDetail_Ext01` (the hash class needs the
  SYSTEM context this pass provides). v2 queries `Win32_BIOS` +
  `Win32_ComputerSystem`, stripping `.` and `,` from make/model the same way
  the community script does.
- The v2 file is headerless on purpose: that's the format Intune's Device
  preparation **Import device identifiers** upload expects, and it matches
  `Get-WindowsAutopilotInfoCommunity.ps1 -identifier -OutputFile`. **Group Tag
  does not apply to v2** — the field hides when you select it, since device
  preparation targets an Entra security group on the policy instead.
- VM self-shuts-down via `shutdown /s /f /t 5`.
- Host polls for VM `Off`, mounts the child VHDX read-only via a folder
  access path (avoids Windows auto-opening Explorer), copies the newest
  matching CSV to the export folder (**Settings → Export folder**,
  `C:\Autopilot CSV Collection\` by default), dismounts, restarts the VM.

### Online mode (Intune AutoPilot import)

- VM lands at the **OOBE region screen** and **never leaves OOBE state**.
- VM-Pilot injects a **single** entry point: **`C:\import.bat`**.
- You press **`Shift+F10`** in vmconnect and run **`C:\import.bat`**. It primes
  the NuGet provider, trusts PSGallery, then installs and launches
  [`Get-WindowsAutopilotImportGUICommunity`](https://www.powershellgallery.com/packages/Get-WindowsAutopilotImportGUICommunity)
  from the PowerShell Gallery (first run only — the VM needs internet).
- That script is a single self-contained dark WPF window fronting Andrew
  Taylor's community AutoPilot engine, and it covers **both** registration
  modes, so you pick v1 or v2 *in the VM* rather than picking a `.bat`:

| Mode in the GUI | Flow | What gets imported |
| --- | ---- | ------------------ |
| **v1** | AutoPilot v1 (profile-based) | Hardware hash, + optional Group Tag / Assigned User, waits for profile assignment, reboots into enrollment |
| **v2** | AutoPilot v2 (Device preparation) | Device identifier `Manufacturer,Model,Serial` |

- A Microsoft sign-in browser opens *inside the VM*. Sign in with an
  Intune admin account (the script will request the right Graph scopes
  on first use).
- **v1:** uploads the hash, polls `state.deviceImportStatus` until `complete`,
  triggers AutoPilot sync, polls `deploymentProfileAssignmentStatus` until
  `assigned`, then reboots. Because OOBE was never completed, the reboot
  returns to OOBE → AutoPilot detects the now-assigned profile and self-enrolls
  the device.
- **v2:** posts the identifier to `deviceManagement/importedDeviceIdentities`.
  **Group Tag / Assigned User do not apply** — device preparation targets an
  Entra security group on the policy, so add the VM's device object to that
  group after the import, then reboot the VM to restart OOBE.

## Repo contents

| File                          | Purpose                                                                       |
| ----------------------------- | ----------------------------------------------------------------------------- |
| `VM-Pilot.psd1`               | PowerShell module manifest. Identity, exports, PSGallery metadata. |
| `VM-Pilot.psm1`               | Module entry. Exposes the `Start-VMPilot` cmdlet. |
| `VMPilot.GUI.ps1`             | The host WPF GUI. Dark theme, segmented controls, status + progress + completion. Every window (main, prompts, VM Cleanup, ISO wizard) is built from one shared ResourceDictionary — see [Theme](#theme). |
| `Get-Win11VHDX.ps1`           | Builder. Downloads Windows 11 or 10 media from Microsoft (resolved from Microsoft's own media catalog), hash-verifies it, and DISM-applies it to a GPT/UEFI VHDX. Accepts `-IsoPath` / `-PickIso` to use your own media instead. Auto-names the VHDX after the release detected inside the image when `-OutVhdx` isn't pinned, and refuses to overwrite a parent any VM still depends on. |
| `VMPilotMediaCatalog.ps1`     | Media resolver, dot-sourced by the builder. Fetches Microsoft's current `products.xml` catalog from the Update Metadata Service (size + SHA256 verified), caches it under `C:\Tools\WinVHDX\catalogs`, and looks up the ESD for a release / channel / language. See [Media catalog](#media-catalog). |
| `catalogs\`                   | Trimmed snapshots of Microsoft's catalog, one per release (`<build>.<ubr>.<stamp>.xml`), so releases Microsoft's service no longer returns still resolve. |
| `VMPilotCollect.ps1`          | Offline: runs inside the VM at specialize. Writes the v1 hash CSV (optional Group Tag column) or, with `-Identifier`, the v2 `Manufacturer,Model,Serial` CSV. |
| `Invoke-VMPilotCloudCleanup.ps1` | Runner behind the VM Cleanup dialog's **Also remove tenant records** option. Hands the VMs' BIOS serials to the `AutopilotCleanup` module's `Invoke-AutopilotCleanup` in a PowerShell 7 window — see [Removing tenant records](#removing-tenant-records-cleanup-vms). `-Preview` resolves and reports without deleting. |
| `VMPilotState.ps1`            | Shared by the GUI, builder and reset script: settings (`%APPDATA%\VM-Pilot\settings.json`), parent build records, which VMs are VM-Pilot's, the reset inventory, and the update check. |
| `Reset-VMPilot.ps1`           | Command-line twin of **Settings → RESET VM-PILOT**: removes VM-Pilot's VMs, parents, settings and legacy cache (plus media and catalogs with `-ResetISO`, collected CSVs with `-IncludeCsv`). See [Resetting state](#resetting-state). |
| `CHANGELOG.md`                | What changed in each release.                                                 |
| `LICENSE`                     | MIT.                                                                          |
| `README.md`                   | This file.                                                                    |

## Prerequisites

- **Windows 10/11 host** with the Hyper-V role and Hyper-V Manager installed.
- **Administrator** rights (the launcher auto-elevates via UAC).
- **PowerShell 7+** (`pwsh.exe`). Windows PowerShell 5.1 can't load the
  module; see [PowerShell 7 only](#powershell-7-only).
- **Parent VHDX** — built automatically on first use, one per Windows release
  and language (see [Parent VHDX names](#parent-vhdx-names)). When none exists
  for the **WINDOWS RELEASE** and **LANGUAGE** selected, the GUI opens the
  **Get Windows Install Media** wizard:
  - Click **DOWNLOAD & BUILD**. VM-Pilot resolves the official media for that
    release from Microsoft's media catalog, downloads it from
    `dl.delivery.mp.microsoft.com` (~4–6 GB, live percentage), verifies it
    against Microsoft's published size and hash (see
    [Release support](#release-support)), and DISM-applies it to the parent
    VHDX for that release and language.
  - Already have media? **USE EXISTING ISO** opens a file picker and skips
    the download. Media from a different release or language than the one
    selected is rejected rather than silently building the wrong parent.
  - Once the wizard finishes, the pending VM build continues automatically.
  You can also open this wizard any time with the green **SETUP** button to
  pre-build a parent VHDX. Each parent is built once and reused, and parents
  for every release and language coexist — switching **WINDOWS RELEASE** or
  **LANGUAGE** never rebuilds another.
- **Internet** — once per release and language to download the Windows media,
  and from inside the VM during Online enrollment so it can
  reach Microsoft Graph.
- **Intune admin account** (Online mode only) with consent for
  `Device.ReadWrite.All`, `DeviceManagementManagedDevices.ReadWrite.All`,
  `DeviceManagementServiceConfig.ReadWrite.All`, and
  `DeviceManagementScripts.ReadWrite.All`.

## Licensing & redistribution

VM-Pilot is MIT-licensed code that **does not include or redistribute any
Microsoft software**. The install media is fetched on your machine, over your
connection, directly from Microsoft's own delivery CDN
(`dl.delivery.mp.microsoft.com`) — the URL comes from Microsoft's own media
catalog (`products.xml`, the one the Media Creation Tool reads).
`Get-Win11VHDX.ps1` then DISM-applies that image to a local VHDX. Microsoft
sees you as the downloader, not VM-Pilot or this repo. No media is mirrored,
re-hosted, or bundled; the only Microsoft data shipped is the catalog metadata
under `catalogs\` (file names, sizes, hashes, URLs). (On download integrity,
see [Release support](#release-support) — the CDN is HTTP-only, so the catalog
hash check is what protects the download.)

You are responsible for ensuring your Windows licensing covers the VMs you
create. For short-lived test/eval VMs that exist only long enough to grab a
hardware hash, unactivated Windows is what Microsoft offers for exactly this
kind of usage. For longer-lived VMs or production deployments, apply a key
per your normal licensing agreement (retail, OEM, volume, MSDN, etc.).

**Do not** publish or share the cached `Win11-*.vhdx` / `Win10-*.vhdx` files this tool
generates — they contain a Microsoft Windows installation and redistributing
them is a EULA violation. They are gitignored for that reason.

## Install + launch

### From PSGallery (recommended)

```powershell
Install-Module VM-Pilot -Scope CurrentUser
Start-VMPilot
```

`Start-VMPilot` runs a fast Hyper-V pre-req check, then spawns the WPF GUI
in a hidden, auto-elevated process. If Hyper-V isn't enabled, the GUI
shows a dark dialog offering to enable it (admin + reboot required) before
opening the main window.

### From source (for development)

```powershell
git clone https://github.com/markorr321/VM-Pilot.git
Import-Module .\VM-Pilot\VM-Pilot.psd1 -Force
Start-VMPilot
```

Importing the manifest by path loads your working copy rather than any
version installed from the Gallery; `Start-VMPilot` then behaves exactly as
above.

## Host GUI controls

| Field                                  | Notes                                                                  |
| -------------------------------------- | ---------------------------------------------------------------------- |
| **MODE** — Offline / Online            | Selects which payload to inject into the VM.                            |
| **LANGUAGE**                           | Windows display language for the VM, from the 38 Microsoft publishes. The list is read from Microsoft's catalog. Defaults to English (United States). |
| **WINDOWS RELEASE** — Win11 26H2 / 25H2 / 24H2, Win10 22H2 | Release the VM is built from. Each release + language has its own cached parent VHDX (see [Parent VHDX names](#parent-vhdx-names)) and they coexist, so switching is free once built. The dot underneath shows whether the selected parent exists. Defaults to Win11 25H2. Win10 22H2 is the final Windows 10 release; see [Release support](#release-support). |
| **VM NAME**                            | Hyper-V VM name. Must not collide with an existing VM.                   |
| **CPU CORES** — slider                 | 1 up to the host's logical cores, in steps of 1. Defaults to 2. Bump to 4 for faster boot. |
| **RAM** — slider                       | 4 GB (the Windows 11 minimum) up to the host's RAM less 2 GB, in steps of 1 GB. Defaults to 4. Bump to 8 for faster boot. The VM uses dynamic memory: it starts with this amount, never grows past it, and gives unused RAM back to the host down to 2 GB. |
| **Memory / Disk** — under the sliders  | The host's free memory and free space on the drive holding `C:\VMs`, refreshed every 5 seconds. Amber when the RAM setting is more than the host has free, when the host has under 16 GB in total, or when the drive has under ~10 GB (a new VM) or ~30 GB (a parent still to build). VM-Pilot asks before a run or build that won't fit; you can continue anyway. |
| **AUTOPILOT VERSION** — v1 Hash / v2 Identifier *(Offline only)* | What the CSV holds: the v1 hardware hash, or the v2 device identifier. See [Offline mode](#offline-mode-csv). Defaults to v1. |
| **GROUP TAG** *(Offline only)*         | Optional, v1 only. Adds a `Group Tag` column to the CSV; leave blank to omit. Type a tag or pick one of the last 10 you used from the dropdown. |
| **CREATE VM**                          | Kicks off the run. Offline adds what it collects: **CREATE VM & COLLECT HWID** (v1) or **CREATE VM & COLLECT IDENTIFIER** (v2). Online reads just **CREATE VM**, because the import happens later, inside the VM. |
| **OPEN AUTOPILOT** *(bottom-left)*     | Launches the Intune AutoPilot Devices page in your default browser.    |
| **SETUP** *(bottom, green)*            | Opens the **Get Windows Install Media** wizard for the selected release and language: **DOWNLOAD & BUILD** pulls official media from Microsoft and builds the parent VHDX end to end (live download + apply percentages, auto-named by the release inside the image); **USE EXISTING ISO** does the same from media you already have. Warns first if a parent VHDX already exists or a VM depends on it. |
| **CLEANUP VMs** *(bottom-right, red)*  | Opens a dialog listing every Hyper-V VM with per-row checkboxes plus Remove Selected / Remove All buttons. Each removal stops the VM, deletes it, and wipes its `C:\VMs\<name>` folder. An optional **Also remove records from Intune / Autopilot / Entra ID** checkbox additionally offboards each removed VM's cloud identity (records-only, keyed on BIOS serial) — see [Removing tenant records](#removing-tenant-records-cleanup-vms). |
| **EXIT** *(bottom-right, gray)*        | Closes the GUI.                                                         |
| **⚙ Settings** *(top-right)*           | Remember last choices, check for newer Windows builds, network switch, export folder, storage used, and **RESET VM-PILOT**. See [Settings, updates and reset](#settings-updates-and-reset). |

Status text and an indeterminate progress bar show what stage you're at.
On success, the run renders a centered **Complete** in green plus a
**DEVICE SERIAL** block — the serial is auto-copied to your clipboard
ready to paste. In Offline mode a popup then shows the full CSV path, with
**OPEN FOLDER** to open Explorer with the file selected. Errors render in
red in the same slot.

## First-run behavior

- **Hyper-V not enabled** — `Start-VMPilot` prints a yellow console notice,
  then the GUI shows a dialog: **Hyper-V Required — Enable it now?** Clicking
  **ENABLE HYPER-V** runs `dism.exe` in the background (1–3 minutes with an
  animated progress bar), then a **Reboot Required** dialog. After reboot,
  run `Start-VMPilot` again and the check passes silently.
- **No switch that reaches the internet** — right after the Hyper-V check.
  If there's no Default Switch, no External switch, and no switch picked in
  Settings, VM-Pilot offers **CREATE SWITCH**. It names the network adapter
  it will use and warns that this PC's network drops for a few seconds.
  **NOT NOW** opens the main window anyway. See
  [Selecting the right switch](#selecting-the-right-switch).
- **First click of CREATE VM** — if no cached parent VHDX exists for the
  selected **WINDOWS RELEASE** and **LANGUAGE**, the **Get Windows Install
  Media** wizard opens. **DOWNLOAD & BUILD** handles it end to end:
  ~10-30 min for the media download (live percentage) plus ~5-10 min for the
  apply. When it finishes, the VM build continues automatically. Each
  release's parent VHDX is built once and cached, and the downloaded media is
  kept under `C:\Tools\WinVHDX` so a rebuild normally reuses it instead of
  downloading again — see [Media caching](#media-caching) for the one case
  where it doesn't.
- **First Online run** — the host downloads nothing extra; the import GUI is
  installed from the PowerShell Gallery *inside the VM* the first time you run
  `C:\import.bat`.
- **Every subsequent run** — the parent VHDX is reused. VM creation + boot is
  the only time spent (~5-10 min total per VM).

## Building media manually (SETUP)

The green **SETUP** button is an on-demand alternative to the auto-triggered
build dialog — useful for pre-building a parent VHDX ahead of time.

1. Click **SETUP** → the **Get Windows Install Media** wizard opens.
   Optionally set **DISK SIZE** (30–50 GB, default 50): the largest the
   parent VHDX, and every VM built on it, can grow. The disk is dynamic, so
   it only uses what Windows writes (typically 20–25 GB). The value is
   remembered for the next build; to change it on an existing parent,
   rebuild it.
2. Click **DOWNLOAD & BUILD** and watch the live status: *Resolving media
   from Microsoft… → Downloading… NN% (n / n MB) → Verifying download
   (SHA256)… → Detected Win11 25H2 (en-us, build 26200) → Applying Windows
   image… NN% → Writing UEFI… → Finalizing*.
3. The VHDX is named for the release and language inside the image
   (`C:\VMs\Win11-25H2.vhdx`, `C:\VMs\Win11-25H2-de-de.vhdx`, ...). On
   success the wizard shows **Build your first VM!** and closes itself.

The wizard builds whichever release and language are selected in the main
window — its title and steps name them, and its "already exists" warning is
scoped to that one parent only. For Win10 22H2 it also notes that Windows 10
is out of support.

Prefer to supply your own media — because you already have an ISO, or because
your network blocks the download — click **USE EXISTING ISO** instead, pick
the file, and the wizard skips straight to the apply. `.iso` is mounted;
a `.esd`/`.wim` is applied directly. Media whose release or language doesn't
match the selection is rejected, so you can't accidentally build a 24H2 parent
while 25H2 is selected, or a French one while German is.

From the CLI the same paths are:

```powershell
.\Get-Win11VHDX.ps1                          # download Win11 25H2 (en-us) + build
.\Get-Win11VHDX.ps1 -Release 26H2            # download Win11 26H2 + build
.\Get-Win11VHDX.ps1 -Release Win10-22H2      # download Win10 22H2 + build
.\Get-Win11VHDX.ps1 -OSLanguage de-de        # German media -> Win11-25H2-de-de.vhdx
.\Get-Win11VHDX.ps1 -PickIso                 # file picker, then build
.\Get-Win11VHDX.ps1 -IsoPath D:\Win11.iso    # explicit media, then build
```

`-OSActivation Retail|Volume` (default `Retail`) and `-OSLanguage` (default
`en-us`) select which catalog entry to download. An unknown language fails
straight away and lists the ones Microsoft publishes.

### Release support

| Release | `-Release` | Build | Catalog hash | Parent VHDX (en-us) |
| ------- | ---------- | ----- | ------------ | ------------------- |
| Windows 11 26H2 | `26H2` | 26300 | SHA256 | `C:\VMs\Win11-26H2.vhdx` |
| Windows 11 25H2 *(default)* | `25H2` | 26200 | SHA256 | `C:\VMs\Win11-25H2.vhdx` |
| Windows 11 24H2 | `24H2` | 26100 | SHA1 only | `C:\VMs\Win11-24H2.vhdx` |
| Windows 10 22H2 | `Win10-22H2` | 19045 | SHA1 only | `C:\VMs\Win10-22H2.vhdx` |

Every download is checked against the size and hash in Microsoft's catalog
before the apply starts. Microsoft publishes SHA256 from 25H2 on; the 24H2 and
Windows 10 catalogs carry only SHA1, which the builder uses instead.

**Windows 10 22H2** is the final Windows 10 release, and Windows 10 left
support in October 2025. Microsoft's catalog serves the December 2023 refresh
(19045.3803), so the VM starts unpatched. That's fine for capturing a hardware
hash; patch it if the VM will live longer. Earlier Windows 10 releases aren't
in Microsoft's catalog.

### Parent VHDX names

One parent per release and language, all in `C:\VMs`:

| Language | Name | Example |
| -------- | ---- | ------- |
| English (United States) | `<release>.vhdx` | `Win11-25H2.vhdx`, `Win10-22H2.vhdx` |
| Any other | `<release>-<language>.vhdx` | `Win11-25H2-de-de.vhdx`, `Win10-22H2-ja-jp.vhdx` |

en-us keeps the plain names earlier versions used, so existing parents are
still found. The builder and the GUI share one naming helper
(`Get-VMPilotParentVhdxName` in `VMPilotMediaCatalog.ps1`), so they always
agree.

The catalog hands out `http://dl.delivery.mp.microsoft.com/...` URLs — plain
HTTP, and that host does not answer on HTTPS, so the URL cannot simply be
upgraded. The hash is what protects the transfer. SHA1 is weaker than SHA256,
but forging a 4 GB file to match a given SHA1 is not a practical attack; if
that still matters to you, prefer 25H2 or 26H2, or supply your own 24H2 media
via **USE EXISTING ISO** / `-IsoPath`.

### Media catalog

Media resolves from Microsoft's `products.xml` — the catalog the Media
Creation Tool reads, listing every Windows 11 ESD by language, edition family
and architecture, with size, hash and download URL. No third-party module is
involved.

- **Live refresh.** Each download first asks Microsoft's Update Metadata
  Service (`fe3.delivery.mp.microsoft.com`) for the current `products.cab`,
  checks it against the size and SHA256 the service published, and saves the
  extracted XML to `C:\Tools\WinVHDX\catalogs\<build>.<ubr>.<stamp>.xml`. If
  Microsoft can't be reached the build warns and carries on with the catalogs
  already on disk.
- **Snapshots.** The service only ever returns the *current* release, so the
  module ships a trimmed snapshot per release under `catalogs\`. For each
  release the newest build on disk (bundled or cached) wins.
- **Edition.** The ESD holds several editions; the builder picks the image by
  `EditionId` (`Professional` for Pro, `Core` for Home) rather than by display
  name.

The approach follows David Segura's OSDCloud — see [Credits](#credits).

If a parent VHDX already exists, SETUP warns before doing anything and names
any VMs that depend on it (which must be removed via **CLEANUP VMs** before a
rebuild can replace the parent).

### Media caching

Downloaded media is cached under `C:\Tools\WinVHDX` and reused on a rebuild,
so the ~4-6 GB download is normally a one-time cost per release. The cache is
keyed on **the exact filename Microsoft's catalog hands back** for that
release, not on the release name:

- **Cache hit** — the file is there and still matches the catalog's size and
  hash: *"Reusing cached media"*, and the build goes straight to the apply.
- **Cache hit, bad size or hash** — the cached file fails its check. It's
  deleted and re-downloaded rather than handed to DISM as a corrupt image.
- **Cache miss** — **Microsoft published a newer build of the same release.**
  The catalog now names a different `.esd` (for example `26200.8653` →
  `26200.9457`, both 25H2), so the cached file doesn't match and the new one
  downloads in full.

That last case is worth knowing about: *"I already built 25H2, why is it
downloading 6 GB again?"* is the catalog moving forward, not a bug. The
resulting parent is simply built from newer media.

**Superseded media is cleaned up after a successful build.** When a newer
download replaces older media for the same release, channel and language, the
builder deletes the older `.esd` once the new parent is done, so the cache
doesn't grow by ~5 GB every time Microsoft refreshes a release. Media for
other languages or releases is left alone. To clear everything, use
**Settings → RESET VM-PILOT** or `.\Reset-VMPilot.ps1 -ResetISO`.

## Settings, updates and reset

The **⚙** button at the top right opens **Settings**. Changes apply and save
immediately, per user, to `%APPDATA%\VM-Pilot\settings.json`.

- **Remember my last choices** *(on by default)*: release, language, mode,
  CPU, RAM and AutoPilot version are restored the next time VM-Pilot opens.
  A saved CPU or RAM value beyond this host's range opens at the slider's
  limit.
- **Check for newer Windows builds** *(on by default)*: see below.
- **Network switch**: the Hyper-V switch new VMs connect to, and
  **CREATE…** for a new External switch. Saved even when Remember my last
  choices is off. See [Selecting the right switch](#selecting-the-right-switch).
- **Export folder**: where Offline collection saves the hash or identifier
  CSV; **BROWSE…** picks another. `C:\Autopilot CSV Collection\` by default.
- **Storage**: how many VMs, parents, media files, catalogs and CSVs VM-Pilot
  has on this PC, and how much space they use.
- **RESET VM-PILOT…**: see [Resetting state](#resetting-state).

### Selecting the right switch

AutoPilot needs the VM on the internet: it has to reach Microsoft to
register, enroll and install apps. VM-Pilot never creates a switch without
asking. It uses the switch picked in **Settings → Network switch**. With
nothing picked, it uses **Default Switch**, then the first **External**
switch. If neither exists, a run stops and points you to Settings rather
than guessing.

| Switch | What the VM gets | Use it when |
|---|---|---|
| **Default Switch** (NAT) | Shares this PC's connection through NAT. Created by Windows; always there unless removed. | Almost always. Works on Wi-Fi, docking stations and most VPNs. |
| **External** | Joins your physical network and gets its own address from your DHCP server. | Your network blocks NAT'd traffic, or the VM must reach on-premises servers or be visible on the LAN. |
| **Internal** | Talks to this PC only. No internet unless someone has set up NAT for it. | Only if you've added NAT yourself; otherwise AutoPilot fails. |
| **Private** | Talks to other VMs only. Never the internet. | Not for AutoPilot. |

**CREATE…** (in Settings, or offered at launch) makes an External switch
named `VM-Pilot External`. It binds to the physical adapter carrying this
PC's default route, skipping VPN adapters. This PC's network drops for a few
seconds while Hyper-V moves the adapter onto the switch. Afterwards the
host's connection runs through a `vEthernet (VM-Pilot External)` adapter;
that's normal. To undo it, delete the switch in Hyper-V Manager →
**Virtual Switch Manager**.

Wi-Fi adapters can be used for an External switch, but some Wi-Fi drivers
and networks don't pass VM traffic. If a VM on an External switch over Wi-Fi
gets no address, use Default Switch instead.

### Update available

Every parent built by 1.0.0 or later gets a small build record next to it
(`Win11-26H2.vhdx.json`: release, language, exact build, source media, build
date). When VM-Pilot opens it refreshes Microsoft's catalog in the background
and compares:

| Dot | Meaning |
| --- | ------- |
| 🟢 **Ready** | Built from the newest build Microsoft offers (tooltip shows the build) |
| 🟡 **Update available** | Microsoft has newer media; the tooltip names both builds and the SETUP button becomes **UPDATE** |
| 🟢 **Ready** · *build not recorded* | Built before builds were tracked; rebuild it once to start tracking |
| 🔴 **Not built** | No parent for this release and language yet |

**To update**, click **UPDATE &lt;release&gt;** → **DOWNLOAD & UPDATE**. The
builder downloads the newer media, hash-checks it, and rebuilds the parent
under the same name. A parent can't be patched in place: VMs built on it use
differencing disks that only hold changes on top of that exact file. So if
VMs were built on the old parent, the wizard lists them and offers **REMOVE
VMs & UPDATE**, which removes them (VM and disk) before the build. Their
Intune / Autopilot / Entra records aren't touched; use **CLEANUP VMs** first if
those need to go too.

Microsoft only refreshes media for the **newest** release (roughly monthly).
Once a release is superseded its catalog stops changing, so older releases
and Windows 10 never show an update.

## In-VM enrollment GUI (Online only)

Once the VM is booted and at OOBE region screen:

1. Press **`Shift+F10`** to open a command prompt.
2. Run **`C:\import.bat`**. On first run it installs
   `Get-WindowsAutopilotImportGUICommunity` from the PowerShell Gallery
   (needs internet in the VM), then launches it.
3. A dark **Autopilot import** window appears with the device serial, the
   **v1 / v2** mode picker, and (v1 only) optional Group Tag and Assigned
   User UPN fields.
4. Pick the mode and start the registration. Live staged progress runs in the
   window; a Microsoft sign-in browser will open — sign in with your Intune
   admin.
5. **v1:** watch the upload + assignment poll. When the script reboots the VM,
   AutoPilot picks up the assigned profile on the next OOBE boot and enrolls
   the device end-to-end without further interaction.
   **v2:** the device identifier is imported; add the device to the Entra
   security group targeted by your Device preparation policy, then reboot the
   VM to restart OOBE.

## Removing tenant records (CLEANUP VMs)

A VM you enrolled in **Online** mode leaves records behind in your tenant —
an Intune managed device, a Windows Autopilot device identity, and an Entra ID
device object — all keyed on the device **serial number**. The **CLEANUP VMs**
dialog can delete those at the same time it removes the local VM:

1. Check the VMs to remove (or use **REMOVE ALL**).
2. Tick **Also remove records from Intune / Autopilot / Entra ID (by serial)**.
   Leave it unchecked to remove the VM locally only.
3. Confirm. VM-Pilot reads each VM's BIOS serial *before* deleting it (the same
   serial Autopilot registered), removes the VM locally, then opens a
   **PowerShell 7** window running `Invoke-VMPilotCloudCleanup.ps1`, which calls
   the `AutopilotCleanup` module's `Invoke-AutopilotCleanup` against those
   serials. At its action menu, choose **[1] Remove records only**.
4. The module signs you in to Microsoft Graph, resolves each serial across all
   three services (Autopilot → Intune → Entra ID), deletes in order, then
   **monitors** removal live in the terminal (*Waiting for 1 of 1 to be removed
   from Intune… ✓ removed…*) until each service confirms the record is gone.

Notes:

- **Records-only, never a wipe.** The VM is being destroyed locally, so there's
  nothing to wipe — pick **[1]** at the menu, not the WIPE options.
- **Why the module's own flow?** Entra ID devices aren't queryable by hardware
  serial (the serial lives in `physicalIds`), so the record is resolved via the
  Autopilot device's Azure AD Device ID. `Invoke-AutopilotCleanup` does that
  resolution and the monitoring; driving the low-level `Remove-*` verbs by
  serial alone would not delete the Entra object.
- **Missing records are a no-op.** An Offline VM whose CSV you never imported
  has no cloud records, so its serial simply reports *not found* per service.
- **Requires PowerShell 7 (`pwsh`)** and the `AutopilotCleanup` module
  (auto-installed from PSGallery on first use). If `pwsh` isn't installed, the
  checkbox is disabled with a note. The Graph sign-in needs an **Intune admin**
  with the same scopes Online enrollment uses.
- **Replication lag:** immediately after an Online enrollment, a just-imported
  device may not yet be deletable from every service; the runner treats a
  not-found as benign, so re-run if a service lags.

## Resetting state

**Settings → RESET VM-PILOT…** removes what VM-Pilot has created on this PC.
It lists everything by category, with sizes; you untick anything to keep,
then confirm an **Are you sure?** prompt before anything is deleted:

| Category | Where | Ticked by default |
| -------- | ----- | ----------------- |
| VMs built by VM-Pilot (VM + `C:\VMs\<name>\`) | Hyper-V | Yes |
| Parent VHDXs and their build records | `C:\VMs\Win11-*.vhdx`, `Win10-*.vhdx` | Yes |
| Downloaded Windows media | `C:\Tools\WinVHDX\*.esd` | Yes |
| Cached Microsoft catalogs | `C:\Tools\WinVHDX\catalogs\` | Yes |
| VM-Pilot settings | `%APPDATA%\VM-Pilot\` | Yes |
| Old community-script cache (0.5.0 and earlier) | `C:\Tools\VMPilot\` | Yes |
| Collected hash / identifier CSVs (`AutoPilotHWID-*.csv`, `AutoPilotID-*.csv`) | The export folder, `C:\Autopilot CSV Collection\` by default | **No**: these are results, not cache |

**Only VM-Pilot's own VMs are ever listed.** A VM counts as VM-Pilot's when
its Notes carry the `Created by VM-Pilot` tag (every VM since 1.0.0), or when
it runs on a differencing disk whose parent is a VM-Pilot parent (catches VMs
from earlier versions). Every other VM on the host is left alone. Records in
Intune / Autopilot / Entra ID are not removed; use **CLEANUP VMs** with *Also
remove records* first if you need those gone.

The same reset from the command line, with the same rules:

```powershell
.\Reset-VMPilot.ps1              # VMs, parents, settings, legacy cache; confirms first
.\Reset-VMPilot.ps1 -ResetISO    # ...plus downloaded media and catalogs
.\Reset-VMPilot.ps1 -IncludeCsv  # ...plus collected CSVs
.\Reset-VMPilot.ps1 -Force       # skip the confirmation
.\Reset-VMPilot.ps1 -Keep ME1    # leave a VM-Pilot VM alone
```

It self-elevates. Earlier versions removed every VM not on a hard-coded keep
list; that list is gone, since VM-Pilot can now tell its own VMs apart.

## Theme

Every window VM-Pilot shows — the main window, the Hyper-V prompts, the ISO
wizard, the VM Cleanup dialog and every confirm in between — is built from one
ResourceDictionary held in `$script:ThemeXaml` and spliced into each window's
`<Window.Resources>` at the `<!-- @THEME@ -->` token by `Get-ThemedXaml`. Load
windows with `New-ThemedWindow` rather than `XamlReader::Load` so they pick it
up. Splicing before parse is deliberate: `StaticResource` only resolves against
resources that already exist when the tree is built, so merging a dictionary
afterwards is too late, and a loose script has no `pack://` URI to reference.

The dictionary is ported from
[`Get-WindowsAutopilotImportGUICommunity`](https://github.com/markorr321/Get-WindowsAutopilotImportCommunity)'s
`src\Themes\Dark.xaml`, so the two tools read as one family on a technician's
bench. Everything is hand-templated because WPF's stock templates are
light-themed — a plain `Background` setter still leaves CheckBoxes, ListBox
rows and ScrollBars grey-on-white.

Two rules worth keeping:

- **No implicit `<Style TargetType="TextBlock">`.** An implicit TextBlock style
  also applies to the TextBlock a `ContentPresenter` generates for string
  content, so a `Foreground` or `FontSize` setter there silently overrides
  every button and segmented-control template — an unchecked `Segment` would
  render white instead of `#A8A8A8`. Text styling is keyed only; windows
  inherit `Foreground` and `FontFamily` from the `Window` element.
- **Don't set `Foreground` locally on a themed control.** A local value
  outranks the style's trigger setters, which freezes hover and checked states
  (this is why `Update-VmList` builds its CheckBoxes without one).

`Show-VMPilotDialog` replaces `[System.Windows.MessageBox]` everywhere. It
takes `-Title`, `-Message`, an optional selectable monospaced `-Detail` block,
`-PrimaryText` / `-SecondaryText`, `-Danger` for destructive confirms, and
`-Owner`; it returns `'Primary'`, `'Secondary'` or `'Closed'`. Enter confirms,
Esc cancels when a secondary button is present.

## Output locations

| Mode    | Location                                                                  |
| ------- | ------------------------------------------------------------------------- |
| Offline | The export folder on the host (**Settings → Export folder**, `C:\Autopilot CSV Collection\` by default) — `AutoPilotHWID-<serial>.csv` (v1) or `AutoPilotID-<serial>.csv` (v2). |
| Online  | Imported directly into your Intune tenant; the CSV exists only inside the VM at `C:\HWID\` and is discarded with the VM. |

## PowerShell 7 only

VM-Pilot requires **PowerShell 7** (`pwsh.exe`). The manifest declares
`PowerShellVersion = '7.0'` and `CompatiblePSEditions = @('Core')`, so
importing it under Windows PowerShell 5.1 fails up front with a clear error
rather than misbehaving later, and `Start-VMPilot` always launches the GUI
with `pwsh.exe`.

Install PowerShell 7 with `winget install --id Microsoft.PowerShell`, or from
<https://aka.ms/powershell>.

**The in-VM scripts are the exception.** `VMPilotCollect.ps1` runs inside the
VM under the Windows PowerShell 5.1 that ships in the image — there is no
`pwsh` there, and installing one into a throwaway VM isn't worth it (the
Gallery import GUI that `C:\import.bat` fetches targets 5.1 for the same
reason). Keep it 5.1-compatible, and keep its **UTF-8 BOM**: 5.1 reads a
BOM-less file as Windows-1252 and chokes on the non-ASCII characters. Some
editors silently re-save without a BOM, so save as "UTF-8 with BOM" when you
edit it.

## Troubleshooting

- **VM doesn't boot to OOBE / never auto-shuts-down (Offline)** — mount the
  child VHDX manually and check `C:\HWID\collection.log` for the script's
  output. Usually a hash-collection error.
- **A bundled `.ps1` shows a parser error ("missing `}`", "Try is missing
  its Catch")** — almost always a Windows PowerShell 5.1 encoding problem.
  The scripts are UTF-8 **with a BOM** so 5.1 reads them correctly; if you
  edit one and your editor strips the BOM, 5.1 re-reads it as Windows-1252
  and mis-tokenizes non-ASCII characters (em-dashes, etc.). Fix: re-save the
  file as **"UTF-8 with BOM"**, or run it under `pwsh` (PowerShell 7). See
  [PowerShell 7 only](#powershell-7-only).
- **Sign-in succeeds but upload returns 403** — your account doesn't have
  the `DeviceManagementServiceConfig.ReadWrite.All` scope granted in your
  tenant. Have an admin grant consent.
- **Online v1 imports + syncs but doesn't reboot** — the community script
  only reboots when run with all three of `-Online -Assign -Reboot`. The
  in-VM `Get-WindowsAutopilotImportGUICommunity` GUI passes them for v1; if
  you've forked it or run the community script by hand, check for `-Assign`.
- **Build fails with "The handle is invalid"** — fixed in 0.7.1. Media is
  downloaded with **BITS** (which is what feeds the live percentage on the
  progress bar); a broken or disabled BITS service used to surface as
  `0x80070006 E_HANDLE` and kill the build. The builder now catches any BITS
  failure, warns, and falls back to a streaming `HttpClient` download that
  reports progress the same way, so the build completes either way. The same
  error code could also come from `Mount-VHD` racing VDS during the apply,
  which the builder now waits out. On an older version, upgrade with
  `Update-Module VM-Pilot`.
- **Build re-downloads media you've already got** — expected when Microsoft
  publishes a newer build of that release; see
  [Media caching](#media-caching).
- **Rebuild blocked / cached VHDX is locked** — a test VM is still using
  the parent as its differencing disk. The builder now refuses to delete a
  parent any VM depends on (and names the VM in the error) rather than
  corrupting that VM; remove those VMs via **CLEANUP VMs** first, then
  rebuild. If it's just attached/mounted in Explorer or Disk Management,
  close that and rebuild — the builder dismounts and retries on its own.

## Credits

Full attribution and licensing for everything VM-Pilot leans on is in
[LICENSE](LICENSE) under **Third-party components**. None of it is bundled
here — each piece is installed from the PowerShell Gallery at runtime, direct
from its publisher.

- **AutoPilot upload + assignment polling** — Andrew Taylor's community fork
  of `Get-WindowsAutopilotInfo`, itself forked from the original by **Michael
  Niehaus**: https://github.com/andrew-s-taylor/WindowsAutopilotInfo
  (**GPL-3.0**)
- **VM provisioning** — ported from [`HyperV.VMFactory`](https://github.com/SasStu/HyperV.VMFactory)
  by **Sascha Stumpler** — the Gen-2 / Secure Boot / vTPM VM that VM-Pilot
  boots from the parent VHDX. Included in VM-Pilot under its **MIT** license
  (notice in [LICENSE](LICENSE)); earlier versions installed the module.
- **Tenant record cleanup (Intune / Autopilot / Entra ID)** — `AutopilotCleanup`
  by Mark Orr: https://github.com/markorr321/Autopilot-Cleanup (**MIT**)
- **Windows media catalog approach** — **David Segura**
  ([@OSDeploy](https://github.com/OSDeploy)), author of **OSDCloud**. VM-Pilot
  0.7.x resolved media through his [`OSD`](https://github.com/OSDeploy/OSD)
  module; the current resolver follows his OSDCloud design (Microsoft's
  `products.xml`, refreshed from the Update Metadata Service, plus per-build
  snapshots) and was built on his recommendation. No OSD code is included; the
  24H2, 25H2 and Windows 10 22H2 snapshots come from his catalog collection.
  Please star and support the project: https://github.com/OSDeploy/OSD
- **Original CLI workflow that this replaced** —
  https://github.com/markorr321/HyperPilot-Offline-HWID-Collection-Workflow
