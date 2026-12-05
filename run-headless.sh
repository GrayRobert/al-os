#!/bin/sh
# Al OS v0.3 - boot inside your terminal (ctrl-a x quits QEMU).
cd "$(dirname "$0")"
sh ./prepare.sh || exit 1
ACCEL=tcg
case "$(uname -s)" in
  Darwin) ACCEL=hvf ;;
  Linux) [ -w /dev/kvm ] && ACCEL=kvm ;;
esac
exec qemu-system-x86_64 -accel "$ACCEL" -cpu max -smp 2 -m 2048 \
  -kernel vmlinuz-virt -initrd .al-initrd.img \
  -append "console=ttyS0 quiet rootfstype=ramfs" -nographic -nic none
