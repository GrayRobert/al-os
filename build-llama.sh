#!/bin/sh
# How the static llama.cpp binary in initramfs-al.cpio was built (AVX2/FMA build for v0.4).
# Needs gcc, cmake, git. Output: llama.cpp/build/bin/llama-completion (static, ~13 MB stripped).
git clone --depth 1 https://github.com/ggml-org/llama.cpp && cd llama.cpp || exit 1
cmake -B build -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON \
  -DGGML_AVX512=OFF -DGGML_OPENMP=OFF -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_EXE_LINKER_FLAGS=-static -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_SERVER=OFF -DLLAMA_BUILD_EXAMPLES=ON
cmake --build build --target llama-completion -j"$(nproc)" && strip build/bin/llama-completion
# The initramfs is Alpine minirootfs + busybox + this binary + src/init, packed with mkcpio.py.
