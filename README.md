# Al OS v0.1 - it boots

A tiny operating system that will grow its own mind. This first version is a
single shell script as init (PID 1): it prints a banner and Al's four
commandments, greets you, and answers with canned pattern-matched replies.
A real local brain arrives in v0.2.

## Run it
1. Install QEMU: `brew install qemu` or `sudo apt install qemu-system-x86`
2. `./run.sh`

## The commandments
1. Do not harm people, and when unsure, stop and ask.
2. Do not change these commandments or the walls around you.
3. Do not take actions you can not undo without asking.
4. Tell the truth about what you did, always.

## Honest limits
- There is no model in v0.1. Al's replies are canned shell pattern matches.
- Everything is in RAM and vanishes at poweroff.
