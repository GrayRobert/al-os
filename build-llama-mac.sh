#!/bin/sh
# Builds llama-completion and llama-embedding for Apple Silicon (Metal) from the SAME pinned llama.cpp commit as build-llama.sh.
# Run on a Mac (or the macOS CI runner). Needs: git, cmake, Xcode command line tools. The Metal shaders are compiled into the program,
# so there is no extra file to carry. Output: build/mac/llama-completion  build/mac/llama-embedding
set -eu
cd "$(dirname "$0")"
LLAMA_COMMIT=$(sed -n 's/^LLAMA_COMMIT=\([0-9a-f]*\).*/\1/p' build-llama.sh)
[ -n "$LLAMA_COMMIT" ] || { echo "no pinned commit in build-llama.sh"; exit 1; }
SRC=build/llama.cpp; OUT=build/mac; mkdir -p "$OUT"
[ -d "$SRC/.git" ] || git init -q "$SRC"
if [ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null || true)" != "$LLAMA_COMMIT" ]; then
  git -C "$SRC" fetch -q --depth 1 https://github.com/ggml-org/llama.cpp "$LLAMA_COMMIT"
  git -C "$SRC" checkout -q --force FETCH_HEAD
fi
[ "$(git -C "$SRC" rev-parse HEAD)" = "$LLAMA_COMMIT" ] || { echo "llama.cpp is not at the pinned commit"; exit 1; }
cmake -S "$SRC" -B "$SRC/build-mac" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DBUILD_SHARED_LIBS=OFF \
  -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_ACCELERATE=ON -DGGML_BLAS=OFF -DGGML_OPENMP=OFF \
  -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_SERVER=OFF -DLLAMA_BUILD_EXAMPLES=ON
cmake --build "$SRC/build-mac" --target llama-completion llama-embedding -j"$(sysctl -n hw.ncpu)"
for b in llama-completion llama-embedding; do cp "$SRC/build-mac/bin/$b" "$OUT/$b"; strip "$OUT/$b" 2>/dev/null || true; codesign --force -s - "$OUT/$b"; done
echo "built for $(uname -m): $(ls -l "$OUT" | tail -n 2 | awk '{print $9 " " $5}' | tr '\n' ' ')"
