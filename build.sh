#!/bin/sh
# Builds the AL-OS v0.7 boot image (usb-template.img.xz) from nothing but this repo and
# pinned downloads. One command: ./build.sh   (Linux, x86_64; about 15 min the first time)
#
# What it does:
#   1. downloads the pinned Alpine minirootfs, the pinned Alpine linux-lts kernel package and
#      the pinned systemd-boot EFI file, and checks each against its SHA-256 (build stops if not)
#   2. builds the static AVX2 llama.cpp binary from a pinned commit (build-llama.sh)
#   3. builds the initramfs: Alpine userland + the 25 kernel modules init loads + src/init
#   4. stages syslinux (BIOS) and systemd-boot (UEFI) boot menus
#   5. packs everything into a 5 GiB FAT32 image with mktemplate.sh, compressed to ./usb-template.img.xz
# Host tools needed (Debian/Ubuntu: apt-get install curl git cmake build-essential xz-utils
#   python3 binutils fdisk dosfstools mtools syslinux syslinux-common):
#   curl git cmake gcc g++ make strip ar tar gzip xz python3 sfdisk mkfs.vfat mcopy mmd syslinux
# Optional env: SYSLINUX_DIR (default /usr/lib/syslinux), JOBS (compile jobs).
# Not bit-for-bit reproducible (file timestamps, xz), but the same pinned inputs every time.
set -eu
cd "$(dirname "$0")"
die() { echo "build.sh: $*" >&2; exit 1; }

# ---------------- pins: change these deliberately, never silently ----------------
ALPINE_BASE=https://dl-cdn.alpinelinux.org/alpine/v3.25
ROOTFS=alpine-minirootfs-3.25.0-x86_64.tar.gz
ROOTFS_URL=$ALPINE_BASE/releases/x86_64/$ROOTFS
ROOTFS_SHA=2ca566adec81d9e0002c2a50366c3a139236bfc9b5763165fd02809613bab568
KERNEL=linux-lts-7.3.7-r1.apk
KERNEL_URL=$ALPINE_BASE/main/x86_64/$KERNEL
KERNEL_SHA=a5395186d508e4b98afd54d18c25e7d3113b380a2dcd2fb7b3183dd12b8d2c6d
SDB=systemd-boot-efi_257.13-1~deb13u1_amd64.deb
SDB_URL="https://snapshot.debian.org/archive/debian/20261204T000000Z/pool/main/s/systemd/$SDB"
SDB_SHA=390ecdcef9bbb753f51bb6d8f696bdae2f1dbedde7239c49ccb2512f137a8933
# v0.8 WiFi: Intel 7265 firmware (two files out of the linux-firmware-intel package), wpa_supplicant and its libraries, openssl (for
# checked https). All from Alpine v3.25 main, pinned by SHA-256.
FW=linux-firmware-intel-20261124-r0.apk;  FW_SHA=9c468cfebef2b9b8a905889ea9adc0cd8d48082cd05976a508cecf2fc2e9e788
WPA_APKS="wpa_supplicant-2.12.1-r0:d9960e223caa0ef5ab3f953a7d324206e359f08277713627050d15c8f54c5404 libnl3-3.12.0-r0:542557a58cd907f1a8d7ce86db0310d9c57735d69d718d721a24773e7e201522 libssl3-3.5.10-r0:6a470f7a398d115425f2e0393408f5e13e6eba2eebb11091f488e51c91e5d5da libcrypto3-3.5.10-r0:9c3030ec11ed1e93de79ed2075e2621d3f40595581df91fe75935d70b68a7b1a dbus-libs-1.16.4-r1:9eb7de5e9d1b7519ac762a85b5dc5e9284dfbde083e3e2a5345e51f0082b9792 pcsc-lite-libs-2.5.2-r0:a87e7e7db13d8327f90ede1a4607b10a843636c3e2eb9f12ac0dc97e9be2431c openssl-3.5.10-r0:40819d892e70710bf458c42c9d53acefd942c2a1dd72bd413cd9a328c0599c03"
# llama.cpp is pinned inside build-llama.sh (tag b13001, commit fb8774a7...).
# The modules init loads, in order. init insmods these by name; build.sh checks the order.
MODULES="usb-common usbcore xhci-hcd xhci-pci ehci-hcd ehci-pci scsi_common scsi_mod usb-storage uas sd_mod libata libahci ahci hwmon nvme-core nvme fat vfat nls_ascii nls_cp437 nls_iso8859-1 nls_utf8 hid hid-generic usbhid rfkill cfg80211 libarc4 mac80211 iwlwifi iwlmvm ccm ctr gcm cmac af_packet"
# ----------------------------------------------------------------------------------

