#!/usr/bin/env python3
"""Mechanics tests for alvault (the secrets vault). Run: ALVAULT=build/vault/alvault python3 tests/vault/test_alvault.py"""
import os, subprocess, tempfile, sys
V = os.environ.get("ALVAULT", "build/vault/alvault")
d = tempfile.mkdtemp(); F = d + "/v.bin"; fails = 0
def run(args, inp):
    p = subprocess.run([V] + args, input=inp.encode(), capture_output=True); return p.returncode, p.stdout.decode(), p.stderr.decode()
def check(name, ok):
    global fails
    print(("PASS " if ok else "FAIL ") + name); fails += 0 if ok else 1
rc, _, _ = run(["init", F], "m1\n"); check("init creates a vault", rc == 0)
check("init never overwrites", run(["init", F], "m1\n")[0] == 6)
check("set stores a value", run(["set", F, "wifi.pass"], "m1\ncorrect horse battery\n")[0] == 0)
check("set stores a second value", run(["set", F, "wifi.ssid"], "m1\nMy Net")[0] == 0)
rc, out, _ = run(["get", F, "wifi.pass"], "m1\n"); check("get returns the value exactly", rc == 0 and out == "correct horse battery")
rc, out, _ = run(["get", F, "wifi.ssid"], "m1\n"); check("value without trailing newline is kept", out == "My Net")
check("wrong master password is refused (exit 3)", run(["get", F, "wifi.pass"], "nope\n")[0] == 3)
check("unknown name is exit 4", run(["get", F, "zzz"], "m1\n")[0] == 4)
rc, out, _ = run(["list", F], "m1\n"); check("list shows names only", out.split() == ["wifi.pass", "wifi.ssid"] and "horse" not in out)
raw = open(F, "rb").read()
check("no plaintext secret in the file", b"horse" not in raw and b"My Net" not in raw and b"wifi" not in raw)
check("same value saved twice gives a different file (fresh nonce)", (run(["set", F, "wifi.ssid"], "m1\nMy Net"), open(F, "rb").read() != raw)[1])
bad = bytearray(open(F, "rb").read()); bad[70] ^= 1; open(d + "/t.bin", "wb").write(bad)
check("a flipped bit is detected", run(["get", d + "/t.bin", "wifi.ssid"], "m1\n")[0] == 3)
hdr = bytearray(open(F, "rb").read()); hdr[9] ^= 1; open(d + "/h.bin", "wb").write(hdr)
check("a changed header is detected (it is authenticated)", run(["get", d + "/h.bin", "wifi.ssid"], "m1\n")[0] == 3)
check("bad names are refused", run(["set", F, "Bad Name"], "m1\nx")[0] == 2)
check("empty master password is refused", run(["get", F, "wifi.pass"], "\n")[0] == 2)
check("passwd changes the master", run(["passwd", F], "m1\nm2\n")[0] == 0 and run(["get", F, "wifi.ssid"], "m2\n")[1] == "My Net" and run(["get", F, "wifi.ssid"], "m1\n")[0] == 3)
check("del removes a secret", run(["del", F, "wifi.ssid"], "m2\n")[0] == 0 and run(["get", F, "wifi.ssid"], "m2\n")[0] == 4 and run(["get", F, "wifi.pass"], "m2\n")[1] == "correct horse battery")
check("no leftover temp file", not os.path.exists(F + ".new"))
check("a non-vault file is refused", (open(d + "/x", "wb").write(b"hello world" * 20), run(["get", d + "/x", "a"], "m\n")[0] == 3)[1])
print("%d failed" % fails); sys.exit(1 if fails else 0)
