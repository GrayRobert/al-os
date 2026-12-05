#!/usr/bin/env python3
"""Tiny newc-cpio writer (no cpio tool needed).
  mkcpio.py DIR OUT          pack a directory tree
  mkcpio.py --file SRC DEST OUT   pack one file at path DEST (e.g. /model.gguf)"""
import os, sys, stat
ino = [1]
def hdr(name, mode, size, nlink=1):
    ino[0] += 1
    nb = name.encode() + b"\0"
    h = "070701" + "".join("%08X" % v for v in (ino[0], mode, 0, 0, nlink, 0, size, 0, 0, 0, 0, len(nb), 0))
    b = h.encode() + nb
    return b + b"\0" * (-len(b) % 4)
def pad(n): return b"\0" * (-n % 4)
def emit_file(out, name, path):
    st = os.stat(path); size = st.st_size
    out.write(hdr(name, stat.S_IFREG | (st.st_mode & 0o777), size))
    with open(path, "rb") as f:
        while True:
            c = f.read(1 << 20)
            if not c: break
            out.write(c)
    out.write(pad(size))
def main():
    a = sys.argv[1:]
    if a[0] == "--file":
        src, dest, outp = a[1:4]
        with open(outp, "wb") as out:
            emit_file(out, dest.lstrip("/"), src)
            out.write(hdr("TRAILER!!!", 0, 0))
        return
    root, outp = a
    with open(outp, "wb") as out:
        for d, dirs, files in os.walk(root):
            dirs.sort()
            for dn in list(dirs):
                p = os.path.join(d, dn)
                if os.path.islink(p):
                    dirs.remove(dn); files.append(dn)
            rel = os.path.relpath(d, root)
            if rel != ".":
                out.write(hdr(rel, stat.S_IFDIR | 0o755, 0))
            for fn in sorted(files):
                p = os.path.join(d, fn); name = os.path.relpath(p, root)
                if os.path.islink(p):
                    t = os.readlink(p).encode()
                    out.write(hdr(name, stat.S_IFLNK | 0o777, len(t))); out.write(t); out.write(pad(len(t)))
                else:
                    emit_file(out, name, p)
        out.write(hdr("TRAILER!!!", 0, 0))
main()