[ "$(uname -s)" = Linux ] || die "build on Linux x86_64 (use the GitHub Actions workflow if you are on a Mac)"
[ "$(uname -m)" = x86_64 ] || die "this must run on x86_64 (the llama.cpp binary is built for AVX2)"
for c in curl git cmake gcc g++ make strip ar tar gzip xz python3 sfdisk mkfs.vfat mcopy mmd syslinux sha256sum; do
  command -v "$c" >/dev/null 2>&1 || die "missing tool: $c (see the list at the top of build.sh)"
done
SYSLINUX_DIR=${SYSLINUX_DIR:-/usr/lib/syslinux}
MODS_BIOS=$SYSLINUX_DIR/modules/bios; MBR=$SYSLINUX_DIR/mbr/mbr.bin
for f in menu.c32 libutil.c32 libcom32.c32 ldlinux.c32; do [ -f "$MODS_BIOS/$f" ] || die "missing $MODS_BIOS/$f (install syslinux-common, or set SYSLINUX_DIR)"; done
[ -f "$MBR" ] || die "missing $MBR (install syslinux-common, or set SYSLINUX_DIR)"
syslinux --version 2>&1 | grep -q '6\.04' || echo "warning: syslinux is not 6.04; the BIOS menu files are 6.04, a mismatch can fail to boot"

DL=build/dl; mkdir -p "$DL"
fetch() { # file url sha256
  if [ -f "$DL/$1" ] && [ "$(sha256sum "$DL/$1" | cut -d' ' -f1)" = "$3" ]; then return; fi
  echo "downloading $1 ..."
  curl -sSL --fail -o "$DL/$1.part" "$2" || die "download failed: $2 (if Alpine removed this version, see BUILDING in the README)"
  mv "$DL/$1.part" "$DL/$1"
  [ "$(sha256sum "$DL/$1" | cut -d' ' -f1)" = "$3" ] || die "checksum mismatch for $1. Refusing to use it."
}
fetch "$ROOTFS" "$ROOTFS_URL" "$ROOTFS_SHA"
fetch "$KERNEL" "$KERNEL_URL" "$KERNEL_SHA"
fetch "$SDB" "$SDB_URL" "$SDB_SHA"
fetch "$FW" "$ALPINE_BASE/main/x86_64/$FW" "$FW_SHA"
for e in $WPA_APKS; do fetch "${e%%:*}.apk" "$ALPINE_BASE/main/x86_64/${e%%:*}.apk" "${e#*:}"; done

echo "== llama.cpp =="
[ -x build/llama-completion ] && [ -x build/llama-embedding ] || sh ./build-llama.sh build/llama-completion build/llama-embedding
echo "== memory (almem, Lua, embedder model) =="
sh ./build-mem.sh
echo "== vault (alvault) =="
sh ./build-vault.sh

echo "== staging =="
rm -rf stage build/rootfs build/kernel build/sdb
mkdir -p stage/boot/syslinux stage/EFI/BOOT stage/loader/entries stage/alos stage/model build/rootfs build/kernel build/sdb

# kernel + modules from the Alpine linux-lts package (an apk is a gzipped tar)
tar -xzf "$DL/$KERNEL" -C build/kernel 2>/dev/null || true     # the leading signature block is not tar, GNU tar warns
KVER=$(ls build/kernel/lib/modules | head -1)
[ -f build/kernel/boot/vmlinuz-lts ] && [ -n "$KVER" ] || die "kernel package did not contain boot/vmlinuz-lts and modules"
cp build/kernel/boot/vmlinuz-lts stage/boot/vmlinuz-lts
# The kernel mounts FAT with its default iocharset and codepage unless told otherwise. If those NLS tables are modules,
# init must load them first, or every vfat mount fails ("IO charset ascii not found"). v0.7.0 and v0.7.1 missed nls_ascii.
KCFG=$(ls build/kernel/boot/config-* 2>/dev/null | head -1)
[ -n "$KCFG" ] || die "the kernel package has no boot/config-*; cannot check the FAT default charset"
for kv in "FAT_DEFAULT_IOCHARSET:nls_" "FAT_DEFAULT_CODEPAGE:nls_cp"; do
  OPT=${kv%%:*}; PFX=${kv#*:}
  VAL=$(sed -n "s/^CONFIG_$OPT=\"\{0,1\}\([^\"]*\)\"\{0,1\}\$/\1/p" "$KCFG")
  [ -n "$VAL" ] || die "CONFIG_$OPT is not set in $KCFG"
  NLSCFG=CONFIG_NLS_$(printf %s "$VAL" | tr 'a-z-' 'A-Z_'); [ "$OPT" = FAT_DEFAULT_CODEPAGE ] && NLSCFG=CONFIG_NLS_CODEPAGE_$VAL
  case "$(sed -n "s/^$NLSCFG=//p" "$KCFG")" in
    y) echo "FAT $OPT=$VAL is built into the kernel" ;;
    m) case " $MODULES " in *" $PFX$VAL "*) echo "FAT $OPT=$VAL: $PFX$VAL is in MODULES" ;; *) die "the kernel's FAT default ($OPT=$VAL) is the module $PFX$VAL, which is not in MODULES. vfat mounts would fail." ;; esac ;;
    *) die "kernel config has no $NLSCFG; cannot tell if the FAT default $OPT=$VAL is available" ;;
  esac
