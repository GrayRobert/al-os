#!/bin/bash
# Regression: skills restored from the root-only FAT ALOSDATA (fmask 0077) must be readable by her safe workspace user.
# Simulates a second boot on a data disk that already holds saved state, with 0600/0700 modes.
# Usage: bash tests/gate/restore_perms.sh   (env: INIT, BOOTMEDIA, MODEL, LLAMA, LUABIN as for the other host tests)
set -u
T=$(mktemp -d); INIT=${INIT:-$(dirname "$0")/../../src/init}
mkdir -p $T/data/al/gens/0/skills; echo rev > $T/data/al/gens/0/index; echo rev > $T/data/al/gens/0/skills/reverse.sh
echo 0 > $T/data/al/current; echo 1 > $T/data/al/nextgen; echo 0 > $T/data/al/stack; : > $T/data/al/ledger
chmod -R go-rwx $T/data/al
export AL_DEV=1 AL_DIR=$T/al WALL_DIR=$T/wall AL_DATA=$T/data AL_RAM=$T/ram AL_RAM_MARGIN_KB=100000 AL_IDLE_QUICK=3 AL_IDLE_DEEP=8 AL_FAKE_NET=1
export BOOTMEDIA=${BOOTMEDIA:?} MODEL=${MODEL:?} LLAMA=${LLAMA:?} LUABIN=${LUABIN:-}
printf '!quit\n' | timeout 60 bash $INIT >$T/out 2>&1
D=$T/al/gens/0/skills/reverse.sh
if [ -f "$D" ] && [ -n "$(find $D $T/al/gens/0/skills -perm -o+r -print 2>/dev/null | head -1)" ] && [ "$(stat -c %a $T/al/gens/0/skills)" -ge 705 ] 2>/dev/null; then echo "PASS: restored skills are world-readable"; rm -rf $T; exit 0; fi
echo "FAIL: restored skill not readable by others (mode $(stat -c %a $D 2>/dev/null), dir $(stat -c %a $T/al/gens/0/skills 2>/dev/null))"; tail -5 $T/out; exit 1
