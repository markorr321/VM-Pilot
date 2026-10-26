<#
.SYNOPSIS
  Downloads Windows 11 (26H2, 25H2, 24H2) or Windows 10 (22H2) install media
  from Microsoft, in any of Microsoft's published languages, and builds a
  Gen-2/UEFI VHDX from it.

.DESCRIPTION
  With no media parameters the download is fully automatic. Media resolves
  from Microsoft's own products.xml catalog -- the one the Media Creation Tool
  reads -- via VMPilotMediaCatalog.ps1: a direct dl.delivery.mp.microsoft.com
  URL plus the expected size and hash. The current release's catalog is
  fetched live from Microsoft's Update Metadata Service; older releases
  resolve from catalog snapshots bundled in catalogs\. No third-party module
  is involved. (This replaced the OSD module's Get-FeatureUpdate, which in
  turn replaced the old Fido page-scraping path.)

  The catalog serves an .esd. DISM applies an .esd directly, so that path skips
  the ISO mount entirely. A hand-supplied .iso still works via -IsoPath /
  -PickIso and is mounted as before.

.EXAMPLE
  # Fully automatic: download 25H2 media and build C:\VMs\Win11-25H2.vhdx
  .\Get-Win11VHDX.ps1

.EXAMPLE
  # Same, for 26H2 -> C:\VMs\Win11-26H2.vhdx. Parents for each release coexist.
  .\Get-Win11VHDX.ps1 -Release 26H2

.EXAMPLE
  # German media -> C:\VMs\Win11-26H2-de-de.vhdx. en-us parents keep the plain
  # name; every other language gets a suffix, so languages coexist too.
  .\Get-Win11VHDX.ps1 -Release 26H2 -OSLanguage de-de

.EXAMPLE
  # Windows 10 22H2, the final Windows 10 release -> C:\VMs\Win10-22H2.vhdx
  .\Get-Win11VHDX.ps1 -Release Win10-22H2

.EXAMPLE
  .\Get-Win11VHDX.ps1 -Release 25H2 -Edition Pro -OutVhdx C:\VMs\Win11-25H2.vhdx

.EXAMPLE
  # Browse to an existing ISO with a file picker instead of downloading.
  # The VHDX is auto-named after the Windows release detected inside the
  # picked ISO (e.g. C:\VMs\Win11-25H2.vhdx) unless you pin -OutVhdx:
  .\Get-Win11VHDX.ps1 -PickIso

.NOTES
  The catalog approach follows David Segura's (@OSDeploy) OSDCloud, which
  VM-Pilot previously depended on for media. Go star it:
  https://github.com/OSDeploy/OSD
#>
[CmdletBinding()]
param(
    # Keep in step with $VMPilotReleases in VMPilotMediaCatalog.ps1 (a
    # ValidateSet has to be literal, and the catalog file isn't loaded yet).
    [ValidateSet('26H2','25H2','24H2','Win10-22H2')] [string]$Release = '25H2',
    [ValidateSet('Home','Pro')]  [string]$Edition  = 'Pro',
    # Licensing channel for downloaded media. Retail is the default because it
    # assumes no volume-licensing agreement; pass Volume if you hold one.
    [ValidateSet('Retail','Volume')] [string]$OSActivation = 'Retail',
    # Media language, in the catalog's culture form (en-us, de-de, fr-fr, ...).
    # Deliberately not ValidateSet'd here -- Microsoft's catalog owns the
    # authoritative list, and a miss reports every language it does carry.
    [string]$OSLanguage = 'en-us',
    # Maximum size of the dynamic VHDX; VMs built on it inherit this. Applied
    # Windows takes about 20 GB, so 30 is the floor that leaves room to update.
    [ValidateRange(30, 50)] [int]$SizeGB = 50,
    [string]$WorkDir  = 'C:\Tools\WinVHDX',
    [string]$OutVhdx  = "C:\VMs\Win11-$Release.vhdx",
    # Pre-supplied media. If provided, skips the download entirely and
    # DISM-applies the existing file. Lets the GUI feed media from any source
    # (Microsoft Software Download page, Visual Studio, VLSC, USB, etc.).
    # An .iso is mounted; an .esd/.wim is applied directly.
    [string]$IsoPath,
    # Pop a Windows "Open file" dialog to pick the media interactively. Sets
    # $IsoPath from whatever the user selects, then follows the same
    # supplied-media path as -IsoPath (skips the download).
    [switch]$PickIso
)

$ErrorActionPreference = 'Stop'

# Catalog lookup, the release table ($VMPilotReleases) and parent naming.
. (Join-Path $PSScriptRoot 'VMPilotMediaCatalog.ps1')
# Parent build records (what each parent was built from, for update checks).
. (Join-Path $PSScriptRoot 'VMPilotState.ps1')

