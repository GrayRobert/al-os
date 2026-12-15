#!/usr/bin/env python3
"""Optional diagnostic. Read a separate staged fixture with the terminal select/os.read path."""
import os
import select
import subprocess
import sys
import time
from pathlib import Path

root = Path(sys.argv[1])
now = time.monotonic
started = now()
deadline = started + 22
seen_ready = seen_save = False
last_stdout = "no complete line"

# Inherit the external watchdog's isolated group. Do not start a new session here.
proc = subprocess.Popen(
    ["/bin/sh", str(root / "alice")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
    env={"HOME": os.environ["HOME"], "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "AL_UI": "1",
         "AL_TEST_RAMGB": "16", "AL_NOWARM": "1", "AL_AUTOSLEEP": "0", "AL_WINDOW_FIXTURE_TRACE": "1"},
)
streams = {proc.stdout.fileno(): ["stdout", b""], proc.stderr.fileno(): ["stderr", b""]}
while streams and now() < deadline:
    readable, _, _ = select.select(list(streams), [], [], 0.1)
    for fd in readable:
        source, partial = streams[fd]
        data = os.read(fd, 65536)
        if not data:
            if partial:
                print(f"direct {source} partial at EOF: {partial[:220]!r}", flush=True)
            del streams[fd]
            continue
        parts = (partial + data).split(b"\n")
        streams[fd][1] = parts.pop()
        for line in parts:
            text = line.decode("utf-8", errors="replace")
            print(f"direct {source} +{now()-started:.2f}s: {text}", flush=True)
            if source != "stdout":
                continue
            if text.strip():
                last_stdout = text[:220]
            if line.startswith(b"AL:READY:") and not seen_ready:
                seen_ready = True
                proc.stdin.write(b"!kill\n")
                proc.stdin.flush()
                deadline = now() + 28
            if line == b"  [alice*] I saved my skills to the stick.":
                seen_save = True
if streams:
    print(f"direct launcher: timeout (READY={seen_ready}, save={seen_save}, last stdout={last_stdout!r})", flush=True)
    # Names only, no command-line arguments, and only this fixture's watchdog group.
    try:
        ps = subprocess.run(["/bin/ps", "-axo", "pid=,ppid=,pgid=,comm="], capture_output=True,
                            text=True, timeout=2, check=True)
        for line in ps.stdout.splitlines():
            fields = line.split(maxsplit=3)
            if len(fields) == 4 and fields[2] == str(os.getpgrp()):
                print("direct process:", line.strip(), flush=True)
    except (OSError, subprocess.SubprocessError):
        print("direct launcher: process snapshot unavailable", flush=True)
    # The external watchdog reaps the direct driver and kills its whole isolated group on failure.
    sys.exit(1)
try:
    rc = proc.wait(timeout=2)
except subprocess.TimeoutExpired:
    raise SystemExit("direct launcher: stdout/stderr closed but wrapper did not exit")
if rc or not (seen_ready and seen_save):
    raise SystemExit(f"direct launcher: incomplete at EOF (READY={seen_ready}, save={seen_save}, exit={rc})")
print("direct launcher: READY, save and EOF control passed", flush=True)
