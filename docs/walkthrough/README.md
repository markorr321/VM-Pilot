# VM-Pilot walkthrough

Setting up VM-Pilot for the first time, then collecting your first device,
exactly as a new user sees it. Each link below opens its own page of steps.

**You'll need** a Windows 10 or 11 Pro, Enterprise or Education PC, admin
rights, [PowerShell 7](https://aka.ms/powershell), about 35 GB of free disk
and an internet connection. To import into Intune, or to use Online mode, an
Intune admin account.

## 1. Set up VM-Pilot (once)

**[Set up VM-Pilot](setup/)**: install it, build Windows 11 26H2, and check
your settings.

## 2. Register a device

Pick one route.

| | Autopilot v1 (hardware hash) | Autopilot v2 (device preparation) |
| --- | --- | --- |
| **Offline**: save a CSV, import it into Intune yourself | **[Route A: Offline, v1](offline-v1/)** | **[Route B: Offline, v2](offline-v2/)** |
| **Online**: the VM registers itself from inside | **[Route C: Online, v1](online-v1/)** | **[Route D: Online, v2](online-v2/)** |

| | Offline | Online |
| --- | --- | --- |
| **You get** | A CSV you import into Intune | The VM registered and enrolled in Intune |
| **Sign-in needed** | Only when you import | An Intune admin account, inside the VM |
| **VM needs the internet** | No | Yes |
| **Use it when** | You want the hash, or need to import later or elsewhere | You want an enrolled test device end to end |

v1 registers the hardware hash with Windows Autopilot and targets devices by
deployment profile and group tag. v2, Autopilot device preparation, uses a
`Manufacturer,Model,Serial` identifier and targets an Entra group instead.

## 3. Afterwards

- **[Next time](next-time/)**: remembered group tags and newer Windows media.
- **[Clean up VMs](clean-up/)**: remove the VMs you're done with.
- **[Reset VM-Pilot](reset/)**: remove everything VM-Pilot created on this PC.
