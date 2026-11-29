#!/bin/sh
# Builds llama.cpp's server (MIT) that Bobby ships in its Resources for the call's local brain
# (Qwen 3.5 4B): a pinned release, static ggml with Metal, one self-contained executable.
# Output: build/llama-bin/llama-server. Skipped when already built for this commit.
set -e
cd "$(dirname "$0")/.."
REV=171527522610996f5f0acf12334e185156ca8f44   # v1.1.0
SRC=build/llama.cpp
OUT=build/llama-bin

if [ -x "$OUT/llama-server" ] && [ "$(cat "$OUT/.rev" 2>/dev/null)" = "$REV" ]; then exit 0; fi
if [ ! -d "$SRC/.git" ]; then
  git clone --quiet https://github.com/ggml-org/llama.cpp "$SRC"
fi
(
  cd "$SRC"
  git fetch --quiet --tags origin
  git checkout --quiet --force "$REV"
  cmake -S . -B build-bobby -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
    -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF \
    -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > /dev/null
  cmake --build build-bobby --config Release -j 8 --target llama-server > /dev/null
)
mkdir -p "$OUT"
cp "$SRC/build-bobby/bin/llama-server" "$OUT/llama-server"
echo "$REV" > "$OUT/.rev"
echo "llama-server built."
