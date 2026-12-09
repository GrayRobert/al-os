#!/bin/sh
# Try AL-OS v0.5 in QEMU without rebooting: boots the actual written stick in a window.
# Usage: sudo ./run.sh /dev/sdX     (after write-usb.sh; KVM gives real speed, without it it crawls)
# AL_MEM=12288 is the default; lower it if your box has less free RAM.
cd "$(dirname "$0")"
DEV=${1:?usage: sudo ./run.sh /dev/sdX}
ACCEL=tcg; CPU=max
case "$(uname -s)" in
  Darwin) ACCEL=hvf; CPU=host ;;
  Linux) if [ -w /dev/kvm ]; then ACCEL=kvm; CPU=host; fi
         grep -q avx2 /proc/cpuinfo || echo "warning: no AVX2 on this CPU, the AL-OS llama.cpp build will crash" ;;
esac
[ "$ACCEL" = tcg ] && echo "warning: no hardware acceleration, this will be extremely slow"
exec qemu-system-x86_64 -accel "$ACCEL" -cpu "$CPU" -smp 4 -m "${AL_MEM:-12288}" \
  -drive if=none,id=stick,file="$DEV",format=raw \
  -device qemu-xhci -device usb-storage,drive=stick,bootindex=0 \
  -nic none
