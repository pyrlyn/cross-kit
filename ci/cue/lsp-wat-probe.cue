package ci

import (
	shared "github.com/pyrlyn/ci/steps"
)

workflows: "lsp-wat-probe": {
	name: "LSP WAT artifact probe"

	// ci.yml calls this last when the pull request changes the WAT staging code; the job `checks` there
	// has the list of files.
	on: {
		workflow_call:     null
		workflow_dispatch: null
	}
	permissions: contents: "read"
	jobs: stage: {
		"runs-on":         "macos-26"
		"timeout-minutes": 15
		steps: [{
			uses: shared.#Actions.checkout.ref
			with: "persist-credentials": false
		}, {
			name: "Fetch exact pinned public WAT asset into runner scratch"
			run:  #"python3 -B scripts/probe-wat-artifact.py --output "$RUNNER_TEMP/wat-pinned.zip""#
		}, {
			name:  "Stage verified bytes with focused Core tests (never execute)"
			shell: "bash"
			run: """
				set -euo pipefail
				package="$RUNNER_TEMP/crosskit-wat-probe"
				mkdir -p "$package/Sources" "$package/Tests"
				cp -R Sources/CrossKitCore "$package/Sources/"
				cp Tests/CrossKitCoreTests/WATArtifactStagingTests.swift "$package/Tests/"
				cat > "$package/Package.swift" <<'SWIFT'
				// swift-tools-version: 5.9
				import PackageDescription
				let package = Package(name: "CrossKitWATProbe", platforms: [.macOS(.v14)],
				    targets: [.target(name: "CrossKitCore", path: "Sources/CrossKitCore"),
				              .testTarget(name: "CrossKitWATProbeTests", dependencies: ["CrossKitCore"], path: "Tests")])
				SWIFT
				cd "$package"
				CROSSKIT_WAT_PROBE_ARTIFACT="$RUNNER_TEMP/wat-pinned.zip" swift test --jobs 2 --filter WATArtifactStagingTests | tee "$RUNNER_TEMP/wat-probe.log"
				# A skipped environment-specific test cannot count as success.
				grep -F "Verified WAT v0.12.0" "$RUNNER_TEMP/wat-probe.log"

				"""
		}]
	}
}
