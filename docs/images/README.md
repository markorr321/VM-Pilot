# Walkthrough screenshots

The images used by the [walkthrough](../walkthrough/), listed by page and
step. ✓ = captured and in use. ⟳ = captured, but needs reshooting.

**To reshoot:** the 13 images marked ⟳. They still show the main button's old
label (COLLECT & UPLOAD, COLLECT HWID or COLLECT IDENTIFIER); it now reads
CREATE VM, CREATE VM & COLLECT HWID or CREATE VM & COLLECT IDENTIFIER. The
main README also uses `online-v1-02-vm-created.png`.

## Set up VM-Pilot

| Step | File | Capture |
| --- | --- | --- |
| 1 | `setup-01-enable-hyperv.png` ✓ | Hyper-V Required dialog |
| 2 | `setup-02-create-switch.png` ✓ | Create a network switch? dialog |
| 3 | `setup-03-not-built.png` ⟳ | Main window, 26H2 **Not built**, SETUP highlighted |
| 4 | `setup-04-download-and-build.png` ✓ | Install media wizard, DOWNLOAD & BUILD highlighted |
| 5 | `setup-05-downloading.png` ✓ | Wizard downloading |
| 6 | `setup-06-applying.png` ✓ | Wizard applying the image (78%) |
| 7 | `setup-07-parent-built.png` ✓ | Wizard showing **Parent VHDX built** |
| 8 | `reset-02-settings.png` ✓ | Settings dialog (shared with Reset, Step 2) |

## Route A: Offline, v1

| Step | File | Capture |
| --- | --- | --- |
| 1 | `offline-v1-hash-01-name-vm.png` ⟳ | VM name highlighted, 26H2 **Ready** |
| 2 | `offline-v1-hash-02-group-tag.png` ⟳ | Group tag highlighted |
| 3 | `offline-v1-hash-03-collect-hwid.png` ⟳ | CREATE VM & COLLECT HWID highlighted |
| 4 | `offline-v1-hash-04-creating-vm.png` ✓ | "Creating virtual machine…" |
| 5 | `offline-v1-hash-05-collecting-hash.png` ✓ | "Collecting hardware hash inside VM…" |
| 5 | *optional* | The vmconnect window while the VM collects |
| 6 | `offline-v1-hash-06-hash-saved.png` ⟳ | Complete + Hardware hash saved popup |
| 6 | *optional* | Explorer with the CSV selected, after OPEN FOLDER |
| 7 | `offline-v1-hash-07-open-autopilot.png` ⟳ | OPEN AUTOPILOT highlighted |
| 8 | `offline-v1-hash-08-intune-import.png` ✓ | Windows Autopilot devices, Import highlighted |
| 9 | `offline-v1-hash-09-select-csv.png` ✓ | Add Autopilot devices, file picker highlighted |
| 10 | `offline-v1-hash-10-csv-checked.png` ✓ | Rows formatted correctly, Import highlighted |
| 11 | `offline-v1-hash-11-importing.png` ✓ | Import in progress |
| 12 | `offline-v1-hash-12-import-completed.png` ✓ | Devices imported notification |
| 13 | `offline-v1-hash-13-profile-assigned.png` ✓ | Device found by serial, profile **Assigned** |
| 14 | `offline-v1-hash-14-restart-vm.png` ✓ | `shutdown /r /t 0` at Shift+F10 |
| 15 | `offline-v1-hash-15-ready-for-enrollment.png` ✓ | "Let's set things up for your work or school" sign-in |
| 15 | *optional* | The Enrollment Status Page after signing in |

## Route B: Offline, v2

| Step | File | Capture |
| --- | --- | --- |
| 2 | `offline-v2-identifier-01-collect-identifier.png` ✓ | Demo-002, v2 Identifier, run under way ("Booting VM…") |
| 3 | `offline-v2-identifier-02-identifier-saved.png` ⟳ | Complete + Device identifier saved popup |
| 4 | `offline-v2-identifier-03-corporate-identifiers.png` ✓ | Corporate device identifiers tab, Add highlighted |
| 5 | `offline-v2-identifier-04-identifier-type.png` ✓ | Identifier type selected |
| 6 | `offline-v2-identifier-05-select-file.png` ✓ | File picker highlighted |
| 7 | `offline-v2-identifier-06-add.png` ✓ | File chosen, Add highlighted |
| 7 | *optional* | The new identifier in the list after Add |
| 8 | `offline-v2-identifier-07-restart-vm.png` ✓ | `shutdown /r /t 0` at Shift+F10 in Demo-002 |
| 10 | `offline-v2-identifier-14-sign-in.png` ✓ | "Let's set things up for your work or school" sign-in |
| 10 | *optional* | The device preparation progress page after signing in |

## Route C: Online, v1

