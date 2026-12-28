#!/bin/sh
# Builds the window-capable Mac pack from a generated terminal pack: same programs, plus Alice.app,
# and the lock-holding staged launcher as the entry point (alice -> alice-engine).
# The pack still carries no language core and no memory: those stay on the stick.
# Usage: sh mac/pack-window.sh TERMINAL_PACK_DIR [--version vX.Y.Z]   -> DIR.tar.gz
set -eu
[ "$(uname)" = Darwin ] || { echo 'The window pack needs a Mac to build and sign Alice.app' >&2; exit 2; }
[ "$#" -ge 1 ] || { echo 'usage: sh mac/pack-window.sh TERMINAL_PACK_DIR [--version vX.Y.Z]' >&2; exit 2; }
SRC=$(cd "$1" && pwd -P); VER=${3:-dev}
[ -f "$SRC/alice" ] && [ -f "$SRC/mac/SHA256SUMS" ] || { echo 'That is not a generated terminal pack' >&2; exit 2; }
[ -z "$(find "$SRC" -type l -print -quit)" ] || { echo 'Symlinks are not a valid pack input' >&2; exit 2; }
( cd "$SRC/mac" && shasum -a 256 -c SHA256SUMS >/dev/null )
SCRIPT=$(cd "$(dirname "$0")" && pwd -P)
WORK=$(mktemp -d "$(dirname "$SRC")/.window-pack.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
OUT=$WORK/alice-mac-window
/usr/bin/ditto "$SRC" "$OUT"
printf 'AL-OS %s\n' "$VER" > "$OUT/mac/version"
sh "$SCRIPT/app/build-app.sh" "$OUT/mac"
( cd "$OUT" && mv alice alice-engine && cp "$SCRIPT/app/staged-launcher.sh" alice && chmod +x alice alice-engine )
( cd "$OUT/mac" &&
  { sed '/  \..\/alice$/d' SHA256SUMS; shasum -a 256 ../alice ../alice-engine; } > SHA256SUMS.new &&
  mv SHA256SUMS.new SHA256SUMS && cp SHA256SUMS SHA256SUMS.all )
( cd "$OUT/mac" && shasum -a 256 -c SHA256SUMS >/dev/null &&
  codesign --verify --strict --deep Alice.app &&
  find Alice.app -type f | LC_ALL=C sort | while IFS= read -r item; do shasum -a 256 "$item"; done > Alice.app.sha256 &&
  shasum -a 256 -c Alice.app.sha256 >/dev/null )
"$OUT/mac/Alice.app/Contents/MacOS/Alice" --selftest
if AL_TEST_FIXTURES=1 "$OUT/mac/Alice.app/Contents/MacOS/Alice" --window-fixture unused unused; then
    echo 'Production binary accepted a fixture-only action' >&2; exit 1
else
    [ "$?" -eq 2 ] || exit 1
fi
TAR=$(dirname "$SRC")/alice-mac-window.tar.gz
tar -czf "$TAR" -C "$OUT" .
echo "window pack ready: $TAR ($(wc -c < "$TAR" | tr -d ' ') bytes)"
