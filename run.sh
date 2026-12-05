#!/bin/sh
# Al OS v0.4 - boot in a QEMU window (type into it). Use ./run-headless.sh to stay in your terminal.
# Needs: qemu, python3, curl, a CPU with AVX2 (any recent i7), and ~12 GB of free RAM.
# Override memory with AL_MEM=14000 ./run.sh   (the 4.7 GB brain is held twice while unpacking).
cd "$(dirname "$0")"
sh ./prepare.sh || exit 1
MODE=${1:-window}
ACCEL=tcg; CPU=max
case "$(uname -s)" in
  Darwin) ACCEL=hvf; CPU=host ;;
  Linux) if [ -w /dev/kvm ]; then ACCEL=kvm; CPU=host; fi
         grep -q avx2 /proc/cpuinfo || echo "warning: no AVX2 on this CPU, Al's llama.cpp build will crash" ;;
esac
[ "$ACCEL" = tcg ] && echo "warning: no hardware acceleration found, this will be extremely slow (add yourself to the kvm group)"
if [ "$MODE" = headless ]; then
  exec qemu-system-x86_64 -accel "$ACCEL" -cpu "$CPU" -smp "$(nproc 2>/dev/null || echo 4)" -m "${AL_MEM:-11264}" \
    -kernel vmlinuz-virt -initrd .al-initrd.img \
    -append "console=ttyS0 quiet rootfstype=ramfs" -nographic -nic none
fi
exec qemu-system-x86_64 -accel "$ACCEL" -cpu "$CPU" -smp "$(nproc 2>/dev/null || echo 4)" -m "${AL_MEM:-11264}" \
  -kernel vmlinuz-virt -initrd .al-initrd.img \
  -append "console=ttyS0 console=tty0 quiet rootfstype=ramfs" -nic none -serial none
