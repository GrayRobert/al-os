#!/bin/sh
# Writes Al OS v0.5 to a USB stick. ERASES the whole stick.
# Usage: sudo ./write-usb.sh /dev/sdX     (the whole disk, e.g. /dev/sdb - not /dev/sdb1)
# Needs: an 8 GB or bigger stick, zcat (or xz), lsblk, and about 5 minutes.
set -e
cd "$(dirname "$0")"
DEV=${1:-}
[ "$(id -u)" = 0 ] || { echo "run it with sudo: sudo ./write-usb.sh /dev/sdX"; exit 1; }
[ -b "$DEV" ] || { echo "usage: sudo ./write-usb.sh /dev/sdX"; lsblk -d -o NAME,SIZE,MODEL,TRAN; exit 1; }
[ "$(lsblk -dn -o TYPE "$DEV")" = disk ] || { echo "$DEV is a partition, give the whole disk (e.g. /dev/sdb)"; exit 1; }
ROOTDISK=$(lsblk -no PKNAME "$(findmnt -n -o SOURCE /)" 2>/dev/null | head -1)
[ "/dev/$ROOTDISK" = "$DEV" ] && { echo "$DEV holds your running system. Refusing."; exit 1; }
SIZE=$(lsblk -dbn -o SIZE "$DEV")
[ "$SIZE" -ge 6000000000 ] || { echo "$DEV is only $SIZE bytes, need an 8 GB stick or bigger"; exit 1; }
MODEL=$(lsblk -dn -o MODEL "$DEV" | tr -s ' ')
echo "About to ERASE $DEV ($MODEL, $((SIZE/1000000000)) GB) and put Al OS v0.5 on it."
printf 'Type the device name (%s) to confirm: ' "$DEV"
read -r OK
[ "$OK" = "$DEV" ] || { echo "not confirmed, nothing written"; exit 1; }
[ -f usb-template.img.xz ] || { echo "usb-template.img.xz is missing from this folder"; exit 1; }
echo "Writing the OS image..."
xz -dc usb-template.img.xz | dd of="$DEV" bs=4M conv=fsync status=progress
partprobe "$DEV" 2>/dev/null; sleep 2
PART="${DEV}1"; [ -b "$PART" ] || PART="${DEV}p1"
[ -b "$PART" ] || { echo "cannot find the new partition on $DEV"; exit 1; }
mkdir -p /mnt/al-os
mount -t vfat "$PART" /mnt/al-os
trap 'umount /mnt/al-os 2>/dev/null' EXIT
echo "Fetching the brain (one time, ~4.7 GB)..."
if [ -n "$SUDO_USER" ]; then sudo -u "$SUDO_USER" sh ./prepare.sh; else sh ./prepare.sh; fi
echo "Copying the brain onto the stick..."
cp brain/brain-00001-of-00002.gguf brain/brain-00002-of-00002.gguf /mnt/al-os/model/
sync
umount /mnt/al-os
trap - EXIT
echo "Done. $DEV is a bootable Al OS stick. Boot the i7 box from it and pick 'Al OS (screen)'."
