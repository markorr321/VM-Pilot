# Route D: Online, Autopilot v2

The VM posts its own device identifier for Autopilot device preparation from
inside Windows setup, then restarts and enrolls.

**Before you start:** [set up VM-Pilot](../setup/) and build Windows 11 26H2.
You'll sign in with an Intune admin account inside the VM, and the VM needs
the internet.

## Start the VM

**Step 1.** Select **Online**, keep **Win11 26H2**, and name the VM. The
screenshots use **Demo-004**. Click **COLLECT & UPLOAD**.

![Online, COLLECT & UPLOAD](../../images/online-v2-01-collect-and-upload.png)

**Step 2.** VM-Pilot creates and starts the VM, then shows **Complete** and
copies the device serial to your clipboard. In the VM's window, Windows setup
is waiting at **Is this the right country or region?** Leave it there.

![VM created](../../images/online-v2-02-vm-created.png)

## Register from inside the VM

**Step 3.** In the VM's window, press **Shift+F10** to open a command prompt,
and change to the root of the drive:

```cmd
cd \
```

![cd to the root of C:](../../images/online-v2-03-cd-to-root.png)

**Step 4.** Run the import script:

```cmd
import.bat
```

The first time, it installs the Autopilot import tool from the PowerShell
Gallery, so the VM needs internet access for this step.

![Running import.bat](../../images/online-v2-04-import-bat.png)

**Step 5.** In **Autopilot Import GUI**, select **Device Preparation**. There's
no group tag here: device preparation targets an Entra group instead. **DEVICE
IDENTIFIER** shows the `Manufacturer,Model,Serial` line it will post. Leave
**Restart this device after the identifier is imported** unticked, and click
**REGISTER THIS DEVICE**.

![Device Preparation, REGISTER THIS DEVICE](../../images/online-v2-05-register-device.png)

**Step 6.** A Microsoft sign-in window opens. Enter your Intune admin
account.

![Entering the Intune admin account](../../images/online-v2-06-admin-sign-in.png)

**Step 7.** Click **Next** and finish signing in.

![Finishing the sign-in](../../images/online-v2-07-sign-in-next.png)

**Step 8.** The tool posts the identifier, and **LIVE OUTPUT** ends with
**Completed**. Click **Restart now**.

![Identifier added, Restart now](../../images/online-v2-08-restart-now.png)

**Step 9.** Click **Restart now** again to confirm.

![Confirming the restart](../../images/online-v2-09-confirm-restart.png)

## Enroll the VM

**Step 10.** The VM restarts.

![The VM restarting](../../images/online-v2-10-restarting.png)

**Step 11.** Windows setup starts again. **[Finish Windows setup](../finish-windows-setup/)**,
then come back here.

**Step 12.** At **Let's set things up for your work or school**, sign in with
an account in the user group your device preparation policy targets. The
device enrolls through Autopilot device preparation, and the setup page shows
your policy's apps and scripts as they're applied.

![Signing in for device preparation](../../images/online-v2-17-sign-in.png)

---

**Done.** Back to [the walkthrough](../), or [clean up the VM](../clean-up/)
when you're finished with it.
