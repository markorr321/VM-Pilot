# Route B: Offline, Autopilot v2

Autopilot device preparation (v2) uses a device identifier instead of a
hash: one line of `Manufacturer,Model,Serial`. VM-Pilot saves it to a CSV;
you add it to Intune as a corporate device identifier, then restart the VM so
it enrolls.

**Before you start:** [set up VM-Pilot](../setup/) and build Windows 11 26H2.

## Save the identifier to a CSV

**Step 1.** Select **Offline** and **v2 Identifier**, keep **Win11 26H2**,
and give the VM a name. The screenshots use **Demo-002**. There's no **GROUP
TAG**, since device preparation targets an Entra group instead, and the
button reads **CREATE VM & COLLECT IDENTIFIER**. Click it.

**Step 2.** VM-Pilot creates the VM, starts it, and reads its identifier
while Windows sets itself up. A window onto the VM opens; there's nothing to
do in it. This takes a few minutes.

![v2 run under way](../../images/offline-v2-identifier-01-collect-identifier.png)

**Step 3.** It ends with **Complete** and the device serial, already on your
clipboard. A popup shows where the CSV was saved:
`AutoPilotID-<serial>.csv` in your export folder.

![Device identifier saved](../../images/offline-v2-identifier-02-identifier-saved.png)

## Add the identifier to Intune

**Step 4.** In Intune, go to **Devices > Windows > Enrollment** and open the
**Corporate device identifiers** tab. Click **Add**, then **Upload CSV
file**.

![Corporate device identifiers](../../images/offline-v2-identifier-03-corporate-identifiers.png)

**Step 5.** Under **Select identifier type**, choose **Manufacturer, model
and serial number (Windows only)**.

![Selecting the identifier type](../../images/offline-v2-identifier-04-identifier-type.png)

**Step 6.** Under **Import identifiers**, click the folder button and choose
the CSV from Step 3.

![Selecting the CSV](../../images/offline-v2-identifier-05-select-file.png)

**Step 7.** Click **Add**. The device appears in the **Corporate device
identifiers** list as `MICROSOFTCORPORATION,VIRTUALMACHINE,<serial>` with
the status **Not contacted** until the VM enrolls.

![Adding the identifier](../../images/offline-v2-identifier-06-add.png)

## Enroll the VM

After collecting the identifier, VM-Pilot started the VM again, and it's
waiting at the first Windows setup screen. It got there before the
identifier was added, so a restart makes Windows setup check again.

**Step 8.** Restart the VM. From an admin PowerShell window on this PC:

```powershell
Restart-VM -Name 'Demo-002' -Force
```

Use your VM's name in place of `Demo-002`. Or, in the VM's window, press
**Shift+F10** and run:

```cmd
shutdown /r /t 0
```

![Restarting the VM from Shift+F10](../../images/offline-v2-identifier-07-restart-vm.png)

**Step 9.** Windows setup starts again. **[Finish Windows setup](../finish-windows-setup/)**,
then come back here.

**Step 10.** At **Let's set things up for your work or school**, sign in with
an account in the user group your device preparation policy targets. Because
the device matches a corporate identifier, it enrolls through Autopilot device
preparation, and the setup page shows your policy's apps and scripts as
they're applied.

![Signing in for device preparation](../../images/offline-v2-identifier-14-sign-in.png)

---

**Done.** Back to [the walkthrough](../), or [clean up the VM](../clean-up/)
when you're finished with it.
