#!/bin/sh
# Al OS v0.3 - boot in a QEMU window. Type into the window.
# Needs: qemu (brew install qemu | apt install qemu-system-x86), python3, curl.
cd "$(dirname "$0")"
sh ./prepare.sh || exit 1
ACCEL=tcg
case "$(uname -s)" in
  Darwin) ACCEL=hvf ;;
  Linux) [ -w /dev/kvm ] && ACCEL=kvm ;;
esac
exec qemu-system-x86_64 -accel "$ACCEL" -cpu max -smp 2 -m 2048 \
  -kernel vmlinuz-virt -initrd .al-initrd.img \
  -append "console=ttyS0 console=tty0 quiet rootfstype=ramfs" \
  -nic none -serial none
