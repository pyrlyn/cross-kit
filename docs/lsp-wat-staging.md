---
title: WAT provider staging gate
tags:
  - cross-kit
  - spec
---

# WAT provider: consent-bound verified-byte staging gate (#16)

The first direct provider candidate is the pinned
[g-plane wasm-language-tools v0.12.0](https://github.com/g-plane/wasm-language-tools/releases/tag/v0.12.0)
macOS archive. Its exact publisher GitHub asset SHA-256 and byte size are
already recorded in the [[lsp-provider-metadata|provider metadata]].
This slice creates an internal **staging-only** API, not automatic
installation or promotion to the reviewed executable install catalog.

- Exact immutable staging plan (provider fixed to WAT, version, arch,
  official asset URL, expected archive length and SHA-256).
- Caller must assert affirmative user confirmation after showing that
  exact plan. Opaque one-use actor-owned approval expires after five
  minutes; cancellation, wrong plan, reuse and unreviewed plan fail
  closed. This API is not yet wired to a UI/CLI consent action and does
  not grant network or install permission.
- Stage accepts only an already obtained local regular artifact, opens
  without following a symlink, bounds length, reads immutable bytes
  and verifies the exact digest before parsing or extraction.
- Narrow ZIP central/local layout validation: bounded entries and
  expansion, no encrypted/unsupported/multidisk archive, unsafe names,
  duplicate names or Unix special/symlink entries; require exactly
  one regular named wat_server member. Use fixed system unzip only
  to stream that member to memory with a length/time bound; never
  extract archive paths or metadata to the filesystem.
- Check resulting thin 64-bit Mach-O executable architecture against
  the pinned arm64/x86_64 plan. Write only into new private temporary
  directory, **mode 0600** (non-executable), return its SHA/length.
  No binary launch, persistent publication or external package change.
  Discard only a tracked scratch directory whose identity still matches.

The normal unit suite exercises synthetic ZIP/Mach-O fixtures; the
hosted-only test requires an explicit ephemeral artifact input and
otherwise skips. The dedicated PR workflow downloads exactly one
public pinned native macOS asset into runner scratch with HTTPS host,
redirect, size and SHA checks. It then builds only Core and the staging
tests in a separate temporary SwiftPM harness and requires the actual
verified-asset observation in the log. It receives no signing credentials,
does not install/execute the binary, and does not touch the owner's Mac.
The real asset check has not been run locally. Hosted CI outcome is
required before claiming actual artifact layout/architecture verified.

Remaining gates: verified isolated LSP initialize/shutdown on supported
architectures, consent UI/CLI, bounded production downloader, managed
versioned destination and receipt, atomic publication, cancellation/
recovery and ownership-safe uninstall. The built-in executable install
catalog stays empty. Kotlin has no publisher digest, Zig/Rust require
toolchain-specific checks, clangd architecture and TS package adapters
remain separate. No file-open event or actual installer is enabled.
