#!/usr/bin/env bash
set -euo pipefail

# Creates a personal self-signed "GnomeTab Code Signing" certificate in your macOS login Keychain.
# Signing GnomeTab.app with a stable certificate (instead of ad-hoc `--sign -`) lets macOS TCC
# match Accessibility and Screen Recording permissions by certificate + bundle ID rather than
# binary hash, so permissions are preserved automatically whenever you update GnomeTab.app.

CERT_NAME="${1:-GnomeTab Code Signing}"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$CERT_NAME\""; then
    echo "Certificate \"$CERT_NAME\" already exists in your Keychain:"
    security find-identity -v -p codesigning | grep "\"$CERT_NAME\""
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.cnf" <<EOF
[ req ]
default_bits       = 2048
distinguished_name = req_dn
prompt             = no
x509_extensions    = v3_code_sign

[ req_dn ]
CN = $CERT_NAME

[ v3_code_sign ]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
subjectKeyIdentifier = hash
EOF

# Prefer macOS system LibreSSL (/usr/bin/openssl) so PKCS#12 export stays 100% compatible with /usr/bin/security import
# (Homebrew OpenSSL 3/4 defaults to PBES2/AES-256 which macOS security import rejects without -legacy).
OPENSSL_BIN="/usr/bin/openssl"
if [[ ! -x "$OPENSSL_BIN" ]]; then
    OPENSSL_BIN="openssl"
fi

echo "==> Generating self-signed code signing certificate \"$CERT_NAME\"..."
"$OPENSSL_BIN" req -x509 -newkey rsa:2048 -nodes \
    -keyout "$TMP_DIR/key.pem" \
    -out "$TMP_DIR/cert.pem" \
    -days 3650 \
    -config "$TMP_DIR/cert.cnf" 2>/dev/null

"$OPENSSL_BIN" pkcs12 -export \
    -out "$TMP_DIR/cert.p12" \
    -inkey "$TMP_DIR/key.pem" \
    -in "$TMP_DIR/cert.pem" \
    -passout pass:gnometab-local

LOGIN_KEYCHAIN="$(security login-keychain | tr -d ' "')"

echo "==> Importing certificate into login Keychain ($LOGIN_KEYCHAIN)..."
security import "$TMP_DIR/cert.p12" -k "$LOGIN_KEYCHAIN" -P "gnometab-local" -T /usr/bin/codesign

echo "==> Trusting \"$CERT_NAME\" for code signing (macOS may prompt for your password)..."
security add-trusted-cert -p codeSign -k "$LOGIN_KEYCHAIN" "$TMP_DIR/cert.pem"

echo ""
echo "Done! Verify identity:"
security find-identity -v -p codesigning | grep "\"$CERT_NAME\"" || true
echo ""
echo "Now rebuild & install with:"
echo "  ./Scripts/build-app.sh release --install"
echo "After granting Accessibility/Screen Recording once, future updates signed with \"$CERT_NAME\" will keep their permissions automatically."
