package ci

import (
	"github.com/pyrlyn/ci/pipeline"
	shared "github.com/pyrlyn/ci/steps"
)

// Order: the version tests on Linux, then the macOS build and tests, then the WAT probe; a failure
// stops the rest. A pull request starts CI once, when it is opened or marked ready for review; drafts
// and later pushes start nothing. Comment `/ci` or `run ci` on the pull request to run it for the
// last commit (ci-command.yml); `manual-result` then copies the result to that commit.
workflows: ci: {
	name: "CI"
	on: {
		pull_request: types: pipeline.#PullRequestTypes
		push: branches:      ["main"]
		workflow_dispatch: null
		workflow_call: {
			inputs: {
				release_version: {
					type:    "string"
					default: ""
				}
				release_build_number: {
					type:    "string"
					default: ""
				}
			}
			secrets: {
				MACOS_CERTIFICATE: required:     true
				MACOS_CERTIFICATE_PWD: required: true
			}
		}
	}
	permissions: contents: "read"

	// A pull request and the manual runs on its branch share a group, so a new run replaces the old one.
	concurrency: {
		group:                "crosskit-ci-${{ github.event.pull_request.head.label || format('{0}:{1}', github.repository_owner, github.ref_name) }}-${{ inputs.release_version || 'regular' }}"
		"cancel-in-progress": "${{ !inputs.release_version }}"
	}
	jobs: {
		workflows: pipeline.#Generated
		checks: {
			if:                pipeline.#NotDraft
			"runs-on":         "ubuntu-latest"
			"timeout-minutes": 5
			outputs: wat: "${{ steps.wat.outputs.changed }}"
			steps: [{
				uses: shared.#Actions.checkout.ref
				with: {
					"fetch-depth":         0
					"persist-credentials": false
				}
			}, {
				name: "Test version planning"
				run:  "python3 -B scripts/test_release_version.py"
			}, {
				name: "Check whether the branch changes the WAT staging code"
				id:   "wat"
				if:   "github.event_name != 'push' && !inputs.release_version"
				env: BASE: "${{ github.base_ref || github.event.repository.default_branch }}"
				run: """
					changed="$(git diff --name-only "origin/$BASE...HEAD" -- \\
					  Sources/CrossKitCore/WATArtifactStaging.swift \\
					  Sources/CrossKitCore/LanguageServerCatalog.swift \\
					  Tests/CrossKitCoreTests/WATArtifactStagingTests.swift \\
					  scripts/probe-wat-artifact.py \\
					  .github/workflows/lsp-wat-probe.yml)"
					printf '%s\\n' "$changed"
					echo "changed=$([[ -n "$changed" ]] && echo true || echo false)" >> "$GITHUB_OUTPUT"

					"""
			}]
		}
		build: {
			needs:             ["workflows", "checks"]
			"runs-on":         "macos-26"
			"timeout-minutes": 45
			steps: [{
				uses: shared.#Actions.checkout.ref
				with: "persist-credentials": false
			}, {
				name: "Xcode version"
				run:  "xcodebuild -version"
			}, {
				name: "Prepare hosted test toolchain"
				run: """
					# Use the project's preferred JDK rather than the image's changing default.
					java_home="$(/usr/libexec/java_home -v 21)"
					echo "JAVA_HOME=$java_home" >> "$GITHUB_ENV"
					echo "$java_home/bin" >> "$GITHUB_PATH"
					"$java_home/bin/java" -version
					# The hosted rustup shim alone is not a usable language server.
					rustup component add rust-analyzer
					rustup run "$(rustup show active-toolchain | awk '{print $1}')" rust-analyzer --version

					"""
			}, {
				name: "Test CLI lifecycle (disposable HOME, no real registry)"
				run:  "scripts/test-crosskit-cli.sh"
			}, {
				name: "Build universal Release"
				env: {
					RELEASE_VERSION:      "${{ inputs.release_version }}"
					RELEASE_BUILD_NUMBER: "${{ inputs.release_build_number }}"
				}
				run: #"scripts/build-universal.sh "$RUNNER_TEMP/CrossKitBuild" "$RELEASE_VERSION" "$RELEASE_BUILD_NUMBER""#
			}, {
				name: "Verify built bundle"
				run: """
					app="$RUNNER_TEMP/CrossKitBuild/Build/Products/Release/CrossKit.app"
					scripts/verify-bundle.sh "$app"

					"""
			}, {

				// A `/ci` comment starts a manual run on the branch of the pull request.
				name: "Test real PlugInKit registry (disposable PR runner, no host launch)"
				if:   "github.event_name == 'pull_request' || (github.event_name == 'workflow_dispatch' && github.ref != 'refs/heads/main')"
				run:  "scripts/test-pluginkit-hosted.sh"
			}, {
				// Run Swift tests after the PR registry probe: their Debug bundle is a
				// second instance of the same extension ID and Xcode can auto-register it.
				name: "Test"
				run:  "scripts/test.sh -parallel-testing-enabled NO"
			}, {
				// Do not expose organization signing credentials to pull-request code.
				// A main push or manual run on main signs the actual tested build.
				name: "Developer ID sign"
				if:   "github.repository == 'pyrlyn/cross-kit' && github.ref == 'refs/heads/main' && github.event_name != 'pull_request'"
				env: {
					MACOS_CERTIFICATE:     "${{ secrets.MACOS_CERTIFICATE }}"
					MACOS_CERTIFICATE_PWD: "${{ secrets.MACOS_CERTIFICATE_PWD }}"
				}
				run: #"scripts/ci-sign-bundle.sh "$RUNNER_TEMP/CrossKitBuild/Build/Products/Release/CrossKit.app""#
			}, {
				name: "Package signed app"
				if:   "github.repository == 'pyrlyn/cross-kit' && github.ref == 'refs/heads/main' && github.event_name != 'pull_request'"
				env: RELEASE_VERSION: "${{ inputs.release_version }}"
				run: """
					mkdir -p "$RUNNER_TEMP/dist"
					if [ -n "$RELEASE_VERSION" ]; then
					  zip="CrossKit-v$RELEASE_VERSION-macos-universal.zip"
					else
					  zip="CrossKit-macos-universal-$GITHUB_SHA.zip"
					fi
					/usr/bin/ditto -c -k --sequesterRsrc --keepParent \\
					  "$RUNNER_TEMP/CrossKitBuild/Build/Products/Release/CrossKit.app" "$RUNNER_TEMP/dist/$zip"
					cd "$RUNNER_TEMP/dist"
					shasum -a 256 "$zip" > "$zip.sha256"

					"""
			}, {
				name: "Upload signed build"
				if:   "github.repository == 'pyrlyn/cross-kit' && github.ref == 'refs/heads/main' && github.event_name != 'pull_request'"
				uses: shared.#Actions.uploadArtifact.ref
				with: {
					name:                "CrossKit-macos-universal-${{ github.sha }}"
					path:                "${{ runner.temp }}/dist"
					"if-no-files-found": "error"
					"retention-days":    14
				}
			}]
		}
		"wat-probe": {
			name:  "LSP WAT artifact probe"
			needs: ["checks", "build"]
			if:    "needs.checks.outputs.wat == 'true'"
			uses:  "./.github/workflows/lsp-wat-probe.yml"
		}
		"manual-result": pipeline.#ManualResult & {
			needs: ["workflows", "checks", "build", "wat-probe"]
			if:    "always() && github.event_name == 'workflow_dispatch' && !inputs.release_version"
		}
	}
}
