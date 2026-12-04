#!/bin/bash
# Import the existing organization PKCS#12 only on a trusted CI runner.
set -euo pipefail
set +x
umask 077

if [[ "${GITHUB_ACTIONS:-}" != true || "${GITHUB_REPOSITORY:-}" != pyrlyn/cross-kit || "${GITHUB_REF:-}" != refs/heads/main || ( "${GITHUB_EVENT_NAME:-}" != push && "${GITHUB_EVENT_NAME:-}" != workflow_dispatch ) ]]; then
  echo "Developer ID signing requires a trusted main CI run." >&2
  exit 1
fi

: "${MACOS_CERTIFICATE:?Missing organization MACOS_CERTIFICATE}"
: "${MACOS_CERTIFICATE_PWD:?Missing organization MACOS_CERTIFICATE_PWD}"
: "${RUNNER_TEMP:?Missing runner temporary directory}"
app="${1:?Usage: ci-sign-bundle.sh CrossKit.app}"
src="$(cd "$(dirname "$0")/.." && pwd)"
[[ -d "$app" ]]

temp="$(mktemp -d "$RUNNER_TEMP/crosskit-sign.XXXXXX")"
keychain="$temp/ci.keychain-db"
certificate="$temp/signing.p12"
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -f "$certificate"
  rmdir "$temp" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Do not put the supplied certificate contents in command arguments or logs.
echo "Decode organization signing PKCS#12"
printf '%s' "$MACOS_CERTIFICATE" | /usr/bin/base64 -D > "$certificate"
unset MACOS_CERTIFICATE
keychain_password="$(/usr/bin/openssl rand -hex 32)"

echo "Create isolated signing keychain"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"

echo "Import certificate and private key as PKCS#12 aggregate"
security import "$certificate" -k "$keychain" -t agg -f pkcs12 -P "$MACOS_CERTIFICATE_PWD" -T /usr/bin/codesign >/dev/null
unset MACOS_CERTIFICATE_PWD
rm -f "$certificate"

# Find the identity before changing its ACL: a certificate without a usable private
# key must fail here with a useful diagnostic, not an ambiguous keychain item error.
echo "Check imported signing identity"
valid_identities="$(security find-identity -v -p codesigning "$keychain")"
identity="$(printf '%s\n' "$valid_identities" | awk '/"Developer ID Application: / {print $2}')"
if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]]; then
  valid_count="$(printf '%s\n' "$valid_identities" | awk '/^[[:space:]]*[0-9]+\)/ {n++} END {print n+0}')"
  developer_count="$(printf '%s\n' "$valid_identities" | awk '/"Developer ID Application: / {n++} END {print n+0}')"
  echo "Expected exactly one valid Developer ID Application signing identity (valid code-signing identities: $valid_count; valid Developer ID Application identities: $developer_count)." >&2
  echo "Check the organization PKCS#12 contains the certificate and its matching private key, and that the certificate is valid for Developer ID Application signing." >&2
  exit 1
fi
unset valid_identities

# Only imported private keys in this ephemeral keychain are authorized; no other
# default keychain or local user identity is modified.
echo "Authorize codesign to use the imported private key"
security set-key-partition-list -S apple-tool:,apple:,codesign: -t private -k "$keychain_password" "$keychain" >/dev/null
unset keychain_password

echo "Sign and verify all universal bundles"
CROSSKIT_SIGN_IDENTITY="$identity" CROSSKIT_SIGN_KEYCHAIN="$keychain" CROSSKIT_SIGN_TIMESTAMP=1 \
  "$src/scripts/codesign-bundle.sh" "$app"
"$src/scripts/verify-bundle.sh" "$app" "$identity"
