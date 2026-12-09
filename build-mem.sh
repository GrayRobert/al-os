#!/bin/sh
# Builds the v0.7 memory pieces from PINNED sources: static almem (SQLite amalgamation compiled in), static Lua 5.4,
# and fetches the pinned bge-small embedder model. Normally called by build.sh. Needs: curl gcc make python3 tar sha256sum.
# Output: build/mem/almem  build/mem/lua  build/mem/embed.gguf
set -eu
cd "$(dirname "$0")"
die() { echo "build-mem.sh: $*" >&2; exit 1; }
SQLITE_ZIP=sqlite-amalgamation-3540100.zip
SQLITE_URL=https://www.sqlite.org/2026/$SQLITE_ZIP
SQLITE_SHA=0a9c8e34352dad46006aa82836d5383bff9dc6bc9ce5a60553c05aa30e6ad1f9
LUA_TGZ=lua-5.4.9.tar.gz
LUA_URL=https://www.lua.org/ftp/$LUA_TGZ
LUA_SHA=2335b6c582a52654f94612bf10d2f4672805d05329aa6568b1d8cd9e5c6fb8e6
EMB=embed.gguf   # bge-small-en-v1.5 Q8_0, from a repo commit pinned by hash
EMB_URL=https://huggingface.co/ChristianAzinn/bge-small-en-v1.5-gguf/resolve/7ff89debbd66b77c92ca3346c812cecf229b7e88/bge-small-en-v1.5.Q8_0.gguf
EMB_SHA=ec38e8da142596baa913124ae50550de284b6916bf59577ef2f0cb9660c2f514
DL=build/dl; M=${MEM_OUT:-build/mem}; mkdir -p "$DL" "$M"
# macOS cannot link static programs and has shasum instead of sha256sum; Linux keeps the fully static build
STATIC=-static; MAKET=posix; LINKF=-static; SHA="sha256sum"
if [ "$(uname)" = Darwin ]; then STATIC=""; MAKET=macosx; LINKF=""; SHA="shasum -a 256"; fi
fetch() { # file url sha256
  if [ -f "$DL/$1" ] && [ "$($SHA "$DL/$1" | cut -d' ' -f1)" = "$3" ]; then return; fi
  echo "downloading $1 ..."
  curl -sSL --fail -o "$DL/$1.part" "$2" || die "download failed: $2"
  mv "$DL/$1.part" "$DL/$1"
  [ "$($SHA "$DL/$1" | cut -d' ' -f1)" = "$3" ] || die "checksum mismatch for $1. Refusing to use it."
}
fetch "$SQLITE_ZIP" "$SQLITE_URL" "$SQLITE_SHA"
fetch "$LUA_TGZ" "$LUA_URL" "$LUA_SHA"
fetch "$EMB" "$EMB_URL" "$EMB_SHA"
cp "$DL/$EMB" "$M/embed.gguf"
python3 -c "
import zipfile,sys
z=zipfile.ZipFile('$DL/$SQLITE_ZIP')
for n in z.namelist():
    b=n.split('/')[-1]
    if b in ('sqlite3.c','sqlite3.h'): open('$M/'+b,'wb').write(z.read(n))
"
[ -f "$M/sqlite3.c" ] || die "sqlite3.c not found in the amalgamation zip"
SQF="-DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_MATH_FUNCTIONS -DSQLITE_THREADSAFE=0 -DSQLITE_OMIT_LOAD_EXTENSION -DSQLITE_DEFAULT_MEMSTATUS=0"
gcc -O2 -w $SQF -c "$M/sqlite3.c" -o "$M/sqlite3.o"
gcc -O2 -w -I"$M" -c src/mem/almem.c -o "$M/almem.o"
gcc $STATIC "$M/almem.o" "$M/sqlite3.o" -lm -o "$M/almem"
strip "$M/almem"
# Lua: `make posix` (no dlopen, so it links static cleanly)
rm -rf "$M/lua-src"; mkdir -p "$M/lua-src"; tar -xzf "$DL/$LUA_TGZ" -C "$M/lua-src" --strip-components=1
( cd "$M/lua-src" && make -s $MAKET MYLDFLAGS="$LINKF" >/dev/null 2>&1 ) || die "lua build failed"
cp "$M/lua-src/src/lua" "$M/lua"; strip "$M/lua"
echo "memory built: almem $(wc -c < "$M/almem") bytes, lua $(wc -c < "$M/lua") bytes, embedder model $(wc -c < "$M/embed.gguf") bytes"
