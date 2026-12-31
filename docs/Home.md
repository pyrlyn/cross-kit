---
title: CrossKit documentation
tags:
  - cross-kit
  - moc
---

# CrossKit documentation

CrossKit is an Xcode Source Editor Extension that connects Xcode to language servers, test
runners and debuggers for Kotlin, Zig, Rust, C++, JavaScript, TypeScript and WebAssembly text.
This note is the map of the vault.

## Start here

- [[Status]]: availability and current installation path.
- [[Overview]]: what CrossKit is, what works today and what is planned.
- [[remaining-work|Remaining work]]: what is left before and after a first release, in order.
- [[GUIDE|User guide]]: installation, settings, every command, and per-language chapters.

## Using CrossKit

- [[GUIDE|User guide]]
- [[commands|Commands]]: each editor command, the LSP request behind it and its effect.
- [[settings-and-language-servers|Settings and language servers]]: the settings window,
  auto-detection order and how to install the servers.
- [[testing-and-debugging|Testing, debugging and previews]]: runners, debuggers, Build & Run,
  Kotlin targets, Compose previews and inline annotations per language.
- [[limitations|Limitations]]: XcodeKit constraints and the workarounds.

## How it is built

- [[Architecture]]: extension, bridge, host app and language servers, and how a command flows.
- [[Modules]]: the Xcode targets and the folders of `CrossKitCore`.
- [[layout|Layout]]: the short repository tree.

## Building and testing

- [[Build]]: toolchain, build, signing, scripts and what CI runs.
- [[tests|Tests]]: what each test suite covers, and the installer registry check.
- [[2026-12-27-review-notes|Review notes (Dec 27)]]: remarks from the third code review.

## Language server management (issue #16)

These notes describe work in progress. Installing servers from CrossKit is not implemented.

- [[lsp-manager-core|Management core]]: the offline registry, discovery and install planning
  model.
- [[lsp-provider-metadata|Provider metadata and command surface]]: pinned candidate release
  metadata and the shared command parser and service.
- [[lsp-wat-staging|WAT provider staging gate]]: consent-bound staging of a verified
  `wat_server` archive.

## Repository files

- [README](../README.md): summary, build, CI builds, releases, the `crosskit` installer and
  enabling the extension in Xcode.
- [brand/README](../brand/README.md): logo and icon assets.
- [project.yml](../project.yml): the XcodeGen spec for all targets.
