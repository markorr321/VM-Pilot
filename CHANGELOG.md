# Changelog

All notable changes to VM-Pilot. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [1.0.0] — unreleased

Everything since the published 0.7.1. It folds together what was developed
as 0.8.0 and 0.9.0, neither of which was published.

**Highlights**

- No third-party modules are installed on the host any more: OSD and
  HyperV.VMFactory are both gone.
- Windows 11 **26H2** and Windows 10 **22H2**, in any of Microsoft's
  **38 languages**.
- New **⚙ Settings** dialog with remembered choices, an update check, a
  storage summary and a one-click **Reset VM-Pilot**.
- Parents built from older media are flagged **Update available** and can be
  rebuilt in place.
- Pick the VM's **network switch** in Settings, or create an External one;
  a host with no switch that reaches the internet is offered one at launch.
- **CPU and RAM sliders**, with the host's free memory and disk shown live.

### Added

#### Windows media straight from Microsoft
- New `VMPilotMediaCatalog.ps1` resolves install media from Microsoft's own
  `products.xml` catalog, the one the Media Creation Tool reads.
- The current catalog is fetched live from Microsoft's Update Metadata
  Service (`fe3.delivery.mp.microsoft.com`). The download is checked against
  the size and SHA256 the service publishes before it's used.
- Per-release catalog snapshots ship in `catalogs\`, because Microsoft's
  service only ever returns the newest release. For each release, the newest
  build on disk wins, and every catalog fetched is cached in
  `C:\Tools\WinVHDX\catalogs`.
- If Microsoft can't be reached, builds carry on with the catalogs already
  on disk.

#### Releases and languages
- **Windows 11 26H2** (build 26300).
- **Windows 10 22H2** (build 19045), the final Windows 10 release. Microsoft's
  catalog serves the December 2023 media, and the wizard notes that Windows 10
  left support in October 2025.
- **LANGUAGE** dropdown listing the 38 languages Microsoft publishes, read
  from the catalog. The builder takes `-OSLanguage`.
- One parent VHDX per release **and** language. English keeps the existing
  names (`Win11-25H2.vhdx`); other languages add a suffix
  (`Win11-25H2-de-de.vhdx`); Windows 10 parents are
  `Win10-22H2[-<language>].vhdx`.
- `-Release Win10-22H2` on the command line.

#### Settings
- **⚙** button at the top right opens a **Settings** dialog. Changes save
  immediately to `%APPDATA%\VM-Pilot\settings.json`.
- **Remember my last choices**: release, language, mode, CPU, RAM and
  AutoPilot version come back on launch.
- **Check for newer Windows builds**: on/off switch for the update check.
- **Network switch**: the Hyper-V switch new VMs connect to, labelled by
  kind (NAT, External, Internal, Private) with a note on whether AutoPilot
  can work over it. **CREATE…** makes an External switch named
  `VM-Pilot External` on the adapter carrying the host's default route
  (skipping VPN adapters), after warning that the network drops for a few
  seconds.
- **Export folder**: where Offline collection saves its CSV, picked with
  **BROWSE…**. Defaults to `C:\Autopilot CSV Collection`.
- **Storage**: counts and sizes of VMs, parents, media, catalogs and CSVs.

#### Update available
- The builder writes a build record next to each parent
  (`Win11-26H2.vhdx.json`: release, language, exact build, source media, build
  date).
- On launch, VM-Pilot refreshes Microsoft's catalog in the background. A
  parent built from older media gets an amber **Update available** dot. The
  tooltip names both builds, and the SETUP button becomes **UPDATE**.
- The update wizard (**DOWNLOAD & UPDATE**) rebuilds the parent from the
  newer media. If VMs were built on the old parent, it lists them and offers
  **REMOVE VMs & UPDATE**, since their differencing disks can't survive the
  parent being replaced.

#### Reset VM-Pilot
- **RESET VM-PILOT…** in Settings removes everything VM-Pilot created, by
  category, with item counts and sizes:
  - VMs built by VM-Pilot
  - parent VHDXs and their build records
  - downloaded Windows media
  - cached catalogs
  - settings
  - the old community-script cache (0.5.0 and earlier)
  - collected CSVs (**off** by default)
- Each category can be unticked. An **"Are you sure?"** confirmation comes
  before anything is deleted, and progress is shown while it runs.
- Only VM-Pilot's own VMs are ever included. New VMs are tagged
  `Created by VM-Pilot` in their Hyper-V Notes, and VMs from earlier versions
  are recognised because they run on a VM-Pilot parent. Every other VM on the
  host is left alone.

#### Network switch
- With no switch picked in Settings, VMs use **Default Switch**, then the
  first **External** switch. With neither, a run stops and points to
  Settings instead of using a switch with no internet.
- At launch, after the Hyper-V check, a host with no switch that reaches
  the internet is offered **CREATE SWITCH**; **NOT NOW** opens the main
  window anyway.

#### Host resources
- **CPU CORES** and **RAM** sliders replace the radio buttons: 1 core up to
  the host's logical cores, and 4 GB up to the host's RAM less 2 GB. A
  saved value outside this host's range opens at the slider's limit.
- A status line under the sliders shows free memory and free space on the
  `C:\VMs` drive, refreshed every 5 seconds. It turns amber when the RAM
  setting is more than the host has free, the host has under 16 GB, or the
  drive is short for a new VM (~10 GB) or a parent build (~30 GB). Runs and
  builds that won't fit ask before starting.
- **DISK SIZE** slider in the install-media wizard (30–50 GB, default 50,
  remembered): the most the parent VHDX, and every VM built on it, can
  grow. The builder's `-SizeGB` is validated to 30–50.

#### Other
- New `VMPilotState.ps1`, shared by the GUI, the builder and
  `Reset-VMPilot.ps1`: settings, build records, which VMs are VM-Pilot's, the
  reset inventory and the update check.
- Dark dropdown style in the shared theme.

### Changed

- **The CSV's saved location is shown in a popup** with **OPEN FOLDER**,
  instead of in a block under the serial that the main window no longer
  had room for.
- **The main button says CREATE VM in every mode.** Online reads
  **CREATE VM**, not COLLECT & UPLOAD, because the import happens later,
  inside the VM. Offline reads **CREATE VM & COLLECT HWID** or
  **CREATE VM & COLLECT IDENTIFIER**.
- **GROUP TAG is a dropdown of recent tags**, beside **AUTOPILOT VERSION**
  and the same height as its buttons. Type a new tag or pick one of the
  last 10 used.
- **Main window layout**: **MODE | LANGUAGE** on the top row, then
  **WINDOWS RELEASE** on its own full-width row with four releases (Win11
  26H2 / 25H2 / 24H2, Win10 22H2). The status dot and the SETUP button follow
  both release and language.
- **Download checks**:
  - **24H2 and Windows 10 downloads are now hash-checked.** Their catalogs
    publish SHA1 only; earlier versions read only SHA256, so these went
    unverified.
  - Downloads and cached media are checked against the catalog's size
    before the hash pass.
- **Edition selection** uses `EditionId` (`Professional` / `Core`) instead
  of the image's display name, so it works in every language.
- **Media supplied with USE EXISTING ISO** is checked for language as well as
  release, and rejected on a mismatch.
- **Older downloads are deleted** after a successful build that replaces
  them: same release, channel and language, older build. The cache no longer
  grows by ~5 GB every time Microsoft refreshes a release.
- **`bcdboot`**: the builder runs the host's `bcdboot.exe` first (it
  handles every Windows 11 image), falling back to the image's own for
  Windows 10. Windows error pop-ups are suppressed while it runs, so a
  failed attempt returns an exit code instead of a modal box.
- **VM memory is bounded by the RAM slider.** VMs start at the slider
  value, never grow past it, and give memory back down to 2 GB. Before,
  dynamic memory allowed 0.5 GB to 1 TB, so a VM could grow far beyond
  its setting.
- **Parent disk size** defaults to 50 GB, down from a fixed 64 GB.
- **No network switch is picked by list order.** VMs used Default Switch,
  else whichever switch Hyper-V listed first, which could be an Internal
  or Private one with no internet.
- **VM creation** uses the built-in Hyper-V cmdlets, ported from
  HyperV.VMFactory: Gen 2, Secure Boot, vTPM, nested virtualization, guest
  services, 1920×1080, disk-first boot. The resulting VM is configured as
  before.
- **`Reset-VMPilot.ps1`** uses the same rules as the GUI's reset:
  - the hard-coded keep list is gone
  - adds `-IncludeCsv`
  - also clears settings, and catalogs with `-ResetISO`
  - `-Keep` now only exempts specific VM-Pilot VMs
- **Running from a clone**: `Import-Module .\VM-Pilot.psd1` and then
  `Start-VMPilot`.

### Removed

- **OSD module dependency.** No more `Install-Module OSD` or NuGet-provider
  bootstrap on the media path.
- **HyperV.VMFactory module dependency.** Its VM-creation code is now part
  of VM-Pilot.
- **`VMPilot.bat`.** `Start-VMPilot` is the only way to launch VM-Pilot.
  PowerShell 7 is still enforced by the module manifest.
- The Intune / Autopilot / Entra ID note in the Reset dialog.

### Fixed

- **Offline collection failed with "Cannot validate argument on parameter
  'InputObject'. The argument is null."** when the parent disk was 50 GB or
  smaller: copying the CSV back looked for a partition over 50 GB.
- **The serial number was unreadable after a run**, drawn under the bottom
  buttons, and the saved-to path was cut off. The form above had grown
  taller than the fixed-height window allowed for.
- **Builds stalled on a "Bad Image" (0xc0e90002) dialog** on a 26300
  host until OK was clicked: the image's `bcdboot` loaded a `bcrypt.dll`
  the host couldn't run.
- **SETUP wizard stuck open after a successful build, with CLOSE not
  responding.** The automatic close ran on the wrong thread and failed. It now
  runs on the UI thread, and closing the wizard never waits on the build.
- **Windows 10 builds on a Windows 11 host failed with "bcdboot failed with
  exit 193".** The host's newer `bcdboot` expects boot files that Windows 10
  media doesn't have.
- **Windows 10 parent named `build19041-<lang>.vhdx`.** DISM reports the
  22H2 image as build 19041, so it wasn't recognised as Windows 10 22H2.
- **A failed build left a half-built VHDX behind.** Under its parent name it
  could show up as Ready. It's now deleted.
- **A VM that failed partway through creation was left behind**, blocking a
  retry with the same name. It's now removed.
- **Reset stopped with "Cannot bind argument to parameter 'Name' because it
  is an empty string"** when the VMs category was unticked or empty.
- **CLEANUP VMs could delete a file in `C:\VMs` that shared a VM's name.**
  Only folders are removed now.

### Notes and known limitations

- **Updates appear only for the newest release** (26H2 today). Microsoft
  stops refreshing media for a release once a newer one ships, so 25H2, 24H2
  and Windows 10 never show **Update available**.
- **Parents built before build records existed** show
  **Ready · build not recorded** until they're rebuilt once.
- **Windows 10 22H2 VMs start unpatched**, from the December 2023 media.
  That's fine for capturing a hardware hash; patch the VM if you keep it.
- **Supplied Windows 10 media from the same 19041 family** (20H2, 21H1, 21H2)
  can't be told apart from 22H2 by its image header. Downloaded media is
  always 22H2.
- **Catalog snapshot sources:** the 24H2, 25H2 and Windows 10 22H2 snapshots
  in `catalogs\` come from David Segura's OSDCloud catalog collection; the
  26H2 snapshot was fetched from Microsoft directly. They contain metadata
  only (file names, sizes, hashes, URLs), no Windows software.

### Credits

- **David Segura** ([@OSDeploy](https://github.com/OSDeploy)): the catalog
  approach follows his OSDCloud design, on his recommendation.
- **Sascha Stumpler**: VM creation is ported from
  [HyperV.VMFactory](https://github.com/SasStu/HyperV.VMFactory) under its MIT
  license (notice in `LICENSE`).

### Commits

| Commit | Summary |
| ------ | ------- |
| `7dc292c` | Drop OSD and HyperV.VMFactory dependencies, add 26H2 |
| `614dd44` | Language selection and Windows 10 22H2 |
| `1c3f326` | Fix Windows 10 22H2 builds on a Windows 11 host |
| `9486104` | Settings dialog, Reset VM-Pilot, and Update available |
| `13ee2ff` | Fix Reset VM-Pilot stopping on an empty VM name |
| `36c15ca` | Remove `VMPilot.bat`; `Start-VMPilot` is the only launcher |
| `a022499` | Shorten the main window subtitle to one line |
| `ccb742e` | Run the host's bcdboot first; suppress loader pop-ups |
| `5d6cf92` | Replace CPU and RAM radio buttons with sliders |
| `eca69d3` | Show host memory and disk space; warn before runs that won't fit |
| `07d4fc2` | Choose the VM network switch in Settings; offer one at launch |
| `f617406` | Bound VM dynamic memory to the RAM slider |
| `d69400c` | Choose the parent disk size in the build wizard (30–50 GB) |
| `cbfae0c` | Shorten the disk size hint to one line |

Not yet committed: export folder setting, saved-CSV popup, recent group
tags, and the main-window layout fixes.

## [0.7.1] — published

Current PowerShell Gallery release and `main` branch. See the release notes
in `VM-Pilot.psd1` for 0.7.1 and earlier.
