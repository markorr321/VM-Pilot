# Reset VM-Pilot

Reset removes what VM-Pilot has created on this PC: its VMs, parent VHDXs,
downloaded media, catalogs and settings. Only VMs VM-Pilot built are ever
listed; other VMs are never touched.

**Step 1.** Click **⚙** at the top right.

![Settings button](../../images/reset-01-settings-button.png)

**Step 2.** Under **RESET**, click **RESET VM-PILOT…**.

![RESET VM-PILOT…](../../images/reset-02-settings.png)

**Step 3.** Each category shows how many items it holds and their size, and
the list below shows exactly what will go. Untick anything you want to keep.
**Collected hash / identifier CSVs** is unticked by default; the screenshots
include it. Click **RESET**.

![Reset VM-Pilot categories](../../images/reset-03-categories.png)

**Step 4.** Check the summary and click **YES, RESET**. This can't be undone,
and rebuilding a parent means downloading Windows media again.

![Are you sure?](../../images/reset-04-are-you-sure.png)

**Step 5.** When it shows **Reset complete.**, every category reads
**none**. Click **CLOSE**. To use VM-Pilot again, start from
[Build Windows 11 26H2](../setup/#build-windows-11-26h2).

![Reset complete](../../images/reset-05-complete.png)

---

Back to [the walkthrough](../).
