# REFINERY RF0102 · Native interface contract

**Version:** `genesis-core` 0.1.0  
**Configuration family:** W1-H / IDX-P1  
**Status:** bounded engineering candidate; not a production integration contract.

## Construction

The host passes a `GenerationSpec` and owned `SourceRevisionInput` records to `NativeIndex::build`.

```rust
use genesis_core::{
    GenerationSpec, NativeIndex, SourceRevisionInput, SUPPORTED_CONFIGURATION_ID,
};

let index = NativeIndex::build(
    GenerationSpec {
        generation_id: "local-notes-r7".into(),
        configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
        multi_field: true,
    },
    revisions,
)?;
index.write_compiled(&compiled_path)?;
```

Each input binds a namespace, host resource ID, numeric document ID, revision ID, title, UTF-8 text and the existing passage metadata. The text is consumed during construction. The builder calculates BLAKE3 and byte length from those exact bytes; callers cannot attach an unrelated digest table to a prebuilt engine through the public API.

Duplicate document IDs, unsupported configurations, oversized source text and invalid source identity fields are rejected. The generation metadata is sorted by document ID.

There is one revision per `doc_id` in a generation. Historical selection is an explicit host decision represented by a different generation input; GENESIS does not contain an authoritative source catalog.

## Activation and query

```rust
let index = NativeIndex::open_compiled(
    &compiled_path,
    expected_generation_id,
    expected_configuration_id,
    expected_generation_sha256,
)?;
let mut workspace = index.workspace();
let result = index.search(
    &mut workspace,
    &CompiledQuery::from_text("example term"),
    SearchBudget { candidate_limit: 32 },
)?;
for hit in result.hits() {
    println!("doc={} score_bits={}", hit.source.doc_id, hit.score_bits);
}
```

`NativeWorkspace` belongs to the caller. It retains its query and hit buffers across calls and must not be shared concurrently without caller synchronization. Independent callers can use independent workspaces against the immutable `NativeIndex`.

The `score_bits` field preserves the exact `f64::to_bits()` value returned by the existing kernel. Result ordering is the kernel's native order. There is no semantic rescoring, vector lookup or graph expansion in this interface.

## Capabilities and host source access

`NativeIndex::capabilities()` reports the configuration ID, IDX-P1 span codec, compiled format version, caller-owned workspace support, host source resolution and multi-field support.

The index stores source identities, not source bodies. A host implements `SourcePermissionGate` and `SourceRevisionProvider`. `resolve_source_slice` validates the binding against the opened generation, checks permission, fetches the host revision, recomputes the full-source BLAKE3, checks the requested UTF-8 range, then checks permission a second time before returning only the requested bytes.

The returned source slice is allocated as a `Vec<u8>`. The host remains responsible for permission policy, provider freshness, auditing and secure handling after return. This local gate does not replace an external authorization system.

## Error and support boundaries

Errors distinguish malformed or unsupported compiled state, generation/configuration mismatch, integrity mismatch, duplicate IDs, source-binding mismatch, permission refusal/revocation, provider failure, source-content mismatch and invalid byte ranges. The caller should preserve these distinctions in its own result contract.

The query budget's candidate limit is supplied by the caller. RF0102 does not impose a universal host request limit or provide a concurrent lifecycle manager. Format v1 supports only the closed W1-H/IDX-P1 configurations. W1-E can be built and tested through its inherited path but cannot be opened from a v1 compiled snapshot. The representation is designed with portable logical fields but was only executed on Windows x86-64 in this attempt.

## Dependency boundary

The normal `genesis-core` closure for the qualified feature set includes `blake3`, `genesis-types`, `hashbrown`, `memmap2`, `serde`, `serde_json`, `sha2` and `anyhow`. `tempfile` is development-only. The audited normal/build tree does not include SQLite, ONNX Runtime or WGPU. The workspace lockfile is inherited unchanged from A002.
