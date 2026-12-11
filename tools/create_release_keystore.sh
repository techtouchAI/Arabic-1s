#!/usr/bin/env bash
#
# Creates the app's permanent release keystore and prints the four values that
# go into the repository secrets, so the same key signs every published build
# and Android accepts each update over the installed copy.
#
# Run it once, on a trusted machine, and keep the resulting .jks file offline:
# losing it means no future build can install over the copies already in use.
#
#   KEYSTORE_STORE_PASSWORD=... KEYSTORE_KEY_ALIAS=... KEYSTORE_KEY_PASSWORD=... \
#     tools/create_release_keystore.sh /secure/path/release.jks
#
# It needs only `keytool` (a JDK) and `base64`; nothing is committed and no
# file is written into the repository.
set -euo pipefail

OUT="${1:-release.jks}"
STORE_PASSWORD="${KEYSTORE_STORE_PASSWORD:?set KEYSTORE_STORE_PASSWORD}"
KEY_PASSWORD="${KEYSTORE_KEY_PASSWORD:?set KEYSTORE_KEY_PASSWORD}"
ALIAS="${KEYSTORE_KEY_ALIAS:?set KEYSTORE_KEY_ALIAS}"
DNAME="${KEYSTORE_DNAME:-CN=Kinan Al-Sayegh, OU=Arabic-1s, O=TechTouchAI, L=Al Hillah, ST=Babil, C=IQ}"
VALIDITY_DAYS="${KEYSTORE_VALIDITY_DAYS:-36500}"

if [ -e "$OUT" ]; then
  echo "refusing to overwrite $OUT" >&2
  exit 1
fi

# PKCS12 is written first (the standard format) and converted to JKS, which is
# what the existing key.properties points at and what older tooling expects.
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

keytool -genkeypair -noprompt \
  -keystore "$TMP/key.p12" -storetype PKCS12 \
  -alias "$ALIAS" \
  -keyalg RSA -keysize 4096 -sigalg SHA256withRSA \
  -validity "$VALIDITY_DAYS" \
  -dname "$DNAME" \
  -storepass "$STORE_PASSWORD" -keypass "$KEY_PASSWORD"

keytool -importkeystore -noprompt \
  -srckeystore "$TMP/key.p12" -srcstoretype PKCS12 \
  -srcstorepass "$STORE_PASSWORD" -srcalias "$ALIAS" -srckeypass "$KEY_PASSWORD" \
  -destkeystore "$OUT" -deststoretype JKS \
  -deststorepass "$STORE_PASSWORD" -destalias "$ALIAS" -destkeypass "$KEY_PASSWORD"

keytool -list -v -keystore "$OUT" -storepass "$STORE_PASSWORD" -alias "$ALIAS" \
  > "$TMP/details.txt" 2>/dev/null
FINGERPRINT="$(grep -m1 'SHA256:' "$TMP/details.txt" | tr -d ' ' | cut -d: -f2-)"

echo
echo "Keystore: $OUT (keep it private and back it up)"
echo "Certificate SHA-256: $FINGERPRINT"
echo
echo "Add these to GitHub → Settings → Secrets and variables → Actions:"
echo "  KEYSTORE_BASE64=$(base64 < "$OUT" | tr -d '\n')"
echo "  KEYSTORE_STORE_PASSWORD=$STORE_PASSWORD"
echo "  KEYSTORE_KEY_ALIAS=$ALIAS"
echo "  KEYSTORE_KEY_PASSWORD=$KEY_PASSWORD"
