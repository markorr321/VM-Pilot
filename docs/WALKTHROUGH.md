# VM-Pilot walkthrough

A screen-by-screen run through the three things VM-Pilot does: building a
parent VHDX, collecting a hardware hash in **Offline** mode, and registering a
device with Intune in **Online** mode.

Every run here uses the same settings:

| Setting | Value |
| --- | --- |
| Windows release | 26H2 |
| CPU cores | 4 |
| RAM | 16 GB |
| Disk size | 50 GB |

The host needs at least 16 GB of free RAM and about 30 GB of free disk for
these settings. VM-Pilot shows both under the CPU and RAM sliders and asks
before a run that won't fit.

## 1. Build the parent VHDX

A parent VHDX is built once per Windows release and language. Every VM is a
small differencing disk on top of it.

1. Launch VM-Pilot (elevated). Select **Offline**, **26H2**, set **CPU CORES**
   to 4 and **RAM** to 16 GB.

   ![VM-Pilot main window](images/01-main-window.png)

2. Click **SETUP**. In the **Get Windows 11 26H2 Install Media** wizard, leave
   **DISK SIZE** at 50 GB. This is the largest each VM's disk can grow; it
   only takes up what Windows writes, about 20–25 GB.

   ![Install media wizard](images/02-setup-wizard.png)

3. Click **DOWNLOAD & BUILD**. VM-Pilot finds the official media in
   Microsoft's catalog and downloads it (about 4–6 GB).

   ![Downloading media](images/03-build-download.png)

4. The download is checked against Microsoft's published hash, then applied
   to `C:\VMs\Win11-26H2.vhdx`.

   ![Applying the Windows image](images/04-build-apply.png)

5. When it reports **Parent VHDX built**, the wizard closes by itself.

   ![Build complete](images/05-build-done.png)

If you skip SETUP, the first COLLECT click opens the same wizard
automatically.

## 2. Offline mode: COLLECT HWID

Offline mode writes the hardware hash to a CSV inside the VM and copies it to
the host. The VM needs no network or sign-in.

1. Select **Offline** and **AUTOPILOT VERSION v1**, name the VM `WALK-OFF`, and
   keep 4 cores and 16 GB. Optionally enter a **GROUP TAG**.

   ![Offline mode ready](images/10-offline-ready.png)

2. Click **COLLECT HWID**. VM-Pilot creates the VM, injects the collection
   script and starts it.

   ![Offline run in progress](images/11-offline-running.png)

3. The VM boots and collects the hash during setup, before OOBE, then shuts
   itself down. There's nothing to do in the vmconnect window.

   ![VM collecting the hash](images/12-offline-vm.png)

4. VM-Pilot copies the CSV out, then shows **Complete** with the device
   serial (already on your clipboard) and where the CSV was saved.

   ![Offline run complete](images/13-offline-complete.png)

5. The CSV is in `C:\Autopilot CSV Collection\`, ready to import in Intune
   under **Devices > Windows enrollment > Devices > Import**.

   ![CSV on the host](images/14-offline-csv.png)

## 3. Online mode: COLLECT & UPLOAD

Online mode registers the VM with Intune from inside the VM, then lets
Autopilot enroll it. The VM needs internet and you need an Intune admin
account.

1. Select **Online**, name the VM `WALK-ON`, and keep 4 cores and 16 GB.

   ![Online mode ready](images/20-online-ready.png)

2. Click **COLLECT & UPLOAD**. VM-Pilot creates and starts the VM and opens
   vmconnect.

   ![Online run in progress](images/21-online-running.png)

3. The VM stops at the OOBE region screen. Leave it there.

   ![OOBE region screen](images/22-online-oobe.png)

4. Press **Shift+F10** and run `C:\import.bat`. The first time, it installs
   the Autopilot import tool from the PowerShell Gallery.

   ![Running import.bat](images/23-online-import.png)

5. The **Autopilot import** window opens with the device serial. Choose
   **v1**, add a Group Tag or Assigned User if you want, and start the
   registration.

   ![Autopilot import window](images/24-online-gui.png)

6. Sign in with your Intune admin account.

   ![Microsoft sign-in](images/25-online-signin.png)

7. The window uploads the hash and waits for Intune to finish the import.

   ![Uploading the hash](images/26-online-upload.png)

8. Once the Autopilot profile is assigned, the VM reboots.

   ![Profile assigned](images/27-online-assigned.png)

9. Back at OOBE, Autopilot picks up the profile and enrolls the device. The
   Enrollment Status Page shows your organization's setup.

   ![Autopilot enrollment](images/28-online-enroll.png)

10. The device appears in Intune under **Devices > Windows enrollment >
    Devices** with the VM's serial.

    ![Device in Intune](images/29-intune-device.png)

For **v2** (Device preparation), the import window posts the device
identifier instead. Add the device to the Entra group your Device preparation
policy targets, then reboot the VM to restart OOBE.

## Retaking the screenshots

The images come from [Capture-Walkthrough.ps1](Capture-Walkthrough.ps1), which
uses the [PSScreenshot](https://www.powershellgallery.com/packages/PSScreenshot)
module:

```powershell
Install-Module PSScreenshot -Scope CurrentUser
.\docs\Capture-Walkthrough.ps1                 # every step
.\docs\Capture-Walkthrough.ps1 -From 20        # resume at the Online steps
```

Run VM-Pilot elevated in another window. At each step the script says what to
put on screen; press **Enter**, switch to that window, and it captures the
primary monitor after a 5-second countdown (`S` skips a step, `Q` quits).
PSScreenshot only captures the primary monitor, so keep VM-Pilot and
vmconnect there.

The captures are full-screen. Crop them, and blur tenant names, accounts,
serials and hashes, before committing.
