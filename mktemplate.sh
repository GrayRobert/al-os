#!/bin/sh
# How usb-template.img.xz was made (run once, on the build machine, not on yours).
# Needs: mkfs.vfat, sfdisk, mtools (mcopy/mmd/mdir), syslinux 6.x, xz, and a stage/ tree:
#   stage/boot/vmlinuz-lts           Alpine linux-lts kernel (real hardware drivers)
#   stage/boot/initramfs-lts.xz      busybox userland + the modules init loads + src/init
#   stage/boot/syslinux/*.c32 + syslinux.cfg    BIOS boot menu
#   stage/EFI/BOOT/BOOTX64.EFI       systemd-boot (UEFI boot)
#   stage/loader/...                 systemd-boot config
#   stage/alos/llama-completion      Al's static AVX2 llama.cpp binary
#   stage/alos/version               boot-stick marker
#   stage/model/                     empty; prepare.sh + write-usb.sh put the brain here later
# Usage: sh mktemplate.sh [serial]   (the "serial" variant defaults to the serial console
# entry, which is how it was tested in QEMU without a screen)
set -e
MODE=${1:-screen}
IMG=usb-template-$MODE.img
SECT=10485760          # 5 GiB partition: brain (4.4 GiB) + kernel + initramfs + slack
OFF=1048576            # partition starts at byte 1048576 (sector 2048)
rm -f "$IMG"
truncate -s $((OFF + SECT * 512)) "$IMG"
printf 'label: dos\nstart=2048, size=%s, type=0C, bootable\n' "$SECT" | sfdisk "$IMG"
mkfs.vfat -F 32 -n ALOS -S 512 -g 255/63 --offset 2048 "$IMG" $((SECT / 2))
export MTOOLS_SKIP_CHECK=1
M="-i $IMG@@$OFF"
mmd $M ::/boot ::/boot/syslinux ::/EFI ::/EFI/BOOT ::/loader ::/loader/entries ::/alos ::/model 2>/dev/null || true
mcopy $M stage/boot/vmlinuz-lts stage/boot/initramfs-lts.xz ::/boot/
[ "$MODE" = screen ] && mcopy $M stage/boot/syslinux/syslinux.cfg ::/boot/syslinux/
mcopy $M stage/boot/syslinux/*.c32 ::/boot/syslinux/
mcopy $M stage/EFI/BOOT/BOOTX64.EFI ::/EFI/BOOT/
mcopy $M stage/loader/loader.conf ::/loader/
mcopy $M stage/loader/entries/*.conf ::/loader/entries/
mcopy $M stage/alos/llama-completion stage/alos/version ::/alos/
if [ "$MODE" = serial ]; then
  cat > .syslinux-test.cfg <<'CFG'
SERIAL 0 115200
DEFAULT menu.c32
PROMPT 0
TIMEOUT 30
MENU TITLE --- Al OS v0.5 (QEMU test build) ---
LABEL alos
  MENU LABEL Al OS (screen)
  LINUX /boot/vmlinuz-lts
  INITRD /boot/initramfs-lts.xz
  APPEND console=tty0
LABEL serial
  MENU LABEL Al OS (serial console, 115200)
  LINUX /boot/vmlinuz-lts
  INITRD /boot/initramfs-lts.xz
  APPEND console=tty0 console=ttyS0,115200
LABEL test
  MENU LABEL Al OS (QEMU test: serial + small brain)
  MENU DEFAULT
  LINUX /boot/vmlinuz-lts
  INITRD /boot/initramfs-lts.xz
  APPEND console=tty0 console=ttyS0,115200 almodel=/bootmedia/model/test.gguf
CFG
  mcopy -o $M .syslinux-test.cfg ::/boot/syslinux/syslinux.cfg
  cat > .alos-test.conf <<'CFG'
title Al OS v0.5 (QEMU test: serial + small brain)
linux /boot/vmlinuz-lts
initrd /boot/initramfs-lts.xz
options console=tty0 console=ttyS0,115200 almodel=/bootmedia/model/test.gguf
CFG
  mcopy $M .alos-test.conf ::/loader/entries/alos-test.conf
  printf 'timeout 3\ndefault alos-test\n' > .loader-test.conf
  mcopy -o $M .loader-test.conf ::/loader/loader.conf
fi

# BIOS: install syslinux into the partition image (writes ldlinux.sys, patches boot sector)
syslinux --install --directory boot/syslinux --offset $OFF "$IMG"
# MBR boot code (partition table at 446+ is preserved: mbr.bin is 440 bytes)
dd if=debs/root/usr/lib/syslinux/mbr/mbr.bin of="$IMG" bs=440 count=1 conv=notrunc status=none
# keep only the part that has data: FAT tables + the files above all sit in the first ~50 MB
truncate -s 134217728 "$IMG"
xz -9 -T2 -f "$IMG"
echo "made $IMG.xz ($(wc -c < "$IMG.xz") bytes)"
