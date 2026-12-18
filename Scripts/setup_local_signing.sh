#!/bin/zsh
# Creates a self-signed "Claude Island Local" code-signing identity in your login keychain.
#
# Why: ad-hoc signatures change on every build, and macOS ties privacy permissions
# (Accessibility, Automation) to the signature — so each rebuild silently loses them.
# Once this identity exists, Scripts/build_app.sh signs local builds with it, so permissions
# granted once keep working across rebuilds.
#
# Local use only (not for distribution). Remove it any time with:
#   security delete-identity -c "Claude Island Local" ~/Library/Keychains/login.keychain-db
set -euo pipefail
NAME="Claude Island Local"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "✔ '$NAME' already exists"
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cfg" <<CFG
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CFG

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cfg" 2>/dev/null
PASS="$(uuidgen)"
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
  -out "$TMP/id.p12" -passout "pass:$PASS" 2>/dev/null
# -T /usr/bin/codesign lets codesign use the key without a password prompt on every build.
security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null

echo "✔ Created '$NAME'. Rebuild with Scripts/build_app.sh — local builds now keep their permissions."
