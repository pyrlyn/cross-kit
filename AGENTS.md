# AGENTS.md

If an AGENTS.md or CLAUDE.md exists higher in the tree, follow it too; on conflict, ask the creator.

## What this repo is

CrossKit is an Xcode Source Editor Extension with a host app. It connects Xcode to language
servers, test runners and debuggers for Kotlin, Zig, Rust, C++, JavaScript, TypeScript and
WebAssembly text. The sandboxed extension sends each editor command over a Mach message port to
the host app, which starts the tools and returns buffer edits. The Xcode project is generated
from `project.yml` with XcodeGen and committed.

| Path | Role |
|---|---|
| `Sources/CrossKitCore/` | Shared framework: bridge, LSP client, server manager, settings, feature services |
| `Sources/CrossKitApp/` | Host app: menu bar item, settings and result windows |
| `Sources/CrossKitExtension/` | XcodeKit extension |
| `Tests/CrossKitCoreTests/` | Unit and end-to-end tests |
| `scripts/` | Build, signing, test and release scripts, and the `crosskit` installer |
| `docs/` | Documentation vault |

## Documentation

Docs and specs are kept in Obsidian format. The repository root is the vault (`.obsidian/`);
notes live in `docs/` and start from `docs/Home.md`.

- Every note starts with YAML frontmatter: `title` and `tags` (the repository name plus the note
  type: `moc`, `overview`, `architecture`, `module`, `guide`, `reference`, `spec`, `research` or
  `adr`).
- Link notes with wiki-links (`[[Note]]`, `[[Note#Heading]]`, `[[Note|text]]`) and embed with
  `![[file]]`. Use Markdown links only for URLs and for source files and folders.
- Every new note is linked from `docs/Home.md` or from a note it links to. No orphan notes and no
  broken wiki-links.
- `README.md`, `AGENTS.md`, `CONTRIBUTING.md`, the changelog and the plan files stay plain GitHub
  Markdown.
- A change that alters behavior a note describes updates that note in the same pull request.

## CI workflows

`.github/workflows/*.yml` are generated from the CUE package in `ci/cue`, which takes the shared
rules from [pyrlyn/ci](https://github.com/pyrlyn/ci). Edit the CUE, never the YAML:

```bash
bash ci/cue/gen.sh         # write the workflows
bash ci/cue/gen.sh check   # fail when they differ
bash ci/cue/gen.sh update  # take the newest pyrlyn/ci, then write them
```
