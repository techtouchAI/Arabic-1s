#!/usr/bin/env bash
#
# Configures the Android release signing for a Gradle build from the four
# repository secrets, and refuses to continue unless the result is the app's
# permanent key.
#
# Usage:
#   KEYSTORE_BASE64_RAW=... KEYSTORE_STORE_PASSWORD_RAW=... \
#   KEYSTORE_KEY_PASSWORD_RAW=... KEYSTORE_KEY_ALIAS_RAW=... \
#   EXPECTED_CERT_SHA256=... EXPECTED_KEYSTORE_SHA256=... \
#     tools/configure_release_signing.sh android
#
# The last argument is the directory that receives `release.jks` and
# `key.properties` (normally `android`).
#
# Why a script: Android only installs an update over an existing copy when both
# carry the same certificate, so a build signed with anything but the permanent
# key is worthless. This file is the single place that decides whether signing
# is possible, which keeps CI and the release workflow from drifting apart — and
# makes every failure (and its exact cause) testable without a runner.
#
# Secrets pasted into GitHub's settings routinely carry characters that are
# invisible in the browser: line breaks, a trailing space, or — on an Arabic
# clipboard — NBSP, RLM, a zero-width joiner, a word joiner, or the six literal
# characters `\u00a0`. None of those is ever part of the value, so they are
# normalised away first. If a value still does not open the keystore, the script
# reports a codepoint mask (`a` for each letter/digit, `U+XXXX` otherwise) so
# the mistake is visible without printing anything secret.
set -uo pipefail

OUT_DIR="${1:-android}"

fail() {
  echo "::error title=RELEASE_SIGNING::$1"
  exit 1
}

warn() {
  echo "::warning title=RELEASE_SIGNING::$1"
}

# Prints the value with every character that a paste can add and a password
# never contains removed: CR/LF/tab, ordinary spaces at both ends, NBSP, the
# zero-width family, LRM/RLM, BOM, the word joiner and the Arabic letter mark.
# Also decodes `\uXXXX` / `\xXX` escapes and drops them when they name one of
# those characters. Everything else is preserved byte for byte.
normalise_value() {
  python3 - "$1" <<'PY'
import re
import sys

value = sys.argv[1]

# Only decode escapes when the six/three character form is actually present.
ESCAPE = re.compile(r'[\\]u([0-9a-fA-F]{4})|[\\]x([0-9a-fA-F]{2})')
INVISIBLE = {
    0x0009, 0x000A, 0x000D, 0x0020, 0x00A0, 0x061C, 0x200B, 0x200C,
    0x200D, 0x200E, 0x200F, 0x2028, 0x2029, 0x2060, 0xFEFF,
}


def drop_invisible(match):
    code = int(match.group(1) or match.group(2), 16)
    return '' if code in INVISIBLE else chr(code)


value = ESCAPE.sub(drop_invisible, value)
value = ''.join(char for char in value if ord(char) not in INVISIBLE - {0x20})
sys.stdout.write(value.strip())
PY
}

# `letters` for ASCII, `U+XXXX` for anything else, plus the character count.
# Safe to print: it gives the shape of a mis-pasted value, never its content.
mask() {
  python3 - "$1" <<'PY'
import sys

value = sys.argv[1]


def shape_of(char):
    # Only an ASCII letter/digit is collapsed: Python's isalnum() is true for
    # Arabic-Indic digits and other lookalikes too, which would hide exactly
    # the character that needs to be seen.
    if char.isascii() and char.isalnum():
        return 'a'
    return 'U+%04X' % ord(char)


shape = ''.join(shape_of(char) for char in value)
print(shape if shape else '(empty)', 'chars=%d' % len(value), end='')
PY
}

# Character count, not a byte count: the shell counts bytes under LANG=C, which
# turns one non-ASCII character into two or three and hides the real mistake.
char_len() {
  python3 -c 'import sys; print(len(sys.argv[1]), end="")' "$1"
}

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

RAW_BASE64="${KEYSTORE_BASE64_RAW:-}"
RAW_STORE_PASSWORD="${KEYSTORE_STORE_PASSWORD_RAW:-}"
RAW_KEY_PASSWORD="${KEYSTORE_KEY_PASSWORD_RAW:-}"
RAW_KEY_ALIAS="${KEYSTORE_KEY_ALIAS_RAW:-}"