# Captured before anything can reassign $Release (the detect step below does).
# Distinguishes "caller asked for this release" from "caller took the default",
# which decides whether a release mismatch in supplied media is an error.
# Same for the language.
$releaseWasExplicit  = $PSBoundParameters.ContainsKey('Release')
$languageWasExplicit = $PSBoundParameters.ContainsKey('OSLanguage')
$OSLanguage = $OSLanguage.ToLowerInvariant()

# --- Admin check ---------------------------------------------------------
$me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Run this from an elevated PowerShell — VHDX mount + DISM require admin."
}

# --- Optional ISO file picker -------------------------------------------
# If -PickIso was requested (and no explicit -IsoPath given), show a native
# Open-file dialog so the user can browse to the ISO they want to convert.
# OpenFileDialog requires an STA thread; PowerShell isn't guaranteed to run
# STA (e.g. -MTA, or pwsh on some hosts), so run the dialog on a dedicated
# STA thread when needed.
if ($PickIso -and -not $IsoPath) {
    Add-Type -AssemblyName System.Windows.Forms

    $showDialog = {
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title  = 'Select the Windows install media to convert'
        $dlg.Filter = 'Windows install media (*.iso;*.esd;*.wim)|*.iso;*.esd;*.wim|All files (*.*)|*.*'
        $dlg.Multiselect = $false
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $dlg.FileName
        }
    }

    if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -eq 'STA') {
        $picked = & $showDialog
    } else {
        $picked = $null
        $t = [System.Threading.Thread]::new([System.Threading.ThreadStart]{ $script:picked = & $showDialog })
        $t.SetApartmentState('STA')
        $t.Start()
        $t.Join()
    }

    if (-not $picked) { throw "No ISO selected — cancelled." }
    $IsoPath = $picked
    Write-Host "Selected ISO: $IsoPath"
}

New-Item -ItemType Directory -Force $WorkDir            | Out-Null
New-Item -ItemType Directory -Force (Split-Path $OutVhdx) | Out-Null

