#!/usr/bin/env python3
"""Static check of a built AL-OS image (usb-template.img or .img.xz). No QEMU needed.
Usage: lint_image.py IMAGE [--version v0.8.1] [--sha256 HEX]
Needs: xz, 7z (p7zip-full). Exit 0 if all checks pass, 1 otherwise. Prints one line per check.
Catches: file missing from the image (v0.8.0 alvault), init loads a module the initramfs lacks or a module vfat needs is missing
(v0.7.1 "IO charset ascii not found"), version file does not match the tag (stale image), init syntax errors."""
import sys, os, re, subprocess, tempfile, hashlib, shutil

def sh(*a, **k):
    return subprocess.run(a, check=True, capture_output=True, text=True, **k).stdout

def main():
    args = sys.argv[1:]
    if not args: sys.exit(__doc__)
    img = args[0]; want_ver = None; want_sha = None
    if '--version' in args: want_ver = args[args.index('--version') + 1]
    if '--sha256' in args: want_sha = args[args.index('--sha256') + 1]
    bad = []
    def check(ok, msg):
        print(('PASS ' if ok else 'FAIL ') + msg)
        if not ok: bad.append(msg)
    tmp = tempfile.mkdtemp()
    try:
        if want_sha:
            h = hashlib.sha256(open(img, 'rb').read()).hexdigest()
            check(h == want_sha, 'sha256 of %s matches the published value' % os.path.basename(img))
        raw = img
        if img.endswith('.xz'):
            raw = os.path.join(tmp, 'img'); open(raw, 'wb').write(subprocess.run(['xz', '-dc', img], check=True, capture_output=True).stdout)
        files = {}
        for line in sh('7z', 'l', '-slt', raw).split('\n\n'):
            m = re.search(r'^Path = (.+)$', line, re.M)
            if m and 'Attributes = A' in line or (m and 'Folder = -' in line): files[m.group(1)] = 1
        lf = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'ALOS_FILES')
        need = open(lf).read().split() if os.path.exists(lf) else 'llama-completion version almem lua llama-embedding alos-embed alos-extract embed.gguf alvault'.split()
        for f in need: check('alos/' + f in files, 'boot partition has alos/' + f)
        for f in ['boot/vmlinuz-lts', 'boot/initramfs-lts.xz']: check(f in files, 'boot partition has ' + f)
        check(any(f.startswith('loader/entries/') for f in files) or 'boot/syslinux/syslinux.cfg' in files, 'a bootloader config is present (BIOS or UEFI)')
        out = os.path.join(tmp, 'p'); os.makedirs(out)
        sh('7z', 'x', '-y', '-o' + out, raw, 'alos/version', 'boot/initramfs-lts.xz')
        ver = open(os.path.join(out, 'alos/version')).read().split('\n')[0].strip()
        if want_ver: check(ver == 'AL-OS ' + want_ver, 'version file says "%s" (wanted AL-OS %s)' % (ver, want_ver))
        else: print('INFO version file: ' + ver)
        ird = os.path.join(tmp, 'ird')
        open(ird, 'wb').write(subprocess.run(['xz', '-dc', os.path.join(out, 'boot/initramfs-lts.xz')], check=True, capture_output=True).stdout)
        x = os.path.join(tmp, 'x'); os.makedirs(x)
        # 7z exits 2 on non-fatal cpio problems (device nodes or symlinks it cannot create as non-root): tolerate it, show stderr, then check the files we need are there
        rr = subprocess.run(['7z', 'x', '-y', '-o' + x, ird], capture_output=True, text=True)
        if rr.returncode != 0: print('INFO 7z exit %d unpacking the initramfs; stderr: %s' % (rr.returncode, (rr.stderr or rr.stdout)[-600:]))
        check(os.path.exists(os.path.join(x, 'init')), 'initramfs unpacked and has init')
        check(os.path.isdir(os.path.join(x, 'lib/modules')), 'initramfs has lib/modules')
        init = open(os.path.join(x, 'init')).read()
        r = subprocess.run(['sh', '-n', os.path.join(x, 'init')], capture_output=True, text=True)
        check(r.returncode == 0, 'init has no shell syntax errors ' + r.stderr[:100])
        # module list: the "for m in ... ; do" loop that runs insmod
        m = re.search(r'for m in ([^;]+?);\s*do\s*\n?[^\n]*insmod', init, re.S)
        mods = m.group(1).replace('\\\n', ' ').split() if m else []
        check(len(mods) > 0, 'found the module list in init (%d modules)' % len(mods))
        have = set()
        for root, _, fs in os.walk(os.path.join(x, 'lib/modules')):
            for f in fs:
                if f.endswith('.ko'): have.add(f[:-3])
        for mod in mods: check(mod in have, 'module %s is in the initramfs' % mod) if mod not in have else None
        check(all(mod in have for mod in mods), 'every module init loads exists in the initramfs')
        # vfat needs the default code page and I/O charset (kernel default iocharset=ascii, codepage 437) or mount fails
        if 'vfat' in mods:
            for need_mod in ('nls_ascii', 'nls_cp437'):
                check(need_mod in mods and need_mod in have, '%s is loaded before vfat mounts (kernel defaults: iocharset=ascii, codepage 437)' % need_mod)
            for cs in re.findall(r'iocharset=(\w+)', init):
                nm = 'nls_' + cs.replace('-', '_').replace('utf8', 'utf8')
                check(nm in have or ('nls_' + cs) in have, 'iocharset=%s has module nls_%s' % (cs, cs))
        # modules should come after the ones they depend on: the build already checks this; here only that the order puts vfat after fat and nls
        if all(k in mods for k in ('fat', 'vfat')): check(mods.index('fat') < mods.index('vfat'), 'fat loads before vfat')
        for b in ('wpa_supplicant', 'openssl', 'ip', 'udhcpc', 'ntpd', 'stty'):
            if 'net_setup' in init: check(any(os.path.exists(os.path.join(x, d, b)) for d in ('bin', 'sbin', 'usr/bin', 'usr/sbin')), 'network tool %s is in the initramfs' % b)
        if 'net_setup' in init:
            fw = [f for f in os.listdir(os.path.join(x, 'lib/firmware'))] if os.path.isdir(os.path.join(x, 'lib/firmware')) else []
            check(any('7265' in f for f in fw), 'Intel 7265 firmware is in the initramfs')
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print('\n%d check(s) failed' % len(bad) if bad else '\nall checks passed')
    sys.exit(1 if bad else 0)
main()
