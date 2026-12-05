#!/bin/sh
# Fetches Al's brain (Qwen2.5-Coder-7B-Instruct, 4-bit, ~4.7 GB, Apache-2.0) once,
# then glues it onto the tiny OS image. Nothing else leaves your machine.
# The model ships as two files (each under the 4 GB cpio limit). llama.cpp loads both.
cd "$(dirname "$0")"
BASE=https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/main
F1=qwen2.5-coder-7b-instruct-q4_k_m-00001-of-00002.gguf   # 3993201376 bytes
F2=qwen2.5-coder-7b-instruct-q4_k_m-00002-of-00002.gguf   # 689872288 bytes
S1=3993201376; S2=689872288
mkdir -p brain
get() { # file size
  if [ "$(wc -c < "brain/$1" 2>/dev/null || echo 0)" != "$2" ]; then
    echo "Downloading $1 (resumable)..."
    curl -L --fail -C - -o "brain/$1" "$BASE/$1" || { echo "download failed, run again to resume"; exit 1; }
  fi
  [ "$(wc -c < "brain/$1")" = "$2" ] || { echo "size mismatch for $1, delete it and retry"; exit 1; }
}
get $F1 $S1; get $F2 $S2
if [ ! -s .al-initrd.img ] || [ brain/$F2 -nt .al-initrd.img ]; then
  python3 mkcpio.py --file brain/$F1 /model/brain-00001-of-00002.gguf .b1.cpio || exit 1
  python3 mkcpio.py --file brain/$F2 /model/brain-00002-of-00002.gguf .b2.cpio || exit 1
  cat initramfs-al.cpio .b1.cpio .b2.cpio > .al-initrd.img && rm -f .b1.cpio .b2.cpio
fi
echo "ready: $(ls -la .al-initrd.img | awk '{print $5}') bytes"