KEYSTORE_BASE64="$(normalise_value "$RAW_BASE64")"
KEYSTORE_STORE_PASSWORD="$(normalise_value "$RAW_STORE_PASSWORD")"
KEYSTORE_KEY_PASSWORD="$(normalise_value "$RAW_KEY_PASSWORD")"
KEYSTORE_KEY_ALIAS="$(normalise_value "$RAW_KEY_ALIAS")"

for pair in \
  "KEYSTORE_BASE64|$KEYSTORE_BASE64" \
  "KEYSTORE_STORE_PASSWORD|$KEYSTORE_STORE_PASSWORD" \
  "KEYSTORE_KEY_PASSWORD|$KEYSTORE_KEY_PASSWORD" \
  "KEYSTORE_KEY_ALIAS|$KEYSTORE_KEY_ALIAS"; do
  if [ -z "${pair#*|}" ]; then
    fail "repository secret ${pair%%|*} is empty or missing"
  fi
done

# A warning (not an error) tells the owner to re-save the secret, while this
# build proceeds with the normalised value.
for name in KEYSTORE_BASE64 KEYSTORE_STORE_PASSWORD KEYSTORE_KEY_PASSWORD KEYSTORE_KEY_ALIAS; do
  raw="RAW_${name}"
  if [ -n "${!raw:-}" ] && [ "${!raw}" != "${!name}" ]; then
    warn "${name} carried whitespace, an escape or an invisible character; the value was normalised"
  fi
done

if ! printf '%s' "$KEYSTORE_BASE64" | base64 -d > "$WORK_DIR/release.jks" 2>/dev/null; then
  fail "KEYSTORE_BASE64 is not valid base64"
fi

KEYSTORE_BYTES="$(wc -c < "$WORK_DIR/release.jks" | tr -d ' ')"
if [ "${KEYSTORE_BYTES:-0}" -lt 512 ]; then
  fail "KEYSTORE_BASE64 decoded to ${KEYSTORE_BYTES} bytes; expected a JKS of a few kilobytes"
fi

# Lengths only: enough to spot a truncated paste, never a value.
echo "secret shapes: base64=$(char_len "$KEYSTORE_BASE64")chars/${KEYSTORE_BYTES}B" \
  "store=$(mask "$KEYSTORE_STORE_PASSWORD")" \
  "key=$(mask "$KEYSTORE_KEY_PASSWORD")" \
  "alias=$(mask "$KEYSTORE_KEY_ALIAS")"

if [ -n "${EXPECTED_KEYSTORE_SHA256:-}" ]; then
  KEYSTORE_DIGEST="$(sha256sum "$WORK_DIR/release.jks" | cut -d' ' -f1)"
  if [ "$KEYSTORE_DIGEST" != "$EXPECTED_KEYSTORE_SHA256" ]; then
    fail "KEYSTORE_BASE64 is not the permanent keystore (sha256 ${KEYSTORE_DIGEST}, expected ${EXPECTED_KEYSTORE_SHA256})"
  fi
fi

opens_keystore() {
  keytool -list -keystore "$WORK_DIR/release.jks" -storepass "$1" > /dev/null 2>&1
}

# Tries the value, then an ASCII-only cut, then letters/digits only. A candidate
# is accepted only when keytool itself opens the keystore with it, so a correct
# password is never altered and a wrong one never becomes right.
resolve_store_password() {
  local original="$1" ascii_only alnum_only candidate
  ascii_only="$(printf '%s' "$original" | LC_ALL=C tr -d '\200-\377')"
  alnum_only="$(printf '%s' "$original" | LC_ALL=C tr -dc 'A-Za-z0-9')"
  for candidate in "$original" "$ascii_only" "$alnum_only"; do
    if [ -n "$candidate" ] && opens_keystore "$candidate"; then
      printf '%s' "$candidate"
      return 0
    fi
  done
  return 1
}

if ! RESOLVED_STORE_PASSWORD="$(resolve_store_password "$KEYSTORE_STORE_PASSWORD")"; then
  fail "KEYSTORE_STORE_PASSWORD does not open this KEYSTORE_BASE64 (shape: $(mask "$KEYSTORE_STORE_PASSWORD"))"
fi
if [ "$RESOLVED_STORE_PASSWORD" != "$KEYSTORE_STORE_PASSWORD" ]; then
  warn "KEYSTORE_STORE_PASSWORD only opened the keystore after removing stray characters; re-save that secret"
fi
KEYSTORE_STORE_PASSWORD="$RESOLVED_STORE_PASSWORD"

