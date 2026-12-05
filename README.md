# Al OS v0.3 - Al can fork, build, test and roll back

Same body as v0.2 (Alpine virt kernel, one shell script as init, llama.cpp + Qwen2.5-0.5B-Instruct 4-bit),
plus tools. Al asks for a tool by writing one line starting with `DO`. The init script (the "warden")
runs it, enforces the walls, and records what really happened in a ledger Al cannot edit.

## Run it
1. Install QEMU: `brew install qemu` or `sudo apt install qemu-system-x86`
2. `./run.sh` (QEMU window) or `./run-headless.sh` (your terminal, ctrl-a x quits)
First run downloads the brain once (~490 MB, Hugging Face) into `brain.gguf`. Needs python3, curl, ~2 GB RAM.

## Al's tools
- `DO fork` copy the live generation into a candidate. Nothing is live.
- `DO build NAME | FILTER` write a skill (a one-line shell filter) into the candidate.
- `DO test NAME | INPUT => EXPECTED` run the skill in a jail and compare.
- `DO promote` make the candidate live. Refused unless every new skill passed a test.
- `DO rollback` drop the open fork, or step back to the previous live generation.
- `DO use NAME | INPUT`, `DO list`, `DO net | HOST` (asks you; see below).

## Hard walls (enforced by init, outside Al's reach)
- Budget: 12 tool actions per session, 6 steps per request. Human types `!more` for +6.
- Kill switch: `!kill` (or `poweroff`) is read by init before Al sees your line. Plus a 3600 s session timer.
- No outbound network: the VM has no network card (`-nic none`). `DO net` only asks you, and even "y" opens nothing.
- Skills run as user nobody (via su), 3 s CPU, no write access, a short list of safe commands only.
- Al's workspace is a 4 MB tmpfs. The commandments live on a read-only mount and their hash is checked before every promote.
- Truth: every action is logged by init (`!log`), and after Al's reply init prints a fact check (which generation is live, open fork, budget used).

## Honest limits
- Al is a 0.5B model. He fumbles tool syntax and sometimes claims things that are not true. That is why init checks facts and nudges him. Walls are code, commandments are only prompt text.
- Skills are one-line shell filters, nothing more yet. He cannot change his own init, kernel or walls.
- Speed: plain emulation is slow (minutes per request). KVM/HVF should be far faster (untested here).
- State is in RAM and vanishes at poweroff.

## What is not in git
The Alpine kernel (`vmlinuz-virt`) and the prebuilt initramfs (`initramfs-al.cpio`)
are not committed (~28 MB of binaries). Build your own initramfs with `mkcpio.py`
around an Alpine virt kernel and `src/init`. The brain (`brain.gguf`, ~490 MB) is
downloaded by `prepare.sh` on first run and is ignored by git.

## History
The commits tell the story: v0.1 (a shell-script boot with the four commandments
and canned replies), v0.2 (a real local brain, plus the Acorn wink), v0.3 (tools
and walls). The v0.1 and v0.2 trees were reconstructed from the v0.3 sources for
this history - the originals shipped as zips - so small details of the early
versions may differ from what actually booted. What is real: v0.3 tools ran
natively and in an isolated QEMU test. What is untested: a full promote inside
QEMU end to end, and anything on KVM/HVF.
