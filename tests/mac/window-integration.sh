#!/bin/sh
# Native acceptance; use --lifecycle for no window, screen capture or image permissions.
# A supplied scratch output directory selects the original full-window visual fixture.
set -eu
[ "$(uname)" = Darwin ] || exit 2
REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
[ "$#" -eq 1 ] || exit 2
if [ "$1" = --lifecycle ]; then MODE=lifecycle; OUT=; else MODE=visual; OUT=$(cd "$1" && pwd -P); fi
T=$(mktemp -d /tmp/alos-window.XXXXXX)
trap 'rm -rf "$T"' EXIT
BASE=$T/terminal
sh "$REPO/mac/pack.sh" "$BASE" --version v0.0-window-ci
( cd "$BASE" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do shasum -a 256 "$f"; done ) > "$T/old-before"
sh "$REPO/mac/app/stage-window-pack.sh" "$BASE" "$T"
P=$T/ALOSDATA
( cd "$BASE" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do shasum -a 256 "$f"; done ) > "$T/old-after"
cmp "$T/old-before" "$T/old-after"
# The fixture binary is for CI only, replacing the production copy on this fake stick only.
sh "$REPO/mac/app/build-app.sh" "$P/mac" --fixtures
cat > "$P/mac/bin/llama-completion" <<'STUB'
#!/bin/sh
for arg do
    if [ "${prompt:-}" = next ]; then prompt=$arg; break; fi
    if [ "$arg" = -f ]; then prompt=next; fi
done
[ -f "${prompt:-}" ] && grep -Fq 'Show me the fixture reader.' "$prompt" || exit 1
printf '%s\n' 'Fixture engine reply verified.'
STUB
chmod +x "$P/mac/bin/llama-completion"
printf 'fake model canary\n' > "$P/mac/model/brain-00001-of-00002.gguf"
mkdir -p "$P/vault"
printf 'fake vault canary\n' > "$P/vault/vault.bin"
shasum -a 256 "$P/vault/vault.bin" "$P/mac/model/brain-00001-of-00002.gguf" > "$T/canaries"
( cd "$P/mac" && { shasum -a 256 ../alice ../alice-engine ../Alice.command; find bin shim init alos-embed alos-extract embed.gguf sandbox.sb.in cores version -type f | LC_ALL=C sort | while IFS= read -r f; do shasum -a 256 "$f"; done; } > SHA256SUMS )
find /tmp -maxdepth 1 -name 'alos-staged.??????' -type d | LC_ALL=C sort > "$T/scratch-before"
# Separate the held-lock negative from the newly staged positive stick.
# Copy the exact packaged entry point; no engine job should be spawned in this probe.
PROBE=$T/held-lock-probe
mkdir "$PROBE" "$PROBE/ALOS-window-session.lock"
cp "$P/alice" "$PROBE/alice"
cat > "$PROBE/alice-engine" <<'LOCKPROBE'
#!/bin/sh
: > "$(dirname "$0")/unexpected-engine-start"
exit 99
LOCKPROBE
rc=0
sh "$PROBE/alice" </dev/null > "$T/held.log" 2>&1 || rc=$?
[ "$rc" -eq 73 ] || { cat "$T/held.log"; echo "held-lock probe returned $rc, expected 73"; exit 1; }
test -d "$PROBE/ALOS-window-session.lock"
test ! -e "$PROBE/unexpected-engine-start"
echo 'held-lock probe: refused with status 73; no engine started; lock preserved'
LOCK="$P/ALOS-window-session.lock"
if [ -e "$LOCK" ] || [ -L "$LOCK" ] || [ -e "$P/mem" ] || [ -e "$P/al" ]; then
    echo 'fresh fixture volume unexpectedly already has session state'; ls -la "$P"; exit 1
fi
echo 'positive fixture: fresh staged volume, no lock, memory, or saved skills'
if [ "$MODE" = lifecycle ]; then
    set -- --window-lifecycle-fixture
else
    rm -f "$OUT/full-window-fixture.png"
    set -- --window-fixture "$OUT/full-window-fixture.png" "$REPO/tests/mac/reader-plain.html"
fi
AL_TEST_RAMGB=16 AL_NOWARM=1 AL_AUTOSLEEP=0 "$P/mac/Alice.app/Contents/MacOS/Alice" "$@" > "$T/app.log" 2>&1 || {
    cat "$T/app.log"
    ls -la "$P"
    if [ -d "$LOCK" ]; then echo 'positive fixture lock is still present'; fi
    exit 1
}
cat "$T/app.log"
grep -Fx 'fixture confirmed save, launcher reap and stdout EOF' "$T/app.log"
if [ "$MODE" = visual ]; then test -s "$OUT/full-window-fixture.png"; fi
test ! -e "$P/ALOS-window-session.lock"
test -f "$P/al/current"
test -f "$P/al/gens/0/skills/reverse.sh"
python3 - "$P/mem/mem.db" <<'PYDB'
import sqlite3, sys
from pathlib import Path
with sqlite3.connect(Path(sys.argv[1]).as_uri() + "?mode=ro", uri=True) as db:
    assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    assert db.execute("SELECT count(*) FROM node WHERE kind='episode' AND body=?",
                      ("Show me the fixture reader.",)).fetchone()[0] >= 1
PYDB
shasum -a 256 -c "$T/canaries"
find /tmp -maxdepth 1 -name 'alos-staged.??????' -type d | LC_ALL=C sort > "$T/scratch-after"
cmp "$T/scratch-before" "$T/scratch-after"
