# Route A: Offline, Autopilot v1

VM-Pilot saves the VM's hardware hash to a CSV; you import it into Intune,
then restart the VM so Autopilot enrolls it.

**Before you start:** [set up VM-Pilot](../setup/) and build Windows 11 26H2.

## Save the hash to a CSV

**Step 1.** Select **Offline** and **v1 Hash**, keep **Win11 26H2** (now
**Ready**), and give the VM a name. The screenshots use **Demo-001** with 4
cores and 16 GB; size it to suit your PC. The line under the sliders shows
what's free.

![Naming the VM](../../images/offline-v1-hash-01-name-vm.png)

**Step 2.** Optionally enter a **GROUP TAG**. It's written into the CSV, so
Intune can target the device by it. The screenshots use **O365**.

![Entering a group tag](../../images/offline-v1-hash-02-group-tag.png)

**Step 3.** Click **CREATE VM & COLLECT HWID**.

![Click CREATE VM & COLLECT HWID](../../images/offline-v1-hash-03-collect-hwid.png)

**Step 4.** VM-Pilot creates the VM and puts a small collection script on
its disk. The status line shows each stage.

![Creating the VM](../../images/offline-v1-hash-04-creating-vm.png)

**Step 5.** The VM starts and reads its hardware hash while Windows sets
itself up, then shuts down. A window onto the VM opens; there's nothing to do
in it. This takes a few minutes.

![Collecting the hardware hash](../../images/offline-v1-hash-05-collecting-hash.png)

**Step 6.** VM-Pilot copies the CSV out of the VM and shows **Complete** with
the device serial, already on your clipboard. A popup shows where the CSV was
saved: `AutoPilotHWID-<serial>.csv` in your export folder. **OPEN FOLDER**
shows it in Explorer.

![Hardware hash saved](../../images/offline-v1-hash-06-hash-saved.png)

## Import the CSV into Intune

**Step 7.** Click **OPEN AUTOPILOT**. Intune's **Windows Autopilot devices**
page opens in your browser.

![Click OPEN AUTOPILOT](../../images/offline-v1-hash-07-open-autopilot.png)

**Step 8.** Sign in with your Intune admin account if asked, then click
**Import**.

![Windows Autopilot devices](../../images/offline-v1-hash-08-intune-import.png)

**Step 9.** In **Add Autopilot devices**, click the folder button and choose
the CSV from Step 6.

![Selecting the CSV](../../images/offline-v1-hash-09-select-csv.png)

**Step 10.** Intune checks the file: **Rows formatted correctly: 1**. Click
**Import**.

![CSV checked, ready to import](../../images/offline-v1-hash-10-csv-checked.png)

**Step 11.** The import runs in the background and can take up to 15
minutes; the bell at the top right shows its progress.

![Import in progress](../../images/offline-v1-hash-11-importing.png)

**Step 12.** When it finishes, the notification reads **Devices imported: 1
Windows Autopilot device(s) uploaded successfully**.

![Import completed](../../images/offline-v1-hash-12-import-completed.png)

**Step 13.** Paste the serial from your clipboard into **Search** (click
**Refresh** first if the list hasn't updated). The device is listed with
your group tag. Once Intune has matched it to a deployment profile,
**Profile status** reads **Assigned**: the device is ready for Autopilot.
That can take a few more minutes, so click **Refresh** until it does.

![Device imported with its profile assigned](../../images/offline-v1-hash-13-profile-assigned.png)

## Enroll the VM

After collecting the hash, VM-Pilot started the VM again, and it's waiting
at the first Windows setup screen. It got there before Intune assigned the
profile, so it already checked for Autopilot and found nothing. A restart
makes it check again.

**Step 14.** Restart the VM. From an admin PowerShell window on this PC:

```powershell
Restart-VM -Name 'Demo-001' -Force
```

Use your VM's name in place of `Demo-001`. Or, in the VM's window, press
**Shift+F10** and run:

```cmd
shutdown /r /t 0
```

![Restarting the VM from Shift+F10](../../images/offline-v1-hash-14-restart-vm.png)

The hash collection only runs once, so the restart goes straight back to
Windows setup.

**Step 15.** This time Autopilot finds the profile and skips the region and
keyboard screens. Windows shows **Let's set things up for your work or
school** with a Microsoft sign-in; if your tenant has company branding set up
in Entra ID, you'll see your organization's name and logo here. Sign in as a
user to finish enrolling; the Enrollment Status Page shows your
organization's setup as it's applied.

![Ready for Autopilot enrollment](../../images/offline-v1-hash-15-ready-for-enrollment.png)

---

**Done.** Back to [the walkthrough](../), or [clean up the VM](../clean-up/)
when you're finished with it.
