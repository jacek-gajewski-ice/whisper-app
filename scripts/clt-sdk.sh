# Sourced by build.sh and scripts/test.sh.
#
# The macOS 27 SDK turns SwiftUI's `@State` into a macro whose plugin
# (SwiftUIMacros) ships only with Xcode, so a Command Line Tools-only build
# fails on every `@State`. CLT still carries the 26 SDK, where `@State` is a
# plain property wrapper — build against that instead. No-op when SDKROOT is
# already set, when Xcode is the active toolchain, or when no 26 SDK exists.
CLT_DIR="/Library/Developer/CommandLineTools"
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p 2>/dev/null)" == "${CLT_DIR}" \
        && -d "${CLT_DIR}/SDKs/MacOSX26.sdk" ]]; then
    export SDKROOT="${CLT_DIR}/SDKs/MacOSX26.sdk"
fi
