package ci

import (
	shared "github.com/pyrlyn/ci/steps"
)

workflows: release: {
	name: "Release"
	on: workflow_dispatch: inputs: {
		bump: {
			description: "Semantic version change (initial only before the first stable tag)"
			type:        "choice"
			required:    true
			default:     "patch"
			options:     ["initial", "major", "minor", "patch"]
		}
		dry_run: {
			description: "Build and verify only; do not create a tag or public release"
			type:        "boolean"
			default:     true
		}
	}
	permissions: contents: "read"
	concurrency: {
		group:                "crosskit-release"
		"cancel-in-progress": false
	}
	jobs: {
		plan: {
			"runs-on":         "ubuntu-latest"
			"timeout-minutes": 5
			outputs: {
				version: "${{ steps.version.outputs.version }}"
				tag:     "${{ steps.version.outputs.tag }}"
			}
			steps: [{
				name: "Require trusted main dispatch"
				run: """
					[[ "$GITHUB_REPOSITORY" = pyrlyn/cross-kit && "$GITHUB_REF" = refs/heads/main ]] ||
					  { echo "Release must be dispatched from main"; exit 1; }

					"""
			}, {
				uses: shared.#Actions.checkout.ref
				with: {
					"fetch-depth":         0
					"persist-credentials": false
				}
			}, {
				name: "Select next stable version"
				id:   "version"
				env: BUMP: "${{ inputs.bump }}"
				run: """
					set -euo pipefail
					version="$(python3 -B scripts/release_version.py "$BUMP")"
					tag="v$version"
					echo "version=$version" >> "$GITHUB_OUTPUT"
					echo "tag=$tag" >> "$GITHUB_OUTPUT"
					echo "Planned release: $tag at $GITHUB_SHA" >> "$GITHUB_STEP_SUMMARY"

					"""
			}]
		}
		build: {
			needs: "plan"
			// `manual-result` in ci.yml asks for statuses: write, although it is skipped here.
			permissions: {
				contents: "read"
				statuses: "write"
			}
			uses: "./.github/workflows/ci.yml"
			with: {
				release_version:      "${{ needs.plan.outputs.version }}"
				release_build_number: "${{ format('{0}', github.run_number) }}"
			}
			secrets: {
				MACOS_CERTIFICATE:     "${{ secrets.MACOS_CERTIFICATE }}"
				MACOS_CERTIFICATE_PWD: "${{ secrets.MACOS_CERTIFICATE_PWD }}"
			}
		}
		publish: {
			needs:             ["plan", "build"]
			if:                "${{ !inputs.dry_run }}"
			"runs-on":         "ubuntu-latest"
			"timeout-minutes": 15
			permissions: contents: "write"
			env: {
				BUMP:    "${{ inputs.bump }}"
				VERSION: "${{ needs.plan.outputs.version }}"
				TAG:     "${{ needs.plan.outputs.tag }}"
			}
			steps: [{
				uses: shared.#Actions.checkout.ref
				with: "fetch-depth": 0
			}, {
				uses: shared.#Actions.downloadArtifact.ref
				with: {
					name: "CrossKit-macos-universal-${{ github.sha }}"
					path: "dist"
				}
			}, {
				name: "Verify signed build archive and publish"
				env: GH_TOKEN: "${{ github.token }}"
				run: """
					set -euo pipefail
					[[ "$GITHUB_REPOSITORY" = pyrlyn/cross-kit && "$GITHUB_REF" = refs/heads/main ]]
					zip="CrossKit-$TAG-macos-universal.zip"
					(
					  cd dist
					  test -f "$zip" && test -f "$zip.sha256"
					  digest="$(cut -d ' ' -f1 "$zip.sha256")"
					  [[ "$digest" =~ ^[[:xdigit:]]{64}$ && "$(cat "$zip.sha256")" = "$digest  $zip" ]]
					  sha256sum -c "$zip.sha256"
					)

					# Recheck against remote tags and main immediately before the immutable tag creation.
					git fetch origin --tags
					main_sha="$(git ls-remote origin refs/heads/main | cut -f1)"
					[[ "$main_sha" = "$GITHUB_SHA" ]] || { echo "Main advanced; rerun release from current main."; exit 1; }
					[[ "$(python3 -B scripts/release_version.py "$BUMP")" = "$VERSION" ]] ||
					  { echo "Version plan changed; rerun release from current tags."; exit 1; }
					[[ -z "$(git ls-remote --tags origin "refs/tags/$TAG")" ]] ||
					  { echo "Tag already exists; refusing to overwrite."; exit 1; }
					releases="$(gh api --paginate "repos/$GITHUB_REPOSITORY/releases?per_page=100" --jq '.[].tag_name')"
					if grep -Fxq "$TAG" <<<"$releases"; then
					  echo "Release already exists; refusing to overwrite."
					  exit 1
					fi

					git config user.name "github-actions[bot]"
					git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
					git tag -a "$TAG" "$GITHUB_SHA" -m "CrossKit $TAG"
					git push origin "refs/tags/$TAG"
					[[ "$(git ls-remote origin "refs/tags/$TAG^{}" | cut -f1)" = "$GITHUB_SHA" ]]

					# Upload a draft first. Never overwrite assets; verify remote copies before making it public.
					gh release create "$TAG" "dist/$zip" "dist/$zip.sha256" --verify-tag --draft --latest=false \\
					  --title "CrossKit $TAG" --generate-notes \\
					  --notes "Universal macOS app for Apple Silicon and Intel. Developer ID signed; not notarized. Verify the ZIP using its SHA-256 checksum."
					mkdir "$RUNNER_TEMP/release-check"
					gh release download "$TAG" --pattern "$zip" --pattern "$zip.sha256" --dir "$RUNNER_TEMP/release-check"
					cmp "dist/$zip" "$RUNNER_TEMP/release-check/$zip"
					cmp "dist/$zip.sha256" "$RUNNER_TEMP/release-check/$zip.sha256"
					expected_assets="$(printf '%s\\n' "$zip" "$zip.sha256" | sort)"
					[[ "$(gh release view "$TAG" --json assets --jq '.assets[].name' | sort)" = "$expected_assets" ]]
					[[ "$(gh release view "$TAG" --json isDraft --jq '.isDraft')" = true ]]
					gh release edit "$TAG" --draft=false --latest
					[[ "$(gh release view "$TAG" --json isDraft --jq '.isDraft')" = false ]]
					echo "Published $(gh release view "$TAG" --json url --jq '.url')" >> "$GITHUB_STEP_SUMMARY"

					"""
			}]
		}
	}
}