done

# initramfs: Alpine userland (busybox + musl) + modules + the genome
tar -xzf "$DL/$ROOTFS" -C build/rootfs --no-same-owner
mkdir -p build/rootfs/lib/modules build/rootfs/bootmedia
# v0.8 WiFi userland and firmware (apks are gzipped tars with a leading signature block, so tar warns; the dot files are metadata)
for e in $WPA_APKS; do tar -xzf "$DL/${e%%:*}.apk" -C build/rootfs --no-same-owner 2>/dev/null || true; done
rm -f build/rootfs/.PKGINFO build/rootfs/.post-* build/rootfs/.pre-* build/rootfs/.trigger
mkdir -p build/fw build/rootfs/lib/firmware/intel/iwlwifi
tar -xzf "$DL/$FW" -C build/fw --no-same-owner lib/firmware/intel/iwlwifi/iwlwifi-7265D-29.ucode.zst lib/firmware/intel/iwlwifi/iwlwifi-7265-17.ucode.zst 2>/dev/null || true
for f in iwlwifi-7265D-29.ucode.zst iwlwifi-7265-17.ucode.zst; do
  [ -s "build/fw/lib/firmware/intel/iwlwifi/$f" ] || die "the firmware package has no $f"
  cp "build/fw/lib/firmware/intel/iwlwifi/$f" build/rootfs/lib/firmware/intel/iwlwifi/"$f"; cp "build/fw/lib/firmware/intel/iwlwifi/$f" build/rootfs/lib/firmware/"$f"
done
for b in sbin/wpa_supplicant usr/bin/openssl; do [ -x "build/rootfs/$b" ] || die "WiFi userland is missing $b"; done
python3 - "$KVER" $MODULES <<'PYEOF'
import sys, re, gzip, os, shutil
kver, mods = sys.argv[1], sys.argv[2:]
base = "build/kernel/lib/modules/" + kver
norm = lambda n: n.replace("_", "-")
paths = {}
for root, _, files in os.walk(base):
    for f in files:
        m = re.match(r"(.+)\.ko(\.gz)?$", f)
        if m: paths[norm(m.group(1))] = os.path.join(root, f)
deps = {}
for line in open(base + "/modules.dep"):
    p, _, d = line.partition(":")
    key = lambda x: norm(re.sub(r"\.ko.*", "", x.split("/")[-1]))
    deps[key(p)] = [key(x) for x in d.split()]
builtin = {norm(re.sub(r"\.ko.*", "", l.strip().split("/")[-1])) for l in open(base + "/modules.builtin")}
done = []
for m in mods:
    n = norm(m)
    if n not in paths: sys.exit("module %s is not in this kernel package (builtin: %s)" % (m, n in builtin))
    for d in deps.get(n, []):
        if d not in [norm(x) for x in done] and d not in builtin:
            sys.exit("module %s needs %s, which init does not load before it. Update src/init and MODULES." % (m, d))
    src = paths[n]
    with open("build/rootfs/lib/modules/%s.ko" % m, "wb") as out:
        out.write(gzip.open(src, "rb").read() if src.endswith(".gz") else open(src, "rb").read())
    done.append(m)
print("modules: %d loaded in a valid dependency order" % len(done))
PYEOF
# every module src/init tries to load must be one we packed, and the other way round
python3 - $MODULES <<'PYEOF'
import sys, re
txt = open("src/init").read()
m = re.search(r"for m in (.*?); do", txt, re.S)
init_mods = m.group(1).replace("\\\n", " ").split()
if init_mods != sys.argv[1:]:
    sys.exit("MODULES in build.sh differs from the list in src/init:\n  init : %s\n  build: %s" % (init_mods, sys.argv[1:]))
print("src/init module list matches MODULES")
PYEOF
install -m 755 src/init build/rootfs/init
# the applets init needs must exist in the userland
for a in du df cp mktemp sh insmod findfs mount umount su timeout setsid sha256sum poweroff nproc clear awk sed grep ip stty ntpd udhcpc tr cut sort uniq wc head tail rev expr tac fold cat ls cp mv rm mkdir; do
  [ -e "build/rootfs/bin/$a" ] || [ -e "build/rootfs/usr/bin/$a" ] || [ -e "build/rootfs/sbin/$a" ] || [ -e "build/rootfs/usr/sbin/$a" ] \
    || die "the Alpine userland has no '$a' (init needs it)"
