# Set up VM-Pilot

You do this once. Afterwards, [pick a route](../#2-register-a-device) to
register a device.

## Install and launch

In PowerShell 7:

```powershell
Install-Module VM-Pilot -Scope CurrentUser
Start-VMPilot
```

VM-Pilot asks for admin rights, then checks two things before it opens.

**Step 1.** If Hyper-V isn't turned on, VM-Pilot offers to turn it on. Click
**ENABLE HYPER-V**. It takes 1–3 minutes, then asks you to restart the PC.
Run `Start-VMPilot` again afterwards.

![Hyper-V Required dialog](../../images/setup-01-enable-hyperv.png)

**Step 2.** VMs need the internet to reach Microsoft. If this PC has no
Hyper-V network switch that can get there, VM-Pilot offers to create one.
**CREATE SWITCH** builds one on your network adapter; this PC's network drops
for a few seconds while it does. **NOT NOW** carries on, and you can set up a
switch later in Settings.

![Create a network switch dialog](../../images/setup-02-create-switch.png)

Most PCs already have Hyper-V's Default Switch, so you may not see this one.

## Build Windows 11 26H2

VM-Pilot builds each Windows release once, as a *parent* virtual disk. Every
VM is a small disk on top of it, so after this one-time build a new VM takes
minutes.

**Step 3.** VM-Pilot opens. Under **WINDOWS RELEASE**, select **Win11 26H2**,
the newest release. Its red dot reads **Not built**: Windows hasn't been
downloaded yet. Click **SETUP Win11 26H2**.

![Main window with 26H2 not built](../../images/setup-03-not-built.png)

**Step 4.** The **Get Windows 11 26H2 Install Media** wizard opens. Leave
**DISK SIZE** at 50 GB: that's the most each VM's disk can grow to, and it
only takes up what Windows writes, usually 20–25 GB. Click **DOWNLOAD &
BUILD**.

![Install media wizard](../../images/setup-04-download-and-build.png)

Already have Windows 11 26H2 media? Click **USE EXISTING ISO** instead and
pick the file; that skips the download.

**Step 5.** VM-Pilot downloads the official Windows media from Microsoft,
about 6 GB. Allow 10–30 minutes.

![Downloading Windows](../../images/setup-05-downloading.png)

**Step 6.** The download is checked against Microsoft's published size and
hash, then installed into `C:\VMs\Win11-26H2.vhdx`.

![Applying the Windows image](../../images/setup-06-applying.png)

**Step 7.** **Parent VHDX built. Build your first VM!** The wizard closes by
itself, and the 26H2 dot in the main window turns green: **Ready**.

![Build complete](../../images/setup-07-parent-built.png)

## Check your settings

**Step 8.** Click **⚙** at the top right. The defaults work for most people;
changes save as soon as you make them.

- **Remember my last choices**: release, language, mode, CPU, RAM and
  Autopilot version come back next time.
- **Check for newer Windows builds**: tells you when Microsoft has newer
  media for a release you've built (see [Next time](../next-time/)).
- **NETWORK SWITCH**: the Hyper-V switch new VMs connect to. Default Switch
  suits almost every network. The note underneath says whether Autopilot can
  work over the one selected; **CREATE…** makes a new one.
- **EXPORT FOLDER**: where Offline mode saves its CSVs,
  `C:\Autopilot CSV Collection` unless you change it with **BROWSE…**.
- **STORAGE**: how much disk VM-Pilot is using.
- **RESET VM-PILOT…**: see [Reset VM-Pilot](../reset/).

![Settings](../../images/reset-02-settings.png)

---

Setup is done. **Next:** [pick a route](../#2-register-a-device) to register a
device.
