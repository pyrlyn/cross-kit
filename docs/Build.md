---
title: Build and test
tags:
  - cross-kit
  - guide
---

# Build and test

How to build, sign and test CrossKit, and what CI does. Installing a published release with the
`crosskit` script is covered in the [README](../README.md#install-and-manage-from-the-terminal).

## Toolchain

| Tool | Version | Where it is set |
|---|---|---|
| Xcode | 16 or later | [README](../README.md#build) |
| macOS deployment target | 14.0 | [project.yml](../project.yml) |
| Swift language mode | 5 | [project.yml](../project.yml) (`SWIFT_VERSION`) |
| XcodeGen | 2.49.1 | [.mise.toml](../.mise.toml) |
| Python 3 | system | used by the release and probe scripts |

The project file `CrossKit.xcodeproj` is generated from `project.yml` and committed, so XcodeGen
is only needed after changing `project.yml`.

> [!warning]
> `.mise.toml` pins XcodeGen 2.49.1, but [scripts/generate.sh](../scripts/generate.sh) runs
> `mise exec xcodegen@2.46.0` when mise is installed, and the comment at the top of
> `project.yml` also names 2.46.

## Build

```sh
scripts/generate.sh                     # regenerate CrossKit.xcodeproj (optional)
xcodebuild -project CrossKit.xcodeproj -scheme CrossKit -configuration Release \
  -derivedDataPath build/DerivedData build
```

The app is written to `build/DerivedData/Build/Products/Release/CrossKit.app`. The `build/`
folder is ignored by git.

For a universal (arm64 and x86_64) Release build, as CI does:

```sh
scripts/build-universal.sh <derived-data-dir>
```

The script reads the version and build number from `project.yml` unless both are passed as
extra arguments, and fails if the app, extension and core `Info.plist` files do not all carry
that version.

## Signing

Xcode's signing is off (`CODE_SIGNING_ALLOWED: NO` in `project.yml`) because Xcode refuses App
Group entitlements without a provisioning profile. The app target's post-build phase runs
[scripts/codesign-bundle.sh](../scripts/codesign-bundle.sh), which signs the bundle inside-out
with the entitlements of each part.

- The default identity is ad-hoc (`-`).
- Set `CROSSKIT_SIGN_IDENTITY` to sign with your own certificate:

```sh
CROSSKIT_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" xcodebuild … build
```

Check a built bundle with:

```sh
scripts/verify-bundle.sh build/DerivedData/Build/Products/Release/CrossKit.app
```

## Test

```sh
scripts/test.sh
```

This runs `xcodebuild test` for the `CrossKit` scheme, which builds every target and runs
`CrossKitCoreTests`. Extra arguments are passed to `xcodebuild`; CI adds
`-parallel-testing-enabled NO`. End-to-end tests skip a language when its server or toolchain
is not installed. The Kotlin feature tests also skip when the Gradle caches they need are
missing, unless `CROSSKIT_E2E_NETWORK=1` allows downloads.
What each suite covers is in [[tests]].

The scripts have their own tests:

```sh
python3 -B scripts/test_release_version.py   # release version planning
scripts/test-crosskit-cli.sh                 # installer lifecycle in a disposable HOME
```

`scripts/test-pluginkit-hosted.sh` changes the real PlugInKit registry and exits with an error
unless it runs on a GitHub-hosted macOS runner for a pull request or for a manual run on a branch
other than `main`.

The repository has no lint or format configuration.

## Continuous integration

Workflows are in [.github/workflows](../.github/workflows).

### CI (`ci.yml`)

Runs on pushes to `main`, manually, when called by the release workflow, and once per pull
request, when it is opened or marked ready for review. Drafts and later pushes start nothing;
comment `/ci` or `run ci` on the pull request to run it for the last commit.

The jobs run one after another, and a failed one stops the rest. `checks` on Linux runs
`scripts/test_release_version.py`. `build` on `macos-26`:

1. Selects JDK 21 and adds the `rust-analyzer` rustup component for the end-to-end tests.
2. Runs `scripts/test-crosskit-cli.sh`.
3. Builds the universal Release app with `scripts/build-universal.sh` and checks it with
   `scripts/verify-bundle.sh`.
4. For pull requests only (their manual runs too), runs `scripts/test-pluginkit-hosted.sh`.
5. Runs `scripts/test.sh -parallel-testing-enabled NO`.
6. On `main` only (never for pull requests), signs the tested build with the organization's
   Developer ID certificate through `scripts/ci-sign-bundle.sh`, zips it with a SHA-256
   checksum, and uploads it as the artifact `CrossKit-macos-universal-<commit>` (kept 14 days).

Last comes the LSP WAT artifact probe below, if the pull request changes its files.

The signed artifacts are not notarized.

### Release (`release.yml`)

Started by hand from `main`, with a `bump` input (`initial`, `major`, `minor`, `patch`) and a
`dry_run` input that defaults to true.

1. **plan** computes the next version with `scripts/release_version.py`.
2. **build** calls the CI workflow with that version and the run number as build number.
3. **publish** (skipped on a dry run) verifies the ZIP checksum, rechecks that `main` and the
   tags have not moved, creates an annotated tag `vX.Y.Z`, uploads the ZIP and checksum to a
   draft release, compares the downloaded copies, and then makes the release public. It refuses
   to overwrite an existing tag or release.

### LSP WAT artifact probe (`lsp-wat-probe.yml`)

The CI workflow calls it for pull requests that touch the WAT staging code, its tests, the catalog,
the probe script or the workflow itself. It can also be started manually. It downloads the pinned
`wat_server` archive with [scripts/probe-wat-artifact.py](../scripts/probe-wat-artifact.py), builds `CrossKitCore` and
`WATArtifactStagingTests` in a temporary Swift package, and requires the verified-asset line in
the test log. The binary is never executed. Background is in [[lsp-wat-staging]].

## Dependency updates

[renovate.json](../renovate.json) extends the shared configuration `pyrlyn/.github:renovate-config`.