done
python3 mkcpio.py build/rootfs build/initramfs.cpio
xz -9e --check=crc32 -T1 -c build/initramfs.cpio > stage/boot/initramfs-lts.xz

# boot loaders
cp "$MODS_BIOS"/menu.c32 "$MODS_BIOS"/libutil.c32 "$MODS_BIOS"/libcom32.c32 "$MODS_BIOS"/ldlinux.c32 stage/boot/syslinux/
cp "$MBR" stage/mbr.bin
cat > stage/boot/syslinux/syslinux.cfg <<'CFG'
UI menu.c32
PROMPT 0
TIMEOUT 100
DEFAULT alos
MENU TITLE --- AL-OS v0.9 ---
LABEL alos
  MENU LABEL AL-OS (screen)
  LINUX /boot/vmlinuz-lts
  INITRD /boot/initramfs-lts.xz
  APPEND console=tty0
LABEL debug
  MENU LABEL AL-OS (debug: chatty boot, shows kernel messages)
  LINUX /boot/vmlinuz-lts
  INITRD /boot/initramfs-lts.xz
  APPEND console=tty0 aldebug=1 loglevel=7 ignore_loglevel
CFG
( cd build/sdb && ar x "../dl/$SDB" && tar -xf data.tar.* ./usr/lib/systemd/boot/efi/systemd-bootx64.efi )
cp build/sdb/usr/lib/systemd/boot/efi/systemd-bootx64.efi stage/EFI/BOOT/BOOTX64.EFI
printf 'timeout 10\ndefault alos.conf\n' > stage/loader/loader.conf
printf 'title AL-OS (screen)\nlinux /boot/vmlinuz-lts\ninitrd /boot/initramfs-lts.xz\noptions console=tty0\n' > stage/loader/entries/alos.conf
printf 'title AL-OS (debug: chatty boot)\nlinux /boot/vmlinuz-lts\ninitrd /boot/initramfs-lts.xz\noptions console=tty0 aldebug=1 loglevel=7 ignore_loglevel\n' > stage/loader/entries/alos-debug.conf
install -m 755 build/llama-completion stage/alos/llama-completion
# v0.7 memory: static almem (SQLite inside), static Lua 5.4, the embedder, its wrappers and the embedder model
install -m 755 build/mem/almem build/mem/lua build/llama-embedding stage/alos/
install -m 755 src/mem/alos-embed src/mem/alos-extract stage/alos/
install -m 755 build/vault/alvault stage/alos/alvault
install -m 644 build/mem/embed.gguf stage/alos/embed.gguf
# the version file names the release tag when CI builds one (v0.7.N), else plain v0.7
case "${GITHUB_REF_NAME:-}" in v0.[0-9].[0-9]*) ALVER=$GITHUB_REF_NAME ;; *) ALVER=v0.9 ;; esac
printf 'AL-OS %s\nkernel %s\nllama.cpp b13001\nsqlite 3.54.1\nlua 5.4.9\nembedder bge-small-en-v1.5 Q8_0\n' "$ALVER" "$KVER" > stage/alos/version

TOTAL=$(cat stage/boot/vmlinuz-lts stage/boot/initramfs-lts.xz stage/alos/llama-completion stage/alos/almem stage/alos/lua stage/alos/llama-embedding stage/alos/embed.gguf stage/alos/alvault stage/EFI/BOOT/BOOTX64.EFI stage/boot/syslinux/* | wc -c)
[ "$TOTAL" -lt 100000000 ] || die "staged files are $TOTAL bytes; the image only keeps its first 128 MB. Raise the truncate size in mktemplate.sh."
echo "== packing image (staged $((TOTAL/1000000)) MB) =="
sh ./mktemplate.sh screen
mv usb-template-screen.img.xz usb-template.img.xz
# QEMU test build (serial console, scripted stand-in model); used by CI only, never published
sh ./mktemplate.sh serial

# the image must really hold every file (v0.7.0 shipped without the memory files and CI did not notice)
xz -dc usb-template.img.xz > build/check.img
for f in $(cat ALOS_FILES); do
  MTOOLS_SKIP_CHECK=1 mdir -b -i build/check.img@@1048576 ::/alos | grep -qi "/$f\$" || die "the image has no alos/$f"
done
rm -f build/check.img
echo "image check: all $(wc -w < ALOS_FILES) files are in /alos"
sha256sum usb-template.img.xz | tee usb-template.img.xz.sha256
echo "build.sh: done -> usb-template.img.xz ($(wc -c < usb-template.img.xz) bytes)"
