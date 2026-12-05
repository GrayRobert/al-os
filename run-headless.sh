#!/bin/sh
# Al OS v0.4 - boot inside your terminal (ctrl-a x quits QEMU).
cd "$(dirname "$0")"
exec sh ./run.sh headless
