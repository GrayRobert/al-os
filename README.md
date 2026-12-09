# AL-OS

**AL-OS stands for A Large Language Operating System.** It is an experiment in building AI into an operating system from the ground up, instead of bolting a chatbot on top of one.

The idea: you do not install apps on it. You tell it what it is for, and it builds what it needs. Say you want an AI content filter, or an AI that manages your smart home devices. Whatever the job, AL-OS is meant to write its own skills for it, write its own software, improve its own programming, learn as it goes and adapt itself to the task. It boots from a USB stick, so the target is any hardware you can plug it into, and the only limit is the hardware you bind it to. Bring your own open-weights language model. AL-OS is not tied to any one model.

It has a small set of immutable commandments that live in the boot software and are enforced from outside the model, so the model cannot talk its way past them. Beyond that it is not boxed in by a fixed purpose. It is a proof of concept: can an operating system be designed around a language model, and can it improve itself safely while it runs?

*Built by Robert Gray with heavy AI assistance, which seems right for an AI-first operating system.*

## Where it is today (honest version)

This is early. The vision above is the direction. Here is what exists, and what does not yet.

**Built and working off-hardware (the real-hardware status is in the next list):**
- Boots from a USB stick (BIOS and UEFI, checked in QEMU), mounts it, and loads a local 7B language core (Qwen2.5-Coder-7B-Instruct, 4-bit, run by llama.cpp). Runs offline; WiFi is optional.
- A tiny init script is the whole OS "genome". It enforces five primary directives and hard walls (12 actions, 3 seconds per test, a 4 MB workspace, skills run as an unprivileged user, a session timer) and gives you a kill switch and a ledger of what it did.
- Alice can write small skills, test them inside those walls, and have a conscience promote them, with rollback. Skills survive reboots on a second partition (ALOSDATA).
- A long-term memory (a small C program on SQLite plus a local embedder) so Alice can recall earlier conversations and facts across reboots. See [DESIGN-MEMORY.md](DESIGN-MEMORY.md).
- WiFi, web and the vault: your network name and password are kept in an encrypted vault on ALOSDATA, unlocked by a master password at boot. The Gate checks every fetch and search (an allowed-host list, https only, nothing private leaves, quotas, a kill switch). See [DESIGN-ASK.md](DESIGN-ASK.md) and [DESIGN-NETWORK.md](DESIGN-NETWORK.md).
- Conversational by default (v0.9.6/v0.9.7): Alice chats, asks before learning a new skill, shows progress, and gives one plain answer. Boot warms the model so the first real answer is faster, recent conversation and her skill list go back into each prompt so follow-ups have context, and memory writes and sleeps show up in `!log`.

**Verified vs untested:**
- The test bed is one x86-64 Chromebox. Verified on real hardware with v0.9.6: it boots and greets, learns hardware skills from scratch (CPU, RAM), remembers across a full reboot (16 episodes and the saved skill generation survived, and she still knew a taught fact afterwards), connects to WiFi through the vault, and searches the web (Wikipedia) for an answer. Earlier: v0.5 booted and answered (slowly, and it made things up, which led to the v0.6 fixes); v0.7.1 failed to mount the stick, which v0.7.2 fixed; v0.7.3 booted with memory on and recall working (20 to 40 seconds an answer on the CPU).
- Verified off-hardware: the boot paths in QEMU (five BIOS/UEFI and disk combinations in CI on every image), image lint (27 checks), the Gate and acceptance flow against a scripted stand-in model, and the memory engine against the real `almem` binary. Details in [MEMORY-STATUS.md](MEMORY-STATUS.md), [TESTING.md](TESTING.md) and [HARDWARE.md](HARDWARE.md).
- Untested: v0.9.7 itself on the Chromebox (the warm-up, conversation history, broader fact extraction, "remember that" keeping web answers, and the clearer WiFi prompt are stub/CI/host-tested only). Memory extraction quality with the real 7B model. The Mac write script on a real Mac.

**Not built yet (direction, not current capability):**
- Self-improvement beyond small skills. Today Alice builds skills inside strict walls. She does not rewrite her own core programming, and the commandments are fixed by design.
- Portability to "any hardware". It is x86-64 only and has been tried on one machine.
- Bring-your-own model. The engine is llama.cpp, so other GGUF models should load in principle, but only Qwen2.5-Coder-7B is wired up and tested, and swapping it is not a supported step yet.
- Remote chat and the rest of the plan are in [ROADMAP.md](ROADMAP.md).

## Quick start: make a stick

The current test image is the **v0.9.7 pre-release**: https://github.com/GrayRobert/al-os/releases/tag/v0.9.7 (about 62 MB). It includes the memory engine and the embedder model; the language core (about 4.7 GB) downloads separately, once. Everything is on `main` now: `git clone https://github.com/GrayRobert/al-os.git`. The latest image, v0.9.7, is untested on hardware; v0.9.6 is the last one that has booted on it.

