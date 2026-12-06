#!/bin/sh
# Builds Alice's static AVX2/FMA llama.cpp binary (llama-completion) from a PINNED commit.
# Normally called by build.sh. Needs: git, cmake, gcc, g++, make, strip.
# Usage: sh build-llama.sh [OUT_FILE [EMBED_OUT_FILE]]   (defaults: build/llama-completion, build/llama-embedding)
# Takes ~10 min on 2 cores, ~1 GB RAM is enough. Output is ~13 MB stripped.
set -eu
cd "$(dirname "$0")"
LLAMA_TAG=b13001
LLAMA_COMMIT=fb8774a79f7138415cb6d48d5fc85c632bfcdc0f   # what tag b13001 pointed at on 2026-12-05
OUT=${1:-build/llama-completion}
mkdir -p build
SRC=build/llama.cpp
[ -d "$SRC/.git" ] || git init -q "$SRC"
if [ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null || true)" != "$LLAMA_COMMIT" ]; then
  git -C "$SRC" fetch -q --depth 1 https://github.com/ggml-org/llama.cpp "$LLAMA_COMMIT"
  git -C "$SRC" checkout -q --force FETCH_HEAD
fi
[ "$(git -C "$SRC" rev-parse HEAD)" = "$LLAMA_COMMIT" ] || { echo "llama.cpp is not at the pinned commit"; exit 1; }
cmake -S "$SRC" -B "$SRC/build" -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON \
  -DGGML_AVX512=OFF -DGGML_OPENMP=OFF -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_EXE_LINKER_FLAGS=-static -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_SERVER=OFF -DLLAMA_BUILD_EXAMPLES=ON
cmake --build "$SRC/build" --target llama-completion llama-embedding -j"${JOBS:-$(nproc)}"
cp "$SRC/build/bin/llama-completion" "$OUT"
strip "$OUT"
OUT_EMB=${2:-build/llama-embedding}
cp "$SRC/build/bin/llama-embedding" "$OUT_EMB"; strip "$OUT_EMB"   # v0.7: the memory embedder
echo "llama-completion built: $OUT ($(wc -c < "$OUT") bytes)"