# --- Resolve install media ----------------------------------------------
# If -IsoPath was supplied (e.g. a hand-picked ISO from the SETUP wizard), use
# that and skip the download flow entirely.
if ($IsoPath) {
    if (-not (Test-Path $IsoPath -PathType Leaf)) {
        throw "Supplied -IsoPath does not exist: $IsoPath"
    }
    $media = $IsoPath
    Write-Host "Using supplied ISO: $media"
} else {
    # --- Resolve media from Microsoft's catalog --------------------------
    # Refresh first so the newest release (and any newer build of it) is
    # picked up; on failure the bundled/cached snapshots still resolve.
    $catalogCache = Join-Path $WorkDir 'catalogs'
    Write-Host "Updating media catalog from Microsoft..."
    $null = Update-VMPilotMediaCatalog -CacheDir $catalogCache

    Write-Host "Resolving $($VMPilotReleases[$Release].Label) $OSActivation ($OSLanguage) from Microsoft's catalog..."
    $fu = Get-VMPilotMediaEntry -Release $Release -OSActivation $OSActivation -OSLanguage $OSLanguage `
              -CatalogDir @((Join-Path $PSScriptRoot 'catalogs'), $catalogCache)
    Write-Host "Catalog match: $($fu.Name)"

    # Strongest hash the catalog publishes for this entry: SHA256 from 25H2
    # on, SHA1 for 24H2. Every entry so far carries one or the other.
    $hashAlg      = if ($fu.Sha256) { 'SHA256' } elseif ($fu.Sha1) { 'SHA1' } else { $null }
    $expectedHash = if ($fu.Sha256) { $fu.Sha256 } else { $fu.Sha1 }

    $media = Join-Path $WorkDir $fu.FileName

    # Reuse a previous download only when it still matches the catalog size
    # and hash. A truncated or superseded file would otherwise surface much
    # later as an opaque DISM failure.
    $needDownload = $true
    if (Test-Path $media -PathType Leaf) {
        if ((Get-Item $media).Length -ne $fu.Size) {
            Write-Warning "Cached media is not the size Microsoft's catalog lists - re-downloading."
            Remove-Item $media -Force
        } elseif ($hashAlg) {
            Write-Host "Verifying cached media..."
            if ((Get-FileHash -Path $media -Algorithm $hashAlg).Hash -ieq $expectedHash) {
                Write-Host "Reusing cached media: $media"
                $needDownload = $false
            } else {
                Write-Warning "Cached media failed its $hashAlg check - re-downloading."
                Remove-Item $media -Force
            }
        } else {
            # No catalog hash to check against, so the size-matched file is
            # taken on trust. Delete it and re-run, or use -PickIso, if you
            # suspect it.
            Write-Host "Reusing cached media (unverified - no catalog hash): $media"
            $needDownload = $false
        }
    }

    if ($needDownload) {
        Write-Host "Downloading media -> $media"
        # Use BITS so we can emit real % progress that the GUI parses and shows
        # on its progress bar. Falls back to Invoke-WebRequest if BITS is broken
        # or unavailable (rare — BITS is a default Windows service).
        $useBits = $true
        try { Import-Module BitsTransfer -ErrorAction Stop } catch { $useBits = $false }

        # Content length as reported by the transfer, used for the completeness
        # check below. 0 means "never learned it".
        $totalBytes = 0

        if ($useBits) {
            $bitsJob = $null
            try {
                $bitsJob = Start-BitsTransfer -Source $fu.Url -Destination $media -DisplayName 'VMPilot-Win11Media' -Asynchronous
                # BITS reports BytesTotal as BG_SIZE_UNKNOWN ([uint64]::MaxValue,
                # 18446744073709551615) until the server's headers arrive -- which
                # is exactly what the first poll sees while the job is still
                # Connecting/Queued. Dividing that by 1MB yields 17592186044416,
                # which overflows [int] and used to abort the whole build. Treat
                # the sentinel as "size not known yet" and keep going; a real
                # total lands within a poll or two.
                $sizeUnknown = [uint64]::MaxValue
                while ($bitsJob.JobState -in 'Transferring','Connecting','Queued') {
                    $b = [uint64]$bitsJob.BytesTransferred
                    $t = [uint64]$bitsJob.BytesTotal
                    if ($t -gt 0 -and $t -ne $sizeUnknown) {
                        $totalBytes = $t
                        $pct = [int](($b / $t) * 100)
                        $cur = [int64]($b / 1MB)
                        $tot = [int64]($t / 1MB)
                        Write-Host "Download progress: $pct% ($cur / $tot MB)"
                    } else {
                        Write-Host "Download progress: unknown ($([int64]($b / 1MB)) MB so far)"
                    }
                    Start-Sleep -Seconds 2
                }
                if ($bitsJob.JobState -eq 'Transferred') {
                    Complete-BitsTransfer -BitsJob $bitsJob
                    Write-Host "Download progress: 100%"
                } else {
                    $errDesc = $bitsJob.ErrorDescription
                    Remove-BitsTransfer -BitsJob $bitsJob -ErrorAction SilentlyContinue
                    throw "BITS transfer ended in state '$($bitsJob.JobState)': $errDesc"
                }
            } catch {
                # BITS failed (E_HANDLE, service error, transfer failure). Clean up
                # the job and fall through to Invoke-WebRequest below.
                if ($bitsJob) {
                    Get-BitsTransfer -JobId $bitsJob.JobId -ErrorAction SilentlyContinue |
                        Remove-BitsTransfer -ErrorAction SilentlyContinue
                }
                Write-Warning "BITS transfer failed ($($_.Exception.Message)) — falling back to Invoke-WebRequest."
                $useBits = $false
            }
        }
        if (-not $useBits) {
            $client   = [System.Net.Http.HttpClient]::new()
            $client.Timeout = [System.Threading.Timeout]::InfiniteTimeSpan
            $response = $null
            try {
                $response = $client.GetAsync($fu.Url, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
                $response.EnsureSuccessStatusCode() | Out-Null
                $contentLength = $response.Content.Headers.ContentLength
                if ($contentLength) { $totalBytes = [uint64]$contentLength }
                $responseStream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
                $fs  = [System.IO.FileStream]::new($media, [System.IO.FileMode]::Create,
                           [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, 1MB)
                $buf = [byte[]]::new(1MB)
                $downloaded = [uint64]0
                $lastPct = -1
                $lastMB  = 0
                try {
                    while (($read = $responseStream.Read($buf, 0, $buf.Length)) -gt 0) {
                        $fs.Write($buf, 0, $read)
                        $downloaded += [uint64]$read
                        if ($totalBytes -gt 0) {
                            $pct = [int](($downloaded / $totalBytes) * 100)
                            if ($pct -ne $lastPct) {
                                $cur = [int64]($downloaded / 1MB)
                                $tot = [int64]($totalBytes / 1MB)
                                Write-Host "Download progress: $pct% ($cur / $tot MB)"
                                $lastPct = $pct
                            }
                        } else {
                            $curMB = [int64]($downloaded / 1MB)
                            if ($curMB -ge $lastMB + 100) {
                                Write-Host "Download progress: unknown ($curMB MB so far)"
                                $lastMB = $curMB
                            }
                        }
                    }
                } finally {
                    $fs.Close()
                    $responseStream.Close()
                }
            } finally {
                if ($response) { $response.Dispose() }
                $client.Dispose()
            }
        }

        # Completeness check: did we get every byte the catalog promised? This
        # catches a truncated transfer cheaply, before the hash pass. It proves
        # nothing about tampering; only the hash does. The catalog size is
        # authoritative; the server's figure is the fallback.
        $expectedBytes = if ($fu.Size -gt 0) { $fu.Size } else { $totalBytes }
        if ($expectedBytes -gt 0) {
            $onDisk = (Get-Item $media).Length
            if ($onDisk -ne $expectedBytes) {
                Remove-Item $media -Force -ErrorAction SilentlyContinue
                throw "Downloaded media is incomplete: got $onDisk bytes, expected $expectedBytes. The file was deleted - re-run to retry."
            }
            Write-Host "Download size verified ($onDisk bytes)."
        }

        # Verify against the catalog hash before spending 10 minutes applying
        # a corrupt image. Delete on mismatch so a re-run starts clean rather
        # than "reusing" the bad file.
        if ($hashAlg) {
            Write-Host "Verifying $hashAlg..."
            $actualHash = (Get-FileHash -Path $media -Algorithm $hashAlg).Hash
            if ($actualHash -ine $expectedHash) {
                Remove-Item $media -Force -ErrorAction SilentlyContinue
                throw "Downloaded media failed $hashAlg verification (expected $expectedHash, got $actualHash). The file was deleted - re-run to retry."
            }
            Write-Host "$hashAlg verified."
        } else {
            # Say so plainly rather than letting silence imply a passed check --
            # the size still matched the catalog either way.
            Write-Warning "Microsoft's catalog published no hash for this media - skipping hash verification."
        }
    }
}

# --- Suppress shell popups for the duration of the build ----------------
# Mounting the ISO and partitioning/formatting the fresh VHDX both make the
# Windows shell pop dialogs: AutoPlay when the ISO gets a drive letter, and
# "You need to format the disk in drive X:" for the raw VHDX volumes. Those
# popups steal focus and can interrupt Format-Volume mid-build (the failure
# seen when building from the GUI wizard). Stop Shell Hardware Detection --
# the service behind AutoPlay and the format prompt -- for the whole build
# and restore it in the finally block below, so it always comes back even if
# the build throws. `mountvol /N` (further down) adds belt-and-suspenders
# against auto-lettering races during partitioning.
$shellHW           = Get-Service -Name ShellHWDetection -ErrorAction SilentlyContinue
$shellHWWasRunning = [bool]($shellHW -and $shellHW.Status -eq 'Running')

# Set once New-VHD has made the output file, and once the build is done; the
# finally block removes a created-but-unfinished VHDX.
$vhdxCreated  = $false
$vhdxComplete = $false

try {
if ($shellHWWasRunning) { Stop-Service -Name ShellHWDetection -Force -ErrorAction SilentlyContinue }

# --- Locate the Windows image -------------------------------------------
# An ISO has to be mounted so we can reach sources\install.wim|esd. Media from
# Microsoft's Feature Update catalog is already a standalone .esd -- it IS the
# image container, so DISM reads it directly and no mount is needed.
$mountedIso = $false
if ([System.IO.Path]::GetExtension($media) -ieq '.iso') {
    Write-Host "Mounting ISO..."
    $isoMount  = Mount-DiskImage -ImagePath $media -PassThru
    $mountedIso = $true
    $isoDrive  = ($isoMount | Get-Volume).DriveLetter
    $sources   = "${isoDrive}:\sources"
    $installImg = Get-ChildItem $sources -Filter 'install.*' |
                  Where-Object { $_.Name -in 'install.wim','install.esd' } |
                  Select-Object -First 1
    if (-not $installImg) { throw "No install.wim/install.esd under $sources" }
    $imagePath = $installImg.FullName
} else {
    Write-Host "Using downloaded image directly (no ISO mount needed)."
    $imagePath = $media
}

# Pick edition index by EditionId, not ImageName: EditionId is the stable,
# language-neutral key, while ImageName is display text. The image list
# doesn't carry EditionId, so read each index's detail.
$editionId = if ($Edition -eq 'Pro') { 'Professional' } else { 'Core' }
$images    = @(Get-WindowsImage -ImagePath $imagePath |
               ForEach-Object { Get-WindowsImage -ImagePath $imagePath -Index $_.ImageIndex })
$imgInfo   = $images | Where-Object { $_.EditionId -eq $editionId } | Select-Object -First 1
if (-not $imgInfo) {
    $available = ($images | ForEach-Object { "$($_.ImageName) [$($_.EditionId)]" }) -join ', '
    throw "Edition $Edition (EditionId $editionId) not found in $imagePath. Available: $available."
}
Write-Host "Using image index $($imgInfo.ImageIndex): $($imgInfo.ImageName)"

# --- Name the VHDX after the release actually inside the ISO -------------
# With -PickIso / -IsoPath the ISO can be any build, so the -Release param
# (and thus the default output name) may not reflect what's really inside.
# Read the image's build number, map it to a friendly release, and use that
# to name the VHDX. Only override the name when the caller did NOT pin
# -OutVhdx explicitly — the GUI always passes -OutVhdx, so it keeps full
# control of naming; this auto-naming only kicks in on direct invocation.
$imgBuild  = ([Version]$imgInfo.Version).Build
$detectedRelease = Get-VMPilotReleaseForImageBuild -Build $imgBuild

# The image's default UI language, in the catalog's lower-case form. DISM
# reports it as e.g. "en-US", sometimes with a " (Default)" marker.
$imgLangs = @($imgInfo.Languages)
$imgLangRaw = if ($imgLangs.Count -gt [int]$imgInfo.DefaultLanguageIndex) { $imgLangs[[int]$imgInfo.DefaultLanguageIndex] } else { $imgLangs | Select-Object -First 1 }
$detectedLanguage = ("$imgLangRaw" -replace '\s*\(Default\)', '').Trim().ToLowerInvariant()
if (-not $detectedLanguage) {
    Write-Warning "Could not read the image's language - assuming $OSLanguage."
    $detectedLanguage = $OSLanguage
}

if ($detectedRelease) {
    Write-Host "Detected $($VMPilotReleases[$detectedRelease].Label) ($detectedLanguage, build $imgBuild) in image."
    # Downloaded media always matches by construction, but hand-supplied media
    # can be anything. When the caller named a release or language explicitly
    # (the GUI always does both, to keep the parent's name honest), a mismatch
    # is an error rather than something to silently rename around.
    if ($releaseWasExplicit -and $detectedRelease -ne $Release) {
        throw "Requested -Release $Release but this media is $($VMPilotReleases[$detectedRelease].Label) (build $imgBuild). Supply matching media, or re-run with -Release $detectedRelease."
    }
    $Release = $detectedRelease
} else {
    # Unknown/newer build: name it by build number so the file is still
    # accurate and distinct rather than mislabeled with the -Release default.
    Write-Warning "Unrecognized Windows build $imgBuild - naming VHDX by build number."
}
if ($languageWasExplicit -and $detectedLanguage -ne $OSLanguage) {
    throw "Requested -OSLanguage $OSLanguage but this media is $detectedLanguage. Supply matching media, or re-run with -OSLanguage $detectedLanguage."
}
if (-not $PSBoundParameters.ContainsKey('OutVhdx')) {
    $vhdxName = if ($detectedRelease) { Get-VMPilotParentVhdxName -Release $detectedRelease -Language $detectedLanguage }
                else { "build$imgBuild-$detectedLanguage.vhdx" }
    $OutVhdx = Join-Path (Split-Path $OutVhdx -Parent) $vhdxName
    New-Item -ItemType Directory -Force (Split-Path $OutVhdx) | Out-Null
    Write-Host "Output VHDX name set from image: $OutVhdx"
}

# --- Remove any existing VHDX at the target path -----------------------
# A prior build, an Explorer/Disk-Management mount, or a VM created from
# this VHDX can leave it locked or depended-on. A blind Remove-Item -Force
# either fails ("being used by another process") or — worse — silently
# deletes a differencing-disk parent and corrupts the child VM. So: refuse
# if a VM depends on it (naming the VM), otherwise dismount + retry-delete.
if (Test-Path $OutVhdx) {
    $target = [System.IO.Path]::GetFullPath($OutVhdx)

    # Refuse to delete a VHDX any VM is using — directly attached or as a
    # differencing-disk parent. Deleting it would break that VM.
    $dependents = @()
    try {
        foreach ($vm in (Get-VM -ErrorAction SilentlyContinue)) {
            foreach ($d in (Get-VMHardDiskDrive -VM $vm -ErrorAction SilentlyContinue)) {
                if (-not $d.Path) { continue }
                $dpFull = [System.IO.Path]::GetFullPath($d.Path)
                $info   = Get-VHD -Path $d.Path -ErrorAction SilentlyContinue
                $parent = if ($info -and $info.ParentPath) { [System.IO.Path]::GetFullPath($info.ParentPath) } else { $null }
                if (($dpFull -ieq $target) -or ($parent -and ($parent -ieq $target))) {
                    $dependents += $vm.Name
                    break
                }
            }
        }
    } catch { }
    if ($dependents) {
        throw "Can't rebuild $OutVhdx - VM(s) depend on it as their disk/parent: $($dependents -join ', '). Remove those VMs (CLEANUP VMs) first, then rebuild."
    }

    # No dependents. Dismount it if attached, drop wimserv handles, retry-delete.
    if ((Get-VHD -Path $OutVhdx -ErrorAction SilentlyContinue).Attached) {
        Write-Host "Existing VHDX is attached - dismounting before rebuild..."
        Dismount-VHD -Path $OutVhdx -ErrorAction SilentlyContinue
    }
    Get-Process wimserv -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

    $removed = $false
    for ($i = 0; $i -lt 5 -and -not $removed; $i++) {
        try { Remove-Item $OutVhdx -Force -ErrorAction Stop; $removed = $true }
        catch {
            Start-Sleep -Seconds 1
            Dismount-VHD -Path $OutVhdx -ErrorAction SilentlyContinue
            Get-Process wimserv -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        }
    }
    if (-not $removed) {
        throw "Can't delete $OutVhdx - it's locked by another process. Is it open or mounted in Explorer / Disk Management? Close whatever is using it, then rebuild."
    }
}
# The old parent's build record describes a file that's gone; a fresh one is
# written once this build completes.
Remove-Item -LiteralPath (Get-VMPilotParentRecordPath $OutVhdx) -Force -ErrorAction SilentlyContinue

# --- Create + partition VHDX -------------------------------------------

Write-Host "Creating $OutVhdx ($SizeGB GB, dynamic)..."
$vhd  = New-VHD -Path $OutVhdx -SizeBytes ($SizeGB * 1GB) -Dynamic
# From here until "Done", a failure leaves a half-built VHDX under the name
# the GUI treats as a ready parent. The finally block deletes it unless the
# build completes.
$vhdxCreated  = $true
# Disable Windows automount before Mount-VHD. Even on a fresh GPT disk,
# Windows's shell can pop "format disk in drive X:" while we're partitioning
# if it tries to auto-letter a partition mid-format. Restored at script end.
& mountvol /N | Out-Null
$vhd  = Mount-VHD -Path $OutVhdx -Passthru
# VDS needs a moment after Mount-VHD before the disk handle is published to
# WMI. Sleep here — between Mount-VHD and Get-Disk — so the pause happens
# before the first WMI call, not after. The pipelined form
# (Mount-VHD | Get-Disk) throws 0x80070006 (E_HANDLE) if VDS hasn't settled
# yet, which makes any post-pipeline sleep useless.
Start-Sleep -Seconds 2
$disk = Get-Disk -Number $vhd.DiskNumber
Initialize-Disk -Number $disk.Number -PartitionStyle GPT

# Assign the drive letter FIRST, then format by letter. Format-Volume
# -Partition fails with "Invalid Parameter" when formatting the ESP (and,
# on some hosts, the NTFS volume) on newer Windows builds (observed on
# 26200); Format-Volume -DriveLetter is reliable. Windows automount was
# disabled above (mountvol /N), so assigning a letter to a not-yet-formatted
# volume does NOT pop "You need to format the disk in drive X: before you
# can use it." — the popup the old format-first ordering was avoiding.

# EFI system partition (FAT32, 100 MB)
$efi = New-Partition -DiskNumber $disk.Number -Size 100MB `
                     -GptType '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
$efi | Add-PartitionAccessPath -AssignDriveLetter
$efiLetter = (Get-Partition -DiskNumber $disk.Number -PartitionNumber $efi.PartitionNumber).DriveLetter
Format-Volume -DriveLetter $efiLetter -FileSystem FAT32 -NewFileSystemLabel 'System' -Confirm:$false | Out-Null

# MSR (16 MB, no letter)
New-Partition -DiskNumber $disk.Number -Size 16MB `
              -GptType '{e3c9e316-0b5c-4db8-817d-f92df00215ae}' | Out-Null

# Windows partition (rest, NTFS)
$win = New-Partition -DiskNumber $disk.Number -UseMaximumSize `
                     -GptType '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'
$win | Add-PartitionAccessPath -AssignDriveLetter
$winLetter = (Get-Partition -DiskNumber $disk.Number -PartitionNumber $win.PartitionNumber).DriveLetter
Format-Volume -DriveLetter $winLetter -FileSystem NTFS -NewFileSystemLabel 'Windows' -Confirm:$false | Out-Null

# --- Apply image + boot files ------------------------------------------
Write-Host "Applying image (this takes a while)..."

# Run dism.exe /Apply-Image directly so we can stream real percentage progress
# to the GUI. Expand-WindowsImage has no progress callback that reaches
# PowerShell streams; dism.exe emits its own CR-delimited progress lines which
# we parse and re-emit as "Apply progress: X%" for the GUI pipeline to consume.
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName               = "$env:SystemRoot\System32\Dism.exe"
$psi.Arguments              = "/Apply-Image /ImageFile:`"$imagePath`" /Index:$($imgInfo.ImageIndex) /ApplyDir:${winLetter}:\"
$psi.UseShellExecute        = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError  = $true
$psi.CreateNoWindow         = $true
$dismProc = [System.Diagnostics.Process]::Start($psi)

# DISM uses \r between progress updates when writing to a console; when
# redirected it may use \r or \n — read in chunks and split on both.
$buf     = New-Object char[] 256
$pending = New-Object System.Text.StringBuilder
$lastPct = -1
while ($true) {
    $read = $dismProc.StandardOutput.Read($buf, 0, $buf.Length)
    if ($read -eq 0) { break }
    for ($i = 0; $i -lt $read; $i++) {
        $ch = $buf[$i]
        if ($ch -eq [char]13 -or $ch -eq [char]10) {
            $line = $pending.ToString().Trim()
            [void]$pending.Clear()
            if ($line -match '\b(\d+(?:\.\d+)?)%') {
                $pct = [int][Math]::Round([double]$Matches[1])
                if ($pct -ne $lastPct) { Write-Host "Apply progress: $pct%"; $lastPct = $pct }
            }
        } else {
            [void]$pending.Append($ch)
        }
    }
}
$dismProc.WaitForExit()
if ($dismProc.ExitCode -ne 0) {
    $errText = try { $dismProc.StandardError.ReadToEnd().Trim() } catch { '' }
    throw "DISM /Apply-Image failed (exit $($dismProc.ExitCode))$(if ($errText) { ": $errText" })"
}

# Verify DISM apply actually wrote a complete Windows install.
# The SYSTEM registry hive is a load-bearing file every Windows boot
# needs — if it's missing or empty, the apply was interrupted and the
# VHDX is unusable (boots to "Recovery: system registry file is missing").
$systemHive = "${winLetter}:\Windows\System32\config\SYSTEM"
if (-not (Test-Path $systemHive)) {
    throw "DISM apply incomplete — $systemHive does not exist. The install.wim may be corrupt or the apply was interrupted."
}
$hiveSize = (Get-Item $systemHive).Length
if ($hiveSize -lt 100KB) {
    throw "DISM apply incomplete — $systemHive is only $hiveSize bytes (expected several MB). The apply was likely interrupted."
}
Write-Host "DISM apply verified (SYSTEM hive: $([int]($hiveSize/1KB)) KB)."

Write-Host "Writing UEFI boot files..."
# Invoke bcdboot via cmd.exe — direct PowerShell invocation has been
# observed to silently fail with exit 87 (invalid parameter) on some
# hosts due to argument parsing quirks. cmd.exe sidesteps them entirely.
#
# The host's bcdboot goes first: it handles every Windows 11 image. The
# image's own bcdboot.exe is the fallback, for an older image the host's
# can't handle -- Windows 11's looks for EFI_EX\bootmgfw_EX.efi (the 2023
# Secure Boot CA boot manager), which Windows 10 22H2 media doesn't carry,
# and fails with exit 193 (0xC1).
#
# Run in place, the image's bcdboot loads its DLLs from the image's
# System32, and a newer image's (e.g. 25H2's bcrypt.dll) can't load on the
# host. Windows reports that with a modal "Bad Image" box that stalls the
# build until someone clicks OK. SEM_FAILCRITICALERRORS (and the GP-fault
# and open-file boxes) is set for the duration -- child processes inherit
# the error mode -- so a failed attempt just returns its exit code.
$bcdArgs  = "${winLetter}:\Windows /s ${efiLetter}: /f UEFI"
$bcdTools = @('bcdboot', "${winLetter}:\Windows\System32\bcdboot.exe") |
            Where-Object { $_ -eq 'bcdboot' -or (Test-Path -LiteralPath $_) }
if (-not ('VMPilot.ErrorMode' -as [type])) {
    Add-Type -Namespace VMPilot -Name ErrorMode -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint mode);'
}
$prevErrorMode = [VMPilot.ErrorMode]::SetErrorMode(0x8003)   # FAILCRITICALERRORS | NOGPFAULTERRORBOX | NOOPENFILEERRORBOX
$bcdOk = $false
$bcdTried = @()
try {
    foreach ($tool in $bcdTools) {
        $bcdCmd = if ($tool -eq 'bcdboot') { "bcdboot $bcdArgs" } else { "`"$tool`" $bcdArgs" }
        $bcdOut = & cmd /c "$bcdCmd 2>&1"
        if ($LASTEXITCODE -eq 0) { $bcdOk = $true; break }
        $bcdTried += "$bcdCmd -> exit $LASTEXITCODE $(($bcdOut | Out-String).Trim())"
        Write-Warning "bcdboot attempt failed: $($bcdTried[-1])"
    }
} finally {
    [void][VMPilot.ErrorMode]::SetErrorMode($prevErrorMode)
}
if (-not $bcdOk) {
    throw "bcdboot failed. Attempts: $($bcdTried -join ' | ')"
}
# Verify bcdboot actually wrote the boot files. Exit 0 has been observed
# with no files written in edge cases; without this check the VHDX boots
# straight to "Start PXE over IPv4" because the EFI partition is empty.
$bootMgr = "${efiLetter}:\EFI\Microsoft\Boot\bootmgfw.efi"
if (-not (Test-Path $bootMgr)) {
    throw "bcdboot reported success (exit 0) but $bootMgr was not written. EFI partition may not be FAT32 or may be unwriteable."
}
Write-Host "Boot files verified at $bootMgr."

