#!/bin/bash
# Verify both architectures, the embedded extension and its entitlements.
set -euo pipefail
app="${1:?Usage: verify-bundle.sh CrossKit.app [certificate SHA-1]}"
identity="${2:-}"
appex="$app/Contents/PlugIns/CrossKitExtension.appex"
core="$app/Contents/Frameworks/CrossKitCore.framework"
kit="$appex/Contents/Frameworks/XcodeKit.framework"

for executable in "$app/Contents/MacOS/CrossKit" "$appex/Contents/MacOS/CrossKitExtension" "$core/CrossKitCore" "$kit/XcodeKit"; do
  [[ -f "$executable" ]]
  # -verify_arch has differing argument parsing across Xcode versions.
  architectures="$(/usr/bin/lipo "$executable" -archs)"
  if [[ " $architectures " != *" arm64 "* || " $architectures " != *" x86_64 "* ]]; then
    echo "Expected arm64 and x86_64 in $executable; found: $architectures" >&2
    exit 1
  fi
done

for bundle in "$core" "$kit" "$appex" "$app"; do
  /usr/bin/codesign --verify --strict --verbose=2 "$bundle"
  if [[ -n "$identity" ]]; then
    # The '=' prefix denotes an inline requirement, not a requirement file path.
    /usr/bin/codesign --verify --strict -R "=certificate leaf = H\"$identity\"" "$bundle"
    details="$(/usr/bin/codesign -d --verbose=4 "$bundle" 2>&1)"
    if ! grep -q '^Authority=Developer ID Application: ' <<<"$details" ||
       ! grep -q '^Timestamp=' <<<"$details"; then
      echo "Expected Developer ID Application authority and secure timestamp: $(basename "$bundle")" >&2
      exit 1
    fi
    echo "Verified expected Developer ID leaf and timestamp: $(basename "$bundle")"
  fi
done
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app"

# Compare the entitlements on the final signed code, not merely the source files.
check_entitlements() {
  local bundle="$1" expected="$2" entitlement_file
  entitlement_file="$(mktemp)"
  if ! /usr/bin/codesign -d --entitlements :- "$bundle" > "$entitlement_file" 2>/dev/null; then
    rm -f "$entitlement_file"
    return 1
  fi
  if ! [[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$entitlement_file")" == "$expected" ]] ||
     ! [[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups:0' "$entitlement_file")" == group.dev.pyrlyn.CrossKit ]]; then
    rm -f "$entitlement_file"
    echo "Unexpected entitlements for $bundle" >&2
    return 1
  fi
  rm -f "$entitlement_file"
}
check_entitlements "$app" false
check_entitlements "$appex" true
