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
printf '%s' "$MACOS_CERTIFICATE" | /usr/bin/base64 -D > "$certificate"
unset MACOS_CERTIFICATE
keychain_password="$(/usr/bin/openssl rand -hex 32)"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$certificate" -k "$keychain" -P "$MACOS_CERTIFICATE_PWD" -T /usr/bin/codesign >/dev/null
unset MACOS_CERTIFICATE_PWD
rm -f "$certificate"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
unset keychain_password

# Refuse a missing/ambiguous or wrong certificate instead of silently ad-hoc signing.
identity="$(security find-identity -v -p codesigning "$keychain" | awk '/"Developer ID Application: / {print $2}')"
if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]]; then
  echo "Expected exactly one valid Developer ID Application identity in the organization certificate." >&2
  exit 1
fi

CROSSKIT_SIGN_IDENTITY="$identity" CROSSKIT_SIGN_KEYCHAIN="$keychain" CROSSKIT_SIGN_TIMESTAMP=1 \
  "$src/scripts/codesign-bundle.sh" "$app"
"$src/scripts/verify-bundle.sh" "$app" "$identity"
