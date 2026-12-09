#!/bin/sh
# Writes AL-OS to a USB stick FROM A MAC (the image version is pinned in IMAGE-SHA256). ERASES the whole stick.
# Usage: ./write-usb-mac.sh [--data-only] [--keep-memory | --wipe-memory] /dev/diskN     (N = the stick's number from `diskutil list external`)
# Alice's memory lives on the ALOSDATA partition. It is created once, when the stick has none. If the stick already
# has it, the script asks: KEEP (default when not run in a terminal) or WIPE. It never wipes it silently.
#   --keep-memory   keep an existing ALOSDATA partition without asking
#   --wipe-memory   deliberately wipe an existing ALOSDATA partition without asking (for scripted use)
# Run it as your normal user; it asks for your password itself (sudo) at the write step.
# Before you run it: ./prepare.sh finished, and usb-template.img.xz is in this folder.
set -e
cd "$(dirname "$0")"
die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(uname)" = Darwin ] || die "this script is for macOS. On Linux use write-usb.sh"
DATAONLY=0; MEMACT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --data-only) DATAONLY=1; shift ;;   # only add the ALOSDATA partition to a stick that already has AL-OS
    --keep-memory) [ "$MEMACT" = wipe ] && die "--keep-memory and --wipe-memory contradict each other"; MEMACT=keep; shift ;;
    --wipe-memory) [ "$MEMACT" = keep ] && die "--keep-memory and --wipe-memory contradict each other"; MEMACT=wipe; shift ;;
    -*) die "unknown option $1" ;;
    *) break ;;
  esac
done
DEV=${1:-}
case "$DEV" in
  /dev/rdisk[0-9]*) DEV=/dev/disk${DEV#/dev/rdisk} ;;
esac
case "$DEV" in
  /dev/disk[0-9]|/dev/disk[0-9][0-9]) ;;
  *) echo "usage: ./write-usb-mac.sh /dev/diskN   (whole disk, no 's1' on the end)"; diskutil list external physical; exit 1 ;;
