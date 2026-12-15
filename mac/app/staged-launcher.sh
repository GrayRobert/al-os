#!/bin/sh
# Only used inside a newly generated staging tree. Alice.command and Alice.app enter here.
set -eu
ROOT=$(cd "$(dirname "$0")" && pwd -P)
ENGINE="$ROOT/alice-engine"
[ -f "$ENGINE" ] && [ ! -L "$ENGINE" ] || exit 2
if [ "${1:-}" = --verify ]; then AL_WINDOW_STAGE=1 exec /bin/sh "$ENGINE" "$@"; fi
LOCK="$ROOT/ALOS-window-session.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
    echo 'AL-OS: this data volume already has a session or an interrupted session lock.' >&2
    exit 73
fi
# On interruption keep the lock. Never use another host's PID or dotfiles to reclaim a lock.
trap 'exit 130' INT TERM HUP
rc=0
AL_WINDOW_STAGE=1 /bin/sh "$ENGINE" "$@" || rc=$?
rmdir "$LOCK" || exit 1
exit "$rc"
