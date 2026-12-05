# Al OS v0.5 - boots from a USB stick on real hardware

v0.4 gave Al a 7B brain, but only inside QEMU. v0.5 swaps the Alpine "virt" kernel for the
Alpine "lts" kernel (real drivers: USB storage, NVMe, SATA, keyboard) and packages Al as a
bootable USB stick. Same genome, same four commandments, same hard walls, same 7B brain.

## Make a stick (on any Linux box)
1. Unpack this folder. You need: an 8 GB or bigger USB stick, curl, xz, sudo.
2. `./prepare.sh` - downloads the brain once (~4.7 GB, two files, resumable) into `brain/`.
3. `sudo ./write-usb.sh /dev/sdX` - ERASES the stick, writes the OS, copies the brain onto it.
   It shows the stick's model and size, refuses your system disk, and asks you to type the
   device name before it writes anything.
4. Boot the i7 box from the stick (boot menu key, or pick USB in the firmware).
   Choose "Al OS (screen)". Both BIOS (syslinux menu) and UEFI (systemd-boot menu) work.

## Try it in QEMU first, without rebooting
`sudo ./run.sh /dev/sdX` (a window) or `sudo ./run-headless.sh /dev/sdX` (your terminal;
pick the "serial console" menu entry). Needs qemu-system-x86_64 and KVM for usable speed.

## What's on the stick
One 5 GB FAT32 partition labelled ALOS: kernel + initramfs in /boot, syslinux (BIOS) and
systemd-boot (UEFI) loaders, Al's static llama.cpp binary in /alos, the brain in /model.
On boot, init loads the hardware drivers, finds the stick by its label, mounts it read-only
and runs the brain straight from the stick (mmap, so the 4.7 GB is not copied into RAM).
Nothing is written to the stick while Al runs; his workspace is still a 4 MB tmpfs, so every
boot starts clean. The stick is safe to remove after poweroff.

## Verified vs untested
Verified here (in QEMU, both boot paths): BIOS (SeaBIOS + syslinux) and UEFI (OVMF +
systemd-boot) both boot the stick to Al's prompt; all 25 driver modules load; the stick is
found by label and mounted; !status and !kill work; clean poweroff. Verified natively:
the warden logic with a real model (fork -> build -> test -> PASS -> warden fact check ->
!status -> !kill), the same check v0.4 passed.
NOT verified: real hardware (your box is the first real test), the 7B brain's speed and
behaviour on real hardware (the QEMU test used a small stand-in brain; the 7B files were
checked by size against Hugging Face, not booted), the on-screen console and keyboard on
your specific box (the drivers load in QEMU, which is not proof for your hardware), and
installing to the internal disk (USB only for now, on purpose: nothing gets wiped).

## Notes
- The boot menu has a "serial console" entry for headless use.
- With the 7B, expect roughly 6-8 GB RAM in use; your 16 GB is comfortable.
- "Al's brain is not on this stick" means the stick was not written fully; rerun write-usb.sh.
- mktemplate.sh documents how the boot image was built (Alpine linux-lts kernel, Ubuntu
  syslinux + Debian systemd-boot loaders, mtools packing; no root needed). You do not run it.