esac
sz() { { wc -c < "$1"; } 2>/dev/null | tr -d ' '; }
# macOS re-mounts a volume the moment the partition table changes (even a stale ALOSDATA from the old stick contents).
# unmount_all unmounts every volume of the stick, retries, and checks that none is mounted before it returns.
unmount_all() {
  _b=${DEV#/dev/}; _i=0
  while [ "$_i" -lt 10 ]; do
    diskutil unmountDisk "$DEV" >/dev/null 2>&1 || diskutil unmountDisk force "$DEV" >/dev/null 2>&1 || true
    _m=0
    for _p in $(diskutil list "$DEV" 2>/dev/null | grep -o "${_b}s[0-9][0-9]*" | sort -u); do
      diskutil info "/dev/$_p" 2>/dev/null | grep -Eq 'Mounted: +Yes' && _m=1
    done
    [ "$_m" = 0 ] && return 0
    sleep 1; _i=$((_i+1))
  done
  return 1
}

if [ "$DATAONLY" = 0 ]; then
# 1. Everything we need must be here BEFORE anything is erased.
[ -f usb-template.img.xz ] || die "usb-template.img.xz is missing from this folder. Run ./prepare.sh, it downloads it."
if command -v xz >/dev/null 2>&1; then XZ="xz -dc"; XZT="xz -t"
elif command -v bsdcat >/dev/null 2>&1; then XZ="bsdcat"; XZT="bsdcat"
else die "no xz found. Install it once with Homebrew: brew install xz (get Homebrew from https://brew.sh)"; fi
$XZT usb-template.img.xz >/dev/null || die "usb-template.img.xz is damaged. Get a fresh copy."
# The image must be the one this checkout pins (IMAGE-SHA256). An old cached image is refused BEFORE anything is erased.
hashof() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
if [ -z "$ALOS_SKIP_HASH" ]; then
  EXPECT=$(cut -d' ' -f1 IMAGE-SHA256 2>/dev/null)
  [ -n "$EXPECT" ] || die "IMAGE-SHA256 is missing. Nothing was erased."
  [ "$(hashof usb-template.img.xz)" = "$EXPECT" ] \
    || die "usb-template.img.xz is not the image this folder expects (an older or different one). Run: rm -f usb-template.img.xz && ./prepare.sh   Nothing was erased."
fi
B1=brain/brain-00001-of-00002.gguf; B2=brain/brain-00002-of-00002.gguf
[ "$(sz $B1)" = 3993201376 ] && [ "$(sz $B2)" = 689872288 ] \
  || die "the language core is not fully downloaded. Run ./prepare.sh first. Nothing was erased."
fi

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
RAW=/dev/r${DEV#/dev/}
DATA_START=10487808                          # first sector after the 5 GiB OS partition

# 2b. Does the stick already hold Alice's memory (an ALOSDATA partition 2)? Decide before anything is erased.
# Reads the MBR (asks for your Mac password once, here). Entry 2 starts at byte 462 of sector 0.
MEM=none; CANKEEP=1; ENTSAVE=$(mktemp /tmp/alos-ent2.XXXXXX); MBR0=$(mktemp /tmp/alos-mbr0.XXXXXX)
sudo dd if="$RAW" of="$MBR0" bs=512 count=1 2>/dev/null || die "cannot read the stick's partition table"
if [ "$(dd if="$MBR0" bs=1 skip=510 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 55aa ] \
   && [ "$(dd if="$MBR0" bs=1 skip=466 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 0c ]; then
  VOL=$(diskutil info "${DEV}s2" 2>/dev/null | awk -F': *' '/Volume Name/{print $2}')
  if [ "$VOL" = ALOSDATA ]; then
    MEM=present
    dd if="$MBR0" bs=1 skip=462 count=16 of="$ENTSAVE" 2>/dev/null
    MSTART=$(od -An -tu4 -j 470 -N 4 "$MBR0" | tr -d ' ')
    MSIZE=$(od -An -tu4 -j 474 -N 4 "$MBR0" | tr -d ' ')
    [ -n "$MSTART" ] && [ -n "$MSIZE" ] && [ "$MSTART" -ge "$DATA_START" ] || CANKEEP=0
  fi
fi
rm -f "$MBR0"
if [ "$MEM" = present ]; then
  echo "This stick already holds Alice's memory (ALOSDATA partition, $(( ${MSIZE:-0} / 2048 )) MB)."
  if [ "$CANKEEP" = 0 ]; then
    [ "$MEMACT" = keep ] && die "the ALOSDATA partition is not where this script can preserve it. Nothing was erased. Back it up, or use --wipe-memory."
    echo "It sits somewhere this script cannot preserve while rewriting the OS, so keeping it is not possible."
  fi
  if [ -z "$MEMACT" ]; then
    if [ -t 0 ]; then
      [ "$DATAONLY" = 1 ] || echo "The OS and language core are rewritten either way. Alice's memory is only erased if you say WIPE."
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
  if [ "$DATAONLY" = 1 ] && [ "$MEMACT" = keep ]; then
    rm -f "$ENTSAVE"; echo "Nothing to do: the stick already has Alice's memory partition."; exit 0
  fi
else
  rm -f "$ENTSAVE"
  [ "$MEMACT" = keep ] && echo "No existing memory partition on this stick; a new one will be created."
fi
if [ "$MEM" = present ] && [ "$MEMACT" = keep ]; then
  echo "About to rewrite the OS partition on $DEV ($NAME, $((SIZE/1000000000)) GB) and put AL-OS ($(awk '{print $2}' IMAGE-SHA256 2>/dev/null)) on it. Alice's memory partition is kept."
else
  echo "About to ERASE everything on $DEV ($NAME, $((SIZE/1000000000)) GB) and put AL-OS ($(awk '{print $2}' IMAGE-SHA256 2>/dev/null)) on it."
fi
diskutil list "$DEV"
printf 'Type the device name (%s) to confirm: ' "$DEV"
read -r OK
[ "$OK" = "$DEV" ] || die "not confirmed, nothing written"


# v0.6: add a second FAT32 partition, ALOSDATA, in the space after the OS partition (Alice saves his skills there).
# The MBR partition table is edited by hand because macOS has no tool for adding a partition to an MBR disk.
le32() { printf "\\$(printf '%03o' $(($1 & 255)))\\$(printf '%03o' $((($1 >> 8) & 255)))\\$(printf '%03o' $((($1 >> 16) & 255)))\\$(printf '%03o' $((($1 >> 24) & 255)))"; }
make_data() {
  echo "$INFO" | grep -E 'Block Size' | grep -q '512 Bytes' || { echo "Skipping the data partition: this stick does not use 512-byte sectors."; return 0; }
  AVAIL=$(( SIZE / 512 - DATA_START - 2048 ))
  [ "$AVAIL" -gt 67108864 ] && AVAIL=67108864      # cap at 32 GiB
  if [ "$AVAIL" -lt 1048576 ]; then echo "No room for a data partition (needs 512 MB past the OS partition). Alice will not remember skills between boots."; return 0; fi
  unmount_all || die "cannot unmount $DEV"
  MBRF=$(mktemp /tmp/alos-mbr.XXXXXX); ENT=$(mktemp /tmp/alos-ent.XXXXXX)
  sudo dd if="$RAW" of="$MBRF" bs=512 count=1 2>/dev/null || die "cannot read the stick's partition table"
  [ "$(dd if="$MBRF" bs=1 skip=510 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 55aa ] || die "the stick has no valid partition table"
  [ "$(dd if="$MBRF" bs=1 skip=450 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 0c ] || die "partition 1 is not the AL-OS partition. Run without --data-only first."
  [ "$(dd if="$MBRF" bs=1 skip=462 count=16 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 00000000000000000000000000000000 ] && FREE=1 || FREE=0
  if [ "$FREE" = 0 ]; then echo "The stick already has a partition 2. Leaving it alone."; rm -f "$MBRF" "$ENT"; return 0; fi
  { printf '\000\376\377\377\014\376\377\377'; le32 "$DATA_START"; le32 "$AVAIL"; } > "$ENT"
  [ "$(wc -c < "$ENT" | tr -d ' ')" = 16 ] || die "internal error building the partition entry"
  dd if="$ENT" of="$MBRF" bs=1 seek=462 conv=notrunc 2>/dev/null
  echo "Adding the ALOSDATA partition ($((AVAIL / 2048)) MB)..."
  sudo dd if="$MBRF" of="$RAW" bs=512 count=1 conv=notrunc 2>/dev/null || die "cannot write the partition table"
  rm -f "$MBRF" "$ENT"; sync
  i=0; while ! diskutil info "${DEV}s2" >/dev/null 2>&1 && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
  diskutil info "${DEV}s2" >/dev/null 2>&1 || die "macOS has not noticed the new partition. Unplug the stick, plug it back in, then run: ./write-usb-mac.sh --data-only $DEV"
  # macOS mounts the partition again as soon as it appears: unmount everything right before newfs, and retry if it slips back
  _n=0
  until unmount_all && sudo newfs_msdos -F 32 -v ALOSDATA "/dev/r${DEV#/dev/}s2" >/dev/null; do
    _n=$((_n+1)); [ "$_n" -ge 4 ] && die "could not format the data partition (the stick keeps being mounted). Unplug and replug it, then run: ./write-usb-mac.sh --data-only --wipe-memory $DEV"
    sleep 2
  done
}

# Put the saved ALOSDATA partition entry back after the image write replaced the partition table.
# Only the 16-byte entry is written; the data past the OS partition was never touched.
restore_mem() {
  echo "Restoring the partition entry for Alice's memory..."
  unmount_all || die "cannot unmount $DEV"
  MBRF=$(mktemp /tmp/alos-mbr.XXXXXX)
  sudo dd if="$RAW" of="$MBRF" bs=512 count=1 2>/dev/null || die "cannot read the stick's partition table"
  [ "$(dd if="$MBRF" bs=1 skip=462 count=16 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 00000000000000000000000000000000 ] || die "partition 2 is unexpectedly in use after the write. Alice's memory was not erased by this script."
  dd if="$ENTSAVE" of="$MBRF" bs=1 seek=462 conv=notrunc 2>/dev/null
  sudo dd if="$MBRF" of="$RAW" bs=512 count=1 conv=notrunc 2>/dev/null || die "cannot write the partition table. The memory data itself was not touched."
  rm -f "$MBRF" "$ENTSAVE"; sync
  i=0; while ! diskutil info "${DEV}s2" >/dev/null 2>&1 && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
  # macOS can take a while to read the label of a partition that just reappeared (or never mounts it), so "Volume Name" is
  # often blank for a few seconds. Ask for it again, nudge it with a mount, and as the real test read the FAT label straight
  # from the partition's first sector (bytes 71-81 of a FAT32 boot sector). That read needs no help from macOS.
  VOL=""; i=0
  while [ "$i" -lt 12 ]; do
    VOL=$(diskutil info "${DEV}s2" 2>/dev/null | awk -F': *' '/Volume Name/{print $2}')
    [ "$VOL" = ALOSDATA ] && break
    [ "$i" = 3 ] && diskutil mount "${DEV}s2" >/dev/null 2>&1 || true
    sleep 1; i=$((i+1))
  done
  RAWLAB=$(sudo dd if="$RAW" bs=512 skip="$MSTART" count=1 2>/dev/null | dd bs=1 skip=71 count=11 2>/dev/null | tr -d '\000' | sed 's/ *$//')
  if [ "$RAWLAB" = ALOSDATA ]; then
    [ "$VOL" = ALOSDATA ] || echo "Note: the memory partition's label reads ALOSDATA on the stick itself; macOS was slow to show it. Fine."
  else
    die "partition 2 does not read as ALOSDATA (label on the stick: '$RAWLAB', macOS says '$VOL'). Alice's memory was not erased by this script. Unplug and replug the stick, then run: diskutil info ${DEV}s2"
  fi
}

if [ "$DATAONLY" = 1 ]; then
  # reaching here with memory present means WIPE was chosen: free the entry so make_data rebuilds it
  if [ "$MEM" = present ]; then
    unmount_all || die "cannot unmount $DEV"
    MBRF=$(mktemp /tmp/alos-mbr.XXXXXX)
    sudo dd if="$RAW" of="$MBRF" bs=512 count=1 2>/dev/null || die "cannot read the stick's partition table"
    dd if=/dev/zero of="$MBRF" bs=1 seek=462 count=16 conv=notrunc 2>/dev/null
    sudo dd if="$MBRF" of="$RAW" bs=512 count=1 conv=notrunc 2>/dev/null || die "cannot write the partition table"
    rm -f "$MBRF" "$ENTSAVE"; sync
  fi
  make_data
  diskutil eject "$DEV" >/dev/null 2>&1 || true
  echo "Done. The ALOSDATA partition is on $DEV. Unplug it."; exit 0
fi
# 3. Unmount, then write to the raw device (rdisk is much faster than disk).
unmount_all || die "cannot unmount $DEV. Close Finder windows or apps using the stick and retry."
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
echo "Copying the language core onto the stick (a few minutes)..."
cp -X "$B1" "$B2" "$MNT/model/"
sync
[ "$(sz "$MNT/model/brain-00001-of-00002.gguf")" = 3993201376 ] && [ "$(sz "$MNT/model/brain-00002-of-00002.gguf")" = 689872288 ] \
  || die "language core copy on the stick has the wrong size. Rerun."
if [ "$MEM" = present ] && [ "$MEMACT" = keep ]; then restore_mem; DATA_NOTE="It keeps Alice's existing memory."; else make_data; DATA_NOTE="It has a data partition."; fi
diskutil eject "$DEV" >/dev/null 2>&1 || diskutil unmountDisk "$DEV" || true
echo "Done. $DEV is a bootable AL-OS stick. $DATA_NOTE It has been ejected. Unplug it. Boot the i7 box from it and pick 'AL-OS (screen)'."