| Step | File | Capture |
| --- | --- | --- |
| 1 | `online-v1-01-collect-and-upload.png` ⟳ | Demo-003, Online, CREATE VM highlighted |
| 2 | `online-v1-02-vm-created.png` ⟳ | Complete + device serial |
| 3 | `online-v1-03-cd-to-root.png` ✓ | `cd \` at Shift+F10 |
| 4 | `online-v1-04-import-bat.png` ✓ | `import.bat` |
| 5 | `online-v1-05-installing-from-gallery.png` ✓ | Installing the import tool from the PowerShell Gallery |
| 6 | `online-v1-06-group-tag.png` ✓ | Autopilot Import GUI, v1, group tag O365 |
| 7 | `online-v1-07-register-device.png` ✓ | REGISTER THIS DEVICE highlighted |
| 8 | `online-v1-08-admin-sign-in.png` ✓ | Microsoft sign-in, admin account entered |
| 9 | `online-v1-09-sign-in-next.png` ✓ | Next highlighted |
| 10 | `online-v1-10-importing.png` ✓ | Importing device into Autopilot |
| 11 | `online-v1-11-waiting-for-profile.png` ✓ | Waiting for deployment profile assignment |
| 12 | `online-v1-12-restarting.png` ✓ | "Just a moment…" after the restart |
| 13 | `online-v1-13-ready-for-enrollment.png` ✓ | "Let's set things up for your work or school" sign-in |
| 13 | *optional* | The Enrollment Status Page after signing in |

## Route D: Online, v2

| Step | File | Capture |
| --- | --- | --- |
| 1 | `online-v2-01-collect-and-upload.png` ⟳ | Demo-004, Online, CREATE VM highlighted |
| 2 | `online-v2-02-vm-created.png` ⟳ | Complete + device serial |
| 3 | `online-v2-03-cd-to-root.png` ✓ | `cd` to the root at Shift+F10 |
| 4 | `online-v2-04-import-bat.png` ✓ | `import.bat` |
| 5 | `online-v2-05-register-device.png` ✓ | Device Preparation, REGISTER THIS DEVICE highlighted |
| 6 | `online-v2-06-admin-sign-in.png` ✓ | Microsoft sign-in, admin account entered |
| 7 | `online-v2-07-sign-in-next.png` ✓ | Next highlighted |
| 8 | `online-v2-08-restart-now.png` ✓ | Completed, Restart now highlighted |
| 9 | `online-v2-09-confirm-restart.png` ✓ | Restart this device now confirmation |
| 10 | `online-v2-10-restarting.png` ✓ | "Just a moment…" after the restart |
| 12 | `online-v2-17-sign-in.png` ✓ | "Let's set things up for your work or school" sign-in |
| 12 | *optional* | The device preparation progress page after signing in |

## Finish Windows setup

| Step | File | Capture |
| --- | --- | --- |
| 1 | `offline-v2-identifier-08-region.png` ✓ | Country or region, United States highlighted |
| 2 | `offline-v2-identifier-09-keyboard.png` ✓ | Keyboard layout, US highlighted |
| 3 | `offline-v2-identifier-10-second-keyboard.png` ✓ | Second keyboard layout, Skip highlighted |
| 4 | `offline-v2-identifier-11-license.png` ✓ | License agreement, Accept highlighted |
| 5 | `offline-v2-identifier-12-device-name.png` ✓ | Name your device, Demo-002, Next highlighted |
| 6 | `offline-v2-identifier-13-work-or-school.png` ✓ | Personal or work or school choice |

## Next time

| Step | File | Capture |
| --- | --- | --- |
| 1 | *needed* | GROUP TAG list open showing recent tags |
| 2 | *needed* | Amber **Update available** dot and **UPDATE** button |

## Clean up VMs

| Step | File | Capture |
| --- | --- | --- |
| 1 | `cleanup-01-cleanup-button.png` ⟳ | CLEANUP VMs highlighted |
| 2 | `cleanup-02-remove-all.png` ✓ | VM Cleanup listing Demo-002 to Demo-005, REMOVE ALL highlighted |
| 3 | `cleanup-03-confirm-remove-all.png` ✓ | Confirm Remove ALL, REMOVE ALL highlighted |
| 4 | `cleanup-04-no-vms.png` ✓ | VM Cleanup showing (no VMs) |

## Reset VM-Pilot

| Step | File | Capture |
| --- | --- | --- |
| 1 | `reset-01-settings-button.png` ⟳ | ⚙ highlighted |
| 2 | `reset-02-settings.png` ✓ | Settings, RESET VM-PILOT… highlighted |
| 3 | `reset-03-categories.png` ✓ | Reset VM-Pilot categories and item list, RESET highlighted |
| 4 | `reset-04-are-you-sure.png` ✓ | Are you sure? summary, YES, RESET highlighted |
| 5 | `reset-05-complete.png` ✓ | Reset complete, every category none |

## Not used

- `setup-06-applying-1-percent.png`: Step 6 of Set up uses the 78% one.
- `online-v2-11-region.png` to `online-v2-16-work-or-school.png`: the same
  Windows setup screens from Demo-004. *Finish Windows setup* uses the
  Demo-002 set.
