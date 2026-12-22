#!/bin/bash
# Isolated lifecycle tests: real filesystem operations in a disposable HOME,
# mocked download/signature/PlugInKit only. Never uses the real plugin registry.
set -euo pipefail
cd "$(dirname "$0")/.."
cli="$PWD/scripts/crosskit"
root="$(mktemp -d "${TMPDIR:-/tmp}/crosskit-cli-test.XXXXXX")"
trap 'rm -rf -- "$root"' EXIT
fixture="$root/run-fixture"
cat > "$fixture" <<'FIXTURE'
#!/bin/bash
set -euo pipefail
source "$CLI"
verify_bundle() {
  [[ -f "$1/signature.ok" && -f "$1/Contents/MacOS/CrossKit" ]]
}
download_release() {
  selected_tag="${1:-v1.0.0}"
  local candidate="$scratch/extracted/CrossKit.app"
  mkdir -p "$candidate/Contents/MacOS" "$candidate/Contents/PlugIns/CrossKitExtension.appex"
  printf '%s' "$selected_tag" > "$candidate/Contents/MacOS/CrossKit"
  touch "$candidate/signature.ok"
}
plugin_command() {
  local registry="$HOME/plugin-registry" events="$HOME/plugin-events"
  case "$1" in
    -a)
      echo add >> "$events"
      # First install: PlugInKit accepts the call but drops the extension.
      if [[ -f "$HOME/drop-next-add" ]]; then rm "$HOME/drop-next-add"; return; fi
      printf '%s\n' "$2" > "$registry" ;;
    -r) [[ "$(cat "$registry")" = "$2" ]] || return 1; rm "$registry"; echo remove >> "$events" ;;
    -e) touch "$HOME/elected"; echo election >> "$events" ;;
    -m)
      if [[ -f "$registry" ]]; then
        local prefix=' '
        [[ ! -f "$HOME/elected" ]] || prefix=+
        printf '%s    dev.pyrlyn.CrossKit.Extension(1.0.0)\tUUID\t2026-12-04 10:00:00 +0000\t%s\n' "$prefix" "$(cat "$registry")"
        if [[ "${DUPLICATE:-0}" = 1 ]]; then
          printf '  dev.pyrlyn.CrossKit.Extension(1.0.0) OTHER /other/CrossKitExtension.appex\n'
        fi
      else
        echo '  (no matches)'
      fi ;;
    *) return 1 ;;
  esac
}
mv() {
  # Simulate a failed receipt commit, not a real permission or disk change.
  if [[ "${FAIL_RECEIPT:-0}" = 1 && "$1" = -f ]]; then return 1; fi
  command mv "$@"
}
main "$@"
FIXTURE
chmod +x "$fixture"
home="$root/home"
mkdir "$home"
run() { HOME="$home" CLI="$cli" "$fixture" "$@"; }
reject() {
  if run "$@" > "$root/rejected.log" 2>&1; then
    echo "Expected rejection: $*" >&2; exit 1
  fi
}
app="$home/Applications/CrossKit.app"
receipt="$home/Library/Application Support/CrossKitInstaller/managed-v1"
settings="$home/Library/Application Support/CrossKit/settings.txt"

run install --dry-run --enable
[[ ! -e "$home/Applications" && ! -e "$home/Library" && ! -e "$home/plugin-events" ]]
run uninstall --dry-run
echo "PASS absent and dry-run"

mkdir -p "$(dirname "$settings")"
echo keep > "$settings"
run install --enable
[[ "$(cat "$app/Contents/MacOS/CrossKit")" = v1.0.0 && -f "$receipt" ]]
[[ "$(cat "$home/plugin-events")" = $'add\nelection' ]]
run status
run install --version 1.1.0
[[ "$(cat "$app/Contents/MacOS/CrossKit")" = v1.1.0 ]]
old_receipt="$(cat "$receipt")"
echo "PASS install, explicit election, status, update"

FAIL_RECEIPT=1 reject install --version 1.2.0
[[ "$(cat "$app/Contents/MacOS/CrossKit")" = v1.1.0 && "$(cat "$receipt")" = "$old_receipt" ]]
echo "PASS failed receipt rollback"

rm "$home/elected"
before="$(grep -c '^election$' "$home/plugin-events")"
DUPLICATE=1 run install --enable
[[ "$(grep -c '^election$' "$home/plugin-events")" = "$before" ]]
echo "PASS duplicate election refused"

