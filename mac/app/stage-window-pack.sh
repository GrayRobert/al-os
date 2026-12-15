#!/bin/sh
# Stage a new app beside a copy of a generated terminal pack. Never modify the input.
# CI use only: sh mac/app/stage-window-pack.sh TERMINAL_PACK_DIR NEW_PARENT
# Creates NEW_PARENT/ALOSDATA, no installer, archive, release or USB operation.
set -eu
[ "$(uname)" = Darwin ] || { echo 'Mac staging requires macOS' >&2; exit 2; }
[ "$#" -eq 2 ] || exit 2
SOURCE=$(cd "$1" && pwd -P)
PARENT=$(cd "$2" && pwd -P)
case "$PARENT/" in "$SOURCE/"*) echo 'Destination must be outside the source pack' >&2; exit 2;; esac
DEST=$PARENT/ALOSDATA
[ ! -e "$DEST" ] && [ ! -L "$DEST" ] || { echo 'Destination already exists' >&2; exit 2; }
[ -f "$SOURCE/alice" ] && [ -f "$SOURCE/mac/SHA256SUMS" ] || exit 2
for entry in mem al vault; do
    [ ! -L "$SOURCE/$entry" ] && [ ! -e "$SOURCE/$entry" ] || { echo 'Use a generated terminal pack, not a user stick' >&2; exit 2; }
done
[ -z "$(find "$SOURCE" -type l -print -quit)" ] || { echo 'Symlinks are not a valid staging input' >&2; exit 2; }
[ ! -e "$SOURCE/mac/Alice.app" ] && [ ! -L "$SOURCE/mac/Alice.app" ] || exit 2
( cd "$SOURCE/mac" && shasum -a 256 -c SHA256SUMS )
WORK=$(mktemp -d "$PARENT/.window-stage.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
/usr/bin/ditto "$SOURCE" "$WORK/ALOSDATA"
SCRIPT=$(cd "$(dirname "$0")" && pwd -P)
sh "$SCRIPT/build-app.sh" "$WORK/ALOSDATA/mac"
( cd "$WORK/ALOSDATA" && mv alice alice-engine && cp "$SCRIPT/staged-launcher.sh" alice && chmod +x alice )
( cd "$WORK/ALOSDATA/mac" &&
  { sed '/  \..\/alice$/d' SHA256SUMS; shasum -a 256 ../alice ../alice-engine; } > SHA256SUMS.new &&
  mv SHA256SUMS.new SHA256SUMS && cp SHA256SUMS SHA256SUMS.all )
( cd "$WORK/ALOSDATA/mac" && shasum -a 256 -c SHA256SUMS &&
  codesign --verify --strict --deep Alice.app &&
  find Alice.app -type f | LC_ALL=C sort | while IFS= read -r item; do shasum -a 256 "$item"; done > Alice.app.sha256 &&
  shasum -a 256 -c Alice.app.sha256 )
"$WORK/ALOSDATA/mac/Alice.app/Contents/MacOS/Alice" --selftest
if AL_TEST_FIXTURES=1 "$WORK/ALOSDATA/mac/Alice.app/Contents/MacOS/Alice" --window-fixture unused unused; then
    echo 'Production binary accepted a fixture-only action' >&2; exit 1
else
    [ "$?" -eq 2 ] || exit 1
fi
mv "$WORK/ALOSDATA" "$DEST"
printf 'Staged and checked: %s\n' "$DEST"
