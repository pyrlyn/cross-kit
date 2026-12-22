---
title: Modules
tags:
  - cross-kit
  - module
---

# Modules

The Xcode project has four targets, all defined in [project.yml](../project.yml) and built by
the `CrossKit` scheme. How they work together is in [[Architecture]]; the short tree is in
[[layout]].

| Target | Type | Bundle identifier | Sources |
|---|---|---|---|
| `CrossKitCore` | framework | `dev.pyrlyn.CrossKit.Core` | [Sources/CrossKitCore](../Sources/CrossKitCore) |
| `CrossKit` | application | `dev.pyrlyn.CrossKit` | [Sources/CrossKitApp](../Sources/CrossKitApp) |
| `CrossKitExtension` | Xcode extension | `dev.pyrlyn.CrossKit.Extension` | [Sources/CrossKitExtension](../Sources/CrossKitExtension) |
| `CrossKitCoreTests` | unit-test bundle | `dev.pyrlyn.CrossKit.CoreTests` | [Tests/CrossKitCoreTests](../Tests/CrossKitCoreTests) |

The app embeds the framework and the extension. The extension links the framework without
embedding it and finds it through its runpath in the app bundle. None of the targets uses a
Swift package.

## CrossKitCore

The shared framework. It imports only Apple frameworks and holds everything that does not need
XcodeKit or SwiftUI, which is why the tests can cover it without Xcode's editor.

### Bridge and editor

| File | Main types | Purpose |
|---|---|---|
| [EditorCommandEngine.swift](../Sources/CrossKitCore/EditorCommandEngine.swift) | `EditorCommand`, `EditorCommandEngine`, `EditorBuffer`, `BufferOperation`, `BridgeTransport` | Maps each menu command to a bridge operation and turns the response into buffer edits and a message. |
| [BridgeProtocol.swift](../Sources/CrossKitCore/BridgeProtocol.swift) | `BridgeOperation`, `BridgeRequest`, `BridgeResponse`, `LSPConvert` | The request and response models, and conversion of raw LSP results into them. |
| [BridgePort.swift](../Sources/CrossKitCore/BridgePort.swift) | `BridgeServer`, `BridgeClient` | The `CFMessagePort` transport: host side and extension side. |
| [BridgeHandler.swift](../Sources/CrossKitCore/BridgeHandler.swift) | `BridgeHandler` | Host-side handling: resolves the document and language, enforces settings, routes to a service or the language server. |
| [Annotations/InlineAnnotations.swift](../Sources/CrossKitCore/Annotations/InlineAnnotations.swift) | `InlineAnnotations`, `InlineKind`, `InlineAnnotationOptions` | Placement of code lens, inlay hint and ErrorLens comments. |

### Language servers and processes

| File | Main types | Purpose |
|---|---|---|
| [Language.swift](../Sources/CrossKitCore/Language.swift) | `Language`, `Feature` | The seven languages (file extensions, server binary name, root markers) and the per-language feature toggles. |
| [ServerManager.swift](../Sources/CrossKitCore/ServerManager.swift) | `ServerManager`, `BridgeError` | Actor that starts, restarts, idles out and stops servers, one per language and workspace root. |
| [LSPClient.swift](../Sources/CrossKitCore/LSPClient.swift) | `LSPClient` | One language-server connection over stdio. |
| [JSONRPC.swift](../Sources/CrossKitCore/JSONRPC.swift), [JSONValue.swift](../Sources/CrossKitCore/JSONValue.swift), [MessageFraming.swift](../Sources/CrossKitCore/MessageFraming.swift) | `RPCMessage`, `JSONValue`, `MessageFramer`, `FrameDecoder` | JSON-RPC messages and `Content-Length` framing, shared by LSP and the bridge. |
| [ChildProcess.swift](../Sources/CrossKitCore/ChildProcess.swift) | `ChildProcess`, `ProcessRegistry` | Child process management. |
| [ServerLocator.swift](../Sources/CrossKitCore/ServerLocator.swift) | `ServerLocator`, `ServerEnvironment`, `WorkspaceResolver` | Server binary auto-detection, the environment passed to servers, and workspace root and scratch file resolution. |
| [Toolchains/ToolFinder.swift](../Sources/CrossKitCore/Toolchains/ToolFinder.swift) | `ToolFinder`, `ServerLaunch` | Finding toolchain binaries and resolving the executable and arguments a server is started with. |
| [SettingsStore.swift](../Sources/CrossKitCore/SettingsStore.swift) | `SettingsStore`, `ServerStatus` | All settings and the last server status, in the App Group defaults. |
| [SharedPaths.swift](../Sources/CrossKitCore/SharedPaths.swift) | `SharedPaths` | App Group identifier, bridge port name and cache directories. |

