<#
.SYNOPSIS
  Everything VM-Pilot leaves on the host: where it lives, how to find it,
  how to remove it, and whether a parent VHDX is out of date.

.DESCRIPTION
  Dot-sourced by VMPilot.GUI.ps1, Get-Win11VHDX.ps1 and Reset-VMPilot.ps1 so
  all three agree on:
    - the folders VM-Pilot writes to ($VMPilotPaths)
    - per-user settings (%APPDATA%\VM-Pilot\settings.json)
    - parent build records (<parent>.vhdx.json, written by the builder)
    - which VMs are VM-Pilot's: tagged "Created by VM-Pilot" in their Notes,
      or running on a differencing disk whose parent is a VM-Pilot parent.
      Nothing else is ever touched, so no keep list is needed.
    - the reset inventory and the reset itself
    - "update available": a parent's recorded build vs the newest build in
      Microsoft's catalog (needs VMPilotMediaCatalog.ps1 loaded too).
#>

$VMPilotPaths = [ordered]@{
    VMs      = 'C:\VMs'
    Media    = 'C:\Tools\WinVHDX'
    Catalogs = 'C:\Tools\WinVHDX\catalogs'
    Csv      = 'C:\Autopilot CSV Collection'
    Settings = Join-Path $env:APPDATA 'VM-Pilot'
    Legacy   = 'C:\Tools\VMPilot'
}
$VMPilotParentGlobs = @((Join-Path $VMPilotPaths.VMs 'Win11-*.vhdx'), (Join-Path $VMPilotPaths.VMs 'Win10-*.vhdx'))
$VMPilotVMTag       = 'Created by VM-Pilot'

# --- Settings -----------------------------------------------------------

$VMPilotSettingsFile = Join-Path $VMPilotPaths.Settings 'settings.json'
$VMPilotDefaultSettings = [ordered]@{
    RememberLastChoices = $true
    CheckForUpdates     = $true
    # Last choices, restored on launch when RememberLastChoices is on.
    Release   = '25H2'
    Language  = 'en-us'
    Mode      = 'Offline'
    Cpu       = 2
    Ram       = 4
    ApVersion = 'v1'
    # Hyper-V switch new VMs connect to; empty = pick automatically
    # (Resolve-VMPilotSwitch). Saved whatever RememberLastChoices says.
    Switch    = ''
    # Parent VHDX size from the build wizard (30-50 GB); every VM built on
    # that parent inherits it. Saved whatever RememberLastChoices says.
    DiskGB    = 50
    # Host folder offline collection copies the CSV to; empty = the default
    # ($VMPilotPaths.Csv). Saved whatever RememberLastChoices says.
    ExportFolder = ''
    # Group tags used for v1 collection, newest first, offered in the
    # GROUP TAG dropdown. Saved whatever RememberLastChoices says.
    GroupTags    = @()
}

function Get-VMPilotExportFolder {
    # Where collected CSVs land: the Settings choice, else the default.
    param([System.Collections.IDictionary]$Settings = (Get-VMPilotSettings))
    if ([string]::IsNullOrWhiteSpace($Settings.ExportFolder)) { $VMPilotPaths.Csv } else { "$($Settings.ExportFolder)" }
}

function Get-VMPilotSettings {
    # Defaults overlaid with whatever the file holds; a missing or unreadable
    # file just means defaults.
    $s = [ordered]@{}
    foreach ($k in $VMPilotDefaultSettings.Keys) { $s[$k] = $VMPilotDefaultSettings[$k] }
    try {
        if (Test-Path -LiteralPath $VMPilotSettingsFile) {
            $saved = Get-Content -LiteralPath $VMPilotSettingsFile -Raw | ConvertFrom-Json
            foreach ($p in $saved.PSObject.Properties) {
                if ($s.Contains($p.Name)) { $s[$p.Name] = $p.Value }
            }
        }
    } catch { }
    $s
}

function Save-VMPilotSettings {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Settings)
    try {
        New-Item -ItemType Directory -Force $VMPilotPaths.Settings | Out-Null
        $Settings | ConvertTo-Json | Set-Content -LiteralPath $VMPilotSettingsFile -Encoding UTF8
    } catch { }
}

# --- Parent build records -------------------------------------------------

# Written by the builder next to each parent it finishes. Holds what the
# parent was built from, so the GUI can tell when Microsoft has newer media.
function Get-VMPilotParentRecordPath { param([Parameter(Mandatory)][string]$VhdxPath) "$VhdxPath.json" }

function Read-VMPilotParentRecord {
    param([Parameter(Mandatory)][string]$VhdxPath)
    $p = Get-VMPilotParentRecordPath $VhdxPath
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    try { Get-Content -LiteralPath $p -Raw | ConvertFrom-Json } catch { $null }
}