# --- Cleanup ------------------------------------------------------------
Write-Host "Dismounting..."
# Robust dismount. wimserv.exe (Windows Imaging Service) frequently
# holds the VHDX open after DISM operations and prevents Hyper-V from
# using it as a differencing-disk parent. Kill it, then retry-loop
# the dismount until Get-VHD confirms Attached=$false. Throw clearly
# if we can't actually free the file — better than silently leaving
# the user with a locked VHDX that fails at VM-creation time.
Dismount-VHD -Path $OutVhdx -ErrorAction SilentlyContinue
Get-Process wimserv -EA SilentlyContinue | Stop-Process -Force -EA SilentlyContinue
Start-Sleep -Seconds 1

$retry = 0
while (((Get-VHD -Path $OutVhdx -ErrorAction SilentlyContinue).Attached) -and $retry -lt 5) {
    Start-Sleep -Seconds 2
    Get-Process wimserv -EA SilentlyContinue | Stop-Process -Force -EA SilentlyContinue
    Dismount-VHD -Path $OutVhdx -ErrorAction SilentlyContinue
    $retry++
}
if ((Get-VHD -Path $OutVhdx -ErrorAction SilentlyContinue).Attached) {
    throw "Failed to dismount $OutVhdx after build. A process is still holding it open."
}

