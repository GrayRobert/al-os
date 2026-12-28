#!/usr/bin/env python3
"""Control: read the staged launcher's stdout with the same select/os.read path as terminal CI."""
import os
import selectors
import subprocess
import sys
import time
from pathlib import Path

root = Path(sys.argv[1])
launcher = root / "alice"
now = time.monotonic
started = now()
seen_ready = False
seen_save = False
buf = b""
with subprocess.Popen(
    ["/bin/sh", str(launcher)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    env={"HOME": os.environ["HOME"], "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "AL_UI": "1",
         "AL_TEST_RAMGB": "16", "AL_NOWARM": "1", "AL_AUTOSLEEP": "0", "AL_WINDOW_FIXTURE_TRACE": "1"},
) as proc:
    try:
        with selectors.DefaultSelector() as sel:
            sel.register(proc.stdout, selectors.EVENT_READ)
            deadline = started + float(os.environ.get("AL_FIXTURE_READY_TIMEOUT", "22"))
            while now() < deadline:
                for key, _ in sel.select(.1):
                    data = os.read(key.fd, 65536)
                    if not data:
                        rc = proc.wait(timeout=2)
                        if rc or not (seen_ready and seen_save):
                            raise SystemExit(f"direct launcher: incomplete at EOF (READY={seen_ready}, save={seen_save}, exit={rc})")
                        print("direct launcher: READY, save and EOF control passed", flush=True)
                        sys.exit(0)
                    buf += data
                    while b"\n" in buf:
                        line, buf = buf.split(b"\n", 1)
                        print("direct launcher:", line.decode("utf-8", errors="replace"), flush=True)
                        if line.startswith(b"AL:READY:") and not seen_ready:
                            seen_ready = True
                            print(f"direct launcher: READY reached in {now()-started:.2f}s", flush=True)
                            proc.stdin.write(b"!kill\n")
                            proc.stdin.flush()
                            deadline = now() + 28
                        if line == b"  [alice*] I saved my skills to the stick.":
                            seen_save = True
        raise SystemExit(f"direct launcher: timed out (READY={seen_ready}, save={seen_save})")
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=2)
