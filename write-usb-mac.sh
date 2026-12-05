#!/bin/sh
# Writes Al OS v0.5 to a USB stick FROM A MAC. ERASES the whole stick.
# Usage: ./write-usb-mac.sh /dev/diskN     (N = the stick's number from `diskutil list external`)
# Run it as your normal user; it asks for your password itself (sudo) at the write step.
# Before you run it: ./prepare.sh finished, and usb-template.img.xz is in this folder.
set -e
cd "$(dirname "$0")"
die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(uname)" = Darwin ] || die "this script is for macOS. On Linux use write-usb.sh"
DEV=${1:-}
case "$DEV" in
  /dev/rdisk[0-9]*) DEV=/dev/disk${DEV#/dev/rdisk} ;;
esac
case "$DEV" in
  /dev/disk[0-9]|/dev/disk[0-9][0-9]) ;;
  *) echo "usage: ./write-usb-mac.sh /dev/diskN   (whole disk, no 's1' on the end)"; diskutil list external physical; exit 1 ;;
esac
sz() { { wc -c < "$1"; } 2>/dev/null | tr -d ' '; }

# 1. Everything we need must be here BEFORE anything is erased.
[ -f usb-template.img.xz ] || die "usb-template.img.xz is missing from this folder. Run ./prepare.sh, it downloads it."
if command -v xz >/dev/null 2>&1; then XZ="xz -dc"; XZT="xz -t"
elif command -v bsdcat >/dev/null 2>&1; then XZ="bsdcat"; XZT="bsdcat"
else die "no xz found. Install it once with Homebrew: brew install xz (get Homebrew from https://brew.sh)"; fi
$XZT usb-template.img.xz >/dev/null || die "usb-template.img.xz is damaged. Get a fresh copy."
B1=brain/brain-00001-of-00002.gguf; B2=brain/brain-00002-of-00002.gguf
[ "$(sz $B1)" = 3993201376 ] && [ "$(sz $B2)" = 689872288 ] \
  || die "the brain is not fully downloaded. Run ./prepare.sh first. Nothing was erased."

# 2. Is this really an external stick, and not a Mac disk?
INFO=$(diskutil info "$DEV" 2>/dev/null) || die "$DEV does not exist. Run: diskutil list external"
echo "$INFO" | grep -Eq 'Whole: +Yes' || die "$DEV is not a whole disk (no 's1' on the end)."
if echo "$INFO" | grep -Eq 'Device Location: +Internal|Internal: +Yes|Virtual: +Yes|Synthesized: +Yes'; then
  die "$DEV is an internal or virtual disk (your Mac's own storage). Refusing."
fi
ROOTWHOLE=$(diskutil info / 2>/dev/null | awk -F': *' '/Part of Whole/{print $2}')
[ "/dev/$ROOTWHOLE" = "$DEV" ] && die "$DEV holds macOS itself. Refusing."
SIZE=$(echo "$INFO" | grep -E 'Disk Size|Total Size' | head -1 | grep -o '[0-9]* Bytes' | head -1 | tr -dc 0-9)
[ -n "$SIZE" ] || die "cannot read the size of $DEV"
[ "$SIZE" -ge 6000000000 ] || die "$DEV is only $((SIZE/1000000)) MB. Need an 8 GB stick or bigger."
NAME=$(echo "$INFO" | awk -F': *' '/Device \/ Media Name/{print $2}')
echo "About to ERASE everything on $DEV ($NAME, $((SIZE/1000000000)) GB) and put Al OS v0.5 on it."
diskutil list "$DEV"
printf 'Type the device name (%s) to confirm: ' "$DEV"
read -r OK
[ "$OK" = "$DEV" ] || die "not confirmed, nothing written"

# 3. Unmount, then write to the raw device (rdisk is much faster than disk).
RAW=/dev/r${DEV#/dev/}
diskutil unmountDisk "$DEV" || die "cannot unmount $DEV. Close Finder windows or apps using the stick and retry."
echo "Writing the OS image (you will be asked for your Mac password; ~1-3 min, no progress bar,"
echo "press Control+T to see progress)..."
$XZ usb-template.img.xz | sudo dd of="$RAW" bs=4m
sync
# 4. Wait for macOS to see the new partition, mount it, copy the brain.
i=0; while ! diskutil info "${DEV}s1" >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 1; i=$((i+1)); done
diskutil info "${DEV}s1" >/dev/null 2>&1 || die "macOS cannot see the new partition. Unplug, replug the stick and rerun this script."
diskutil mount "${DEV}s1" >/dev/null 2>&1 || true
MNT=$(diskutil info "${DEV}s1" | awk -F': *' '/Mount Point/{print $2}')
[ -n "$MNT" ] && [ -d "$MNT" ] || die "the stick did not mount. Unplug, replug, and rerun."
[ -f "$MNT/alos/version" ] || die "the written stick does not look right (no /alos/version at $MNT). Rerun."
mkdir -p "$MNT/model"
echo "Copying the brain onto the stick (a few minutes)..."
cp -X "$B1" "$B2" "$MNT/model/"
sync
[ "$(sz "$MNT/model/brain-00001-of-00002.gguf")" = 3993201376 ] && [ "$(sz "$MNT/model/brain-00002-of-00002.gguf")" = 689872288 ] \
  || die "brain copy on the stick has the wrong size. Rerun."
diskutil eject "$DEV" >/dev/null 2>&1 || diskutil unmountDisk "$DEV" || true
echo "Done. $DEV is a bootable Al OS stick and has been ejected. Unplug it. Boot the i7 box from it and pick 'Al OS (screen)'."