# Only the ISO path mounted anything; downloaded .esd media never was.
if ($mountedIso) { Dismount-DiskImage -ImagePath $media | Out-Null }

$vhdxComplete = $true

# Record what this parent was built from, for the GUI's "Update available"
# check. Ubr (the 9711 in 26300.9711) is the comparable part: Windows 10 22H2
# images report base build 19041 while the catalog lists 19045.
$imgVer = [Version]$imgInfo.Version
$ubr    = if ($imgVer.Revision -gt 0) { $imgVer.Revision } else { [int]$imgInfo.SPBuild }
$catalogBuild = if ($fu) { ([regex]::Match($fu.FileName, '^\d{5}\.\d+')).Value } else { $null }
try {
    Write-VMPilotParentRecord -VhdxPath $OutVhdx -Record ([ordered]@{
        Release      = $Release
        Language     = $detectedLanguage
        OSActivation = $OSActivation
        Edition      = $Edition
        ImageVersion = "$imgVer"
        Ubr          = $ubr
        CatalogBuild = $catalogBuild
        Source       = if ($fu) { $fu.FileName } else { Split-Path $media -Leaf }
        BuiltAt      = (Get-Date).ToString('s')
    })
} catch {
    Write-Warning "Could not write the build record for $OutVhdx ($($_.Exception.Message)) - update checks won't cover this parent."
}

