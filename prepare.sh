#!/bin/sh
# Works on Linux and stock macOS (needs only curl, wc, tr).
# Fetches the boot image (if missing) and Al's language core (Qwen2.5-Coder-7B-Instruct, 4-bit, ~4.7 GB, Apache-2.0) once,
# into ./brain. write-usb.sh copies it onto the stick. Nothing else leaves your machine.
# The model ships as two files (each under the 4 GB FAT32 file limit). llama.cpp loads both.
cd "$(dirname "$0")"
BASE=https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/main
F1=qwen2.5-coder-7b-instruct-q4_k_m-00001-of-00002.gguf   # 3993201376 bytes
F2=qwen2.5-coder-7b-instruct-q4_k_m-00002-of-00002.gguf   # 689872288 bytes
S1=3993201376; S2=689872288
# The boot image (~22 MB) lives in the GitHub release, not in git.
TPL_URL=https://github.com/GrayRobert/al-os/releases/download/v0.7.1/usb-template.img.xz
if [ ! -s usb-template.img.xz ]; then
  echo "Downloading the boot image usb-template.img.xz (~22 MB)..."
  curl -L --fail -o usb-template.img.xz.part "$TPL_URL" && mv usb-template.img.xz.part usb-template.img.xz \
    || { rm -f usb-template.img.xz.part; echo "boot image download failed (is the v0.7.1 release published?), run again"; exit 1; }
fi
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
