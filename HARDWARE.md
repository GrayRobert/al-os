# Hardware matrix

What has been tried, and how. "Emulated" means a QEMU boot in CI (the scripted stand-in model, so it proves booting, mounting, the init, skills, the Gate; it cannot prove real WiFi chips, firmware, GPUs or speed). "Real" means someone booted it on the machine.

| Machine | Boot | WiFi | Result |
|---|---|---|---|
| QEMU BIOS + USB, e1000 | emulated | none | CI (see the boot-matrix job) |
| QEMU UEFI + USB, virtio | emulated | none | CI |
| QEMU BIOS + SATA, rtl8139 | emulated | none | CI |
| QEMU UEFI + NVMe, e1000 | emulated | none | CI |
| ASUS Chromebox (Intel 7265) | real | Intel 7265 firmware shipped | v0.7.3 booted; v0.8.x and later not yet tested on it |

## Add your machine
1. Boot AL-OS, type `!hwreport`, then `!selftest`.
2. Open an issue with the "Hardware report" template and paste both outputs. Nothing in them is secret.
3. Say whether it booted from USB, whether the stick was found, and whether WiFi worked (`!wifi`).

Only the Intel 7265 firmware is shipped today. Other WiFi chips need their driver module and firmware added to `build.sh`; see DESIGN-HARDWARE.md.
