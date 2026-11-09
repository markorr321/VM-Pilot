<#
.SYNOPSIS
    Wipes VM-Pilot state so the next run exercises the full pipeline from zero.

.DESCRIPTION
    Command-line twin of Settings > RESET VM-PILOT in the GUI, using the same
    rules (VMPilotState.ps1). Removes:
      - VMs VM-Pilot built, and their C:\VMs\<name>\ folders. A VM counts as
        VM-Pilot's when it's tagged "Created by VM-Pilot" in its Notes, or
        runs on a differencing disk whose parent is a VM-Pilot parent VHDX.
        Every other VM is left alone.
      - Every parent VHDX (C:\VMs\Win11-*.vhdx and Win10-*.vhdx -- one per
        release and language) and its build record.
      - VM-Pilot's settings (%APPDATA%\VM-Pilot).
      - The cached community AutoPilot script (C:\Tools\VMPilot\...), left
        behind by VM-Pilot 0.5.0 and earlier.

    Optionally also removes the downloaded Windows media and cached catalogs
    (-ResetISO) and the collected hash/identifier CSVs (-IncludeCsv). Records
    in Intune / Autopilot / Entra ID are never touched; use the GUI's CLEANUP
    VMs dialog for those.

    Self-elevates to Administrator. Prompts for confirmation before destroying
    anything (skip with -Force).

.PARAMETER ResetISO
    Also delete the downloaded Windows media (C:\Tools\WinVHDX\*.esd / *.iso)
    and the cached Microsoft catalogs, so the next build re-downloads both.
    Adds ~10-30 min to the next build.

.PARAMETER IncludeCsv
    Also delete the collected CSVs (AutoPilotHWID-*.csv / AutoPilotID-*.csv)
    in the export folder chosen in Settings, C:\Autopilot CSV Collection by
    default. Off by default: those are results, not cache.

.PARAMETER Force
    Skip the interactive confirmation prompt. Useful for scripted CI.

.PARAMETER Keep
    VM names to leave alone even though they're VM-Pilot's.

.EXAMPLE
    PS> .\Reset-VMPilot.ps1
    Removes VM-Pilot's VMs, parents, settings and legacy cache. Asks first.

.EXAMPLE
    PS> .\Reset-VMPilot.ps1 -ResetISO -Force
    Everything above plus downloaded media and catalogs. No confirmation.

.LINK
    https://github.com/markorr321/VM-Pilot
#>
[CmdletBinding()]
param(
    [Alias('ResetMedia')]
    [switch]$ResetISO,
    [switch]$IncludeCsv,
    [switch]$Force,
    [string[]]$Keep = @()
)

# ----- Self-elevate -----
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Elevating to Administrator...' -ForegroundColor Yellow
    $psExe = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
    $argList = @('-NoExit','-ExecutionPolicy','Bypass','-File',"`"$PSCommandPath`"")
    if ($ResetISO)   { $argList += '-ResetISO' }
    if ($IncludeCsv) { $argList += '-IncludeCsv' }
    if ($Force)      { $argList += '-Force' }
    if ($Keep)       { $argList += '-Keep'; $argList += ($Keep -join ',') }
    Start-Process $psExe -ArgumentList $argList -Verb RunAs
    return
}

. (Join-Path $PSScriptRoot 'VMPilotState.ps1')
$separator = '=' * 70

$keys = @('VMs', 'Parents', 'Settings', 'Legacy')
if ($ResetISO)   { $keys += 'Media', 'Catalogs' }
if ($IncludeCsv) { $keys += 'Csv' }

$inventory = @(Get-VMPilotInventory)
if ($Keep) {
    $vmCat = $inventory | Where-Object Key -eq 'VMs'
    $vmCat.Data  = @($vmCat.Data | Where-Object { $_.Name -notin $Keep })
    $vmCat.Items = @($vmCat.Data | ForEach-Object { "$($_.Name)  ($($_.State), $($_.Reason))" })
    $vmCat.Count = $vmCat.Data.Count
}

# ----- Inventory -----
Write-Host "`n$separator" -ForegroundColor Cyan
Write-Host '  VM-Pilot Reset - inventory' -ForegroundColor Cyan
Write-Host $separator -ForegroundColor Cyan

$total = 0
foreach ($c in $inventory) {
    $chosen = $keys -contains $c.Key
    $size   = if ($c.Bytes) { '  (~{0:N1} GB)' -f ($c.Bytes / 1GB) } else { '' }
    Write-Host ("`n{0}{1}{2}" -f $c.Label, $size, $(if (-not $chosen) { '  - kept' })) -ForegroundColor $(if ($chosen) { 'Yellow' } else { 'DarkGray' })
    if (-not $chosen) { continue }
    if ($c.Count -eq 0) { Write-Host '  (none)' -ForegroundColor DarkGray; continue }
    $c.Items | ForEach-Object { Write-Host "  - $_" }
    $total += $c.Count
}
if ($total -eq 0) {
    Write-Host "`nNothing to remove." -ForegroundColor Green
    return
}

# ----- Confirm -----
if (-not $Force) {
    Write-Host "`nThis cannot be undone." -ForegroundColor Red
    $ans = Read-Host 'Type YES to proceed'
    if ($ans -ne 'YES') {
        Write-Host 'Aborted.' -ForegroundColor Yellow
        return
    }
}

$failed = @(Invoke-VMPilotReset -Inventory $inventory -Keys $keys -Progress { param($t) Write-Host $t -ForegroundColor Yellow })

# ----- Verify -----
Write-Host "`n$separator" -ForegroundColor Cyan
Write-Host '  Done. Current state:' -ForegroundColor Cyan
Write-Host $separator -ForegroundColor Cyan
foreach ($c in @(Get-VMPilotInventory)) {
    "  {0,-48} {1}" -f $c.Label, $c.Count
}
if ($failed.Count) {
    Write-Host "`nCould not remove (in use?):" -ForegroundColor Red
    $failed | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
} else {
    Write-Host "`nReady for a clean VM-Pilot run." -ForegroundColor Green
}
