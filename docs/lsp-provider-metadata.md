---
title: LSP provider metadata and shared command surface
tags:
  - cross-kit
  - spec
---

# LSP provider metadata and shared command surface (#16)

Follow-up to [[lsp-manager-core|offline core]]. This slice connects the
shared command service to Settings inventory/enablement and adds a strict
parser for arguments after the future canonical `crosskit lsp` entrypoint.
It does not yet wire the executable launcher (separate #17), install/uninstall,
download assets, start new servers or observe file-open events.

## Pinned publisher metadata (2026-12-04)

Read-only GitHub release API metadata at the exact tags below; no release
asset fetched or executed. SHA-256 values and sizes are recorded in
`LanguageServerCatalog.swift` when the publisher API included them.
These are **candidate metadata**, not reviewed installation pins.
The production installable release catalog is still empty.

| Provider | Exact tag | macOS release metadata | Why execution remains blocked |
|---|---|---|---|
| Kotlin | [1.3.13](https://github.com/fwcd/kotlin-language-server/releases/tag/1.3.13) | server.zip, 87,291,855 B; digest null | Trusted checksum and JDK/runtime review required. |
| Zig | [0.17.0](https://github.com/zigtools/zls/releases/tag/0.17.0) | aarch64/x86_64 tar.xz, 1,045,676/1,214,848 B, publisher SHA-256 | Workspace Zig must be compatible ([matrix](https://zigtools.org/zls/releases/)); verify upstream minisign and runtime. |
| Rust | [2026-11-30](https://github.com/rust-lang/rust-analyzer/releases/tag/2026-11-30) | aarch64/x86_64 .gz, 14,382,831/15,061,747 B, SHA-256 | Prefer exact existing rustup component; standalone/toolchain/rust-src compatibility still unverified. |
| C++ | [23.1.0](https://github.com/clangd/clangd/releases/tag/23.1.0) | generic macOS ZIP 100,060,151 B, SHA-256 | Native arch/layout unverified, existing Xcode clangd preferred. |
| JS/TS legacy | [v6.1.0](https://github.com/typescript-language-server/typescript-language-server/releases/tag/v6.1.0) | no GitHub asset; [exact package.json](https://github.com/typescript-language-server/typescript-language-server/blob/v6.1.0/package.json) Node >=22.22.2 | Pinned isolated npm/integrity + compatible TS adapter required. |
| JS/TS native | [v7.0.2](https://github.com/microsoft/TypeScript/releases/tag/v7.0.2) | arm64/x64 .tgz, 9,270,373/10,057,523 B, SHA-256 | Official native package artifact layout/launcher/LSP capabilities unverified; not same as legacy server. |
| WAT/WAST | [v0.12.0](https://github.com/g-plane/wasm-language-tools/releases/tag/v0.12.0) | arm64/x86_64 ZIP, 1,542,579/1,599,539 B, SHA-256 | Small direct candidate for first isolated artifact/architecture/handshake probe; no executable trust proof yet. |

The catalog contains eleven records covering every provider. Status returns
only records for the current architecture or an explicitly unknown arch;
it cannot turn a record into an installable pin. Unknown integrity,
prerequisites and package layouts are visible rather than guessed.
A later installer must separately verify downloaded bytes against the
reviewed pin, validate archive and binary identity, test an isolated LSP
handshake and obtain exact user consent before any actual managed install.

## Shared GUI/CLI contract

`LanguageServerCommandParser` accepts fixed list/status, enable/disable,
install **--dry-run** with catalog provider/version, and uninstall
**--dry-run**. Unknown arguments, arbitrary URLs, rolling version names,
non-dry-run install/uninstall are rejected. `LanguageServerCommandService`
routes typed commands to the same actor, returns Codable inventory,
a pure plan or a stable blocked reason. Uninstall is blocked without
a managed receipt; no existing/custom/external executable deletion.

Settings now reads that service's inventory, displays provider/version
metadata with a review-required explanation where the server is missing,
and writes enablement through the same service. The host gracefully stops
the language's current server on a toggle (existing behavior).
No provider preference UI or runtime binary-selection change in this
slice. CLI process/App Group/host transport, execution and consent UI
remain future work; do not advertise working shell CLI LSP subcommands yet.
The future adapter must not silently fall back to a different preferences
domain if the shared App Group is inaccessible.

## Verification

Eleven deterministic focused XCTest cases (seven existing core + four
new parser/metadata/service tests) passed against the complete actual
CrossKitCore in the reused isolated one-job SwiftPM harness. All
CrossKitApp SwiftUI sources typechecked against that Core on Apple Silicon
(macOS deployment 14, Swift 5 mode). No full local Xcode build, install,
server launch, or Xcode document-open test; hosted PR CI is required.