function Write-VMPilotParentRecord {
    param([Parameter(Mandatory)][string]$VhdxPath, [Parameter(Mandatory)][System.Collections.IDictionary]$Record)
    $Record | ConvertTo-Json | Set-Content -LiteralPath (Get-VMPilotParentRecordPath $VhdxPath) -Encoding UTF8
}

# --- What VM-Pilot owns ---------------------------------------------------

function Get-VMPilotParents {
    @(Get-ChildItem -Path $VMPilotParentGlobs -File -ErrorAction SilentlyContinue)
}

function Get-VMPilotVMs {
    <#
      VMs VM-Pilot built: tagged in Notes (every VM since 0.9.0), or on a
      differencing disk whose parent is a VM-Pilot parent (catches VMs from
      earlier versions). Returns VM objects with a Reason note property.
    #>
    $parents = @(Get-VMPilotParents | ForEach-Object { $_.FullName.ToLowerInvariant() })
    foreach ($vm in @(Get-VM -ErrorAction SilentlyContinue)) {
        $reason = $null
        if ("$($vm.Notes)" -like "*$VMPilotVMTag*") { $reason = 'tagged' }
        else {
            foreach ($d in @(Get-VMHardDiskDrive -VM $vm -ErrorAction SilentlyContinue)) {
                if (-not $d.Path) { continue }
                $info = Get-VHD -Path $d.Path -ErrorAction SilentlyContinue
                if ($info -and $info.ParentPath -and ($parents -contains ([IO.Path]::GetFullPath($info.ParentPath)).ToLowerInvariant())) {
                    $reason = "child of $(Split-Path $info.ParentPath -Leaf)"; break
                }
            }
        }
        if ($reason) { $vm | Add-Member -NotePropertyName Reason -NotePropertyValue $reason -Force -PassThru }
    }
}

function Get-VMPilotDependentVMs {
    # VMs whose disk is a differencing child of this parent.
    param([Parameter(Mandatory)][string]$VhdxPath)
    $target = ([IO.Path]::GetFullPath($VhdxPath)).ToLowerInvariant()
    foreach ($vm in @(Get-VM -ErrorAction SilentlyContinue)) {
        foreach ($d in @(Get-VMHardDiskDrive -VM $vm -ErrorAction SilentlyContinue)) {
            if (-not $d.Path) { continue }
            $full = ([IO.Path]::GetFullPath($d.Path)).ToLowerInvariant()
            $info = Get-VHD -Path $d.Path -ErrorAction SilentlyContinue
            $par  = if ($info -and $info.ParentPath) { ([IO.Path]::GetFullPath($info.ParentPath)).ToLowerInvariant() } else { $null }
            if ($full -eq $target -or $par -eq $target) { $vm; break }
        }
    }
}

