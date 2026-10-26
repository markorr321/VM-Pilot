<#
.SYNOPSIS
    Runs VM-Pilot through a parent build, an Offline run and an Online run,
    capturing the screenshots for docs/WALKTHROUGH.md as it goes.

.DESCRIPTION
    Launches the dev build of VM-Pilot, drives it through UI Automation (the
    same controls a user clicks) and captures each screen with the Screenshot
    module (diecknet/PSScreenshot) into docs/images. Settings are 4 CPU
    cores, 16 GB RAM and a 50 GB parent disk unless overridden.

    The only hands-on step is in Online mode: the Autopilot import tool runs
    inside the VM, so you choose v1, start the import and sign in there. The
    runner beeps and waits for that, then carries on by itself.

    What a full run does on this host:
      - Rebuilds the parent VHDX for -Release (-Language) at -DiskGB. That
        REMOVES every VM built on that parent. -SkipBuild keeps the parent.
      - Removes and recreates the WALK-OFF and WALK-ON VMs.
      - Leaves WALK-ON running (enrolled or at OOBE) and WALK-OFF turned off.

.PARAMETER SkipBuild
    Reuse the existing parent VHDX and skip the build screens.

.PARAMETER SkipOffline
.PARAMETER SkipOnline
    Skip that section.

.EXAMPLE
    .\docs\Invoke-Walkthrough.ps1
    .\docs\Invoke-Walkthrough.ps1 -SkipBuild -SkipOffline   # Online only

.NOTES
    Needs: elevation (it asks via UAC), PowerShell 7, the Screenshot module
    cloned at -ScreenshotModule (git clone https://github.com/diecknet/PSScreenshot
    C:\Projects\PSScreenshot), and VM-Pilot's windows on the primary monitor.
    The images are PNGs of just the window, so there's nothing else on screen
    to crop; blur the tenant name, account, serial and hash before committing.
#>
[CmdletBinding()]
param(
    [string]$Root = (Split-Path $PSScriptRoot -Parent),
    [string]$OutDir = (Join-Path $PSScriptRoot 'images'),
    [string]$ScreenshotModule = 'C:\Projects\PSScreenshot\src\Screenshot\Screenshot.psd1',
    [string]$Release = '26H2',
    [string]$Language = 'en-us',
    [int]$Cpu = 4,
    [int]$RamGB = 16,
    [int]$DiskGB = 50,
    [string]$OfflineVM = 'WALK-OFF',
    [string]$OnlineVM = 'WALK-ON',
    [switch]$SkipBuild,
    [switch]$SkipOffline,
    [switch]$SkipOnline
)
$ErrorActionPreference = 'Stop'

