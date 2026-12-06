#!/bin/sh
# Builds alvault (the secrets vault) as a static program from PINNED Monocypher 4.0.2 (public domain / BSD-2). Normally called by build.sh.
# Needs: curl gcc tar sha256sum. Output: build/vault/alvault
set -eu
cd "$(dirname "$0")"
die() { echo "build-vault.sh: $*" >&2; exit 1; }
MC=monocypher-4.0.2.tar.gz
MC_URL=https://monocypher.org/download/$MC
MC_SHA=38d07179738c0c90677dba3ceb7a7b8496bcfea758ba1a53e803fed30ae0879c   # first fetched 2026-12-06; compare with monocypher.org before trusting
DL=build/dl; V=build/vault; mkdir -p "$DL" "$V"
if ! { [ -f "$DL/$MC" ] && [ "$(sha256sum "$DL/$MC" | cut -d' ' -f1)" = "$MC_SHA" ]; }; then
  echo "downloading $MC ..."; curl -sSL --fail -o "$DL/$MC.part" "$MC_URL" || die "download failed: $MC_URL"; mv "$DL/$MC.part" "$DL/$MC"
  [ "$(sha256sum "$DL/$MC" | cut -d' ' -f1)" = "$MC_SHA" ] || die "checksum mismatch for $MC. Refusing to use it."
fi
rm -rf "$V/src"; mkdir -p "$V/src"; tar -xzf "$DL/$MC" -C "$V/src" --strip-components=1
gcc -O2 -Wall -I"$V/src/src" src/vault/alvault.c "$V/src/src/monocypher.c" -static -o "$V/alvault"
strip "$V/alvault"
echo "vault built: alvault $(wc -c < "$V/alvault") bytes"
