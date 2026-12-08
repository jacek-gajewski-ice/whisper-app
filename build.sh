#!/usr/bin/env bash
# Build WhisperDictate as a SPM executable, then assemble a .app bundle around it.
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="WhisperDictate"
APP_DIR="${APP_NAME}.app"
BUNDLE_ID="com.gajewskij.WhisperDictate"
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Info.plist)"

# Before clt-sdk.sh: whisper.cpp builds against the default SDK whether run from here or alone.
WC_BIN="$(scripts/build-whisper.sh)"

source scripts/clt-sdk.sh

echo "==> swift build -c release"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
if [[ ! -x "${BIN_PATH}" ]]; then
    echo "error: built binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "==> assembling ${APP_DIR}"
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"

cp "${BIN_PATH}" "${APP_DIR}/Contents/MacOS/${APP_NAME}"
cp Info.plist "${APP_DIR}/Contents/Info.plist"

# App icon. Generate once if missing; reuse on subsequent builds.
if [[ ! -f AppIcon.icns ]]; then
    echo "==> AppIcon.icns missing — running generate-icon.sh"
    ./generate-icon.sh
fi
cp AppIcon.icns "${APP_DIR}/Contents/Resources/AppIcon.icns"

# Create a minimal PkgInfo (some tools expect it).
printf 'APPL????' > "${APP_DIR}/Contents/PkgInfo"

# ---- Bundle whisper-cli ----
# scripts/build-whisper.sh links ggml statically with the Metal shaders
# embedded, so whisper-cli is the whole runtime: no dylibs or backend .so files.
echo "==> bundling whisper-cli runtime"
WHISPER_DIR="${APP_DIR}/Contents/Resources/whisper"
mkdir -p "${WHISPER_DIR}/bin"
cp "${WC_BIN}" "${WHISPER_DIR}/bin/whisper-cli"

# A Homebrew reference or a newer minimum OS works on this Mac and fails on a
# recipient's, so either has to stop the build rather than ship.
bad=0
while IFS= read -r f; do
    [[ "$(file -b "$f")" == Mach-O* ]] || continue
    # grep without -q: an early exit would SIGPIPE otool and, under pipefail, hide a match.
    if otool -L "$f" | grep '/opt/homebrew' >/dev/null; then
        echo "error: ${f} references /opt/homebrew" >&2
        bad=1
    fi
    minos="$(otool -l "$f" | awk '/LC_BUILD_VERSION/ { b = 1 } b && $1 == "minos" && !m { print $2; m = 1 }')"
    if [[ -z "${minos}" || "$(printf '%s\n%s\n' "${minos}" "${MIN_OS}" | sort -V | tail -1)" != "${MIN_OS}" ]]; then
        echo "error: ${f} needs macOS ${minos:-unknown}, Info.plist promises ${MIN_OS}" >&2
        bad=1
    fi
done < <(find "${APP_DIR}" -type f)
[[ "${bad}" -eq 0 ]] || exit 1

# Prefer a stable self-signed identity (created by ./setup-cert.sh) over ad-hoc.
# Stable identity → TCC keeps Accessibility / Input Monitoring grants across rebuilds.
CERT_CN="WhisperDictate Local Sign"
SIGN_ID="-"
SIGN_LABEL="ad-hoc"
if security find-identity -v -p codesigning "${HOME}/Library/Keychains/login.keychain-db" 2>/dev/null \
        | grep -qF "${CERT_CN}"; then
    SIGN_ID="${CERT_CN}"
    SIGN_LABEL="self-signed (${CERT_CN})"
fi

echo "==> codesign: ${SIGN_LABEL}"
# --deep does not sign executables under Resources/, so whisper-cli gets the
# app's identity explicitly instead of keeping its linker ad-hoc signature.
codesign --force --sign "${SIGN_ID}" "${WHISPER_DIR}/bin/whisper-cli"
codesign --force --deep --sign "${SIGN_ID}" --identifier "${BUNDLE_ID}" "${APP_DIR}"

echo "==> verify"
codesign --verify --verbose=2 "${APP_DIR}" 2>&1 | sed 's/^/    /'

echo
echo "Built: ${PWD}/${APP_DIR}"
echo "Run:   open ${APP_DIR}"
echo "Install: cp -R ${APP_DIR} /Applications/"
