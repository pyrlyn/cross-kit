---
title: Remaining work
tags:
  - cross-kit
  - reference
---

# Remaining work

As of 2026-12-31 CrossKit works for its seven languages when the language servers are
already installed: editing features, tests, debugging, coverage and previews are in `main`, and
CI builds, tests and signs a universal app. No release has been published, and
installing language servers from CrossKit is only partly built. The work left is a first release,
notarization and the language server manager.

## P1: needed for a first release

- [ ] **Publish the first stable release.** `crosskit install` and the README describe a release
  that does not exist, and the [Release workflow](https://github.com/pyrlyn/cross-kit/actions/workflows/release.yml)
  has never run. Done when a dry run passes, the first version is published, and
  `crosskit install --enable --open` works on a clean Mac with every command tried once in Xcode,
  because the XcodeKit glue has no automated tests. Source: [[Status]], [[Build]],
  [[limitations]].
- [ ] **Choose a license.** The repository has no license file, so others have no stated right to
  use or change it. Done when `LICENSE` is in the root and the README names it.

## P2: planned scope

- [ ] **Notarize the released app.** The app is signed with a Developer ID, but not notarized, so
  macOS can block a downloaded copy. Done when the release job notarizes and staples the app and
  [scripts/verify-bundle.sh](../scripts/verify-bundle.sh) or the release job checks it. Source: [[Build]],
  [[limitations]].
- [ ] **Language server manager** ([#16](https://github.com/pyrlyn/cross-kit/issues/16)). The offline
  model, the pinned metadata and the staging gate for `wat_server` exist. Left, in order:
  - [ ] a verified start and stop of a staged `wat_server` on both architectures;
  - [ ] the install job: bounded download, consent, versioned folder, receipt, cancel and recovery;
  - [ ] the offer after a command that misses its server, and `crosskit lsp` with the same actions;
  - [ ] reviewed releases for the other providers;
  - [ ] the opt-in observer of opened documents, tested in real Xcode.

  Source: [[lsp-manager-core]], [[lsp-provider-metadata]], [[lsp-wat-staging]].
- [ ] **Harden the process and client layer.** Four remarks of the review: descriptors left open when
  a later `pipe()` fails, error output lost when a chunk ends inside a character, a document marked
  as open before the server got it, and an unused parameter. Done when each is fixed and
  `ChildProcess` has its own unit tests. Source: [[2026-12-27-review-notes|Review notes]].

## Known limits, not tasks

What XcodeKit does not allow, such as completion pop-ups or live diagnostics, is in [[limitations]].
