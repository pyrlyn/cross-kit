#!/bin/sh
# Signs CrossKit.app inside-out with the right entitlements per bundle.
# Identity: $CROSSKIT_SIGN_IDENTITY (e.g. "Developer ID Application: …"), default ad-hoc "-".
set -eu
identity="${CROSSKIT_SIGN_IDENTITY:--}"
app="${1:-$TARGET_BUILD_DIR/$WRAPPER_NAME}"
src="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
appex="$app/Contents/PlugIns/CrossKitExtension.appex"
# Local/ad-hoc signing remains unchanged. CI opts into a secure timestamp and
# limits identity lookup to its temporary keychain.
sign() {
  # The final argument is always the bundle; no identity private material in logs.
  for bundle do :; done
  printf 'Signing %s\n' "$(basename "$bundle")"
  if [ "${CROSSKIT_SIGN_TIMESTAMP:-0}" = 1 ]; then
    set -- --timestamp "$@"
  else
    set -- --timestamp=none "$@"
  fi
  if [ -n "${CROSSKIT_SIGN_KEYCHAIN:-}" ]; then
    set -- --keychain "$CROSSKIT_SIGN_KEYCHAIN" "$@"
  fi
  codesign --force --sign "$identity" "$@"
}
[ -d "$appex/Contents/Frameworks/XcodeKit.framework" ] && sign "$appex/Contents/Frameworks/XcodeKit.framework"
[ -d "$app/Contents/Frameworks/CrossKitCore.framework" ] && sign "$app/Contents/Frameworks/CrossKitCore.framework"
sign --entitlements "$src/Sources/CrossKitExtension/CrossKitExtension.entitlements" "$appex"
sign --entitlements "$src/Sources/CrossKitApp/CrossKit.entitlements" "$app"
if [ -n "${CROSSKIT_SIGN_KEYCHAIN:-}" ]; then
  echo "Signed $app with the verified CI identity"
else
  echo "Signed $app with identity '$identity'"
fi
