#!/bin/sh
# Builds the OmniVoice TTS server (omnivoice.cpp, MIT) that Bobby ships in its Resources:
# a pinned commit, Bobby's small patch (a "steps" request option, 16 halves the time),
# static ggml with Metal, so the server is one self-contained executable.
# Output: build/omnivoice-bin/tts-server. Skipped when already built for this commit.
set -e
cd "$(dirname "$0")/.."
REV=a650381a67905fd6ad08b323ed026b042a07b623
SRC=build/omnivoice.cpp
OUT=build/omnivoice-bin

if [ -x "$OUT/tts-server" ] && [ "$(cat "$OUT/.rev" 2>/dev/null)" = "$REV" ]; then exit 0; fi
if [ ! -d "$SRC/.git" ]; then
  git clone --quiet https://github.com/ServeurpersoCom/omnivoice.cpp "$SRC"
fi
(
  cd "$SRC"
  git fetch --quiet origin
  git checkout --quiet --force "$REV"
  git submodule update --init --recursive --quiet
  git apply ../../scripts/omnivoice-steps.patch
  cmake -S . -B build-bobby -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
    -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_BLAS=ON > /dev/null
  cmake --build build-bobby --config Release -j 8 --target tts-server > /dev/null
)
mkdir -p "$OUT"
cp "$SRC/build-bobby/tts-server" "$OUT/tts-server"
echo "$REV" > "$OUT/.rev"
echo "OmniVoice server built."
