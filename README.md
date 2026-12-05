# Al OS v0.5 - boots from a USB stick on real hardware

v0.4 gave Al a 7B brain, but only inside QEMU. v0.5 swaps the Alpine "virt" kernel for the
Alpine "lts" kernel (real drivers: USB storage, NVMe, SATA, keyboard) and packages Al as a
bootable USB stick. Same genome, same four commandments, same hard walls, same 7B brain.

## Make a stick on a Mac (Intel or Apple Silicon)
Not tested on a Mac. The Mac script was written from Apple's documented `diskutil` and `dd`
behaviour and checked for syntax and parsing only. It has never run against a real stick, so
treat the first run as the test and read each prompt. The stick gets ERASED: use one with
nothing you want on it.

You need: an 8 GB or bigger USB stick (a USB-C adapter if your Mac has no USB-A), the Al OS
folder (download the ZIP from the green Code button on https://github.com/GrayRobert/al-os, or
`git clone` it), ~5 GB free disk space, and internet. Stock macOS has `curl`, `dd`,
`diskutil`. For the `.xz` file it also needs `xz` or `bsdcat`; if the script says "no xz found",
run `brew install xz` once (Homebrew: https://brew.sh). There is no join step: the template is one
file and the brain is two files that stay separate.

Steps, in Terminal:
1. `cd` into the Al OS folder (type `cd `, drag the folder onto the Terminal window, press Return).
2. Download the boot image (~22 MB, from the repo's v0.5 release) and the brain (about 4.7 GB,
   once, resumable) in one go: `./prepare.sh`
   If a ZIP download left it not runnable, run `chmod +x *.sh` first. It ends with a line starting `brain ready:`. If it says "download failed", run it again.
3. Plug in the stick. If Finder shows a "disk not readable" dialog, click Ignore (never Initialize).
4. Find it: `diskutil list external physical`
   Look for the line starting `/dev/disk4 (external, physical):` (your number may differ) with the
   size of your stick. Note the number, e.g. `/dev/disk4`. If unsure, unplug it, run the command
   again, plug it in, and see which entry appears. Never use a disk that says `internal`.
5. Write it (replace disk4 with your number): `./write-usb-mac.sh /dev/disk4`
   It checks everything first, refuses internal disks and the disk macOS runs from, shows the
   stick, and asks you to type `/dev/disk4` to confirm. It asks for your Mac password once, then
   writes for a minute or two with no progress bar (press Control+T to see progress), then copies
   the brain (a few minutes). It ends with `Done.` and ejects the stick.
   If macOS blocks it with a permissions message, give Terminal access under System Settings >
   Privacy & Security > Full Disk Access (and Removable Volumes if listed), reopen Terminal, rerun.
6. Unplug the stick, plug it into the i7 box and power on. Press the boot-menu key straight
   away (commonly F12, F10, F8, Esc or F11, depending on the maker) and pick the USB stick. If it
   appears as both a "UEFI" and a plain entry, either works. Choose "Al OS (screen)".

If it goes wrong: "usb-template.img.xz is missing": run `./prepare.sh` again (it fetches it). "brain is not fully downloaded": redo step 2. "macOS cannot see the new partition" or
"did not mount": unplug, replug, rerun step 5. "Al's brain is not on this stick" at boot: rerun
step 5. Windows is not supported; Linux users use `sudo ./write-usb.sh /dev/sdX` after
`./prepare.sh` (same checks, `lsblk -d -o NAME,SIZE,MODEL,TRAN` to find the stick).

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
- The boot image is built by build.sh (see BUILDING). You only need that if you want to rebuild it.

## BUILDING the boot image from source
You do not need this to use Al OS (prepare.sh downloads the ready image). It is here so anyone can
rebuild the image from this repo alone. Everything is pinned and checksummed.

What goes in the image, and where it comes from:
| Part | Source (pinned) |
|---|---|
| Kernel + the 25 driver modules | Alpine v3.25 `linux-lts-7.3.7-r1.apk`, SHA-256 in build.sh |
| Userland (busybox, musl) | Alpine `alpine-minirootfs-3.25.0-x86_64.tar.gz`, SHA-256 in build.sh |
| Genome (PID 1) | `src/init` in this repo, packed with `mkcpio.py` (no root, no cpio tool) |
| Llama engine | llama.cpp tag b13001, commit fb8774a79f71..., built static with AVX2/FMA by `build-llama.sh` |
| UEFI loader | Debian `systemd-boot-efi 257.13-1~deb13u1` from snapshot.debian.org, SHA-256 in build.sh |
| BIOS loader | syslinux 6.04 from your distro's `syslinux` + `syslinux-common` |
| Packing | `mktemplate.sh`: 5 GiB FAT32 (label ALOS), no root needed |

Easiest: GitHub Actions. In the repo, Actions > build-image > Run workflow (or push a NEW tag such as
`v0.6`, which also publishes the image as a release asset). Never re-push an existing tag: the workflow
replaces that release's image, so pushing `v0.5` again would overwrite the boot-tested image. Takes about 15 minutes; the image is
the `usb-template` artifact.

On your own machine (Linux x86_64 only; a Mac needs Actions or a Linux VM/box):
1. `sudo apt-get install curl git cmake build-essential xz-utils python3 binutils fdisk dosfstools mtools syslinux syslinux-common`
2. `./build.sh`  (about 10 min to compile llama.cpp, then under a minute to pack)
3. It writes `usb-template.img.xz` and a `.sha256` next to it. `write-usb-mac.sh` / `write-usb.sh`
   use that file as is.

Limits, stated plainly:
- The result is functionally the same each time but not byte-identical (timestamps).
- Alpine drops old package versions from its mirror. If a download 404s, bump the pins at the top
  of build.sh (version, URL, SHA-256) and the MODULES list if init needs it.
- The first image (the one the v0.5 release carried) was built before this script existed, from
  an Alpine kernel and llama.cpp commit that were not recorded. A rebuild uses the pinned versions
  above, so it is a newer kernel and a different llama.cpp than what was tested in QEMU.
- The rebuild was packed and inspected but never booted (see below).
