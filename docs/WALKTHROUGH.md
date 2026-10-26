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
   Microsoft's catalog and downloads it (about 4–6 GB). If the download is
   already cached from an earlier build, it's verified and reused instead.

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

9. Back at OOBE, Autopilot picks up the profile and shows your
   organization's sign-in page.

   ![Autopilot sign-in](images/28-online-autopilot.png)

10. Sign in as a user to run the enrollment. The Enrollment Status Page shows
    your organization's setup, and the device appears in Intune under
    **Devices > Windows enrollment > Devices** with the VM's serial.

    ![Enrollment Status Page](images/29-online-esp.png)

For **v2** (Device preparation), the import window posts the device
identifier instead. Add the device to the Entra group your Device preparation
policy targets, then reboot the VM to restart OOBE.

## Retaking the screenshots

[Invoke-Walkthrough.ps1](Invoke-Walkthrough.ps1) runs all three sections by
itself: it launches VM-Pilot, drives the controls through UI Automation,
answers VM-Pilot's own dialogs, watches the VMs boot and reboot, and saves
each window as a PNG in `docs/images` with the
[Screenshot](https://github.com/diecknet/PSScreenshot) module.

```powershell
git clone https://github.com/diecknet/PSScreenshot C:\Projects\PSScreenshot
.\docs\Invoke-Walkthrough.ps1                        # build + Offline + Online
.\docs\Invoke-Walkthrough.ps1 -SkipBuild -SkipOffline  # Online only
```

It asks for elevation, then needs you only in Online mode: the Autopilot
import tool runs inside the VM, so when it beeps, choose **v1**, start the
import and sign in there, pressing **4** and **5** in the console at the
import window and the sign-in page and **Enter** once the upload is running.
It then waits for the reboot by itself. At the end it offers to capture the
Enrollment Status Page if you sign in to the VM.

Before you run it:

- A full run rebuilds the parent VHDX for 26H2, which **removes every VM
  built on it**. Use `-SkipBuild` to keep the parent and skip the build
  screens.
- It removes and recreates `WALK-OFF` and `WALK-ON`, and leaves `WALK-ON`
  running.
- Keep VM-Pilot and vmconnect on the primary monitor.
- The captures are of just the window, but they still show your tenant name,
  account, serial and hash. Blur those before committing.
