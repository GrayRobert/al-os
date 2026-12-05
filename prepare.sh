#!/bin/sh
# Fetches Al's brain (Qwen2.5-0.5B-Instruct, 4-bit, ~490 MB) once, then
# glues it onto the tiny OS image. Nothing else leaves your machine.
cd "$(dirname "$0")"
URL=https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf
if [ ! -s brain.gguf ]; then
  echo "Downloading Al's brain (~490 MB, one time)..."
  curl -L --fail -o brain.gguf.part "$URL" && mv brain.gguf.part brain.gguf || { echo "download failed"; exit 1; }
fi
if [ ! -s .al-initrd.img ] || [ brain.gguf -nt .al-initrd.img ]; then
  python3 mkcpio.py --file brain.gguf /model.gguf .brain.cpio || exit 1
  cat initramfs-al.cpio .brain.cpio > .al-initrd.img && rm -f .brain.cpio
fi
