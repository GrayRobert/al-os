#!/bin/sh
# Works on Linux and stock macOS (needs only curl, wc, tr).
# Fetches the boot image (if missing) and Alice's language core (Qwen2.5-Coder-7B-Instruct, 4-bit, ~4.7 GB, Apache-2.0) once,
# into ./brain. write-usb.sh copies it onto the stick. Nothing else leaves your machine.
# The model ships as two files (each under the 4 GB FAT32 file limit). llama.cpp loads both.
cd "$(dirname "$0")"
BASE=https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/main
F1=qwen2.5-coder-7b-instruct-q4_k_m-00001-of-00002.gguf   # 3993201376 bytes
F2=qwen2.5-coder-7b-instruct-q4_k_m-00002-of-00002.gguf   # 689872288 bytes
S1=3993201376; S2=689872288
# The boot image (~60 MB) lives in the GitHub release, not in git. IMAGE-SHA256 pins exactly which image this
# checkout expects. A cached usb-template.img.xz that does not match is replaced (an old image used to be reused silently).
# IMAGE-SHA256 holds: <sha256>  <release tag>, for example: abc123...  v0.9.0
EXPECT=$(cut -d' ' -f1 IMAGE-SHA256 2>/dev/null)
TAG=$(awk '{print $2}' IMAGE-SHA256 2>/dev/null)
[ -n "$TAG" ] || { echo "IMAGE-SHA256 has no release tag (second column). Re-download this folder."; exit 1; }
TPL_URL=https://github.com/GrayRobert/al-os/releases/download/$TAG/usb-template.img.xz
echo "This folder expects boot image $TAG, sha256 $EXPECT"
[ -n "$EXPECT" ] || { echo "IMAGE-SHA256 is missing or empty (re-download this folder)"; exit 1; }
hashof() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
if [ -s usb-template.img.xz ] && [ -z "$ALOS_SKIP_HASH" ] && [ "$(hashof usb-template.img.xz)" != "$EXPECT" ]; then
  echo "The usb-template.img.xz in this folder is not the $TAG image (an older or different one). Moving it to usb-template.img.xz.old and downloading the right one."
  mv -f usb-template.img.xz usb-template.img.xz.old
fi
if [ ! -s usb-template.img.xz ]; then
  echo "Downloading the boot image usb-template.img.xz (~60 MB)..."
  curl -L --fail -o usb-template.img.xz.part "$TPL_URL" && mv usb-template.img.xz.part usb-template.img.xz \
    || { rm -f usb-template.img.xz.part; echo "boot image download failed (is the $TAG release published?), run again"; exit 1; }
  if [ -z "$ALOS_SKIP_HASH" ] && [ "$(hashof usb-template.img.xz)" != "$EXPECT" ]; then
    rm -f usb-template.img.xz; echo "the downloaded image does not match IMAGE-SHA256; removed it. Run again."; exit 1
  fi
fi
echo "boot image ready: $TAG, sha256 $(hashof usb-template.img.xz) (checked)"
mkdir -p brain
sz() { { wc -c < "$1"; } 2>/dev/null | tr -d ' '; }   # macOS wc pads with spaces
get() { # url-name stick-name size
  if [ "$(sz "brain/$2")" != "$3" ]; then
    echo "Downloading $2 (resumable)..."
    curl -L --fail -C - -o "brain/$2" "$BASE/$1" || { echo "download failed, run again to resume"; exit 1; }
  fi
  [ "$(sz "brain/$2")" = "$3" ] || { echo "size mismatch for $2, delete it and retry"; exit 1; }
}
get $F1 brain-00001-of-00002.gguf $S1
get $F2 brain-00002-of-00002.gguf $S2
echo "language core ready: $(sz brain/brain-00001-of-00002.gguf) + $(sz brain/brain-00002-of-00002.gguf) bytes"
