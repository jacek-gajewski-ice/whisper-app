#!/usr/bin/env bash
# One-time: create a self-signed code-signing cert in the login keychain so
# successive WhisperDictate builds share a stable signing identity. Without
# this, every rebuild changes the binary's cdhash and macOS TCC re-prompts
# for Accessibility / Input Monitoring even though the toggle is still on.
set -euo pipefail

CERT_CN="WhisperDictate Local Sign"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "${CERT_CN}" "${KEYCHAIN}" >/dev/null 2>&1; then
    echo "==> '${CERT_CN}' already in login keychain — nothing to do."
    security find-identity -v -p codesigning "${KEYCHAIN}" | grep -F "${CERT_CN}" || true
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

cat > "${WORK}/codesign.cnf" <<EOF
[req]
distinguished_name = dn
prompt = no
[dn]
CN = ${CERT_CN}
O  = Personal
[v3]
basicConstraints = CA:false
extendedKeyUsage = codeSigning
keyUsage = digitalSignature
EOF

echo "==> generating 10-year self-signed code-signing cert"
openssl req -newkey rsa:2048 -nodes \
    -keyout "${WORK}/key.pem" \
    -x509 -days 3650 \
    -out "${WORK}/cert.pem" \
    -config "${WORK}/codesign.cnf" -extensions v3 \
    >/dev/null 2>&1

echo "==> importing certificate into login keychain"
security import "${WORK}/cert.pem" -k "${KEYCHAIN}" -T /usr/bin/codesign

echo "==> importing private key into login keychain (codesign access)"
security import "${WORK}/key.pem" -k "${KEYCHAIN}" -T /usr/bin/codesign

echo "==> trusting cert for code signing in user keychain"
# -p codeSign trusts only for code signing; -k limits to login keychain so no sudo.
security add-trusted-cert -p codeSign \
    -k "${KEYCHAIN}" \
    "${WORK}/cert.pem" || {
        echo "  (add-trusted-cert may have prompted you for keychain auth)"
    }

echo
echo "==> verifying"
if security find-identity -v -p codesigning "${KEYCHAIN}" | grep -F "${CERT_CN}" >/dev/null; then
    security find-identity -v -p codesigning "${KEYCHAIN}" | grep -F "${CERT_CN}"
    echo "✓ '${CERT_CN}' is now available as a code-signing identity"
    echo
    echo "Next: ./build.sh — will sign with this cert automatically."
else
    echo "✗ cert imported but not yet recognized as a codesigning identity."
    echo "  Open Keychain Access → find '${CERT_CN}' → double-click → Trust → 'Code Signing: Always Trust'."
    exit 1
fi
