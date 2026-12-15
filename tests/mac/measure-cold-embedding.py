#!/usr/bin/env python3
"""First real embedder invocation in the targeted job; bound by the external fixture watchdog."""
import math
import os
import subprocess
import time
from pathlib import Path

root = Path(__file__).resolve().parents[2]
env = dict(os.environ, ALOS_EMBED_BIN=str(root / "build/mac/llama-embedding"),
           ALOS_EMBED_MODEL=str(root / "build/mem/embed.gguf"), ALOS_EMBED_THREADS="4")
start = time.monotonic()
print("real embedding: starting first invocation (one synthetic probe, 4 threads)", flush=True)
proc = subprocess.run(["/bin/sh", str(root / "src/mem/alos-embed")], input="probe\n",
                      capture_output=True, text=True, env=env)
elapsed = time.monotonic() - start
try:
    rows = [line.split() for line in proc.stdout.splitlines() if line.strip()]
    valid = len(rows) == 1 and len(rows[0]) == 384 and all(math.isfinite(float(n)) for n in rows[0])
except ValueError:
    valid = False
if not valid or proc.returncode:
    raise SystemExit(f"real embedding: invalid result after {elapsed:.2f}s (wrapper exit {proc.returncode})")
print(f"real embedding: valid 384 dimensions in {elapsed:.2f}s", flush=True)
