#!/bin/bash
# Real PlugInKit API integration using only a disposable GitHub-hosted PR runner.
# A `/ci` comment on a pull request starts a manual run on its branch, never on main.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" = true && "${RUNNER_ENVIRONMENT:-}" = github-hosted &&
   ( "${GITHUB_EVENT_NAME:-}" = pull_request ||
     ( "${GITHUB_EVENT_NAME:-}" = workflow_dispatch && "${GITHUB_REF:-}" != refs/heads/main ) ) &&
   "$(uname -s)" = Darwin && "$(id -u)" != 0 ]] || {
  echo "This registry-mutating test must run on a disposable GitHub-hosted macOS PR runner." >&2
  exit 1
}
[[ -n "${RUNNER_TEMP:-}" && -d "$RUNNER_TEMP" ]] || exit 1
# shellcheck source=scripts/crosskit
source "$(dirname "$0")/crosskit"
app="$RUNNER_TEMP/CrossKitBuild/Build/Products/Release/CrossKit.app"
extension="$app/Contents/PlugIns/CrossKitExtension.appex"
[[ -d "$app" && ! -L "$app" && -d "$extension" && ! -L "$extension" ]] || fail "expected the disposable CI build"
/usr/bin/codesign --verify --deep --strict "$app"
# Development signature is ONLY a test fixture; never relax production trust.
if verify_bundle "$app"; then fail "expected an ad-hoc fixture, not a trusted distribution app"; fi
read_matches || fail "cannot query runner registry"
printf 'Initial fixture registry matches=%s exact=%s use=%s\n%s\n' "$matches" "$exact_matches" "$elected" "$match_output"
[[ "$matches" = "$exact_matches" && "$matches" -le 1 && "$elected" = 0 ]] ||
  fail "unexpected pre-existing or elected registry entries; no mutation attempted"
removed=""
# shellcheck disable=SC2329 # Invoked by EXIT trap.
cleanup_fixture() {
  local result=$?
  trap - EXIT
  set +e
  # This is the disposable runner's test identifier only. Restore its default
  # election if we can still prove no other physical instance is affected.
  if read_matches && [[ "$matches" = "$exact_matches" && "$matches" -le 1 ]]; then
    /usr/bin/pluginkit -e default -p "$EXT_POINT" -i "$EXT_ID" || result=1
    /usr/bin/pluginkit -r "$extension" || true
  else
    echo "Unexpected registry state during teardown; leaving it to runner disposal." >&2
    result=1
  fi
  if [[ -n "$removed" ]]; then
    mv -- "$removed" "$app" || result=1
  fi
  exit "$result"
}
trap cleanup_fixture EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
register_extension || fail "real registry did not confirm registration"
[[ "$matches" = 1 && "$exact_matches" = 1 ]] || fail "unexpected physical matches"
enable_extension || fail "real registry did not confirm explicit use election"
[[ "$elected" = 1 ]] || fail "use election not observed"
# Restore the runner's neutral election before removing only this path.
/usr/bin/pluginkit -e default -p "$EXT_POINT" -i "$EXT_ID"
read_matches && [[ "$matches" = 1 && "$exact_matches" = 1 && "$elected" = 0 ]] || fail "default election not observed"
unregister_extension || fail "actual exact-path unregister failed"
# Removing the app is the normal next step after uninstall. Move it to a
# non-bundle name in the same disposable build directory, never launch it.
removed="${app%.app}.fixture-removed"
[[ ! -e "$removed" && ! -L "$removed" ]] || fail "unexpected fixture destination"
mv -- "$app" "$removed"
for _ in {1..10}; do
  if read_matches && [[ "$matches" = 0 && "$exact_matches" = 0 ]]; then
    echo "Verified actual PlugInKit unique registration, use/default elections, exact unregistration and absence after removal."
    exit 0
  fi
  sleep 1
done
fail "actual registry still contains a match after fixture removal"