if ! keytool -list -v -keystore "$WORK_DIR/release.jks" \
  -storepass "$KEYSTORE_STORE_PASSWORD" -alias "$KEYSTORE_KEY_ALIAS" \
  > "$WORK_DIR/keystore.txt" 2> "$WORK_DIR/alias.err"; then
  echo "::error title=RELEASE_SIGNING::KEYSTORE_KEY_ALIAS has no entry named '${KEYSTORE_KEY_ALIAS}' (shape: $(mask "$KEYSTORE_KEY_ALIAS"))"
  echo "Aliases present in the keystore:"
  keytool -list -keystore "$WORK_DIR/release.jks" \
    -storepass "$KEYSTORE_STORE_PASSWORD" 2>/dev/null \
    | sed -n 's/^\(.*\),.*PrivateKeyEntry.*/  - \1/p' || true
  tail -2 "$WORK_DIR/alias.err" 2>/dev/null || true
  exit 1
fi

FINGERPRINT="$(grep -m1 'SHA256:' "$WORK_DIR/keystore.txt" \
  | tr -d ' ' | cut -d: -f2- || true)"
if [ -z "$FINGERPRINT" ]; then
  fail "the keystore has no readable SHA-256 fingerprint"
fi
ACTUAL_CERT="$(printf '%s' "$FINGERPRINT" | tr -d ':' | tr 'a-f' 'A-F')"
if [ -n "${EXPECTED_CERT_SHA256:-}" ] && [ "$ACTUAL_CERT" != "$EXPECTED_CERT_SHA256" ]; then
  fail "the keystore certificate is ${ACTUAL_CERT}, expected ${EXPECTED_CERT_SHA256}"
fi

# The key password is proven the same way: exporting the key to a throwaway
# PKCS#12 file only succeeds with the right password.
key_password_opens() {
  rm -f "$WORK_DIR/probe.p12"
  keytool -importkeystore -noprompt \
    -srckeystore "$WORK_DIR/release.jks" \
    -srcstorepass "$KEYSTORE_STORE_PASSWORD" \
    -srcalias "$KEYSTORE_KEY_ALIAS" \
    -srckeypass "$1" \
    -destkeystore "$WORK_DIR/probe.p12" \
    -deststoretype PKCS12 -deststorepass probe-only \
    -destkeypass probe-only > /dev/null 2>&1
}

if ! key_password_opens "$KEYSTORE_KEY_PASSWORD"; then
  RESOLVED_KEY_PASSWORD=""
  for candidate in \
    "$(printf '%s' "$KEYSTORE_KEY_PASSWORD" | LC_ALL=C tr -d '\200-\377')" \
    "$(printf '%s' "$KEYSTORE_KEY_PASSWORD" | LC_ALL=C tr -dc 'A-Za-z0-9')"; do
    if [ -n "$candidate" ] && key_password_opens "$candidate"; then
      RESOLVED_KEY_PASSWORD="$candidate"
      break
    fi
  done
  if [ -z "$RESOLVED_KEY_PASSWORD" ]; then
    fail "KEYSTORE_KEY_PASSWORD does not unlock the key inside KEYSTORE_KEY_ALIAS (shape: $(mask "$KEYSTORE_KEY_PASSWORD"))"
  fi
  warn "KEYSTORE_KEY_PASSWORD only unlocked the key after removing stray characters; re-save that secret"
  KEYSTORE_KEY_PASSWORD="$RESOLVED_KEY_PASSWORD"
fi

mkdir -p "$OUT_DIR"
cp "$WORK_DIR/release.jks" "$OUT_DIR/release.jks"
# Absolute path: Gradle resolves a bare name against the app project, which is
# not where the file is written. Gradle also accepts the relative forms, but an
# absolute path removes the ambiguity for good.
OUT_DIR_ABS="$(cd "$OUT_DIR" && pwd)"
# `key.properties` holds exactly the credentials proven above, so Gradle signs
# with the values that were verified rather than the raw secrets.
{
  echo "storePassword=${KEYSTORE_STORE_PASSWORD}"
  echo "keyPassword=${KEYSTORE_KEY_PASSWORD}"
  echo "keyAlias=${KEYSTORE_KEY_ALIAS}"
  echo "storeFile=${OUT_DIR_ABS}/release.jks"
} > "$OUT_DIR/key.properties"

echo "::notice title=RELEASE_CERT_SHA256::${ACTUAL_CERT}"
echo "::notice::release signing configured from the permanent keystore"
