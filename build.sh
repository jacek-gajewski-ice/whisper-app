#!/usr/bin/env bash
# Build WhisperDictate as a SPM executable, then assemble a .app bundle around it.
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="WhisperDictate"
APP_DIR="${APP_NAME}.app"
BUNDLE_ID="com.gajewskij.WhisperDictate"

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

# ---- Bundle whisper-cli + ggml runtime ----
# Layout inside the bundle:
#   Contents/Resources/whisper/bin/whisper-cli
#   Contents/Resources/whisper/bin/libggml-{metal,blas,cpu-*}.so   ← next to whisper-cli
#   Contents/Resources/whisper/lib/{libwhisper.1,libggml.0,libggml-base.0}.dylib
#
# Both whisper-cli and libggml carry an LC_RPATH of `@loader_path/../lib`,
# so any dylib referenced as @rpath/<name>.dylib resolves to whisper/lib/.
# ggml's backend loader probes the executable's directory for .so files
# (after its compile-time GGML_BACKEND_DIR, which won't exist on recipient
# machines without Homebrew), so the .so files live alongside whisper-cli.
echo "==> bundling whisper-cli runtime"
WHISPER_DIR="${APP_DIR}/Contents/Resources/whisper"
mkdir -p "${WHISPER_DIR}/bin" "${WHISPER_DIR}/lib"

WC_BIN="/opt/homebrew/bin/whisper-cli"
WHISPER_LIB_DIR="/opt/homebrew/opt/whisper-cpp/lib"
GGML_LIB_DIR="/opt/homebrew/opt/ggml/lib"
GGML_LIBEXEC_DIR="/opt/homebrew/opt/ggml/libexec"

if [[ ! -x "${WC_BIN}" ]]; then
    echo "    ${WC_BIN} not found; skipping bundle (recipients will need brew install whisper-cpp)"
else
    cp -L "${WC_BIN}"                                "${WHISPER_DIR}/bin/whisper-cli"
    cp -L "${WHISPER_LIB_DIR}/libwhisper.1.dylib"    "${WHISPER_DIR}/lib/"
    cp -L "${GGML_LIB_DIR}/libggml.0.dylib"          "${WHISPER_DIR}/lib/"
    cp -L "${GGML_LIB_DIR}/libggml-base.0.dylib"     "${WHISPER_DIR}/lib/"
    chmod u+w "${WHISPER_DIR}/bin/whisper-cli" "${WHISPER_DIR}/lib/"*.dylib

    if [[ -d "${GGML_LIBEXEC_DIR}" ]]; then
        cp -L "${GGML_LIBEXEC_DIR}/"*.so "${WHISPER_DIR}/bin/"
        chmod u+w "${WHISPER_DIR}/bin/"*.so
    fi

    # Rewrite Homebrew-absolute references in whisper-cli to @rpath/<dylib>.
    install_name_tool \
        -change "${GGML_LIB_DIR}/libggml.0.dylib"      "@rpath/libggml.0.dylib" \
        -change "${GGML_LIB_DIR}/libggml-base.0.dylib" "@rpath/libggml-base.0.dylib" \
        "${WHISPER_DIR}/bin/whisper-cli"

    # libwhisper: rewrite its own install name + the same Homebrew references.
    install_name_tool -id "@rpath/libwhisper.1.dylib"  "${WHISPER_DIR}/lib/libwhisper.1.dylib"
    install_name_tool \
        -change "${GGML_LIB_DIR}/libggml.0.dylib"      "@rpath/libggml.0.dylib" \
        -change "${GGML_LIB_DIR}/libggml-base.0.dylib" "@rpath/libggml-base.0.dylib" \
        "${WHISPER_DIR}/lib/libwhisper.1.dylib"

    # libggml + libggml-base install names. Their cross-deps already use @rpath.
    install_name_tool -id "@rpath/libggml.0.dylib"      "${WHISPER_DIR}/lib/libggml.0.dylib"
    install_name_tool -id "@rpath/libggml-base.0.dylib" "${WHISPER_DIR}/lib/libggml-base.0.dylib"

    LIB_COUNT=$(ls "${WHISPER_DIR}/lib/"*.dylib 2>/dev/null | wc -l | tr -d ' ')
    SO_COUNT=$(ls "${WHISPER_DIR}/bin/"*.so 2>/dev/null | wc -l | tr -d ' ')
    echo "    bundled whisper-cli + ${LIB_COUNT} dylibs + ${SO_COUNT} backends"
fi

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
# Sign nested executables/dylibs first — install_name_tool invalidated their
# original signatures, and codesign --deep won't re-sign already-signed nested
# binaries that were modified after signing.
if [[ -d "${WHISPER_DIR}" ]]; then
    while IFS= read -r f; do
        codesign --force --sign "${SIGN_ID}" "$f"
    done < <(find "${WHISPER_DIR}" -type f \( -name "*.dylib" -o -name "*.so" -o -name "whisper-cli" \))
fi
codesign --force --deep --sign "${SIGN_ID}" --identifier "${BUNDLE_ID}" "${APP_DIR}"

echo "==> verify"
codesign --verify --verbose=2 "${APP_DIR}" 2>&1 | sed 's/^/    /'

echo
echo "Built: ${PWD}/${APP_DIR}"
echo "Run:   open ${APP_DIR}"
echo "Install: cp -R ${APP_DIR} /Applications/"
