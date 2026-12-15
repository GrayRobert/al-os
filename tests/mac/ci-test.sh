#!/bin/sh
# Runs on a Mac (the macOS CI runner). Builds a fake stick from the Mac pack, swaps the language core for the scripted stand-in,
# and plays the terminal-mode acceptance scenario through the real launcher (checksums, scratch folder, sandbox, loop).
# Needs: build/mem/*, build/mac/* (real arm64 builds), python3. Usage: sh tests/mac/ci-test.sh
set -eu
cd "$(dirname "$0")/../.."; REPO=$(pwd)
STICK=$(mktemp -d /tmp/fakestick.XXXXXX); P=$STICK/ALOSDATA
echo "== pack"; sh mac/pack.sh "$P" --version v0.0-ci
echo "== real arm64 programs"
file "$P"/mac/bin/* | cut -c1-120
"$P/mac/bin/almem" --help >/dev/null 2>&1 || "$P/mac/bin/almem" stats >/dev/null 2>&1 || true
echo "hello world" | ALOS_EMBED_BIN="$P/mac/bin/llama-embedding" ALOS_EMBED_MODEL="$P/mac/embed.gguf" sh "$P/mac/alos-embed" | head -n 1 | awk '{print "embedding floats: " NF; if (NF != 384) exit 1}'   # alos-embed ends with one blank line by design
echo "== shims"
PATH="$P/mac/shim:$PATH"; export PATH
timeout 1 sleep 3 && { echo "timeout shim did not stop sleep"; exit 1; } || [ $? = 124 ] || { echo "wrong exit code"; exit 1; }
[ "$(nproc)" -ge 1 ]; echo abc | sha256sum | cut -c1-8; printf 'a\nb\n' | tac | head -n 1
echo "== sandbox profile"
W=$(mktemp -d /tmp/sbw.XXXXXX); W=$(cd "$W" && pwd -P); mkdir -p "$W/tmp/skill"; cd "$W/tmp/skill";   # /tmp is a symlink to /private/tmp: the profile needs the real path, and the shell must not start in a folder it cannot read
 sed "s#@WORK@#$W#g" "$REPO/mac/sandbox.sb.in" > "$W/sb.sb"
echo 'ls $HOME 2>&1 | head -n 1' > "$W/t1.sh"; sandbox-exec -f "$W/sb.sb" /bin/sh "$W/t1.sh" | tee "$W/o1"; grep -qi "not permitted" "$W/o1"
echo 'echo x > '"$W"'/tmp/skill/ok && echo wrote' > "$W/t2.sh"; [ "$(sandbox-exec -f "$W/sb.sb" /bin/sh "$W/t2.sh")" = wrote ]
echo 'echo x > '"$W"'/nope 2>&1; echo rc=$?' > "$W/t3.sh"; sandbox-exec -f "$W/sb.sb" /bin/sh "$W/t3.sh" | tee "$W/o3"; grep -q "rc=1" "$W/o3"
echo 'curl -s -m 5 https://example.com >/dev/null 2>&1; echo rc=$?' > "$W/t4.sh"; sandbox-exec -f "$W/sb.sb" /bin/sh "$W/t4.sh" | tee "$W/o4"; ! grep -q "rc=0" "$W/o4"
cd "$REPO"
echo "== launcher with the stand-in core"
cp tests/gate/stub_llama_acceptance.sh "$P/mac/bin/llama-completion"; chmod +x "$P/mac/bin/llama-completion"
echo dummy > "$P/mac/model/brain-00001-of-00002.gguf"
( cd "$P/mac" && { shasum -a 256 ../alice ../Alice.command; find bin shim init alos-embed alos-extract embed.gguf sandbox.sb.in cores version -type f | sort | while read -r f; do shasum -a 256 "$f"; done; } > SHA256SUMS )
rm -f /tmp/stub-n /tmp/stub-n2
AL_TEST_RAMGB=16 STUB_HW='sysctl -n machdep.cpu.brand_string' STUB_HWEXP=Apple AL_IDLE_QUICK=3 AL_IDLE_DEEP=8 AL_SLEEP_EVERY=3 AL_FAKE_NET=1 \
  python3 tests/boot/qemu_boot.py --cmd "exec sh $P/alice" acceptance-mac
echo "== a clean exit and a killed run both leave nothing"
# the scenario above ends by killing the launcher (no chance to clean up): the next start removes that leftover, then a clean !kill removes its own
# A SIGKILL must have left scratch behind. Otherwise this would only test a clean exit.
ls -d /tmp/alice.?????? >/dev/null
AL_IDLE_QUICK=3 AL_IDLE_DEEP=8 AL_SLEEP_EVERY=3 AL_FAKE_NET=1 AL_TEST_RAMGB=16 \
  python3 - "$P/alice" <<'PYTEST'
import os, signal, subprocess, sys

# Bound both the launcher exit and EOF, so a child that holds the output open fails the test.
p = subprocess.Popen(["sh", sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                     stderr=subprocess.STDOUT, start_new_session=True)
try:
    output, _ = p.communicate(b"!kill\n", timeout=120)
    print("\n".join(output.decode(errors="replace").splitlines()[-10:]))
    if p.returncode or b"You used my kill switch" not in output:
        sys.exit(f"!kill did not exit cleanly (launcher status: {p.returncode})")
    try:
        os.killpg(p.pid, 0)
    except ProcessLookupError:
        pass
    else:
        sys.exit("a process remained in the launcher group after !kill")
except subprocess.TimeoutExpired as e:
    print("\n".join((e.output or b"").decode(errors="replace").splitlines()[-30:]))
    sys.exit(f"!kill did not close the console within 120s (launcher status: {p.poll()})")
finally:
    try:
        os.killpg(p.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    p.wait(timeout=5)
PYTEST
echo "== nothing left on the Mac"
ls -d /tmp/alice.* 2>/dev/null && { echo "scratch folder was not removed"; exit 1; } || echo "scratch folder gone"
ls "$P"; ls "$P/mem" "$P/al" 2>/dev/null | head
python3 tests/mac/session-regression.py "$P"
echo "== window-mode protocol (AL_UI)"
python3 tests/mac/ui-protocol-test.py "$P"
echo "== tamper check: a changed file must stop the launcher"
echo "# changed" >> "$P/mac/init"; sh "$P/alice" 2>&1 | head -n 3 | grep -qi "do not match" && echo "tamper refused"
