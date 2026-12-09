#!/bin/sh
# runs inside the container: build almem and Lua from the pinned sources, then start the loop with the adapter as her core
set -eu
apt-get update -qq >/dev/null && apt-get install -y -qq --no-install-recommends gcc make libc6-dev curl ca-certificates unzip python3 procps util-linux >/dev/null
rm -rf /build && mkdir -p /build && cp -r /al-os/. /build/ && cd /build
# the pinned bge embedder (~35 MB) is skipped for the spike: she uses the built-in hash embedder, so recall is a bit weaker than on the stick
sed -i 's|^fetch "\$EMB".*|:|; s|^cp "\$DL/\$EMB".*|:|' build-mem.sh
sh build-mem.sh >/tmp/bm.log 2>&1 || { cat /tmp/bm.log; exit 1; }
mkdir -p /bm/alos /bm/model; cp build/mem/almem build/mem/lua /bm/alos/; cp src/alos-core /bm/alos/; chmod +x /bm/alos/*
echo dev > /bm/model/spike.gguf; echo "AL-OS spike" > /bm/alos/version
export AL_DEV=1 AL_DIR=/tmp/al WALL_DIR=/tmp/wall AL_DATA=/spike-data BOOTMEDIA=/bm MODEL=/bm/model/spike.gguf LLAMA=/bm/alos/alos-core AL_RAM=/tmp/ram AL_RAM_MARGIN_KB=100000 LUABIN=/bm/alos/lua
exec bash /build/src/init
