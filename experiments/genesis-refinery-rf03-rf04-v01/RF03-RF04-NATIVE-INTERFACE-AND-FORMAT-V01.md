# GENESIS Refinery RF03/RF04 — Native interface and compiled format

## Scope

This release advances the existing RF0102 W1-H / IDX-P1 engine in an isolated successor workspace. It keeps the RF0102 source package and GNRF format version 1, adds caller-pinned whole-artifact identity and admission checks, and supplies a host-owned lifecycle example. No scoring, ranking, tokenizer or representation semantics changed.

## Compiled open contract

`NativeIndex::open_compiled_bytes` receives a stable caller-owned byte slice, the expected generation/configuration identities, the expected generation manifest SHA-256, the expected whole-artifact SHA-256, and the caller's maximum admitted byte count. It rejects an over-limit input before hashing or parsing; it then checks the full-file digest, validates the GNRF framing and section digests, validates metadata/configuration bindings, and restores the serving index from persisted state. Its tests assert that source-to-index construction is not called during open.

The host must check file length before allocating the input buffer. The library limit is a second admission check; it cannot undo an allocation the host already made. SHA-256 establishes byte identity, not publisher authentication, authorization or source permission.

The existing path-based `open_compiled` API remains available for RF0102 compatibility. RF03/RF04's whole-artifact-pinned path is the tested successor route. The API is a development release boundary, not yet a broad semver stability promise.

## GNRF v1 framing

The 156-byte header contains the `GNRF0001` magic, a little-endian format version, metadata and state lengths, and SHA-256 plus BLAKE3 digests for each section. Metadata is JSON; query state is the existing persisted native state encoding. The payload remains owned after deserialization; this is not a zero-copy serving format. Section ceilings remain 256 MiB for metadata and 64 GiB for state, with checked conversions, additions, exact file-length agreement and fail-closed hashes.

No durable format version changed. The successor adds an expected whole-file root and caller-selected size admission at the API boundary. There are no new dependencies. The release package uses its inherited normal dependency closure; SQLite, ONNX Runtime and WGPU are not reachable from the core runtime path.

## Host ownership

The host fixture owns source revisions, permission decisions, generation publication and catalog state. It demonstrates pinned readers, independent workspaces, source binding checks, permission recheck before source-slice return, successor publication and explicit generation selection. Host state is local synthetic test state; GENESIS does not become an authoritative catalog or publisher.

## Limits

This work does not establish power-loss durability, production publication, signed publishers, authorization policy, semantic validity, large-corpus economics or Memory Ascent integration. Persistent GNRF v1 remains an owned snapshot rather than a mapped serving representation.