# UI Automation can't reach an elevated window from a non-elevated process,
# and VM-Pilot needs Hyper-V, so the whole run is elevated.
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')) {
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"") + ($PSBoundParameters.GetEnumerator() | ForEach-Object {
        if ($_.Value -is [switch]) { if ($_.Value) { "-$($_.Key)" } } else { "-$($_.Key)", "`"$($_.Value)`"" } })
    Start-Process pwsh -Verb RunAs -ArgumentList $args
    return
}

Import-Module $ScreenshotModule -Force
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
Add-Type -Namespace Walk -Name Native -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
[DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
[DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr hWnd, int attr, out RECT rect, int size);
// The frame as drawn. GetWindowRect also counts the invisible resize
// borders, which would put a strip of the desktop around each capture.
public static RECT GetFrameRect(IntPtr hWnd) {
    RECT r;
    if (DwmGetWindowAttribute(hWnd, 9, out r, Marshal.SizeOf(typeof(RECT))) != 0) GetWindowRect(hWnd, out r);
    return r;
}
'@
# Physical pixels from here on, so window rects match what CopyFromScreen reads.
[void][Walk.Native]::SetProcessDpiAwarenessContext([IntPtr](-4))

$script:GuiScript = Join-Path $Root 'VMPilot.GUI.ps1'
if (-not (Test-Path $script:GuiScript)) { throw "VMPilot.GUI.ps1 not found under $Root." }
New-Item -ItemType Directory -Force $OutDir, (Join-Path $OutDir 'frames') | Out-Null
$script:Frames = Join-Path $OutDir 'frames'
$script:Captured = [ordered]@{}

function Log { param([string]$Text, [string]$Color = 'Gray') Write-Host ("[{0:HH:mm:ss}] {1}" -f (Get-Date), $Text) -ForegroundColor $Color }

# ----- UI Automation helpers ---------------------------------------------
$AE = [System.Windows.Automation.AutomationElement]
$TS = [System.Windows.Automation.TreeScope]

function Get-ProcessWindows {
    # Every window of a process. UIA lists a WPF window that has an Owner (the
    # wizard, and every dialog) as a child of its owner, not at the top, so
    # this walks down through owned windows. Found fresh each call: dialogs
    # come and go, and a cached element goes stale when its window closes.
    param([int]$ProcessId)
    $byPid  = [System.Windows.Automation.PropertyCondition]::new($AE::ProcessIdProperty, $ProcessId)
    $isWin  = [System.Windows.Automation.PropertyCondition]::new($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::Window)
    $found  = [System.Collections.Generic.List[object]]::new()
    $queue  = [System.Collections.Generic.Queue[object]]::new()
    foreach ($w in $AE::RootElement.FindAll($TS::Children, $byPid)) { $queue.Enqueue($w) }
    while ($queue.Count) {
        $w = $queue.Dequeue(); $found.Add($w)
        try { foreach ($o in $w.FindAll($TS::Children, $isWin)) { $queue.Enqueue($o) } } catch { }
    }
    $found
}
function Find-Window {
    param([string]$TitleLike, [int]$ProcessId, [int]$TimeoutSec = 30)
    $end = (Get-Date).AddSeconds($TimeoutSec)
    do {
        $wins = if ($ProcessId) { Get-ProcessWindows $ProcessId } else {
            @($AE::RootElement.FindAll($TS::Children, [System.Windows.Automation.Condition]::TrueCondition)) }
        $w = $wins | Where-Object { $_.Current.Name -like $TitleLike } | Select-Object -First 1
        if ($w) { return $w }
        Start-Sleep -Milliseconds 300
    } while ((Get-Date) -lt $end)
    $null
}
function Find-Element {
    # By AutomationId, which WPF takes from x:Name. $null when it isn't there
    # (yet), including when its Visibility is Collapsed.
    param($Window, [string]$Id, [int]$TimeoutSec = 0)
    $end = (Get-Date).AddSeconds($TimeoutSec)
    $c = [System.Windows.Automation.PropertyCondition]::new($AE::AutomationIdProperty, $Id)
    do {
        try { $el = $Window.FindFirst($TS::Descendants, $c) } catch { $el = $null }
        if ($el) { return $el }
        if ($TimeoutSec) { Start-Sleep -Milliseconds 250 }
    } while ((Get-Date) -lt $end)
    $null
}
function Get-Text   { param($Window, [string]$Id) $el = Find-Element $Window $Id; if ($el) { $el.Current.Name } else { $null } }
function Invoke-Click { param($Window, [string]$Id)
    (Find-Element $Window $Id -TimeoutSec 10).GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
function Select-Radio { param($Window, [string]$Id)
    (Find-Element $Window $Id -TimeoutSec 10).GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select() }
function Set-Slider { param($Window, [string]$Id, [double]$Value)
    (Find-Element $Window $Id -TimeoutSec 10).GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).SetValue($Value) }
function Set-Text { param($Window, [string]$Id, [string]$Value)
    (Find-Element $Window $Id -TimeoutSec 10).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($Value) }

function Wait-Until {
    # Polls $Condition until it returns something truthy. Answers VM-Pilot's
    # dialogs on the way so a "Continue anyway?" never stalls the run.
    param([scriptblock]$Condition, [int]$TimeoutSec, [string]$What, [int]$IntervalMs = 500)
    $end = (Get-Date).AddSeconds($TimeoutSec)
    do {
        Resolve-Dialogs
        $r = & $Condition
        if ($r) { return $r }
        Start-Sleep -Milliseconds $IntervalMs
    } while ((Get-Date) -lt $end)
    throw "Timed out after $TimeoutSec s waiting for: $What"
}

# Dialogs VM-Pilot may raise mid-run, and which button answers them. Each is
# answered once; anything else is left for the user and logged.
$script:DialogAnswers = @(
    @{ Title = 'Low on resources';             Button = 'BtnPrimary' }   # CONTINUE ANYWAY
    @{ Title = '*parent VHDX already exists*'; Button = 'BtnPrimary' }   # REBUILD / REMOVE VMs & REBUILD
)
$script:Answered = @{}
function Resolve-Dialogs {
    foreach ($w in Get-ProcessWindows $script:Gui.Id) {
        $title = $w.Current.Name
        foreach ($d in $script:DialogAnswers) {
            if ($title -like $d.Title -and -not $script:Answered["$title$($w.Current.NativeWindowHandle)"]) {
                $script:Answered["$title$($w.Current.NativeWindowHandle)"] = $true
                Log "Dialog '$title' - answering with $($d.Button)" Yellow
                Invoke-Click $w $d.Button
            }
        }
    }
}

# ----- Screenshots ----------------------------------------------------------
function Save-Shot {
    # Brings the window to the front (the capture is read from the screen, so
    # anything on top of it would show) and saves just its frame as PNG.
    param($Window, [string]$Name, [string]$Folder = $OutDir)
    $h = [IntPtr]$Window.Current.NativeWindowHandle
    [void][Walk.Native]::ShowWindow($h, 9)   # SW_RESTORE, in case it's minimized
    [void][Walk.Native]::SetForegroundWindow($h)
    Start-Sleep -Milliseconds 600
    $r = [Walk.Native]::GetFrameRect($h)
    if ($r.Right -le $r.Left) { throw "Can't read the frame of '$($Window.Current.Name)'." }
    $f = New-Screenshot -X $r.Left -Y $r.Top -Width ($r.Right - $r.Left) -Height ($r.Bottom - $r.Top) -Path $Folder -FileName "$Name.png"
    if ($Folder -eq $OutDir) { $script:Captured[$Name] = $f.FullName; Log "captured $Name" Green }
    $f
}
function Save-ShotOnce { param($Window, [string]$Name) if (-not $script:Captured.Contains($Name)) { Save-Shot $Window $Name | Out-Null } }

# ----- VMs and vmconnect ----------------------------------------------------
function Remove-WalkVM {
    param([string]$Name)
    $vm = Get-VM -Name $Name -ErrorAction SilentlyContinue
    if (-not $vm) { return }
    Log "Removing earlier VM $Name" Yellow
    Close-VmConnect $Name
    if ($vm.State -ne 'Off') { Stop-VM -Name $Name -TurnOff -Force }
    $disks = @(Get-VMHardDiskDrive -VMName $Name | ForEach-Object Path)
    Remove-VM -Name $Name -Force
    $disks | ForEach-Object { Remove-Item -LiteralPath $_ -Force -ErrorAction SilentlyContinue }
}
function Close-VmConnect {
    param([string]$Name)
    Get-Process vmconnect -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like "$Name on *" } |
        ForEach-Object { [void]$_.CloseMainWindow() }
}
function Find-VmConnect {
    # vmconnect titles the window "<VM> on <host> - Virtual Machine Connection".
    param([string]$Name, [int]$TimeoutSec = 60)
    Find-Window -TitleLike "$Name on *" -TimeoutSec $TimeoutSec
}
function Wait-Heartbeat {
    # Hyper-V reports a heartbeat once Windows's integration services run
    # inside the VM; the desktop (or OOBE) is up shortly after.
    param([string]$Name, [int]$TimeoutSec = 600)
    [void](Wait-Until { (Get-VM -Name $Name).Heartbeat -like 'Ok*' } $TimeoutSec "$Name heartbeat" 2000)
}
function Wait-Reboot {
    # True when the VM's uptime drops; the condition keeps frames rolling.
    param([string]$Name, [int]$TimeoutSec, [scriptblock]$Tick)
    $last = (Get-VM -Name $Name).Uptime
    Wait-Until {
        if ($Tick) { & $Tick }
        $now = (Get-VM -Name $Name).Uptime
        $rebooted = $now -lt $last
        $last = $now
        $rebooted
    } $TimeoutSec "$Name to reboot" 10000
}
function Send-ToWindow {
    param($Window, [string]$Keys)
    $h = [IntPtr]$Window.Current.NativeWindowHandle
    [void][Walk.Native]::SetForegroundWindow($h)
    Start-Sleep -Milliseconds 500
    [System.Windows.Forms.SendKeys]::SendWait($Keys)
}
function Read-KeyIfAny {
    try { if ([Console]::KeyAvailable) { return [Console]::ReadKey($true) } } catch { }
    $null
}

# ----- Launch VM-Pilot ------------------------------------------------------
Log "Removing earlier walkthrough VMs"
Remove-WalkVM $OfflineVM; Remove-WalkVM $OnlineVM

Log "Launching VM-Pilot from $Root"
$script:Gui = Start-Process pwsh -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script:GuiScript`"" -WindowStyle Hidden -PassThru
$main = Find-Window -TitleLike 'VM-Pilot' -ProcessId $script:Gui.Id -TimeoutSec 90
if (-not $main) { throw 'The VM-Pilot window did not appear.' }
Start-Sleep -Seconds 2   # catalog check and host status settle

function Set-MainChoices {
    param([string]$Mode, [string]$VMName, [string]$ApVersion = 'v1')
    Select-Radio $main "Mode$Mode"
    Select-Radio $main ('Rel' + ($Release -replace '-', '_'))
    Set-Slider $main 'CpuSlider' $Cpu
    Set-Slider $main 'RamSlider' $RamGB
    if ($Mode -eq 'Offline') { Select-Radio $main "Ap$ApVersion" }
    if ($VMName) { Set-Text $main 'VMNameBox' $VMName }
    Start-Sleep -Milliseconds 400
}
function Start-Run {
    # Clicks COLLECT and captures the main window once the run is under way.
    param([string]$Shot)
    Invoke-Click $main 'RunButton'
    [void](Wait-Until { (Get-Text $main 'StatusText') -match 'Injecting|Booting|Creating' } 180 'the run to start')
    Save-ShotOnce $main $Shot
}

try {
    # ===== 1. Build the parent ============================================
    if (-not $SkipBuild) {
        Log '== Build =='
        Set-MainChoices -Mode Offline
        Save-ShotOnce $main '01-main-window'
        Invoke-Click $main 'IsoWizardButton'
        $wiz = Find-Window -TitleLike '*Install Media' -ProcessId $script:Gui.Id -TimeoutSec 30
        if (-not $wiz) { throw 'The install media wizard did not open.' }
        Set-Slider $wiz 'DiskSlider' $DiskGB
        Start-Sleep -Milliseconds 400
        Save-ShotOnce $wiz '02-setup-wizard'
        Invoke-Click $wiz 'BtnBuild'
        $done = Wait-Until {
            $s = Get-Text $wiz 'WizStatus'
            if     ($s -match '^Downloading… (\d+)%' -and [int]$Matches[1] -ge 5 -and [int]$Matches[1] -le 95) { Save-ShotOnce $wiz '03-build-download' }
            elseif ($s -match '^Reusing cached media')                                                   { Save-ShotOnce $wiz '03-build-cached' }
            elseif ($s -match '^Applying Windows image… (\d+)%' -and [int]$Matches[1] -ge 10)            { Save-ShotOnce $wiz '04-build-apply' }
            elseif ($s -match 'Build your first VM')  { Save-ShotOnce $wiz '05-build-done'; return 'built' }
            elseif ($s -match '^Build failed')         { return $s }
            $false
        } 5400 'the parent build' 200
        if ($done -ne 'built') { throw "Parent build failed: $done" }
        [void](Wait-Until { -not (Get-ProcessWindows $script:Gui.Id | Where-Object { $_.Current.Name -like '*Install Media' }) } 30 'the wizard to close')
    }

    # ===== 2. Offline: COLLECT HWID =======================================
    if (-not $SkipOffline) {
        Log '== Offline =='
        Set-MainChoices -Mode Offline -VMName $OfflineVM -ApVersion v1
        Save-ShotOnce $main '10-offline-ready'
        Start-Run '11-offline-running'
        $vc = Find-VmConnect $OfflineVM 120
        if (-not $vc) { throw 'vmconnect did not open for the Offline VM.' }
        [void](Wait-Until { (Get-Text $main 'StatusText') -match '^Collecting' } 300 'collection to start')
        Start-Sleep -Seconds 90   # past the boot logo, into Windows setup
        Save-ShotOnce $vc '12-offline-vm'
        [void](Wait-Until { (Find-Element $main 'HashPathText') -or (Find-Element $main 'ResultText') } 1500 'the Offline run to finish' 2000)
        Start-Sleep -Seconds 1
        Save-ShotOnce $main '13-offline-complete'
        $err = Get-Text $main 'ResultText'
        if ($err) { Log "Offline run reported: $err" Red }

        Start-Process explorer.exe -ArgumentList '"C:\Autopilot CSV Collection"'
        $ex = Find-Window -TitleLike 'Autopilot CSV Collection' -TimeoutSec 20
        if ($ex) {
            Start-Sleep -Seconds 1
            Save-ShotOnce $ex '14-offline-csv'
            try { $ex.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close() } catch { }
        }
        # The Offline VM has done its job; free its RAM for the Online run.
        Close-VmConnect $OfflineVM
        Stop-VM -Name $OfflineVM -TurnOff -Force -ErrorAction SilentlyContinue
    }

    # ===== 3. Online: COLLECT & UPLOAD =====================================
    if (-not $SkipOnline) {
        Log '== Online =='
        Set-MainChoices -Mode Online -VMName $OnlineVM
        Save-ShotOnce $main '20-online-ready'
        Start-Run '21-online-running'
        $vc = Find-VmConnect $OnlineVM 120
        if (-not $vc) { throw 'vmconnect did not open for the Online VM.' }
        Wait-Heartbeat $OnlineVM
        Start-Sleep -Seconds 60   # OOBE's region screen
        Save-ShotOnce $vc '22-online-oobe'

        # Shift+F10 opens a command prompt at OOBE; import.bat installs and
        # starts the Autopilot import tool.
        Send-ToWindow $vc '+{F10}'
        Start-Sleep -Seconds 4
        Send-ToWindow $vc 'C:\import.bat{ENTER}'
        Start-Sleep -Seconds 3
        Save-ShotOnce $vc '23-online-import'

        [Console]::Beep(880, 250); [Console]::Beep(1100, 350)
        Write-Host ''
        Write-Host 'YOUR TURN, in the VM window:' -ForegroundColor Cyan
        Write-Host '  1. Wait for the Autopilot import window (it installs first).'
        Write-Host '  2. Choose v1 and start the import. Sign in with your Intune admin account.'
        Write-Host 'Back here, press  4  when the import window is showing,  5  at the sign-in page,'
        Write-Host 'and  Enter  once the upload is running. The VM is also captured every 10 s meanwhile.'
        Write-Host ''
        $n = 0
        $go = $false
        while (-not $go) {
            $k = Read-KeyIfAny
            switch ($k.KeyChar) {
                '4' { Save-Shot $vc '24-online-gui' | Out-Null }
                '5' { Save-Shot $vc '25-online-signin' | Out-Null }
            }
            if ($k -and $k.Key -eq 'Enter') { $go = $true; break }
            if (($n++ % 20) -eq 0) { Save-Shot $vc ('pause-{0:000}' -f ($n / 20)) $script:Frames | Out-Null }
            Start-Sleep -Milliseconds 500
        }

        # Upload and profile assignment, then the tool reboots the VM. Frames
        # every 10 s; the first is the upload, the last before the reboot is
        # the assignment.
        Log 'Waiting for the import to finish and the VM to reboot'
        $i = 0
        [void](Wait-Reboot $OnlineVM 1800 { Save-Shot $vc ('upload-{0:000}' -f ($script:i++)) $script:Frames | Out-Null })
        $frames = Get-ChildItem $script:Frames -Filter 'upload-*.png' | Sort-Object Name
        if ($frames) {
            Copy-Item $frames[0].FullName  (Join-Path $OutDir '26-online-upload.png')   -Force; $script:Captured['26-online-upload']   = 'frame'
            Copy-Item $frames[-1].FullName (Join-Path $OutDir '27-online-assigned.png') -Force; $script:Captured['27-online-assigned'] = 'frame'
        }

        # Back at OOBE, Autopilot finds the assigned profile.
        Wait-Heartbeat $OnlineVM
        Start-Sleep -Seconds 120
        Save-ShotOnce $vc '28-online-autopilot'

        [Console]::Beep(880, 250)
        Write-Host ''
        Write-Host 'Optional: sign in to the VM to run the enrollment, then press Enter here to' -ForegroundColor Cyan
        Write-Host 'capture the Enrollment Status Page. Press S to skip.' -ForegroundColor Cyan
        $ans = Read-Host
        if ($ans -notmatch '^[Ss]') { Save-ShotOnce $vc '29-online-esp' }
    }
} finally {
    Log 'Closing VM-Pilot'
    try { Invoke-Click $main 'ExitButton' } catch { }
    Write-Host ''
    Write-Host "Captured $($script:Captured.Count) screens into $OutDir" -ForegroundColor Green
    $script:Captured.Keys | ForEach-Object { "  $_" }
    Write-Host "Rolling frames are in $($script:Frames) (not needed in the repo)."
}
