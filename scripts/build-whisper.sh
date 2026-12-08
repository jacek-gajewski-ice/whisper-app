#!/usr/bin/env bash
# Build a self-contained whisper-cli from a pinned whisper.cpp release, for the
# macOS version in Info.plist. Prints the path of the built binary on stdout;
# progress goes to stderr. A second run with the same tag and target is a no-op.
set -euo pipefail

WHISPER_TAG="v1.9.4"

cd "$(dirname "$0")/.."

TARGET="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Info.plist)"
ROOT="${PWD}/.whisper"
SRC="${ROOT}/whisper.cpp-${WHISPER_TAG}"
BUILD="${ROOT}/build-${WHISPER_TAG}-macos${TARGET}"
BIN="${BUILD}/bin/whisper-cli"

if [[ -x "${BIN}" ]]; then
    echo "${BIN}"
    exit 0
fi

if ! command -v cmake >/dev/null; then
    echo "error: cmake not found; install it with: brew install cmake" >&2
    exit 1
fi

if [[ ! -d "${SRC}" ]]; then
    echo "==> fetching whisper.cpp ${WHISPER_TAG}" >&2
    mkdir -p "${ROOT}"
    git clone --quiet --depth 1 --branch "${WHISPER_TAG}" \
        https://github.com/ggml-org/whisper.cpp.git "${SRC}" >&2
fi

echo "==> building whisper-cli ${WHISPER_TAG} for macOS ${TARGET}" >&2
# Static libs + embedded Metal shaders: whisper-cli is one file with no dylibs or
# backend .so files to bundle. NATIVE off so no -mcpu=native; OpenMP off because
# Apple clang has none and it would link Homebrew's libomp.
cmake -S "${SRC}" -B "${BUILD}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="${TARGET}" \
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
    -DBUILD_SHARED_LIBS=OFF \
    -DGGML_NATIVE=OFF \
    -DGGML_OPENMP=OFF \
    -DGGML_CCACHE=OFF \
    -DGGML_METAL=ON \
    -DGGML_METAL_EMBED_LIBRARY=ON \
    -DWHISPER_SDL2=OFF \
    -DWHISPER_CURL=OFF \
    -DWHISPER_BUILD_TESTS=OFF \
    -DWHISPER_BUILD_SERVER=OFF >&2
cmake --build "${BUILD}" --config Release --target whisper-cli -j "$(sysctl -n hw.ncpu)" >&2

echo "${BIN}"
