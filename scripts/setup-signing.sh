#!/bin/sh
# Creates the "Bobby Local Signing" certificate on this Mac, once (install-bobby.sh signs with it).
# A stable local identity, so macOS keeps Bobby's permissions (microphone, Accessibility…) across
# builds. Self-signed, valid 10 years, for code signing only; it never leaves this Mac.
# KEYCHAIN=… to use another keychain (tests); default: the login keychain.
set -e
NAME="Bobby Local Signing"
KEYCHAIN="${KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "« $NAME » existe déjà."
  exit 0
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
# A throwaway password for the transfer file only (deleted with it).
PASS=$(/usr/bin/openssl rand -hex 12)
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
  -out "$TMP/bobby.p12" -passout "pass:$PASS" 2>/dev/null
security import "$TMP/bobby.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "« $NAME » créé dans le trousseau."
