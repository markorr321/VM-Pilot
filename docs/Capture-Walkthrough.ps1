<#
.SYNOPSIS
    Captures the screenshots for docs/WALKTHROUGH.md with PSScreenshot.

.DESCRIPTION
    Walks through a parent build, an Offline COLLECT HWID run and an Online
    COLLECT & UPLOAD run, one step at a time. At each step it says what to put
    on screen; press Enter, switch to that window, and after the countdown it
    saves the primary monitor as docs/images/<step>.png (overwriting any
    earlier take). Run VM-Pilot itself separately, elevated, on the primary
    monitor.

    Keys at each prompt: Enter = capture, S = skip, Q = quit.

    The shots are full-screen and the repo is public: before committing, crop
    or blur tenant names, sign-in accounts, serials and hashes.

.EXAMPLE
    Install-Module PSScreenshot -Scope CurrentUser
    .\docs\Capture-Walkthrough.ps1
    .\docs\Capture-Walkthrough.ps1 -From 20-online   # resume at a step
#>
param(
    [string]$OutDir = (Join-Path $PSScriptRoot 'images'),
    [int]$Delay = 5,
    # Step id (or its prefix) to start from, e.g. '10' or '20-online'.
    [string]$From
)
$ErrorActionPreference = 'Stop'
Import-Module PSScreenshot

# Save-Screenshot sizes the capture from Screen.Bounds, which a DPI-unaware
# process gets in scaled pixels - at 150% that saves only the top-left of the
# screen. Opting in to DPI awareness first makes it the full screen.
Add-Type -Namespace VMPilotDocs -Name Dpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
[void][VMPilotDocs.Dpi]::SetProcessDPIAware()

New-Item -ItemType Directory -Force $OutDir | Out-Null
$staging = Join-Path ([IO.Path]::GetTempPath()) "vmpilot-shots-$PID"
New-Item -ItemType Directory -Force $staging | Out-Null

$steps = @(
    @{ Id = '01-main-window';     Text = 'VM-Pilot main window: Offline mode, WINDOWS RELEASE 26H2, CPU CORES 4, RAM 16 GB.' }
    @{ Id = '02-setup-wizard';    Text = 'Click SETUP. Wizard open with DISK SIZE at 50 GB (do not start yet).' }
    @{ Id = '03-build-download';  Text = 'Click DOWNLOAD & BUILD. Capture while it shows "Downloading... NN%".' }
    @{ Id = '04-build-apply';     Text = 'Capture while it shows "Applying Windows image... NN%".' }
    @{ Id = '05-build-done';      Text = 'Capture "Parent VHDX built. Build your first VM!" before the wizard closes.' }

    @{ Id = '10-offline-ready';   Text = 'Offline mode, AUTOPILOT VERSION v1, VM NAME WALK-OFF, CPU 4, RAM 16 GB.' }
    @{ Id = '11-offline-running'; Text = 'Click COLLECT HWID. Capture the main window with the progress status.' }
    @{ Id = '12-offline-vm';      Text = 'vmconnect window while the VM boots and collects (before it shuts down).' }
    @{ Id = '13-offline-complete';Text = 'Main window showing Complete, the DEVICE SERIAL and the CSV path.' }
    @{ Id = '14-offline-csv';     Text = 'Explorer open on C:\Autopilot CSV Collection showing the new CSV.' }

    @{ Id = '20-online-ready';    Text = 'Online mode, VM NAME WALK-ON, CPU 4, RAM 16 GB.' }
    @{ Id = '21-online-running';  Text = 'Click COLLECT & UPLOAD. Capture the main window with the progress status.' }
    @{ Id = '22-online-oobe';     Text = 'vmconnect at the OOBE region screen.' }
    @{ Id = '23-online-import';   Text = 'Shift+F10, type C:\import.bat (capture before or just after pressing Enter).' }
    @{ Id = '24-online-gui';      Text = 'The Autopilot import window in the VM, mode v1 selected.' }
    @{ Id = '25-online-signin';   Text = 'The Microsoft sign-in prompt in the VM (blur the account later).' }
    @{ Id = '26-online-upload';   Text = 'Import window showing the upload / import status progressing.' }
    @{ Id = '27-online-assigned'; Text = 'Import window showing the profile assigned, just before the reboot.' }
    @{ Id = '28-online-enroll';   Text = 'After the reboot: OOBE showing your organization / Enrollment Status Page.' }
    @{ Id = '29-intune-device';   Text = 'Host browser: Intune > Devices > Windows enrollment > Devices, showing the VM serial.' }
)

$started = -not $From
$section = ''
try {
    foreach ($s in $steps) {
        if (-not $started) { if ($s.Id.StartsWith($From)) { $started = $true } else { continue } }

        $sec = switch -Regex ($s.Id) { '^0' { 'BUILD' } '^1' { 'OFFLINE - COLLECT HWID' } '^2' { 'ONLINE - COLLECT & UPLOAD' } }
        if ($sec -ne $section) { $section = $sec; Write-Host "`n== $section ==" -ForegroundColor Cyan }

        Write-Host "`n[$($s.Id)] $($s.Text)" -ForegroundColor White
        $key = Read-Host "Enter = capture in $Delay s, S = skip, Q = quit"
        if ($key -match '^[Qq]') { break }
        if ($key -match '^[Ss]') { continue }

        Get-ChildItem $staging -Filter *.png | Remove-Item -Force
        for ($i = $Delay; $i -gt 0; $i--) { Write-Host -NoNewline "$i.. "; Start-Sleep -Seconds 1 }
        Save-Screenshot -Folder $staging
        $shot = Get-ChildItem $staging -Filter *.png | Sort-Object LastWriteTime | Select-Object -Last 1
        if (-not $shot) { Write-Warning 'No screenshot was saved.'; continue }
        $dest = Join-Path $OutDir "$($s.Id).png"
        Move-Item -LiteralPath $shot.FullName -Destination $dest -Force
        Write-Host "saved $dest" -ForegroundColor Green
    }
} finally {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "`nDone. Crop/blur tenant names, accounts, serials and hashes in $OutDir before committing." -ForegroundColor Yellow
