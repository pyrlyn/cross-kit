---
title: Architecture
tags:
  - cross-kit
  - architecture
---

# Architecture

CrossKit is split into a sandboxed Xcode extension, a host app that is not sandboxed, and a
shared framework used by both. The extension only moves text; the host app does all process
work. The targets and folders are described in [[Modules]].

## Components

```mermaid
flowchart TD
    Xcode["Xcode"] -->|XcodeKit command| Ext["CrossKitExtension.appex<br/>(sandboxed)"]
    Ext -->|"CFMessagePort group.dev.pyrlyn.CrossKit.bridge<br/>JSON, Content-Length framed"| Host["CrossKit.app<br/>(host, not sandboxed)"]
    Host -->|"stdio, JSON-RPC 2.0"| LSP["Language servers<br/>one per language and workspace root"]
    Host --> Tools["Test runners, build tools,<br/>debuggers, preview renderer"]
    Host -->|Apple Events| Xcode
    Ext -. reads .-> Defaults[("App Group UserDefaults<br/>group.dev.pyrlyn.CrossKit")]
    Host -. reads and writes .-> Defaults
```

| Component | Role |
|---|---|
| Extension (`Sources/CrossKitExtension`) | Receives the menu command, collects the buffer lines and selection, sends one request and applies the returned buffer operations. |
| Bridge (`BridgeClient`, `BridgeServer`) | Request and reply transport between the two processes over a Mach message port. |
| Host app (`Sources/CrossKitApp`) | Menu bar item, settings and result windows; owns `ServerManager` and `BridgeHandler`. |
| Core (`Sources/CrossKitCore`) | Everything shared: protocol models, the editor command engine, LSP client, process management, settings and the test, debug, run, preview and coverage services. |

## Why a host app

Xcode only loads sandboxed extensions, and a sandboxed process cannot start arbitrary binaries.
The host app therefore has the App Sandbox turned off in
[CrossKit.entitlements](../Sources/CrossKitApp/CrossKit.entitlements) and starts the language
servers, runners and debuggers. Both bundles belong to the App Group
`group.dev.pyrlyn.CrossKit`.

## The bridge

- The host serves a `CFMessagePort` named `group.dev.pyrlyn.CrossKit.bridge`. The sandbox lets
  an extension look up Mach port names that start with its App Group identifier. No files or
  sockets are shared.
- Requests and replies are JSON (`BridgeRequest`, `BridgeResponse` in
  [BridgeProtocol.swift](../Sources/CrossKitCore/BridgeProtocol.swift)), framed with the same
  `Content-Length` header that LSP uses.
- `BridgeServer` runs on its own thread and blocks it until the handler finishes, so requests
  are handled one at a time.
- If the port does not exist, `BridgeClient` asks the extension to launch the host app in the
  background and retries the lookup for up to 15 seconds.
- The extension waits 180 seconds for a reply, or the configured test timeout plus 60 seconds
  for commands the engine marks as long-running.

## How a command flows

```mermaid
sequenceDiagram
    participant X as Xcode
    participant E as Extension
    participant H as Host (BridgeHandler)
    participant S as Language server
    X->>E: perform(command, buffer)
    E->>E: check the language is enabled (shared defaults)
    E->>H: BridgeRequest (operation, text, line, character, content UTI)
    H->>X: Apple Events: paths of open source documents
    H->>H: resolve file, language, feature toggle, workspace root
    H->>S: sync the document, then the LSP request
    S-->>H: result
    H-->>E: BridgeResponse
    E->>X: replace lines, set selection, or show an alert
```

1. `SourceEditorCommand` maps the command identifier to an `EditorCommand` and builds an
   `EditorBuffer`. **Open CrossKit Settings** only launches the host app.
2. `EditorCommandEngine` turns the command into a `BridgeOperation`, sends it through a
   `BridgeTransport`, and converts the response into `BufferOperation` values (replace lines,
   select a range) plus an optional message. XcodeKit can only show a message as an error
   alert.
3. In the host, `BridgeHandler` resolves the document. Xcode does not tell an extension the file
   path, so `XcodeDocumentLocator` asks Xcode through Apple Events for its open source documents
   and picks the one whose contents match the buffer, or the one sharing the most lines when the
   buffer has unsaved edits. If no file is found, language features use a scratch file under
   `~/Library/Caches/CrossKit/Scratch`; tests, debugging, build, run, coverage and previews
   need a saved file.
4. The handler rejects the request if the language or the feature is turned off, then routes it:
   test operations to `TestService`, debug to `DebugService`, build and run to `RunService`,
   coverage to `CoverageService`, previews to `PreviewService` (Kotlin) or `InspectService`
   (C++, JavaScript, TypeScript, WebAssembly), and everything else to the language server.
5. Results that have a window (test runs, debug sessions, program runs, previews, inspections,
   coverage reports) are also pushed to `AppModel`, which publishes them to the SwiftUI views.

Annotation text is produced as `// [CrossKit]` internally; for WebAssembly text the engine
rewrites the marker to `;; [CrossKit]` on the way in and out.

## Language server lifecycle

`ServerManager` is an actor that owns one `LSPClient` per language and workspace root.

- **Lazy start.** A server starts on the first request and completes the `initialize` handshake
  before the request is sent.
- **Workspace root.** `WorkspaceResolver` looks for the language's root markers (for example
  `Cargo.toml`, `build.zig`, `settings.gradle.kts`, `CMakeLists.txt`, `package.json`).
- **Binary.** A path chosen in the settings is used as is; otherwise `ServerLocator` detects one.
  The order is in [[settings-and-language-servers#Auto-detection order]].
- **Crashes.** An unexpected exit restarts the server after 1, 2, 4, 8, then 16 seconds. After
  more than five crashes within five minutes it stays stopped and the error is shown in the
  settings window.
- **Idle shutdown.** A monitor checks every 30 seconds and stops servers unused for longer than
  the idle timeout.
- **Status.** Every state change is written to the shared defaults and pushed to the host UI.

## Settings

`SettingsStore` wraps `UserDefaults(suiteName: "group.dev.pyrlyn.CrossKit")`. The host enforces
the settings; the extension reads the same store so it can refuse a command for a disabled
language before contacting the host. Missing keys fall back to built-in defaults.

## Cache directories

| Path | Contents |
|---|---|
| `~/Library/Caches/CrossKit/Scratch` | Scratch projects for buffers whose file could not be found |
| `~/Library/Caches/CrossKit/Debug` | Debug builds of loose files and per-session lldb and jdb command files |
| `~/Library/Caches/CrossKit/Preview` | The Compose preview renderer and rendered PNGs |

## Signing

Xcode's own signing is off in [project.yml](../project.yml) because Xcode refuses App Group
entitlements without a provisioning profile. A post-build script signs the finished bundle
inside-out instead. See [[Build#Signing]].
