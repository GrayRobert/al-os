# Al OS v0.2 - Al has a brain

Same body as v0.1 (Alpine virt kernel, one shell script as init), plus a real
local mind: llama.cpp running Qwen2.5-0.5B-Instruct (4-bit) inside the VM.
The commandments are on the boot screen and in Al's system prompt, and there is
a small Acorn wink at boot (a beep, "BBC Computer 32K", and a bare ">" for two
seconds).

## Run it
1. Install QEMU: `brew install qemu` or `sudo apt install qemu-system-x86`
2. `./run.sh` (QEMU window) or `./run-headless.sh` (your terminal, ctrl-a x quits)
First run downloads the brain once (~490 MB, Hugging Face) into `brain.gguf`. Needs python3, curl, ~2 GB RAM.

## Honest limits
- It is a 0.5B model: friendly but often wrong, with a short memory (history resets after a few turns).
- The commandments are prompt text, not enforcement. Real walls arrive in v0.3.
- Plain emulation is slow (a reply can take a minute); KVM/HVF should be far faster (untested).
