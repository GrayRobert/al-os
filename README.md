# AL-OS

### An operating system that builds its own skills. Give it a purpose and it writes the software to fulfil it.

**AL-OS stands for A Large Language Operating System.** It is an experiment in building AI into an operating system from the ground up, instead of bolting a chatbot on top of one.

The idea: you do not install apps on it. You tell it what it is for, and it builds what it needs. Say you want an AI content filter, or an AI that manages your smart home devices. Whatever the job, AL-OS is meant to write its own skills for it, write its own software, improve its own programming, learn as it goes and adapt itself to the task. It boots from a USB stick, so the target is any hardware you can plug it into, and the only limit is the hardware you bind it to. Bring your own open-weights language model. AL-OS is not tied to any one model.

It has a small set of immutable commandments that live in the boot software and are enforced from outside the model, so the model cannot talk its way past them. Beyond that it is not boxed in by a fixed purpose. It is a proof of concept: can an operating system be designed around a language model, and can it improve itself safely while it runs?

*Built by Robert Gray with heavy AI assistance, which seems right for an AI-first operating system.*

## Where it is today (honest version)

This is early. The vision above is the direction. Here is what exists, and what does not yet.

**Built and working off-hardware (the real-hardware status is in the next list):**
- Boots from a USB stick (BIOS and UEFI, checked in QEMU), mounts it, and loads a local 7B language core (Qwen2.5-Coder-7B-Instruct, 4-bit, run by llama.cpp). No cloud, no network.
- A tiny init script is the whole OS "genome". It enforces five primary directives and hard walls (12 actions, 3 seconds per test, a 4 MB workspace, skills run as an unprivileged user, a session timer, no network) and gives you a kill switch and a ledger of what it did.
- Al can write small skills, test them inside those walls, and have a warden promote them, with rollback. Skills survive reboots on a second partition (ALOSDATA).
- v0.7: a long-term memory (a small C program on SQLite plus a local embedder) so Al can recall earlier conversations and facts. See [DESIGN-MEMORY.md](DESIGN-MEMORY.md).

**Verified vs untested:**
- The test bed is one x86-64 Chromebox. Verified on real hardware: the v0.5 image booted on the Chromebox and Al answered (slowly, and it made things up, which led to the v0.6 fixes). Nothing newer has completed a hardware boot yet. The first v0.7.1 attempt failed to mount the stick, which is fixed in v0.7.2 but not yet confirmed on hardware.
- Verified off-hardware: the boot paths in QEMU, the warden logic with a real model, the stick-writing scripts' logic, and the memory engine (35 tests pass on a dev box). Details in [MEMORY-STATUS.md](MEMORY-STATUS.md) and the verified-vs-untested section below.
- Untested: v0.7.x on the Chromebox, memory extraction with the real 7B model, the Mac write script on a real Mac.

**Not built yet (direction, not current capability):**
- Self-improvement beyond small skills. Today Al builds skills inside strict walls. He does not rewrite his own core programming, and the commandments are fixed by design.
- Portability to "any hardware". It is x86-64 only and has been tried on one machine.
- Bring-your-own model. The engine is llama.cpp, so other GGUF models should load in principle, but only Qwen2.5-Coder-7B is wired up and tested, and swapping it is not a supported step yet.
- Network access, the soft skills, remote chat and the rest of the plan are in [ROADMAP.md](ROADMAP.md).

## Quick start: make a stick

The current test image is the **v0.7.2 pre-release**: https://github.com/GrayRobert/al-os/releases/tag/v0.7.2 (about 57 MB). It includes the memory engine and the embedder model, so nothing extra downloads at first boot. v0.7.0 and v0.7.1 are superseded (v0.7.0 lacked the memory files, v0.7.1 could not mount the stick). This branch (`v0.7-memory`) is not merged into `main`, so clone it: `git clone -b v0.7-memory https://github.com/GrayRobert/al-os.git`. It is untested on hardware.

Commands on a Mac (details below): `./prepare.sh`, then `diskutil list external physical`, then `./write-usb-mac.sh /dev/diskN`. On Linux: `./prepare.sh`, then `sudo ./write-usb.sh /dev/sdX`. The stick gets ERASED.

## What v0.7 added
A long-term memory on the ALOSDATA partition (`ALOSDATA/mem/mem.db`). Before each answer Al is shown a few relevant old memories, marked as data and never as instructions. Controls: `!memory`, `!memory dump`, `!sleep` (quick tidy-up), `!sleep deep` (the language core reads new memories, slow), `!right` / `!wrong` (tell it whether the last recall helped). `!forget` erases skills only and never touches memory. Nothing in the image wipes memory.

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
file and the language core is two files that stay separate.