### Feature services

| Folder | Main types | Purpose |
|---|---|---|
| [Testing](../Sources/CrossKitCore/Testing) | `TestDiscovery`, `TestRunnerResolver`, `TestExecutor`, `TestService`, `TestResultParser`, `CppTesting`, `JSTesting`, `WasmTesting` | Test discovery, runner selection and command construction, execution and result parsing. |
| [Debugging](../Sources/CrossKitCore/Debugging) | `DebuggerLocator`, `LaunchPlanner`, `LaunchConfiguration`, `DebugService`, `DebugSession`, `DAPClient`, `CDPClient` | Debugger detection, launch planning, and debug sessions over the Debug Adapter Protocol and the Chrome DevTools Protocol. |
| [Running](../Sources/CrossKitCore/Running) | `RunService`, `ProgramRun` | Build Project and Run File. |
| [Kotlin](../Sources/CrossKitCore/Kotlin) | `KotlinProject`, `KotlinTargetInfo`, `KotlinTargetChoice` | Kotlin Multiplatform target parsing and selection. |
| [Preview](../Sources/CrossKitCore/Preview) | `PreviewDiscovery`, `PreviewService`, `PreviewRendererSource`, `InspectService` | `@Preview` discovery, the embedded renderer source, preview rendering and file inspections. |
| [Coverage](../Sources/CrossKitCore/Coverage) | `CoverageService`, `CoverageReport`, `LCOVParser`, `WatCoverage` | Coverage runs and collection from LCOV, llvm-cov and WAT counters. |
| [Wasm](../Sources/CrossKitCore/Wasm) | `WatSource`, `WatInstrumenter`, `WasmBinary`, `WasmHarness` | WAT scanning and instrumentation, the `.wasm` reader and the Node.js harness. |
| [Icons](../Sources/CrossKitCore/Icons) | `FileIconStyle` | Badge and colours per file type. |

### Language server management

Work in progress for issue #16; see [[lsp-manager-core]], [[lsp-provider-metadata]] and
[[lsp-wat-staging]].

| File | Main types |
|---|---|
| [LanguageServerManagement.swift](../Sources/CrossKitCore/LanguageServerManagement.swift) | `LanguageServerRegistry`, `LanguageServerDiscovery`, `LanguageServerManagement`, `LanguageServerInstallPlan` |
| [LanguageServerCatalog.swift](../Sources/CrossKitCore/LanguageServerCatalog.swift) | `LanguageServerReleaseMetadata` |
| [LanguageServerCommands.swift](../Sources/CrossKitCore/LanguageServerCommands.swift) | `LanguageServerCommandParser`, `LanguageServerCommandService` |
| [WATArtifactStaging.swift](../Sources/CrossKitCore/WATArtifactStaging.swift) | `WATStagingPlan`, `WATStagingConsent`, `WATArtifactStager` |

## CrossKit (host app)

A SwiftUI app with a menu bar item. It depends on `CrossKitCore`.

