#!/usr/bin/env python3
"""Stream synthetic checkpoints and bound the native command outside its event loop."""
import os
import selectors
import signal
import subprocess
import sys
import time


DEADLINE_SECONDS = int(os.environ.get("AL_FIXTURE_DEADLINE", "65"))


def run(log):
    command = sys.argv[2:]
    if not command:
        return 2
    print(f"watchdog: launching {os.path.basename(command[0])} (deadline {DEADLINE_SECONDS}s)", flush=True)
    child = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, start_new_session=True)
    deadline = time.monotonic() + DEADLINE_SECONDS
    eof = False
    try:
        with selectors.DefaultSelector() as selector:
            selector.register(child.stdout, selectors.EVENT_READ)
            while time.monotonic() < deadline:
                status = child.poll()
                if eof and status is not None:
                    try:
                        os.killpg(child.pid, 0)
                    except ProcessLookupError:
                        return status if status >= 0 else 128 - status
                    print("watchdog: child exited but its isolated process group is still active", flush=True)
                    return 1
                if eof:
                    time.sleep(0.05)
                    continue
                for key, _ in selector.select(timeout=0.1):
                    data = os.read(key.fd, 32768)
                    if data:
                        sys.stdout.buffer.write(data)
                        sys.stdout.buffer.flush()
                        log.write(data)
                        log.flush()
                    else:
                        eof = True
                        selector.unregister(key.fileobj)
        print(f"watchdog: deadline (exit={child.poll()}, output_eof={eof})", flush=True)
        return 124
    finally:
        try:
            os.killpg(child.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            child.wait(timeout=3)
        except subprocess.TimeoutExpired:
            print("watchdog: child did not reap after kill", flush=True)
            sys.exit(125)
        child.stdout.close()


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(2)
    with open(sys.argv[1], "wb") as log:
        sys.exit(run(log))
