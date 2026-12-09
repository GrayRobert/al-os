#!/bin/sh
# Writes AL-OS to a USB stick (the image version is pinned in IMAGE-SHA256). ERASES the whole stick. Linux only.
# Usage: sudo ./write-usb.sh [--keep-memory | --wipe-memory] /dev/sdX   (the WHOLE disk, e.g. /dev/sdb, not /dev/sdb1)
# Alice's memory lives on the ALOSDATA partition. It is created once, when the stick has none. If the stick already
# has it, the script asks: KEEP (default when not run in a terminal) or WIPE. It never wipes it silently.
#   --keep-memory   keep an existing ALOSDATA partition without asking
#   --wipe-memory   deliberately wipe an existing ALOSDATA partition without asking (for scripted use)
# Before you run it: ./prepare.sh must have finished (brain/ holds the two .gguf files),
# and usb-template.img.xz must sit in this folder. Needs: xz, dd, lsblk, mount, 8 GB+ stick.
set -e
cd "$(dirname "$0")"
die() { echo "ERROR: $*" >&2; exit 1; }
MEMACT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --keep-memory) [ "$MEMACT" = wipe ] && die "--keep-memory and --wipe-memory contradict each other"; MEMACT=keep; shift ;;
    --wipe-memory) [ "$MEMACT" = keep ] && die "--keep-memory and --wipe-memory contradict each other"; MEMACT=wipe; shift ;;
    -*) die "unknown option $1" ;;
    *) break ;;
  esac
done
DEV=${1:-}
[ "$(id -u)" = 0 ] || die "run it with sudo: sudo ./write-usb.sh /dev/sdX"
for c in lsblk xz dd mount umount; do command -v "$c" >/dev/null 2>&1 || die "$c is not installed"; done
[ -n "$DEV" ] && [ -b "$DEV" ] || { echo "usage: sudo ./write-usb.sh /dev/sdX"; lsblk -d -o NAME,SIZE,MODEL,TRAN; exit 1; }
[ "$(lsblk -dn -o TYPE "$DEV")" = disk ] || die "$DEV is not a whole disk. Give e.g. /dev/sdb, not /dev/sdb1"

# 1. Everything we need must be here BEFORE anything is erased.
[ -f usb-template.img.xz ] || die "usb-template.img.xz is missing from this folder. Run ./prepare.sh, it downloads it."
xz -t usb-template.img.xz || die "usb-template.img.xz is damaged. Get a fresh copy."
# The image must be the one this checkout pins (IMAGE-SHA256). An old cached image is refused BEFORE anything is erased.
hashof() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
if [ -z "$ALOS_SKIP_HASH" ]; then
  EXPECT=$(cut -d' ' -f1 IMAGE-SHA256 2>/dev/null)
  [ -n "$EXPECT" ] || die "IMAGE-SHA256 is missing. Nothing was erased."
  [ "$(hashof usb-template.img.xz)" = "$EXPECT" ] \
    || die "usb-template.img.xz is not the image this folder expects (an older or different one). Run: rm -f usb-template.img.xz && ./prepare.sh   Nothing was erased."
fi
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

# 2b. Does the stick already hold Alice's memory (an ALOSDATA partition)? Decide before anything is erased.
DATA_START=10487808                      # first sector after the 5 GiB OS partition
P2="${DEV}2"; case "$DEV" in *[0-9]) P2="${DEV}p2";; esac
MEM=none; MSTART=""; MSIZE=""
if [ -b "$P2" ]; then
  LBL=$(blkid -s LABEL -o value "$P2" 2>/dev/null || lsblk -dnr -o LABEL "$P2" 2>/dev/null || true)
  if [ "$LBL" = ALOSDATA ]; then
    MEM=present
    L2=$(sfdisk -d "$DEV" 2>/dev/null | grep "^$P2 " || true)
    MSTART=$(echo "$L2" | sed -n 's/.*start= *\([0-9][0-9]*\),.*/\1/p')
    MSIZE=$(echo "$L2" | sed -n 's/.*size= *\([0-9][0-9]*\),.*/\1/p')
  fi
