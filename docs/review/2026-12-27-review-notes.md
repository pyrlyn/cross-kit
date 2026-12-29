---
title: Review notes (Dec 27)
tags:
  - cross-kit
  - reference
---

# Review notes (Dec 27)

Third review pass over `main` at `b27061f`. Covered: the transport and process layer of
`CrossKitCore` (`MessageFraming`, `JSONRPC`, `BridgePort`, `ChildProcess`, `LSPClient`, `DAPClient`),
the WebAssembly binary reader, the release-version script and the `crosskit` installer. The app UI
and the per-language test and coverage parsers got only a skim. A bug found in the same pass (a
framing error left the LSP and DAP clients deaf until every request timed out) is fixed in a separate
pull request. These notes are not bugs.

## Process and clients

- `Sources/CrossKitCore/ChildProcess.swift` `init`: the three `pipe()` calls share one `guard`. When the
  second or third fails, the descriptors of the earlier pipes are never closed. Close what was opened
  before throwing.
- `Sources/CrossKitCore/LSPClient.swift` `receiveStderr`: each chunk is decoded with
  `String(data:encoding: .utf8)`, so a chunk that ends inside a multi-byte character is dropped
  whole, and with it the start of the next line in `recentStderr` (shown to the user when a server
  dies). Keep the tail as bytes, as `DAPClient` does, or decode with `String(decoding:as:)`.
- `LSPClient.request(_:_:timeout:allowWhenTerminating:)`: `allowWhenTerminating` is never read. Either
  drop it or make it mean something (today `shutdown` works only because `terminated` is set by process
  exit, not by `markTerminatingIntentionally`).
- `LSPClient.syncDocument`: the document is recorded as open (and its version bumped) before
  `didOpen` / `didChange` is written. If the write throws, later syncs send `didChange` for a document
  the server never opened. Record the version after a successful write.

## Tests

- `ChildProcess` (process-group kill, exit-code decoding, `waitForExit` with several waiters) has no
  unit test of its own; a `/bin/sh -c` child would cover it in milliseconds.
