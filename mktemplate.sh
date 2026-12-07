#!/bin/sh
# Packs the stage/ tree (made by build.sh) into usb-template-<mode>.img.xz: a 5 GiB FAT32
# partition (label ALOS) with BIOS boot (syslinux) and UEFI boot (systemd-boot). No root needed.
# Normally called by build.sh; run build.sh, not this. Needs: sfdisk, mkfs.vfat, mtools
# (mcopy/mmd), syslinux 6.04, xz. stage/ must hold:
#   boot/vmlinuz-lts, boot/initramfs-lts.xz, boot/syslinux/{syslinux.cfg,*.c32},
#   EFI/BOOT/BOOTX64.EFI, loader/loader.conf, loader/entries/*.conf,
#   alos/{llama-completion,version,almem,lua,llama-embedding,alos-embed,alos-extract,embed.gguf,alvault}, mbr.bin (the 440-byte syslinux MBR)
# Usage: sh mktemplate.sh [serial]   (the "serial" variant is the QEMU test build)
set -e
MODE=${1:-screen}
IMG=usb-template-$MODE.img
SECT=10485760          # 5 GiB partition: brain (4.4 GiB) + kernel + initramfs + slack
OFF=1048576            # partition starts at byte 1048576 (sector 2048)
rm -f "$IMG"
truncate -s $((OFF + SECT * 512)) "$IMG"
printf 'label: dos\nstart=2048, size=%s, type=0C, bootable\n' "$SECT" | sfdisk "$IMG"
mkfs.vfat -F 32 -n ALOS -i 414C4F53 -S 512 -g 255/63 --offset 2048 "$IMG" $((SECT / 2))
export MTOOLS_SKIP_CHECK=1
M="-i $IMG@@$OFF"
mmd $M ::/boot ::/boot/syslinux ::/EFI ::/EFI/BOOT ::/loader ::/loader/entries ::/alos ::/model 2>/dev/null || true
mcopy $M stage/boot/vmlinuz-lts stage/boot/initramfs-lts.xz ::/boot/
[ "$MODE" = screen ] && mcopy $M stage/boot/syslinux/syslinux.cfg ::/boot/syslinux/
mcopy $M stage/boot/syslinux/*.c32 ::/boot/syslinux/
mcopy $M stage/EFI/BOOT/BOOTX64.EFI ::/EFI/BOOT/
mcopy $M stage/loader/loader.conf ::/loader/
mcopy $M stage/loader/entries/*.conf ::/loader/entries/
for f in $(cat ALOS_FILES); do
  [ -f "stage/alos/$f" ] || { echo "mktemplate.sh: stage/alos/$f is missing" >&2; exit 1; }
  mcopy $M "stage/alos/$f" ::/alos/
done
if [ "$MODE" = serial ]; then
  # QEMU test build: serial console, a dummy model file and a scripted stand-in for llama (tests/gate/stub_llama_acceptance.sh)
  TA="console=tty0 console=ttyS0,115200 almodel=/bootmedia/model/test.gguf allama=test-llama"
  head -c 4096 /dev/zero > .test.gguf; mcopy -o $M .test.gguf ::/model/test.gguf
  cp tests/gate/stub_llama_acceptance.sh .test-llama; mcopy -o $M .test-llama ::/alos/test-llama
  printf 'SERIAL 0 115200\nDEFAULT test\nPROMPT 0\nTIMEOUT 10\nLABEL test\n  LINUX /boot/vmlinuz-lts\n  INITRD /boot/initramfs-lts.xz\n  APPEND %s\n' "$TA" > .syslinux-test.cfg
  mcopy -o $M .syslinux-test.cfg ::/boot/syslinux/syslinux.cfg
  printf 'title AL-OS (QEMU test)\nlinux /boot/vmlinuz-lts\ninitrd /boot/initramfs-lts.xz\noptions %s\n' "$TA" > .alos-test.conf
  mcopy -o $M .alos-test.conf ::/loader/entries/alos-test.conf
  printf 'timeout 3\ndefault alos-test.conf\n' > .loader-test.conf
  mcopy -o $M .loader-test.conf ::/loader/loader.conf
fi

# BIOS: install syslinux into the partition image (writes ldlinux.sys, patches boot sector)
syslinux --install --directory boot/syslinux --offset $OFF "$IMG"
# MBR boot code (partition table at 446+ is preserved: mbr.bin is 440 bytes)
dd if=stage/mbr.bin of="$IMG" bs=440 count=1 conv=notrunc status=none
# keep only the part that has data: FAT tables + the files above all sit in the first ~90 MB (with the embedder model)
truncate -s 134217728 "$IMG"
xz -9 -T2 -f "$IMG"
echo "made $IMG.xz ($(wc -c < "$IMG.xz") bytes)"