| File | Purpose |
|---|---|
| [CrossKitApp.swift](../Sources/CrossKitApp/CrossKitApp.swift) | Entry point (`@main`): the Settings and Test Results windows, the menu bar menu, and the app delegate that starts the bridge at launch and shuts servers down at quit. |
| [AppModel.swift](../Sources/CrossKitApp/AppModel.swift) and its `+Features`, `+Inspection` extensions | The main-actor model: creates `ServerManager`, `BridgeHandler` and `BridgeServer`, and publishes statuses, test runs, debug sessions, program runs, previews and coverage reports to the views. |
| [SettingsView.swift](../Sources/CrossKitApp/SettingsView.swift) | The settings window: per-language sections, test, debug and Kotlin target settings, inline annotations, launch configurations. |
| [TestResultsView.swift](../Sources/CrossKitApp/TestResultsView.swift), [DebuggerView.swift](../Sources/CrossKitApp/DebuggerView.swift), [RunView.swift](../Sources/CrossKitApp/RunView.swift), [PreviewView.swift](../Sources/CrossKitApp/PreviewView.swift), [CoverageView.swift](../Sources/CrossKitApp/CoverageView.swift) | The result windows. |
| [XcodeDocumentLocator.swift](../Sources/CrossKitApp/XcodeDocumentLocator.swift) | Finds the edited file through Apple Events and opens locations in Xcode with `xed --line`. |
| [FileIconView.swift](../Sources/CrossKitApp/FileIconView.swift) | Draws the document icons used in CrossKit's windows. |

## CrossKitExtension

One file, [SourceEditorExtension.swift](../Sources/CrossKitExtension/SourceEditorExtension.swift):

- `SourceEditorExtension` launches the host app in the background when the extension loads.
- `SourceEditorCommand` handles every menu command: it builds the buffer, runs
  `EditorCommandEngine` with a `BridgeClient`, and applies the buffer operations.
- `HostLauncher` locates and opens the enclosing `CrossKit.app`.

The 22 menu commands are declared in the extension's `Info.plist` section of
[project.yml](../project.yml); their identifiers end with the `EditorCommand` case name. The
target links `XcodeKit` and copies `XcodeKit.framework` into the extension at build time.

## CrossKitCoreTests

XCTest unit and end-to-end suites for `CrossKitCore`. What each file covers is in [[tests]].

## Scripts

| Script | Purpose |
|---|---|
| [scripts/generate.sh](../scripts/generate.sh) | Regenerates `CrossKit.xcodeproj` from `project.yml` with XcodeGen. |
| [scripts/test.sh](../scripts/test.sh) | Builds and runs the test target with `xcodebuild test`. |
| [scripts/build-universal.sh](../scripts/build-universal.sh) | Universal Release build; checks the version fields of the app, extension and core. |
| [scripts/codesign-bundle.sh](../scripts/codesign-bundle.sh) | Signs the app bundle inside-out; runs as a post-build phase of the app target. |
| [scripts/ci-sign-bundle.sh](../scripts/ci-sign-bundle.sh) | Developer ID signing; refuses to run outside a trusted CI run on `main`. |
| [scripts/verify-bundle.sh](../scripts/verify-bundle.sh) | Verifies both architectures, the embedded extension and its entitlements. |
| [scripts/crosskit](../scripts/crosskit) | The user-level installer: `install`, `uninstall`, `status`. |
| [scripts/test-crosskit-cli.sh](../scripts/test-crosskit-cli.sh) | Installer lifecycle tests in a disposable home directory with mocked downloads, signatures and PlugInKit. |
| [scripts/test-pluginkit-hosted.sh](../scripts/test-pluginkit-hosted.sh) | PlugInKit registry test; runs only on a GitHub-hosted pull-request runner. |
| [scripts/release_version.py](../scripts/release_version.py), [scripts/test_release_version.py](../scripts/test_release_version.py) | Release version planning and its tests. |
| [scripts/probe-wat-artifact.py](../scripts/probe-wat-artifact.py) | Downloads the pinned `wat_server` archive for the WAT probe workflow. |