Commands on a Mac (details below): `./prepare.sh`, then `diskutil list external physical`, then `./write-usb-mac.sh /dev/diskN`. On Linux: `./prepare.sh`, then `sudo ./write-usb.sh /dev/sdX`. The stick gets ERASED (an existing memory partition offers KEEP or WIPE; it is never wiped silently).

## What v0.7 added
A long-term memory on the ALOSDATA partition (`ALOSDATA/mem/mem.db`). Before each answer Alice is shown a few relevant old memories, marked as data and never as instructions. Controls: `!memory`, `!memory dump`, `!sleep` (quick tidy-up), `!sleep deep` (the language core reads new memories, slow), `!right` / `!wrong` (tell it whether the last recall helped). `!forget` erases skills only and never touches memory. Nothing in the image wipes memory.

## Make a stick on a Mac (Intel or Apple Silicon)
Not tested on a Mac. The Mac script was written from Apple's documented `diskutil` and `dd`
behaviour and checked for syntax and parsing only. It has never run against a real stick, so
treat the first run as the test and read each prompt. The stick gets ERASED: use one with
nothing you want on it.

You need: an 8 GB or bigger USB stick (a USB-C adapter if your Mac has no USB-A), the AL-OS
folder (download the ZIP from the green Code button on https://github.com/GrayRobert/al-os, or
`git clone` it), ~5 GB free disk space, and internet. Stock macOS has `curl`, `dd`,
`diskutil`. For the `.xz` file it also needs `xz` or `bsdcat`; if the script says "no xz found",
run `brew install xz` once (Homebrew: https://brew.sh). There is no join step: the template is one
file and the language core is two files that stay separate.

Steps, in Terminal:
1. `cd` into the AL-OS folder (type `cd `, drag the folder onto the Terminal window, press Return).
2. Download the boot image (~62 MB, from the repo's v0.9.7 release) and the language core (about 4.7 GB,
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
   appears as both a "UEFI" and a plain entry, either works. Choose "AL-OS (screen)".

If it goes wrong: "usb-template.img.xz is missing": run `./prepare.sh` again (it fetches it). "language core is not fully downloaded": redo step 2. "macOS cannot see the new partition" or
"did not mount": unplug, replug, rerun step 5. "BOOT PROBLEM: Alice's language core is not available" at boot: rerun
step 5. Windows is not supported; Linux users use `sudo ./write-usb.sh /dev/sdX` after
`./prepare.sh` (same checks, `lsblk -d -o NAME,SIZE,MODEL,TRAN` to find the stick).

## Try it in QEMU first, without rebooting
`sudo ./run.sh /dev/sdX` (a window) or `sudo ./run-headless.sh /dev/sdX` (your terminal;
it needs a serial console entry, which the v0.7.3 stick menu no longer has). Needs qemu-system-x86_64 and KVM for usable speed.

## What's on the stick
One 5 GB FAT32 partition labelled ALOS: kernel + initramfs in /boot, syslinux (BIOS) and
systemd-boot (UEFI) loaders, Alice's static llama.cpp binary in /alos (plus the memory engine `almem`, Lua, the `llama-embedding` binary, the two wrappers `alos-embed` and `alos-extract`, the embedder model `embed.gguf`, and the vault helper `alvault`), the language core in /model.
On boot, init loads the hardware drivers, finds the stick by its label, mounts it read-only
and runs the language core straight from the stick (mmap, so the 4.7 GB is not copied into RAM).
The ALOS partition is mounted read-only and never written while Alice runs. Alice's workspace is
still a 4 MB RAM disk, wiped every boot. What survives is on a second partition (see Memory).

## Memory (new in v0.6)
The stick has a second FAT32 partition labelled ALOSDATA, in the space after the 5 GiB OS
partition (up to 32 GiB, at least 512 MB free needed). write-usb.sh / write-usb-mac.sh create it.
It is mounted read-write at boot, readable only by root, so Alice's sandboxed skills cannot touch it.
Only her conscience writes to it, and only these things:
- every skill generation Alice has built, which one is live, and the rollback stack
- the ledger (the record of what Alice actually did)
- the long-term memory database and the encrypted vault (v0.8)
Saves happen on every promote, every rollback and on !kill, written to a temp copy and swapped in,
so a power cut does not leave half a save. An unfinished fork is never saved. On boot the banner
says `memory: ON` and Alice starts with the saved skills live (rollback still works).
At boot Alice greets you ("Hi, I am a large language operating system AL-OS, but you can call me Alice.").
It no longer asks what to call it. An old `persona` file on ALOSDATA from earlier versions is ignored (harmless).
Controls: `!forget` erases the saved skills (next boot starts fresh; long-term memory stays). To wipe everything, re-run
the write script. No ALOSDATA partition, or a too-big or corrupt saved state: Alice starts fresh and says so.
It does NOT persist: her chat history, anything outside skills and long-term memory, or a fork she has not promoted.
Your Mac can read the partition (it shows up as ALOSDATA) under `al/` if you want to look.

The write scripts create the memory partition only if it is absent. If the stick already has an ALOSDATA
partition (its saved skills and memory), a rewrite asks you **KEEP or WIPE**. It is never wiped silently:
not in a terminal means KEEP. Scripted use: `--keep-memory` or `--wipe-memory` (they contradict, so using
both is an error). The OS partition is rewritten either way; only the memory partition is kept or wiped.

Adding memory to a stick written before v0.6 (the published image is the v0.9.7 pre-release): it needs the v0.9 boot image too (the memory code
is in the image), so rewrite it with `./write-usb-mac.sh /dev/diskN` (erases the OS partition; memory offers KEEP) after `./prepare.sh`.
`./write-usb-mac.sh --data-only /dev/diskN` only adds the partition to a stick that already has
the current image. To skip the partition: `ALOS_NO_DATA=1 sudo ./write-usb.sh ...` (Linux).

## WiFi, web and the vault (v0.8+; verified on hardware in v0.9.6)
At boot Alice's OS asks for your WiFi name and password (hidden). If you choose a master password it keeps them in an
encrypted vault on ALOSDATA (`vault/vault.bin`); next boot you only type the master password (pressing Enter means
stay offline). `!wifi` connects later, `!wifi forget` removes the saved network. Only the OS touches the network.
Alice asks with `DO search` or `DO fetch`, the Gate checks each one, and what comes back is shown to her as untrusted
data. See `DESIGN-NETWORK.md` for what the vault does and does not protect.

## Naming
- The software is **AL-OS** (pronounced "Alice"): "a large language operating system". It is not a perfect acronym, on purpose.
- By convention the model is called **Alice**, unless a sentence is about the software itself, which is **AL-OS**.
  So: Alice is the model, AL-OS is the software around it. The repo keeps the name `al-os`.
- The model is the **language core**, not the "brain". It is only the part that handles basic communication,
  and it may become ephemeral later, with its memory persisted separately. Files and folders still say `brain`.

## Test notes
The detailed, dated test notes (what was checked in QEMU and natively, what each real-hardware run found, and what is still unverified) are in [TESTING.md](TESTING.md).

## Roadmap (ideas, not built)

The fuller plan, stage by stage, is in [ROADMAP.md](ROADMAP.md).
- Keep the language core ephemeral and persist only its memory, possibly in a graph-style store,
  instead of anything tied to the model.

## Notes
- The boot menu has two entries: "AL-OS (screen)" (the default, 10 second wait) and "AL-OS (debug: chatty boot)". The serial console entry was removed in v0.7.3.
- The boot image is built by build.sh (see BUILDING). You only need that if you want to rebuild it.

## BUILDING the boot image from source
You do not need this to use AL-OS (prepare.sh downloads the ready image). It is here so anyone can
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
`v0.9.8`, which also publishes the image as a release asset). Never re-push an existing tag: the workflow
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

## v0.9: the Gate, search, self-checks and conversation
- No more approving each web request. A policy called the Gate checks every fetch and search: an allowed-host list, hosts you name in your own message, https only, no private data leaving (WiFi name and password, vault password, emails, long numbers, key-like strings, names from Alice's memory of you), quotas, and a kill switch. Everything is in `!log`. `!net`, `!net off`, `!net on`, `!allowed`, `!allow HOST`, `!never WORD`.
- Search tries Tavily (keyless), then Context.dev (keyless), then Wikipedia. Both keyless services see the search text. Results are wrapped as untrusted data.
- `!skills` lists what Alice has taught herself. `!hwreport` prints what this computer is. `!selftest` checks the image works here.
- Conversational by default (v0.9.6): she asks before learning, shows progress dots, and gives one plain answer. Boot narrates less unless you boot the debug menu entry or say `!verbose`.
- v0.9.7: the model warms up during boot (the first real answer no longer pays the load), recent conversation and her skill list go back into each prompt, "remember that" after a web answer keeps the web answer with its source, more everyday phrasings count as facts, and the vault WiFi prompt explains itself.
- Honest limits: the Gate stops private words and secrets, not a paraphrase or a slow drip of small queries. See DESIGN-ASK.md section 3.
- Try it: ask "Tell me about your hardware". She should say she does not know how yet, build and test a skill, promote it, use it, and answer. Then type `!skills` and `!log`.
- Tests: `tests/image/lint_image.py` (image contents), `tests/boot/qemu_boot.py` (QEMU boot matrix in CI, scripted stand-in model), `tests/gate/` (Gate and acceptance flow on a host). See HARDWARE.md and TESTING.md.
