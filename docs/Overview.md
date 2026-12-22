---
title: Overview
tags:
  - cross-kit
  - overview
---

# Overview

CrossKit is an Xcode Source Editor Extension with a companion host app. It lets you work on
Kotlin, Zig, Rust, C++, JavaScript, TypeScript and WebAssembly text (`.wat`, `.wast`) files in
Xcode by forwarding editor commands to each language's own tools: a Language Server Protocol
server, the native test runner, a debugger and the build tool.

It is for people who keep a project in Xcode but have sources in these languages next to Swift,
and want completion, navigation, diagnostics, test runs and debugging without leaving the editor.

## What it consists of

- **CrossKit.app**, the host app. It runs in the menu bar, owns the settings and result windows,
  and starts every external process.
- **CrossKit Extension**, the sandboxed Xcode extension. It adds the **Editor › CrossKit** menu,
  sends the buffer and cursor to the host and applies the edits that come back.
- **`scripts/crosskit`**, a shell installer that downloads, verifies, installs, updates and
  removes a signed release under `~/Applications`.

How the parts talk to each other is in [[Architecture]]. The code layout is in [[Modules]].

## What works today

Everything below is implemented in `Sources/` and exercised by the suites listed in [[tests]].

| Area | What it does |
|---|---|
| Language features | Completion, go to definition, find references, hover and diagnostics through the language server. See [[commands]]. |
| Tests | Test discovery, run a file or the test at the cursor, results in the Test Results window. |
| Debugging | Debug a file or a single test with a breakpoint on the cursor line. |
| Build and run | Build Project and Run File, listed in the Run window. |
| Kotlin targets | Kotlin Multiplatform JVM and Kotlin/Native targets read from `build.gradle(.kts)`. |
| Compose previews | `@Preview` functions rendered to PNG on the desktop JVM. |
| Inline annotations | Code lenses, inlay hints and ErrorLens written as `// [CrossKit]` comments. |
| Coverage and inspections | Coverage runs and file inspection tabs for C++, JavaScript, TypeScript and WebAssembly. |
| Settings | A native settings window; values are stored in the shared App Group defaults. |
| Installer | `crosskit install`, `status` and `uninstall` for published releases. |

The per-language runners, debuggers and tools are listed in [[testing-and-debugging]] and, in
full detail, in the [[GUIDE|user guide]].

XcodeKit only lets an extension edit the buffer and show an alert, so results appear as editor
edits, removable comment lines, alerts and host-app windows. See [[limitations]].

## What is planned

Managing language servers from CrossKit (issue #16) is in progress and not usable yet:

- The core has an offline model for providers, discovery and install planning
  ([[lsp-manager-core]]), pinned candidate release metadata and a command parser and service
  ([[lsp-provider-metadata]]), and a staging gate for a verified `wat_server` archive
  ([[lsp-wat-staging]]).
- The settings window already reads its server inventory and writes language enablement through
  that command service.
- The built-in list of reviewed installable releases is empty. Nothing is downloaded or
  installed, and the installer script rejects `crosskit lsp` as not implemented.

Until then you install the language servers yourself; see [[settings-and-language-servers]].

## Network and privacy

The app and the extension make no network calls; they only start local binaries. Build tools
that CrossKit starts (Gradle, Cargo, Maven) may use the network on their own. The `crosskit`
installer script downloads a release ZIP and its checksum from GitHub Releases.

## Distribution

The app version is set in [project.yml](../project.yml) (`MARKETING_VERSION`). CI builds a
universal (Apple Silicon and Intel) app; builds from `main` are signed with a Developer ID
certificate but are not notarized. Stable releases are published by a manually started
workflow. See [[Build]].

## Relation to other pyrlyn projects

CrossKit has no source dependency on another pyrlyn repository and uses no third-party Swift
packages. The only link is [renovate.json](../renovate.json), which extends the shared Renovate
configuration from `pyrlyn/.github`.