Steps, in Terminal:
1. `cd` into the Al OS folder (type `cd `, drag the folder onto the Terminal window, press Return).
2. Download the boot image (~57 MB, from the repo's v0.7.2 release) and the language core (about 4.7 GB,
   once, resumable) in one go: `./prepare.sh`
   If a ZIP download left it not runnable, run `chmod +x *.sh` first. It ends with a line starting `language core ready:`. If it says "download failed", run it again.
3. Plug in the stick. If Finder shows a "disk not readable" dialog, click Ignore (never Initialize).
4. Find it: `diskutil list external physical`
   Look for the line starting `/dev/disk4 (external, physical):` (your number may differ) with the
   size of your stick. Note the number, e.g. `/dev/disk4`. If unsure, unplug it, run the command
   again, plug it in, and see which entry appears. Never use a disk that says `internal`.
5. Write it (replace disk4 with your number): `./write-usb-mac.sh /dev/disk4`
   It checks everything first, refuses internal disks and the disk macOS runs from, shows the
   stick, and asks you to type `/dev/disk4` to confirm. It asks for your Mac password once, then
   writes for a minute or two with no progress bar (press Control+T to see progress), then copies
   the language core (a few minutes). It ends with `Done.` and ejects the stick.
   If macOS blocks it with a permissions message, give Terminal access under System Settings >
   Privacy & Security > Full Disk Access (and Removable Volumes if listed), reopen Terminal, rerun.
6. Unplug the stick, plug it into the i7 box and power on. Press the boot-menu key straight
   away (commonly F12, F10, F8, Esc or F11, depending on the maker) and pick the USB stick. If it
   appears as both a "UEFI" and a plain entry, either works. Choose "Al OS (screen)".

If it goes wrong: "usb-template.img.xz is missing": run `./prepare.sh` again (it fetches it). "language core is not fully downloaded": redo step 2. "macOS cannot see the new partition" or
"did not mount": unplug, replug, rerun step 5. "BOOT PROBLEM: Al's language core is not available" at boot: rerun
step 5. Windows is not supported; Linux users use `sudo ./write-usb.sh /dev/sdX` after
`./prepare.sh` (same checks, `lsblk -d -o NAME,SIZE,MODEL,TRAN` to find the stick).

## Try it in QEMU first, without rebooting
`sudo ./run.sh /dev/sdX` (a window) or `sudo ./run-headless.sh /dev/sdX` (your terminal;
it needs a serial console entry, which the v0.7.2 stick menu no longer has). Needs qemu-system-x86_64 and KVM for usable speed.

## What's on the stick
One 5 GB FAT32 partition labelled ALOS: kernel + initramfs in /boot, syslinux (BIOS) and
systemd-boot (UEFI) loaders, Al's static llama.cpp binary in /alos (v0.7 also puts the memory engine `almem`, Lua, the `llama-embedding` binary, the two wrappers `alos-embed` and `alos-extract`, and the embedder model `embed.gguf` there), the language core in /model.
On boot, init loads the hardware drivers, finds the stick by its label, mounts it read-only
and runs the language core straight from the stick (mmap, so the 4.7 GB is not copied into RAM).
The ALOS partition is mounted read-only and never written while Al runs. Al's workspace is
still a 4 MB RAM disk, wiped every boot. What survives is on a second partition (see Memory).

## Memory (new in v0.6)
The stick has a second FAT32 partition labelled ALOSDATA, in the space after the 5 GiB OS
partition (up to 32 GiB, at least 512 MB free needed). write-usb.sh / write-usb-mac.sh create it.
It is mounted read-write at boot, readable only by root, so Al's sandboxed skills cannot touch it.
Only the warden writes to it, and only these things:
- every skill generation Al has built, which one is live, and the rollback stack
- the ledger (the record of what Al actually did)
Saves happen on every promote, every rollback and on !kill, written to a temp copy and swapped in,
so a power cut does not leave half a save. An unfinished fork is never saved. On boot the banner
says `memory: ON` and Al starts with the saved skills live (rollback still works).
At first boot Al greets you ("Hi, I am ALLOS, a large language operating system. You can call
me Allen, Alice or just Al...") and asks what you would prefer. Your answer (or Enter for no
preference) is saved in `persona` on ALOSDATA when memory is ON, put in Al's prompt, and not asked
again. Without memory he asks every boot. `!name` changes it. The repo and project stay called Al OS.
Controls: `!forget` erases the saved skills (next boot starts fresh; the persona answer stays). To wipe everything, re-run
the write script. No ALOSDATA partition, or a too-big or corrupt saved state: Al starts fresh and says so.
It does NOT persist: his chat history, anything outside skills, or a fork he has not promoted.
Your Mac can read the partition (it shows up as ALOSDATA) under `al/` if you want to look.