# A newer download replaces the older media for the same release, channel and
# language. Delete those older ESDs so the cache doesn't grow by ~5 GB every
# time Microsoft refreshes a release.
if ($fu) {
    $esdPattern = '^(?<b>\d{5})\.(?<u>\d+)\.\d{6}-\d{4}\..*_(?<ch>CLIENTCONSUMER_RET|CLIENTBUSINESS_VOL)_x64FRE_(?<lang>[A-Za-z-]+)\.esd$'
    $cur = [regex]::Match($fu.FileName, $esdPattern)
    if ($cur.Success) {
        foreach ($old in @(Get-ChildItem -LiteralPath $WorkDir -Filter '*.esd' -File -ErrorAction SilentlyContinue)) {
            $m = [regex]::Match($old.Name, $esdPattern)
            if ($m.Success -and $old.Name -ne $fu.FileName -and
                $m.Groups['b'].Value -eq $cur.Groups['b'].Value -and
                $m.Groups['ch'].Value -eq $cur.Groups['ch'].Value -and
                $m.Groups['lang'].Value -eq $cur.Groups['lang'].Value -and
                [int]$m.Groups['u'].Value -lt [int]$cur.Groups['u'].Value) {
                Remove-Item -LiteralPath $old.FullName -Force -ErrorAction SilentlyContinue
                Write-Host "Removed superseded media: $($old.Name)"
            }
        }
    }
}

Write-Host "`nDone: $OutVhdx" -ForegroundColor Green
Write-Host "Attach to a Gen-2 Hyper-V VM with Secure Boot + TPM enabled."
}
finally {
    # Restore shell popups: re-enable automount and Shell Hardware Detection
    # (both disabled at the top of the build). Runs on success AND failure so
    # AutoPlay / format prompts are never left disabled system-wide.
    & mountvol /E | Out-Null
    if ($shellHWWasRunning) { Start-Service -Name ShellHWDetection -ErrorAction SilentlyContinue }

    # A build that failed after creating the VHDX must not leave it behind:
    # under its parent name the GUI would show it as Ready, and VMs built on
    # it wouldn't boot. Only the file this run created is removed.
    if ($vhdxCreated -and -not $vhdxComplete -and (Test-Path -LiteralPath $OutVhdx)) {
        Write-Warning "Build failed - removing the incomplete $OutVhdx."
        Dismount-VHD -Path $OutVhdx -ErrorAction SilentlyContinue
        Get-Process wimserv -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 1
        Remove-Item -LiteralPath $OutVhdx -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $OutVhdx) {
            Write-Warning "Could not delete $OutVhdx - delete it by hand before using this release."
        }
    }
}