function Remove-VMPilotVM {
    # Stop + remove the VM, then its C:\VMs\<name> folder. The folder is only
    # removed when it really is a folder, so a VM named like a file in C:\VMs
    # (say, a parent VHDX) can never take that file with it.
    param([Parameter(Mandatory)][string]$Name)
    Stop-VM   -Name $Name -TurnOff -Force -ErrorAction SilentlyContinue
    Remove-VM -Name $Name -Force -ErrorAction SilentlyContinue
    $dir = Join-Path $VMPilotPaths.VMs $Name
    if (Test-Path -LiteralPath $dir -PathType Container) {
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Get-VMPilotFolderSize {
    param([string]$Path, [string[]]$Include = @('*'), [switch]$NoRecurse)
    # -Include only filters a wildcard path when not recursing, hence '\*'.
    $f = if ($NoRecurse) { @(Get-ChildItem -Path (Join-Path $Path '*') -File -Include $Include -ErrorAction SilentlyContinue) }
         else            { @(Get-ChildItem -Path $Path -File -Recurse -Include $Include -ErrorAction SilentlyContinue) }
    [pscustomobject]@{ Files = $f; Count = $f.Count; Bytes = [long](($f | Measure-Object Length -Sum).Sum) }
}

function Get-VMPilotInventory {
    <#
      Everything a reset can remove, by category. Each entry: Key, Label,
      Items (strings for display), Count, Bytes, Default (checked or not).
      Collected CSVs are results, not cache, so they default to off. Records
      in Intune / Autopilot / Entra live in the tenant and aren't included.
    #>
    $vms     = @(Get-VMPilotVMs)
    $vmBytes = 0
    foreach ($vm in $vms) {
        $dir = Join-Path $VMPilotPaths.VMs $vm.Name
        if (Test-Path -LiteralPath $dir -PathType Container) { $vmBytes += (Get-VMPilotFolderSize $dir).Bytes }
    }
    $parents = @(Get-VMPilotParents)
    $records = @($parents | ForEach-Object { Get-VMPilotParentRecordPath $_.FullName } | Where-Object { Test-Path -LiteralPath $_ })
    $media   = Get-VMPilotFolderSize $VMPilotPaths.Media @('*.esd', '*.iso', '*.wim')
    $cats    = Get-VMPilotFolderSize $VMPilotPaths.Catalogs @('*.xml')
    # The export folder may be one the user also keeps other files in, so only
    # VM-Pilot's own CSV names count, and only at its top level.
    $csv     = Get-VMPilotFolderSize (Get-VMPilotExportFolder) @('AutoPilotHWID-*.csv', 'AutoPilotID-*.csv') -NoRecurse
    $legacy  = Get-VMPilotFolderSize $VMPilotPaths.Legacy
    $settingsExists = Test-Path -LiteralPath $VMPilotSettingsFile

    @(
        [pscustomobject]@{ Key = 'VMs';      Label = 'VMs built by VM-Pilot';            Default = $true
                           Items = @($vms | ForEach-Object { "$($_.Name)  ($($_.State), $($_.Reason))" }); Count = $vms.Count; Bytes = $vmBytes; Data = $vms }
        [pscustomobject]@{ Key = 'Parents';  Label = 'Parent VHDXs';                      Default = $true
                           Items = @($parents.FullName); Count = $parents.Count; Bytes = [long](($parents | Measure-Object Length -Sum).Sum); Data = @($parents.FullName) + $records }
        [pscustomobject]@{ Key = 'Media';    Label = 'Downloaded Windows media';          Default = $true
                           Items = @($media.Files.FullName); Count = $media.Count; Bytes = $media.Bytes; Data = @($media.Files.FullName) }
        [pscustomobject]@{ Key = 'Catalogs'; Label = 'Cached Microsoft catalogs';         Default = $true
                           Items = @($cats.Files.FullName); Count = $cats.Count; Bytes = $cats.Bytes; Data = @($cats.Files.FullName) }
        [pscustomobject]@{ Key = 'Settings'; Label = 'VM-Pilot settings';                 Default = $true
                           Items = @(if ($settingsExists) { $VMPilotSettingsFile }); Count = [int]$settingsExists; Bytes = 0; Data = @(if ($settingsExists) { $VMPilotSettingsFile }) }
        [pscustomobject]@{ Key = 'Legacy';   Label = 'Old community-script cache (0.5.0 and earlier)'; Default = $true
                           Items = @($legacy.Files.FullName); Count = $legacy.Count; Bytes = $legacy.Bytes; Data = @($legacy.Files.FullName) }
        [pscustomobject]@{ Key = 'Csv';      Label = 'Collected hash / identifier CSVs';  Default = $false
                           Items = @($csv.Files.FullName); Count = $csv.Count; Bytes = $csv.Bytes; Data = @($csv.Files.FullName) }
    )
}

function Invoke-VMPilotReset {
    <#
      Removes the chosen inventory categories. VMs go first, because their
      disks pin the parents. Returns the paths/VMs that could not be removed.
      Requires elevation (Hyper-V and C:\VMs).
    #>
    param([Parameter(Mandatory)][object[]]$Inventory, [Parameter(Mandatory)][string[]]$Keys, [scriptblock]$Progress)
    $failed = @()
    $say = { param($t) if ($Progress) { & $Progress $t } }

    $pick = @($Inventory | Where-Object { $Keys -contains $_.Key })
    # Where-Object drops the $null that @() makes of "no VMs category picked"
    # (or an empty one) -- otherwise the loop runs once with no VM and
    # Remove-VMPilotVM fails on an empty -Name.
    $vmsToRemove = @(($pick | Where-Object Key -eq 'VMs').Data | Where-Object { $_ -and $_.Name })
    foreach ($vm in $vmsToRemove) {
        & $say "Removing VM $($vm.Name)…"
        Remove-VMPilotVM -Name $vm.Name
        if (Get-VM -Name $vm.Name -ErrorAction SilentlyContinue) { $failed += "VM $($vm.Name)" }
    }

    $files = @($pick | Where-Object Key -ne 'VMs' | ForEach-Object { $_.Data } | Where-Object { $_ })
    if ($pick.Key -contains 'Parents') {
        # wimserv.exe often keeps a freshly built parent open.
        foreach ($p in @(($pick | Where-Object Key -eq 'Parents').Data | Where-Object { $_ -and $_ -like '*.vhdx' })) {
            Dismount-VHD -Path $p -ErrorAction SilentlyContinue
        }
        Get-Process wimserv -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
    foreach ($f in $files) {
        if (-not $f) { continue }
        & $say "Deleting $(Split-Path $f -Leaf)…"
        Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $f) { $failed += $f }
    }
    # Tidy folders that are now empty (never the CSV folder unless it was chosen).
    foreach ($dir in @($VMPilotPaths.Catalogs, $VMPilotPaths.Legacy, $VMPilotPaths.Settings)) {
        if ((Test-Path -LiteralPath $dir -PathType Container) -and -not (Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
            Remove-Item -LiteralPath $dir -Force -ErrorAction SilentlyContinue
        }
    }
    $failed
}

# --- Update available -----------------------------------------------------

function Get-VMPilotUpdateState {
    <#
      Compares a parent's build record with the newest catalog on disk for
      the same release, language and channel. State is one of:
        Current          - built from the newest build Microsoft lists
        UpdateAvailable  - Microsoft lists a newer build
        Unknown          - no build record (built before 0.9.0, or by hand)
      Builds are compared by UBR (the number after the build, 9711 in
      26300.9711): Windows 10 22H2 images report base build 19041 while the
      catalog says 19045, but the UBR always matches.
    #>
    param([Parameter(Mandatory)][string]$VhdxPath, [Parameter(Mandatory)][string[]]$CatalogDir)
    $rec = Read-VMPilotParentRecord $VhdxPath
    if (-not $rec -or -not $rec.Release -or -not $rec.Ubr) {
        return [pscustomobject]@{ State = 'Unknown'; Current = $null; Latest = $null }
    }
    $current = "$($rec.CatalogBuild)"
    if (-not $current) { $current = "$($rec.Ubr)" }
    try {
        $entry = Get-VMPilotMediaEntry -Release $rec.Release -OSActivation ($(if ($rec.OSActivation) { $rec.OSActivation } else { 'Retail' })) `
                     -OSLanguage $rec.Language -CatalogDir $CatalogDir
    } catch {
        return [pscustomobject]@{ State = 'Unknown'; Current = $current; Latest = $null }
    }
    $m = [regex]::Match($entry.FileName, '^(?<b>\d{5})\.(?<u>\d+)')
    $latest = "$($m.Groups['b'].Value).$($m.Groups['u'].Value)"
    $state  = if ([int]$m.Groups['u'].Value -gt [int]$rec.Ubr) { 'UpdateAvailable' } else { 'Current' }
    [pscustomobject]@{ State = $state; Current = $current; Latest = $latest }
}

# --- Network switch -------------------------------------------------------
# Autopilot needs the VM on the internet. Default Switch (NAT through the
# host) and External switches get there; Internal only does if someone has
# set up NAT for it, and Private never does.

$VMPilotDefaultSwitchId    = 'c08cb7b8-9b3c-408e-8e30-5e16a3aeb444'   # fixed on every host
$VMPilotExternalSwitchName = 'VM-Pilot External'

function Get-VMPilotSwitches {
    # Each switch with its kind (NAT / External / Internal / Private) and
    # whether a VM on it can reach the internet. Throws if Hyper-V can't be
    # queried, so callers can tell "no switches" from "couldn't look".
    foreach ($s in @(Get-VMSwitch -ErrorAction Stop)) {
        $kind = if ("$($s.Id)" -eq $VMPilotDefaultSwitchId -or $s.Name -eq 'Default Switch') { 'NAT' } else { "$($s.SwitchType)" }
        [pscustomobject]@{
            Name     = $s.Name
            Kind     = $kind
            Internet = $kind -in 'NAT', 'External'
            Label    = "$($s.Name) ($kind)"
        }
    }
}

function Resolve-VMPilotSwitch {
    # The switch new VMs use: the saved choice while it still exists (even
    # an Internal one, since the user picked it), else Default Switch, else
    # the first External switch. $null when nothing can reach the internet.
    param([string]$Preferred, [object[]]$Switches)
    if ($Preferred) {
        $hit = $Switches | Where-Object Name -eq $Preferred | Select-Object -First 1
        if ($hit) { return $hit }
    }
    $Switches | Where-Object Internet |
        Sort-Object @{ Expression = { if ($_.Kind -eq 'NAT') { 0 } else { 1 } } } |
        Select-Object -First 1
}

function Get-VMPilotUplinkAdapter {
    # The physical adapter an External switch should bind to: the one that
    # carries the host's default route, else the first connected one. A VPN's
    # virtual adapter can hold the route, hence the physical-only filter.
    $physical = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up')
    if (-not $physical) { return $null }
    $routes = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                Sort-Object { $_.RouteMetric + $_.InterfaceMetric })
    foreach ($r in $routes) {
        $hit = $physical | Where-Object ifIndex -eq $r.ifIndex | Select-Object -First 1
        if ($hit) { return $hit }
    }
    $physical | Sort-Object ifIndex | Select-Object -First 1
}
