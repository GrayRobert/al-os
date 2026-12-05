# Al OS v0.4 - a 7B brain for a real machine

v0.3 gave Al tools and walls, but a 0.5B model could not use them (he wrote the wrong code and gave up).
v0.4 swaps the brain for Qwen2.5-Coder-7B-Instruct (4-bit, Apache-2.0) and builds llama.cpp with AVX2
for a modern i7. The tools, the four commandments and the hard walls are the same as v0.3.

## Run it (on a Linux or Mac box with QEMU)
1. Install QEMU (`sudo apt install qemu-system-x86` or `brew install qemu`), python3, curl.
2. Make sure KVM works on Linux (`ls -l /dev/kvm`, be in the `kvm` group). Without it Al is far too slow.
3. `./run.sh` (a window) or `./run-headless.sh` (your terminal, ctrl-a x quits).
First run downloads the brain once (~4.7 GB, two files, resumable) into `brain/`, then packs it onto the image.
Needs about 12 GB of free RAM (default VM size 11 GB; `AL_MEM=14000 ./run.sh` to change). Leave the VM no less than ~10 GB.
Expect a few words per second on an i7 CPU, as a guess. That is untested.

## Hard walls (unchanged from v0.3, enforced by init, not by Al)
12 tool actions per session (`!more` for 6 more), 6 steps per request, `!kill` read by init before Al sees input,
3600 s session timer, no network card, skills run as user `nobody` with a 3 s CPU limit and a short command list,
4 MB workspace, commandments on a read-only mount with a hash check before promote, a ledger (`!log`) written by init,
and a fact check printed after every reply.

## Verified vs untested
Verified: the v0.3 logic and walls in QEMU with the 0.5B model (see v0.3 capture: walls held, the model failed the task).
The v0.4 scripts pass shell syntax checks; the 7B download URLs and sizes were checked against Hugging Face.
NOT verified: booting v0.4 with the 7B model (my build machine has 2 GB RAM and no KVM), the AVX2 binary inside the VM,
the speed estimate, whether the 7B actually completes fork/build/test/promote, and the 11 GB memory default on your box.

## Not bare metal yet
This runs inside QEMU on your machine. Booting directly from a USB stick would need a kernel with real hardware
drivers (USB, NVMe, graphics). The Alpine "virt" kernel used here has none, so that is a later step.
