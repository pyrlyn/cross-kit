---
title: Language server management core
tags:
  - cross-kit
  - spec
---

# Language server management core (first slice, #16)

This first additive layer supplies a shared offline management model for
future GUI and canonical `crosskit lsp` adapters. It is not yet connected
to the host bridge, Settings UI, CLI, or live-process ServerManager.
There is no file-open observer, server installation, network request,
server execution or uninstall in this slice. Existing CrossKit behavior
and auto-detection remain unchanged.

- `LanguageServerRegistry` describes all seven supported languages and
  seven provider IDs (JS/TS share the legacy and native TypeScript families).
  Provider descriptors carry upstream URL, executable names, prerequisite
  kinds. Built-in reviewed release list is intentionally **empty**;
  candidate provider descriptions are not approval to download a release.
- `LanguageServerDiscovery` is an injectable metadata-only adapter over
  the existing locator. Detected executable paths are not proof of
  protocol/runtime compatibility. A missing JDK or Node path is
  reported; actual project toolchain/runtime-version compatibility is
  unknown until separately resolved. Custom paths are authoritative
  even when invalid.
- `LanguageServerManagement` actor lists/statuses and updates the same
  persisted enablement preference as SettingsStore, with an independent
  per-language preferred-provider option, the last known host process
  status (cached, not a liveness probe), and opt-in proactive offers
  (default off). A preferred provider missing is distinct from an
  invalid custom path. Offer decisions deduplicate provider/workspace
  in one manager lifetime; no observer or install side effect.
- Pure `planInstall` rejects disabled/existing/invalid custom or
  unsupported provider, missing/ambiguous/unreviewed version, wrong
  architecture, and unknown/missing/incompatible prerequisites.
  Release validation in this initial GitHub-asset model requires an
  exact pinned official-repository HTTPS release asset and SHA-256
  metadata syntax, not an arbitrary URL. It does **not** verify a
  downloaded artifact or constitute user consent. Future npm/rustup
  adapters require their own independently reviewed policy. No runtime
  download catalog may be loaded from a project's configuration.

## Validation

Seven focused deterministic fake-provider XCTest cases cover language
coverage/shared families, custom/external/native detection, separate
JS/TS enablement and preference, opt-in/deduplicated offer decisions,
strict pins/host/architecture, prerequisite refusal and no replacement
of existing/custom paths. Full production CrossKitCore sources were
compiled in a separate local SwiftPM harness (no external dependencies,
one job) with just these tests. XcodeGen-generated project includes the
new source and test; the app/extension and real Xcode file-open behavior
are not exercised by that focused test.

Next slices: integrate live discovery/preferences and typed missing-server
response with the host; reviewed concrete provider pins and runtime/
toolchain resolver; explicit consent and verified managed install job;
both GUI/CLI consume the shared API and coordinated store, including
headless mode, ownership-safe uninstall and disabling live processes.
See [issue #16](https://github.com/pyrlyn/cross-kit/issues/16) for full
acceptance conditions and documented XcodeKit limits.
