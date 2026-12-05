#!/bin/sh
# Same as run.sh but stays in your terminal (ctrl-a x quits).
# Pick the "serial console" entry in the boot menu, or you will see nothing after it.
# Usage: sudo ./run-headless.sh /dev/sdX
cd "$(dirname "$0")"
DEV=${1:?usage: sudo ./run-headless.sh /dev/sdX}
ACCEL=tcg; CPU=max
[ -w /dev/kvm ] && { ACCEL=kvm; CPU=host; }
exec qemu-system-x86_64 -accel "$ACCEL" -cpu "$CPU" -smp 4 -m "${AL_MEM:-12288}" \
  -drive if=none,id=stick,file="$DEV",format=raw \
  -device qemu-xhci -device usb-storage,drive=stick,bootindex=0 \
  -display none -serial stdio -nic none