fi
CANKEEP=1
if [ "$MEM" = present ]; then
  if [ -z "$MSTART" ] || [ -z "$MSIZE" ] || [ "$MSTART" -lt "$DATA_START" ]; then CANKEEP=0; fi
  MEMMB=$(( ${MSIZE:-0} / 2048 ))
  echo "This stick already holds Alice's memory (ALOSDATA partition, $MEMMB MB)."
  if [ "$CANKEEP" = 0 ]; then
    [ "$MEMACT" = keep ] && die "the ALOSDATA partition is not where this script can preserve it. Nothing was erased. Back it up, or use --wipe-memory."
    echo "It sits somewhere this script cannot preserve while rewriting the OS, so keeping it is not possible."
  fi
  if [ -z "$MEMACT" ]; then
    if [ -t 0 ]; then
      echo "The OS and language core are rewritten either way. Alice's memory is only erased if you say WIPE."
      while :; do
        if [ "$CANKEEP" = 1 ]; then printf 'Type KEEP to keep his memory, or WIPE to erase it: '; else printf 'Type WIPE to erase it and continue (anything else stops): '; fi
        read -r ANS || die "no answer, nothing written"
        case "$ANS" in
          KEEP) [ "$CANKEEP" = 1 ] && { MEMACT=keep; break; } ;;
          WIPE) MEMACT=wipe; break ;;
          *) [ "$CANKEEP" = 0 ] && die "not confirmed, nothing written" ;;
        esac
      done
    else
      [ "$CANKEEP" = 1 ] || die "not a terminal and no --wipe-memory given. Nothing was erased."
      echo "Not a terminal, so keeping it. (Use --wipe-memory to erase it deliberately.)"
      MEMACT=keep
    fi
  fi
  [ "$MEMACT" = wipe ] && echo "Alice's memory WILL BE WIPED." || echo "Alice's memory will be KEPT."
else
  [ "$MEMACT" = keep ] && echo "No existing memory partition on this stick; a new one will be created."
fi
if [ "$MEM" = present ] && [ "$MEMACT" = keep ]; then
  echo "About to rewrite the OS partition on $DEV ($MODEL, $((SIZE/1000000000)) GB, connection: ${TRAN:-unknown}) and put AL-OS ($(awk "{print \$2}" IMAGE-SHA256 2>/dev/null)) on it. Alice's memory partition is kept."
else
  echo "About to ERASE everything on $DEV ($MODEL, $((SIZE/1000000000)) GB, connection: ${TRAN:-unknown}) and put AL-OS ($(awk "{print \$2}" IMAGE-SHA256 2>/dev/null)) on it."
fi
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

# v0.6: a second partition, ALOSDATA (FAT32), in the space after the OS partition. Alice's memory lives there.
# It is created only when the stick has none. An existing one is put back untouched (the image write replaced the
# partition table, but the data past the OS partition was never written). Skip with: ALOS_NO_DATA=1
if [ "$MEM" = present ] && [ "$MEMACT" = keep ]; then
  echo "Restoring the partition entry for Alice's memory..."
  printf 'start=%s, size=%s, type=0C\n' "$MSTART" "$MSIZE" | sfdisk --append "$DEV" >/dev/null || die "could not restore the memory partition entry. The data itself was not touched."
  partprobe "$DEV" 2>/dev/null || blockdev --rereadpt "$DEV" 2>/dev/null || true
  udevadm settle 2>/dev/null || true
  i=0; while [ ! -b "$P2" ] && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
  [ -b "$P2" ] || die "cannot find $P2. Alice's memory was not erased. Unplug and replug the stick and check it."
  LBL=$(blkid -s LABEL -o value "$P2" 2>/dev/null || true)
  [ "$LBL" = ALOSDATA ] || die "$P2 came back without the ALOSDATA label. Alice's memory was not erased by this script. Unplug and replug, then check."
  DATA_NOTE="It keeps Alice's existing memory."
elif [ -z "${ALOS_NO_DATA:-}" ]; then
  AVAIL=$(( SIZE / 512 - DATA_START - 2048 ))
  [ "$AVAIL" -gt 67108864 ] && AVAIL=67108864          # cap at 32 GiB
  if [ "$AVAIL" -lt 1048576 ]; then
    echo "No room for a data partition (needs 512 MB past the OS partition). Alice will not remember skills between boots."
    DATA_NOTE="It has no memory partition."
  else
    echo "Creating the ALOSDATA partition ($((AVAIL / 2048)) MB)..."
    printf 'start=%s, size=%s, type=0C\n' "$DATA_START" "$AVAIL" | sfdisk --append "$DEV" >/dev/null || die "could not add the data partition"
    partprobe "$DEV" 2>/dev/null || blockdev --rereadpt "$DEV" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
    i=0; while [ ! -b "$P2" ] && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
    [ -b "$P2" ] || die "cannot find the data partition $P2. Unplug and replug the stick, then rerun."
    umount "$P2" 2>/dev/null || true
    command -v mkfs.vfat >/dev/null 2>&1 || die "mkfs.vfat is missing (install dosfstools). The OS partition is fine; rerun after installing it."
    mkfs.vfat -F 32 -n ALOSDATA "$P2" >/dev/null || die "could not format $P2"
    DATA_NOTE="It has a fresh, empty memory partition."
  fi
fi
echo "Done. $DEV is a bootable AL-OS stick. Safe to unplug. ${DATA_NOTE:-}Boot the i7 box from it and pick 'AL-OS (screen)'."
