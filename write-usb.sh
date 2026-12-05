#!/bin/sh
# Writes Al OS v0.5 to a USB stick. ERASES the whole stick. Linux only.
# Usage: sudo ./write-usb.sh /dev/sdX     (the WHOLE disk, e.g. /dev/sdb, not /dev/sdb1)
# Before you run it: ./prepare.sh must have finished (brain/ holds the two .gguf files),
# and usb-template.img.xz must sit in this folder. Needs: xz, dd, lsblk, mount, 8 GB+ stick.
set -e
cd "$(dirname "$0")"
DEV=${1:-}
die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run it with sudo: sudo ./write-usb.sh /dev/sdX"
for c in lsblk xz dd mount umount; do command -v "$c" >/dev/null 2>&1 || die "$c is not installed"; done
[ -n "$DEV" ] && [ -b "$DEV" ] || { echo "usage: sudo ./write-usb.sh /dev/sdX"; lsblk -d -o NAME,SIZE,MODEL,TRAN; exit 1; }
[ "$(lsblk -dn -o TYPE "$DEV")" = disk ] || die "$DEV is not a whole disk. Give e.g. /dev/sdb, not /dev/sdb1"

# 1. Everything we need must be here BEFORE anything is erased.
[ -f usb-template.img.xz ] || die "usb-template.img.xz is missing from this folder. Run ./prepare.sh, it downloads it."
xz -t usb-template.img.xz || die "usb-template.img.xz is damaged. Get a fresh copy."
B1=brain/brain-00001-of-00002.gguf; B2=brain/brain-00002-of-00002.gguf
[ "$(wc -c < "$B1" 2>/dev/null || echo 0)" = 3993201376 ] && [ "$(wc -c < "$B2" 2>/dev/null || echo 0)" = 689872288 ] \
  || die "the language core is not fully downloaded. Run ./prepare.sh (as your normal user, not sudo) first. Nothing was erased."

# 2. Refuse a disk that holds the running system (checks every partition, LVM and swap on it).
if lsblk -nr -o MOUNTPOINT "$DEV" | grep -Eq '^(/|/boot|/boot/efi|/home|/usr|/var|\[SWAP\])$'; then
  die "$DEV holds your running system. Refusing."
fi
SIZE=$(lsblk -dbn -o SIZE "$DEV")
[ "$SIZE" -ge 6000000000 ] || die "$DEV is only $((SIZE/1000000)) MB. Need an 8 GB stick or bigger."
MODEL=$(lsblk -dn -o MODEL "$DEV" | tr -s ' ')
TRAN=$(lsblk -dn -o TRAN "$DEV")
echo "About to ERASE everything on $DEV ($MODEL, $((SIZE/1000000000)) GB, connection: ${TRAN:-unknown}) and put Al OS v0.5 on it."
[ "$TRAN" = usb ] || echo "WARNING: $DEV does not report itself as USB. Make sure it is the stick."
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT "$DEV"
printf 'Type the device name (%s) to confirm: ' "$DEV"
read -r OK
[ "$OK" = "$DEV" ] || die "not confirmed, nothing written"

# 3. Unmount whatever the desktop auto-mounted from the stick.
for m in $(lsblk -nr -o MOUNTPOINT "$DEV" | grep -v '^$'); do umount "$m" || die "cannot unmount $m, close anything using it"; done

echo "Writing the OS image..."
xz -dc usb-template.img.xz | dd of="$DEV" bs=4M conv=fsync status=progress
sync
partprobe "$DEV" 2>/dev/null || blockdev --rereadpt "$DEV" 2>/dev/null || true
udevadm settle 2>/dev/null || true
PART="${DEV}1"; case "$DEV" in *[0-9]) PART="${DEV}p1";; esac
i=0; while [ ! -b "$PART" ] && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
[ -b "$PART" ] || die "cannot find the new partition $PART. Unplug and replug the stick, then rerun."
# a desktop may have auto-mounted the fresh partition; take it back
umount "$PART" 2>/dev/null || true
MNT=$(mktemp -d /tmp/alos-mnt.XXXXXX)
mount -t vfat "$PART" "$MNT" || die "cannot mount $PART"
trap 'umount "$MNT" 2>/dev/null; rmdir "$MNT" 2>/dev/null' EXIT
[ -f "$MNT/alos/version" ] || die "the written stick does not look right (no /alos/version). Rerun."
mkdir -p "$MNT/model"
echo "Copying the language core onto the stick (a few minutes)..."
cp "$B1" "$B2" "$MNT/model/"
sync
[ "$(wc -c < "$MNT/model/brain-00001-of-00002.gguf")" = 3993201376 ] && [ "$(wc -c < "$MNT/model/brain-00002-of-00002.gguf")" = 689872288 ] \
  || die "language core copy on the stick has the wrong size. Rerun."
umount "$MNT"
trap - EXIT
rmdir "$MNT" 2>/dev/null || true

# v0.6: a second partition, ALOSDATA (FAT32), in the space after the OS partition. Al saves his skills there.
# The OS partition stays read-only at boot. Skip with: ALOS_NO_DATA=1 sudo ./write-usb.sh /dev/sdX
DATA_START=10487808                      # first sector after the 5 GiB OS partition
if [ -z "${ALOS_NO_DATA:-}" ]; then
  AVAIL=$(( SIZE / 512 - DATA_START - 2048 ))
  [ "$AVAIL" -gt 67108864 ] && AVAIL=67108864          # cap at 32 GiB
  if [ "$AVAIL" -lt 1048576 ]; then
    echo "No room for a data partition (needs 512 MB past the OS partition). Al will not remember skills between boots."
  else
    echo "Creating the ALOSDATA partition ($((AVAIL / 2048)) MB)..."
    printf 'start=%s, size=%s, type=0C\n' "$DATA_START" "$AVAIL" | sfdisk --append "$DEV" >/dev/null || die "could not add the data partition"
    partprobe "$DEV" 2>/dev/null || blockdev --rereadpt "$DEV" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
    P2="${DEV}2"; case "$DEV" in *[0-9]) P2="${DEV}p2";; esac
    i=0; while [ ! -b "$P2" ] && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
    [ -b "$P2" ] || die "cannot find the data partition $P2. Unplug and replug the stick, then rerun."
    umount "$P2" 2>/dev/null || true
    command -v mkfs.vfat >/dev/null 2>&1 || die "mkfs.vfat is missing (install dosfstools). The OS partition is fine; rerun after installing it."
    mkfs.vfat -F 32 -n ALOSDATA "$P2" >/dev/null || die "could not format $P2"
  fi
fi
echo "Done. $DEV is a bootable Al OS stick. Safe to unplug. It has an ALOSDATA partition, so Al remembers his skills. Boot the i7 box from it and pick 'Al OS (screen)'."