The write scripts create the memory partition only if it is absent. If the stick already has an ALOSDATA
partition (its saved skills and persona), a rewrite asks you **KEEP or WIPE**. It is never wiped silently:
not in a terminal means KEEP. Scripted use: `--keep-memory` or `--wipe-memory` (they contradict, so using
both is an error). The OS partition is rewritten either way; only the memory partition is kept or wiped.

Adding memory to a stick written before v0.6 (the published image is the v0.7.2 pre-release): it needs the v0.7 boot image too (the memory code
is in the image), so rewrite it with `./write-usb-mac.sh /dev/diskN` (erases it) after `./prepare.sh`.
`./write-usb-mac.sh --data-only /dev/diskN` only adds the partition to a stick that already has
the v0.7 image. To skip the partition: `ALOS_NO_DATA=1 sudo ./write-usb.sh ...` (Linux).

## Naming
- The OS and its persona are **ALLOS**, "a large language operating system". It is not a perfect acronym, on purpose.
- The repo and project stay **Al OS** / **AL-OS**.
- It answers to **Allen**, **Alice** or **Al**. It has no gender, so you can pick one for it, or not.
- The model is the **language core**, not the "brain". It is only the part that handles basic communication,
  and it may become ephemeral later, with its memory persisted separately. Files and folders still say `brain`.

## What changed after the first real-hardware run
v0.5 booted and answered on a real Chromebox, and the first conversation showed three problems, fixed in v0.6:
- Long replies were not wrapped. Output is now wrapped to the console width.
- Al invented things, including his own origin ("a team of developers") and a claim that he had added
  a directive. There is now a fifth primary directive, "Never make things up or assume. If you do not
  know, say so plainly." (so the wall hash shown at boot changed). His prompt now gives him one true
  line about where he came from (made by Robert Gray with an AI assistant, as an experiment), says the
  directives are fixed in the boot software and that he can not change them, and to say "I do not know".
  This is a prompt-level fix for a small model: it should help, not guarantee. The walls enforce the rest.
- Slow answers looked like a hang. Al now says "Loading my language core from the stick..." before the
  first answer, then "thinking...." with dots and the seconds taken for every answer.
The part that does the talking is called the "language core" in everything you see on screen (it is not
a whole brain, just the piece that handles basic communication). Files and folders still use the old
name `brain`.

## Roadmap (ideas, not built)

The fuller plan, stage by stage, is in [ROADMAP.md](ROADMAP.md).
- Keep the language core ephemeral and persist only its memory, possibly in a graph-style store,
  instead of anything tied to the model.

## Verified vs untested (v0.5 boot tests; v0.6 memory below)
Verified here (in QEMU, both boot paths): BIOS (SeaBIOS + syslinux) and UEFI (OVMF +
systemd-boot) both boot the stick to Al's prompt; all 25 driver modules load; the stick is
found by label and mounted; !status and !kill work; clean poweroff. Verified natively:
the warden logic with a real model (fork -> build -> test -> PASS -> warden fact check ->
!status -> !kill), the same check v0.4 passed.
NOT verified: real hardware (your box is the first real test), the 7B language core's speed and
behaviour on real hardware (the QEMU test used a small stand-in language core; the 7B files were
checked by size against Hugging Face, not booted), the on-screen console and keyboard on
your specific box (the drivers load in QEMU, which is not proof for your hardware), and
installing to the internal disk (USB only for now, on purpose: nothing gets wiped).

Real hardware, v0.5: the stick booted and Al answered on the owner's Chromebox (first answer slow, replies ran off the right edge, Al made things up; see above). Everything in v0.6 is untested on hardware.
v0.6 memory and greeting. Checked off-hardware: the greeting asked, saved the answer to the data dir, a second run said "Hi again" with it, and !name re-asked and overwrote it (all in the real init script on the host shell).
Also:  the save/restore/forget logic ran in the real init script
(host shell, with a stand-in language core): promote saved, a second run restored generation 1 as live,
!forget removed it. The Linux partition commands (sfdisk append + mkfs.vfat) ran on an image file
and produced a valid second partition with the OS partition intact. The Mac partition-table edit
was checked by writing the same entry into a test image and reading it back with sfdisk. NOT
verified: booting the v0.6 image at all (QEMU or hardware), the real ALOSDATA mount and write
on a USB stick, any of write-usb-mac.sh on a Mac (diskutil/newfs_msdos steps, whether macOS
notices the new partition without a replug), unclean-poweroff behaviour of FAT with the sync mount.

## Notes
- The boot menu has two entries: "Al OS (screen)" (the default, 10 second wait) and "Al OS (debug: chatty boot)". The serial console entry was removed in v0.7.2.
- With the 7B, expect roughly 6-8 GB RAM in use; your 16 GB is comfortable.
- "BOOT PROBLEM: Al's language core is not available" means the stick was not written fully; rerun write-usb.sh.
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
`v0.6.1`, which also publishes the image as a release asset). Never re-push an existing tag: the workflow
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
