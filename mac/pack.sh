#!/bin/sh
# Assembles the Mac pack: the files that go onto the stick's ALOSDATA partition for terminal mode (no model, no memory).
# Usage: sh mac/pack.sh OUTDIR [--version vX.Y.Z]     Expects build/mem/{almem,lua,embed.gguf} and build/mac/{llama-completion,llama-embedding}.
# Result:  OUTDIR/alice  OUTDIR/Alice.command  OUTDIR/mac/...  and  OUTDIR.tar.gz
set -eu
cd "$(dirname "$0")/.."
OUT=$1; VER=${3:-dev}
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
rm -rf "$OUT"; mkdir -p "$OUT/mac/bin" "$OUT/mac/shim"
cp build/mac/llama-completion build/mac/llama-embedding build/mem/almem build/mem/lua "$OUT/mac/bin/"
cp mac/shim/* "$OUT/mac/shim/"; cp src/init "$OUT/mac/init"; cp src/mem/alos-embed src/mem/alos-extract "$OUT/mac/"
cp build/mem/embed.gguf "$OUT/mac/embed.gguf"; cp mac/sandbox.sb.in mac/cores "$OUT/mac/"
printf 'AL-OS %s\n' "$VER" > "$OUT/mac/version"
cp mac/alice "$OUT/alice"; printf '#!/bin/sh\nexec /bin/sh "$(dirname "$0")/alice" "$@"\n' > "$OUT/Alice.command"
chmod +x "$OUT/alice" "$OUT/Alice.command" "$OUT"/mac/bin/* "$OUT"/mac/shim/* "$OUT/mac/alos-embed" "$OUT/mac/alos-extract" "$OUT/mac/init"
[ "$(uname)" = Darwin ] && codesign --force -s - "$OUT"/mac/bin/*   # stripping a program on Apple Silicon drops its signature; sign it again
mkdir -p "$OUT/mac/model"
( cd "$OUT/mac" && { sha ../alice ../Alice.command; find bin shim init alos-embed alos-extract embed.gguf sandbox.sb.in cores version -type f | sort | while read -r f; do sha "$f"; done; } > SHA256SUMS && cp SHA256SUMS SHA256SUMS.all )
tar -czf "$OUT.tar.gz" -C "$OUT" .
echo "pack ready: $OUT.tar.gz ($(wc -c < "$OUT.tar.gz" | tr -d ' ') bytes)"
