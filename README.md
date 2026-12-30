> [!WARNING]
> **In development.** This project has no stable release yet.

<h1><picture><source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg"><img src="assets/logo.svg" width="32" height="32" align="absmiddle" alt=""></picture> CrossKit</h1>

CrossKit is an Xcode Source Editor Extension that bridges Xcode to Language Server Protocol (LSP) servers for **Kotlin**, **Zig**, **Rust**, **C++**, **JavaScript**, **TypeScript**, and **WebAssembly** text.

## Install (development preview)

There is no published stable GitHub Release or Homebrew cask yet. On macOS, download
an available `CrossKit-macos-universal-<commit>` ZIP and its checksum from a successful
[main-branch GitHub Actions run](https://github.com/pyrlyn/cross-kit/actions/workflows/ci.yml?query=branch%3Amain).
Actions artifacts require a signed-in GitHub account, expire, and are not notarized stable installers.
Verify the checksum and follow [Enable in Xcode](#enable-in-xcode) after extracting the bundle.
Alternatively [view the GitHub source](https://github.com/pyrlyn/cross-kit) and build it below.
The terminal installer requires a published release and is not usable for installation yet.

## Supported languages

| Language | Server | File extensions (default) |
|---|---|---|
| Kotlin | [`kotlin-language-server`](https://github.com/fwcd/kotlin-language-server) | `.kt`, `.kts` |
| Zig | [`zls`](https://github.com/zigtools/zls) | `.zig` |
| Rust | [`rust-analyzer`](https://rust-analyzer.github.io) | `.rs` |
| C++ | [`clangd`](https://clangd.llvm.org) | `.cpp`, `.cc`, `.cxx`, `.c++`, `.hpp`, `.hh`, `.hxx`, `.ipp`, `.tpp` |
| JavaScript | [`typescript-language-server`](https://github.com/typescript-language-server/typescript-language-server) | `.js`, `.mjs`, `.cjs`, `.jsx` |
| TypeScript | `typescript-language-server` (or TypeScript 7's `tsc --lsp`) | `.ts`, `.mts`, `.cts`, `.tsx` |
| WebAssembly | [`wat_server`](https://github.com/g-plane/wasm-language-tools) | `.wat`, `.wast` |

It provides completion, go to definition, find references, diagnostics, and hover info as **Editor › CrossKit** menu commands, which you can bind to keys. It also runs tests with each language's native runner (`zig test` / `zig build test`, `cargo test` / `cargo nextest`, JUnit 5 through Gradle) starts debug sessions (lldb-dap, lldb, CodeLLDB, or JDWP with jdb), builds and runs programs, handles Kotlin Multiplatform JVM and Kotlin/Native targets, renders Compose Multiplatform `@Preview` functions in a Preview window, and approximates Code Lens, inlay hints, and ErrorLens with `// [CrossKit]` comments. C++ (CMake/CTest with GoogleTest or Catch2, lldb-dap), JavaScript/TypeScript (Vitest, Jest, node:test, bun; the Node.js inspector), and WebAssembly (wasmtime, a Node.js harness, `.wast` scripts) also get code coverage in a Coverage window (llvm-cov, V8/istanbul LCOV, instrumented WAT) and file inspections in the Preview window (assembly, symbols, emitted JavaScript, WAT, hex). Source files are shown with macOS-style document icons in CrossKit's windows. A detailed user guide is in [docs/GUIDE.md](docs/GUIDE.md). Everything is configured in a native settings window, so you never edit a config file. CrossKit makes no network calls; it only launches local server binaries.

## How it works

```
Xcode ──XcodeKit──▶ CrossKitExtension.appex (sandboxed)
                         │  CFMessagePort "group.dev.pyrlyn.CrossKit.bridge" (JSON, Content-Length framed)
                         ▼
                    CrossKit.app (host, not sandboxed, menu bar + settings window)
                         │  stdio, JSON-RPC 2.0 with LSP Content-Length framing
                         ▼
          kotlin-language-server / zls / rust-analyzer (one per language + workspace root)
```

* **Why a host app?** Apple requires one to ship the extension. Xcode also only loads *sandboxed* extensions, and a sandboxed process cannot spawn arbitrary binaries. So all process management lives in the host app, which is deliberately **not sandboxed**. The extension only collects the buffer and the cursor, sends a request, and applies the resulting edits.
* **IPC.** The extension and the host share the App Group `group.dev.pyrlyn.CrossKit`. The sandbox lets the extension look up Mach ports prefixed with that group, so the host serves a `CFMessagePort` named `group.dev.pyrlyn.CrossKit.bridge`. No files or sockets are shared, which keeps macOS container-protection prompts out of the way. If the host is not running, the extension launches it in the background.
* **Settings.** They live in `UserDefaults(suiteName: "group.dev.pyrlyn.CrossKit")`, the shared App Group store. The host enforces them, and the extension reads the same store. Defaults are built in: every language is on, every feature is on, binaries are auto-detected, and idle servers stop after 15 minutes.
* **Server lifecycle** (`ServerManager`):
  * A server starts lazily on the first request for its language and workspace root, then completes the `initialize`/`initialized` handshake.
  * Workspace roots are detected from `Cargo.toml`, `build.zig`, `settings.gradle(.kts)`, `build.gradle(.kts)`, or `pom.xml`, then from `.git`, then from the file's folder.
  * A crashed server restarts with exponential backoff (1, 2, 4, 8, 16 s). After 5 crashes in 5 minutes it stays down and the error appears in settings.
  * Idle servers shut down after the configured timeout.
  * Shutdown is clean: `shutdown` → `exit`, then SIGTERM, then SIGKILL. Each server runs in its own process group, so helpers such as rust-analyzer's proc-macro server or zls's `zig build` runner are reaped too. Quitting the host stops everything.

## Build

You need Xcode 16 or later (tested with Xcode 27.2 on macOS 27). The project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen), pinned in `.mise.toml`. The generated `CrossKit.xcodeproj` is committed, so you only need XcodeGen when you change `project.yml`.

```sh
scripts/generate.sh                     # regenerate CrossKit.xcodeproj (optional)
xcodebuild -project CrossKit.xcodeproj -scheme CrossKit -configuration Release \
  -derivedDataPath build/DerivedData build
scripts/test.sh                         # unit + end-to-end tests
```

**Signing.** Xcode refuses App Group entitlements without a provisioning profile, so Xcode's own signing is turned off (`CODE_SIGNING_ALLOWED=NO`). Instead, `scripts/codesign-bundle.sh` signs the finished app inside-out with the right entitlements, ad-hoc (`-`) by default. To sign with your certificate, set an identity:

```sh
CROSSKIT_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" xcodebuild … build
```

### CI builds

GitHub Actions builds and tests CrossKit on macOS for each pull request, then creates a universal
(Apple Silicon and Intel) Release app. Pull requests run only ad-hoc signing; signing secrets
are never provided to the PR job's steps.

On each push to `main` (or manual CI run on `main`), the verified build is signed inside-out
using the organization’s existing `MACOS_CERTIFICATE` (base64 PKCS#12) and
`MACOS_CERTIFICATE_PWD` secrets. CI requires a valid Developer ID Application certificate;
missing credentials or signature verification failures fail the job. Download the signed
`CrossKit-macos-universal-<commit>` artifact from that successful Actions run. It contains
a ZIP preserving the app bundle and a SHA-256 checksum; extract the ZIP before installation.

These signed CI artifacts are separate from stable releases. They are not notarized installers.
Gatekeeper acceptance and Xcode extension activation require separate real-machine testing;
App Store Connect notarization is not configured by this workflow.

### Stable releases

No stable release is published yet. Once a stable release is published, its universal ZIP and SHA-256 checksum will be available from [GitHub Releases](https://github.com/pyrlyn/cross-kit/releases).

Maintainers: run **Actions → Release → Run workflow** from `main`. Select `initial` once to publish
the configured app version (currently 1.0.0), or choose `major`, `minor`, or `patch` to increment the
highest existing stable `vX.Y.Z` tag. Keep `dry_run` enabled for a signed build without publication;
disable it explicitly to publish. No push or tag automatically starts a public release.

The workflow tests, builds and signs the versioned app using the same CI path. It checks the app,
extension and core version fields, verifies the ZIP checksum, creates a non-overwriting annotated
tag at the tested main commit, uploads both assets to a draft and compares the downloaded copies
before publication. If main/tags change during the build, or a tag/release already exists, it fails
instead of overwriting. If interrupted after tag creation, inspect that tag and any draft before
retrying; do not blindly bump again.

## Install and manage from the terminal

The repository includes the `crosskit` CLI. Installation through it will work once a signed stable release is published; no local Xcode build or elevated privileges will then be needed. The following commands describe that future release-install path from a checked-out copy of this repository:

```sh
./scripts/crosskit install --enable --open
./scripts/crosskit status
./scripts/crosskit uninstall
```

To use the short `crosskit` command anywhere, copy the reviewed script onto your own PATH
(for example, `mkdir -p ~/.local/bin && install -m 755 scripts/crosskit ~/.local/bin/crosskit`
if `~/.local/bin` is on PATH). The script does not edit shell profiles.

- `crosskit install` downloads the latest stable GitHub Release; running it again updates the
  app. Use `--version v1.0.0` to select a particular published stable release.
- The ZIP and SHA-256 are checked before extraction, and all signed components must match
  CrossKit's Developer ID team and bundle IDs. App, extension and Core versions must match the
  release tag. If no public release exists yet, installation fails clearly.
- The app goes into `~/Applications/CrossKit.app`. Only that exact, receipt-matched installation
  is updated or removed; an unrelated manual copy is never adopted or overwritten.
- Both install and uninstall accept `--dry-run`. Uninstall unregisters only the managed extension
  path and preserves the app's settings and other copies. Quit CrossKit and Xcode before updating
  or uninstalling; the CLI does not terminate either app.
- `--enable` explicitly requests the current user's PlugInKit election only when the matching
  extension is unique. This is a registry/election operation, not proof Xcode will load it.
  `--open` requests normal app launch. macOS may still require first-launch approval,
  extension activation, and Automation permission; the script does not change Gatekeeper,
  quarantine, SIP, or TCC. If the signed but not notarized app cannot be opened, review
  [Apple's guidance](https://support.apple.com/en-us/102445) and make the decision yourself.
- The `crosskit lsp` command family is planned separately ([roadmap #16](https://github.com/pyrlyn/cross-kit/issues/16));
  language-server management is not implemented by this installer.

## Enable in Xcode

1. If using the CLI, open `~/Applications/CrossKit.app` once. For a manual development build,
   copy `build/DerivedData/Build/Products/Release/CrossKit.app` to `/Applications` and open it.
   A menu bar icon appears.
2. Go to **System Settings › General › Login Items & Extensions**, find **Xcode Source Editor** (or **Extensions › Xcode Source Editor**), and enable **CrossKit**. The **Open Extensions Settings…** button in CrossKit opens this pane.
3. Restart Xcode. The commands appear under **Editor › CrossKit**. Bind keys in **Xcode › Settings › Key Bindings** by searching for "CrossKit".
4. The first time you run a command, macOS asks whether CrossKit may control Xcode. Allow it so CrossKit can tell which file is being edited (see Limitations).

## Documentation

The documentation is an Obsidian vault that starts at [docs/Home.md](docs/Home.md).

A detailed user guide is in [docs/GUIDE.md](docs/GUIDE.md). The README sections that used to follow are now:

- [Settings and language servers](docs/settings-and-language-servers.md)
- [Commands](docs/commands.md)
- [Testing, debugging and previews](docs/testing-and-debugging.md)
- [Limitations](docs/limitations.md)
- [Tests](docs/tests.md)
- [Layout](docs/layout.md)
