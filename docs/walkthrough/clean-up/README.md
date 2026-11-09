# Clean up VMs

**Step 1.** Click **CLEANUP VMs**.

![CLEANUP VMs](../../images/cleanup-01-cleanup-button.png)

**Step 2.** **VM Cleanup** lists every VM on this PC with its state. Tick the
ones you're done with and click **REMOVE SELECTED**, or click **REMOVE ALL**
to remove every VM listed. The screenshots remove all four demo VMs.

![VM Cleanup, REMOVE ALL](../../images/cleanup-02-remove-all.png)

**REMOVE ALL** includes VMs you didn't create with VM-Pilot, so check the list
first.

**Step 3.** Confirm. The popup lists the VMs to be removed; click **REMOVE
ALL** (or **REMOVE**, for selected VMs). Each VM is stopped, deleted from
Hyper-V, and its `C:\VMs\<name>` folder is wiped.

![Confirm Remove ALL](../../images/cleanup-03-confirm-remove-all.png)

**Step 4.** The list refreshes; here it shows **(no VMs)**. Click **CLOSE**.

![No VMs left](../../images/cleanup-04-no-vms.png)

---

Back to [the walkthrough](../).
