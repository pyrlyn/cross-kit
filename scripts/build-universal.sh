#!/bin/bash
# Common CI and versioned release build; CI later replaces ad-hoc with Developer ID signing.
set -euo pipefail
cd "$(dirname "$0")/.."
derived="${1:?Usage: build-universal.sh derived-data [release-version build-number]}"
version="${2:-}"
build_number="${3:-}"
# Regular CI verifies the configured app version too; release builds override it.
if [[ -z "$version" && -z "$build_number" ]]; then
  version="$(python3 -B -c 'from scripts.release_version import project_version; print(project_version(open("project.yml").read()))')"
  build_number="$(sed -nE 's/^[[:space:]]*CURRENT_PROJECT_VERSION:[[:space:]]*"?([1-9][0-9]*)"?[[:space:]]*$/\1/p' project.yml)"
fi
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ||
      ! "$build_number" =~ ^[1-9][0-9]*$ ]]; then
  echo "Invalid release version or build number" >&2
  exit 1
fi
settings=(ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build_number")

xcodebuild -project CrossKit.xcodeproj -scheme CrossKit -configuration Release \
  -derivedDataPath "$derived" "${settings[@]}" build

app="$derived/Build/Products/Release/CrossKit.app"
for plist in "$app/Contents/Info.plist" \
             "$app/Contents/PlugIns/CrossKitExtension.appex/Contents/Info.plist" \
             "$app/Contents/Frameworks/CrossKitCore.framework/Resources/Info.plist"; do
  actual_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
  actual_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
  if [[ "$actual_version" != "$version" || "$actual_build" != "$build_number" ]]; then
    echo "Bundle version mismatch: $plist ($actual_version/$actual_build, expected $version/$build_number)" >&2
    exit 1
  fi
done
echo "Verified release version $version / build $build_number in app, extension and core"
