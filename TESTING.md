# Test notes

These are the detailed notes behind the short "Where it is today" section in the [README](README.md). They are history as of v0.5 and v0.6, plus what was checked for v0.7 (see also [MEMORY-STATUS.md](MEMORY-STATUS.md)). The rule is the same throughout: "verified" means it was run and seen to work; everything else is untested.

## What changed after the first real-hardware run
v0.5 booted and answered on a real Chromebox, and the first conversation showed three problems, fixed in v0.6:
- Long replies were not wrapped. Output is now wrapped to the console width.
- Alice invented things, including his own origin ("a team of developers") and a claim that he had added
  a directive. There is now a fifth primary directive, "Never make things up or assume. If you do not
  know, say so plainly." (so the wall hash shown at boot changed). His prompt now gives him one true
  line about where he came from (made by Robert Gray with an AI assistant, as an experiment), says the
  directives are fixed in the boot software and that he can not change them, and to say "I do not know".
  This is a prompt-level fix for a small model: it should help, not guarantee. The walls enforce the rest.
- Slow answers looked like a hang. Alice now says "Loading my language core from the stick..." before the
  first answer, then "thinking...." with dots and the seconds taken for every answer.
The part that does the talking is called the "language core" in everything you see on screen (it is not
a whole brain, just the piece that handles basic communication). Files and folders still use the old
name `brain`.


## Verified vs untested (v0.5 boot tests; v0.6 memory below)
Verified here (in QEMU, both boot paths): BIOS (SeaBIOS + syslinux) and UEFI (OVMF +
systemd-boot) both boot the stick to Alice's prompt; all 25 driver modules load; the stick is
found by label and mounted; !status and !kill work; clean poweroff. Verified natively:
her conscience logic with a real model (fork -> build -> test -> PASS -> conscience fact check ->
!status -> !kill), the same check v0.4 passed.
NOT verified: real hardware (your box is the first real test), the 7B language core's speed and
behaviour on real hardware (the QEMU test used a small stand-in language core; the 7B files were
checked by size against Hugging Face, not booted), the on-screen console and keyboard on
your specific box (the drivers load in QEMU, which is not proof for your hardware), and
installing to the internal disk (USB only for now, on purpose: nothing gets wiped).

Real hardware, v0.5: the stick booted and Alice answered on the owner's Chromebox (first answer slow, replies ran off the right edge, Alice made things up; see above). Everything in v0.6 is untested on hardware.
v0.6 memory and greeting. Checked off-hardware: the greeting asked, saved the answer to the data dir, a second run said "Hi again" with it, and !name re-asked and overwrote it (all in the real init script on the host shell).
Also:  the save/restore/forget logic ran in the real init script
(host shell, with a stand-in language core): promote saved, a second run restored generation 1 as live,
!forget removed it. The Linux partition commands (sfdisk append + mkfs.vfat) ran on an image file
and produced a valid second partition with the OS partition intact. The Mac partition-table edit
was checked by writing the same entry into a test image and reading it back with sfdisk. NOT
verified: booting the v0.6 image at all (QEMU or hardware), the real ALOSDATA mount and write
on a USB stick, any of write-usb-mac.sh on a Mac (diskutil/newfs_msdos steps, whether macOS
notices the new partition without a replug), unclean-poweroff behaviour of FAT with the sync mount.


## v0.9 (Gate, search, acceptance flow)
Verified on a host (not on an image, not on the Chromebox): Gate refusals (unlisted host, http, raw IP, ?query on unlisted host, private words, long numbers, WiFi secret, long text after web text, kill switch after 3 blocked requests); live Tavily search; the hardware acceptance flow with a scripted stand-in model (fork, build, test, promote, use, answer, then `!skills`, `!log`, `!hwreport`, `!selftest`, `!net off`) driven by `tests/boot/qemu_boot.py` against the init.
Not verified: a real 7B model choosing those steps; Context.dev path; QEMU matrix (first run is in CI); real WiFi on the Chromebox.
On the Chromebox: flash, boot, type "Tell me about your hardware". Expect: a line that she does not know yet, then fork, build, test, promote, use, an answer. Then `!skills` (the new skill is listed), `!log` (each step), `!net`. If anything fails, type `!hwreport` and `!selftest` and send the output.
