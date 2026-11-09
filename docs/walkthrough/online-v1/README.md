# Route C: Online, Autopilot v1

The VM uploads its own hardware hash to Windows Autopilot from inside Windows
setup, waits for its deployment profile, then restarts into Autopilot.

**Before you start:** [set up VM-Pilot](../setup/) and build Windows 11 26H2.
You'll sign in with an Intune admin account inside the VM, and the VM needs
the internet.

## Start the VM

**Step 1.** Select **Online**, keep **Win11 26H2**, and name the VM. The
screenshots use **Demo-003**. Click **COLLECT & UPLOAD**.

![Online, COLLECT & UPLOAD](../../images/online-v1-01-collect-and-upload.png)

**Step 2.** VM-Pilot creates and starts the VM, then shows **Complete** and
copies the device serial to your clipboard. In the VM's window, Windows setup
is waiting at **Is this the right country or region?** Leave it there.

![VM created](../../images/online-v1-02-vm-created.png)

## Register from inside the VM

**Step 3.** In the VM's window, press **Shift+F10** to open a command prompt,
and change to the root of the drive:

```cmd
cd \
```

![cd to the root of C:](../../images/online-v1-03-cd-to-root.png)

**Step 4.** Run the import script:

```cmd
import.bat
```

![Running import.bat](../../images/online-v1-04-import-bat.png)

**Step 5.** The first time, it installs the Autopilot import tool from the
PowerShell Gallery, so the VM needs internet access for this step.

![Installing from the PowerShell Gallery](../../images/online-v1-05-installing-from-gallery.png)

**Step 6.** **Autopilot Import GUI** opens on **Register this device**, with
the VM's serial, model and maker under **This device**. Keep **Autopilot v1**
selected, and enter a **GROUP TAG** (and an **ASSIGNED USER UPN**) if you want
one.

![Autopilot Import GUI with a group tag](../../images/online-v1-06-group-tag.png)

**Step 7.** Click **REGISTER THIS DEVICE**.

![REGISTER THIS DEVICE](../../images/online-v1-07-register-device.png)

**Step 8.** A Microsoft sign-in window opens. Enter your Intune admin
account.

![Entering the Intune admin account](../../images/online-v1-08-admin-sign-in.png)

**Step 9.** Click **Next** and finish signing in.

![Finishing the sign-in](../../images/online-v1-09-sign-in-next.png)

**Step 10.** The tool uploads the hash and waits for Intune to import the
device. **LIVE OUTPUT** shows its progress.

![Importing the device into Autopilot](../../images/online-v1-10-importing.png)

**Step 11.** Once the device is imported and synced, the tool waits for the
deployment profile to be assigned. That can take several minutes.

![Waiting for the deployment profile](../../images/online-v1-11-waiting-for-profile.png)

## Enroll the VM

**Step 12.** Once the profile is assigned, the VM restarts on its own;
there's nothing to restart by hand.

![The VM restarting](../../images/online-v1-12-restarting.png)

**Step 13.** This time Autopilot finds the profile and skips the region and
keyboard screens. Windows shows **Let's set things up for your work or
school**. Sign in as a user to finish enrolling; the Enrollment Status Page
shows your organization's setup as it's applied.

![Ready for Autopilot enrollment](../../images/online-v1-13-ready-for-enrollment.png)

---

**Done.** Back to [the walkthrough](../), or [clean up the VM](../clean-up/)
when you're finished with it.
