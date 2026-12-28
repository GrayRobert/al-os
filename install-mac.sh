#!/bin/sh
# Adds AL-OS terminal mode to a stick FROM A MAC: copies the Mac pack (about 100 MB: programs, launcher, rules checks) onto the stick's
# ALOSDATA partition. It never touches Alice's memory (mem/), skills (al/) or vault. The language core is already on the stick: the
# launcher reads it from the boot partition, so nothing big is copied.
# Usage:  ./install-mac.sh [--pack alice-mac.tar.gz] [/Volumes/ALOSDATA]
# Without --pack it downloads the pack that MAC-SHA256 pins (<sha256>  <release tag>) and checks it.
cd "$(dirname "$0")"
die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(uname)" = Darwin ] || die "run this on a Mac."
PACK=""; VOL=""
while [ $# -gt 0 ]; do case "$1" in --pack) PACK=$2; shift 2;; -*) die "unknown option $1";; *) VOL=$1; shift;; esac; done
VOL=${VOL:-/Volumes/ALOSDATA}
[ -d "$VOL" ] || die "$VOL is not mounted. Plug the AL-OS stick in (its data partition is called ALOSDATA)."
hashof() { shasum -a 256 "$1" | cut -d' ' -f1; }
if [ -z "$PACK" ]; then
  EXPECT=$(cut -d' ' -f1 MAC-SHA256 2>/dev/null); TAG=$(awk '{print $2}' MAC-SHA256 2>/dev/null)
  [ -n "$EXPECT" ] && [ -n "$TAG" ] || die "no Mac pack is pinned in MAC-SHA256 yet (it is added when terminal mode is released). Use --pack FILE to install a pack you built."
  PACK=alice-mac.tar.gz
  if [ ! -s "$PACK" ] || [ "$(hashof "$PACK")" != "$EXPECT" ]; then
    echo "Downloading the Mac pack ($TAG)..."
    curl -L --fail -o "$PACK.part" "https://github.com/GrayRobert/al-os/releases/download/$TAG/alice-mac.tar.gz" && mv "$PACK.part" "$PACK" || { rm -f "$PACK.part"; die "download failed"; }
  fi
  [ "$(hashof "$PACK")" = "$EXPECT" ] || { rm -f "$PACK"; die "the pack does not match MAC-SHA256; removed it."; }
  echo "Mac pack $TAG checked."
fi
TMP=$(mktemp -d /tmp/alos-mac.XXXXXX); trap 'rm -rf "$TMP"' EXIT
tar -xzf "$PACK" -C "$TMP" || die "cannot unpack $PACK"
[ -f "$TMP/alice" ] && [ -d "$TMP/mac/bin" ] || die "that does not look like an AL-OS Mac pack."
rm -rf "$VOL/mac.new"; mkdir -p "$VOL/mac.new" && cp -R "$TMP/mac/." "$VOL/mac.new/" || die "could not copy to $VOL (full?). Nothing was changed."
mkdir -p "$VOL/mac.new/model"; [ -d "$VOL/mac/model" ] && cp -R "$VOL/mac/model/." "$VOL/mac.new/model/" 2>/dev/null
rm -rf "$VOL/mac.old"; [ -d "$VOL/mac" ] && mv "$VOL/mac" "$VOL/mac.old"
mv "$VOL/mac.new" "$VOL/mac" && cp "$TMP/alice" "$TMP/Alice.command" "$VOL/" && chmod +x "$VOL/alice" "$VOL/Alice.command"
# A window pack installs the lock-holding launcher as alice and keeps the real launcher beside it.
if [ -f "$TMP/alice-engine" ]; then
  cp "$TMP/alice-engine" "$VOL/" && chmod +x "$VOL/alice-engine" || die "could not copy alice-engine to $VOL"
else
  rm -f "$VOL/alice-engine"
fi
rm -rf "$VOL/mac.old"; sync
( cd "$VOL/mac" && shasum -a 256 -c SHA256SUMS >/dev/null 2>&1 ) && echo "Copied and checked." || die "copied, but the checksums on the stick do not match. Run it again."
if [ -d "$VOL/mac/Alice.app" ]; then
  echo "Done. AL-OS is on $VOL. Plug this stick into an Apple Silicon Mac, open the stick and double-click"
  echo "  Alice.app   (in the stick's mac folder), or run:  $VOL/alice"
else
  echo "Done. Terminal mode is on $VOL. Plug this stick into an Apple Silicon Mac and run:  $VOL/alice"
fi
echo "(the language core is read from the stick's boot partition; Alice's memory and skills stay as they were.)"