run uninstall --dry-run
[[ -d "$app" && -f "$receipt" ]]
run uninstall
[[ ! -e "$app" && ! -e "$receipt" && "$(cat "$settings")" = keep ]]
grep -Fxq remove "$home/plugin-events"
run uninstall
rm "$home/plugin-events"
touch "$home/drop-next-add"
run install > "$root/retry.log"
grep -Fq "Registered CrossKit's exact extension path" "$root/retry.log"
[[ "$(cat "$home/plugin-events")" = $'add\nadd' ]]
run uninstall
echo "PASS registration retried after a dropped first add"
echo "PASS exact unregistration, removal, preserved settings, idempotent uninstall"

mkdir -p "$app/Contents/MacOS"
echo unmanaged > "$app/Contents/MacOS/CrossKit"
touch "$app/signature.ok"
reject install
reject uninstall
[[ "$(cat "$app/Contents/MacOS/CrossKit")" = unmanaged ]]
rm -rf "$app"
run install
echo tampered > "$app/Contents/MacOS/CrossKit"
reject uninstall
[[ "$(cat "$app/Contents/MacOS/CrossKit")" = tampered ]]
rm -rf "$app"
mkdir "$root/unrelated"
ln -s "$root/unrelated" "$app"
reject uninstall
[[ -d "$root/unrelated" && -L "$app" ]]
echo "PASS unmanaged, modified receipt, symlink protected"
reject install --version v01.0.0
reject uninstall --enable
reject lsp list
echo "PASS invalid arguments and unimplemented LSP rejected"

# Exercise the actual download/checksum/archive parser with local synthetic
# release files. The HTTP and signature functions are mocked; tar is real.
download_fixture="$root/download-fixture"
cat > "$download_fixture" <<'DOWNLOAD'
#!/bin/bash
set -euo pipefail
source "$CLI"
scratch="$HOME/scratch"
mkdir "$scratch"
curl_release() {
  local url="" target=""
  while [[ "$#" != 0 ]]; do
    case "$1" in
      --max-filesize) shift ;;
      -o) shift; target="$1" ;;
      https://*) url="$1" ;;
    esac
    shift
  done
  [[ -n "$target" && -n "$url" ]]
  if [[ "$url" == */releases/latest ]]; then
    cp "$ASSETS/latest.json" "$target"
  else
    cp "$ASSETS/${url##*/}" "$target"
  fi
}
verify_bundle() { [[ -f "$1/Contents/MacOS/CrossKit" && "$2" = 1.0.0 ]]; }
download_release ""
[[ "$selected_tag" = v1.0.0 ]]
DOWNLOAD
chmod +x "$download_fixture"
assets="$root/assets"
mkdir -p "$assets/tree/CrossKit.app/Contents/MacOS"
printf 'mock app' > "$assets/tree/CrossKit.app/Contents/MacOS/CrossKit"
printf '{"tag_name":"v1.0.0"}' > "$assets/latest.json"
zip=CrossKit-v1.0.0-macos-universal.zip
/usr/bin/ditto -c -k --keepParent "$assets/tree/CrossKit.app" "$assets/$zip"
(cd "$assets" && /usr/bin/shasum -a 256 "$zip" > "$zip.sha256")
run_download() {
  local test_home
  test_home="$(mktemp -d "$root/download-home.XXXXXX")"
  HOME="$test_home" CLI="$cli" ASSETS="$assets" "$download_fixture"
}
run_download
echo "PASS release lookup, exact checksum and archive extraction"
printf '%064d  %s
' 0 "$zip" > "$assets/$zip.sha256"
if run_download > "$root/rejected.log" 2>&1; then exit 1; fi
grep -Fq 'release checksum mismatch' "$root/rejected.log"
echo "PASS bad checksum rejected"
echo stray > "$assets/tree/stray.txt"
(cd "$assets/tree" && /usr/bin/zip -qr "$assets/$zip" stray.txt)
(cd "$assets" && /usr/bin/shasum -a 256 "$zip" > "$zip.sha256")
if run_download > "$root/rejected.log" 2>&1; then exit 1; fi
grep -Fq 'unexpected archive member' "$root/rejected.log"
echo "PASS unexpected archive content rejected"
