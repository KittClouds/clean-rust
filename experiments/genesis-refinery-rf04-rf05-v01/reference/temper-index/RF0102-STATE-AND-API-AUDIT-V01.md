# REFINERY RF0102 · State and native API audit

**Attempt:** `genesis-refinery-rf0102-v01`  
**Reference:** `experiments/genesis-inspect-v01-a002`  
**Candidate:** W1-H / IDX-P1  
**Scope:** source and implementation review plus the bounded synthetic measurements cited below.

## Finding

The query path can be reopened without source-to-index construction. The persistent candidate retains the query-sufficient logical index and source identity manifest, then validates and decodes them into owned serving structures. It does not retain source text, a host source provider, or mutable query workspace.

This is a portable serialized snapshot, not a memory-mapped zero-copy query engine. The file is temporarily mapped to validate its sections; the query structures are subsequently decoded into owned `Vec` and `HashMap` state. Execution was verified on this Windows x86-64 host; cross-platform execution is not yet demonstrated.

## State census

| State | Role | Persisted | Activation behavior |
|---|---|---:|---|
| Frozen query configuration and configuration fingerprint | Selects the existing W1-H/IDX-P1 parameters | Yes | Checked against the closed configuration table |
| External document IDs and source byte/token counts | Query-to-host identity and length checks | Yes | Rebuilt into owned vectors |
| Term, alias, morphology, stem and compound dictionaries/postings | Native retrieval | Yes | Decoded into owned maps and posting vectors |
| Term document frequencies and scoring metadata | Existing score computation | Yes | Decoded; numerical impact values preserve their `f32` bit patterns |
| IDX-P1 positional offsets, directory and encoded spans | Ordered/positional retrieval | Yes | Decoded as the existing span-codec representation |
| Helper, temporal, stale-revision and revision-group fields | Existing query eligibility and scoring | Yes | Decoded into owned per-document state |
| Namespace, resource ID, document/revision IDs, content BLAKE3 and byte length | Host source binding | Yes, in a separate manifest | Validated against query-index IDs and lengths |
| Original source bytes, title/body strings, temporary tokenizer state | Build input or host-owned content | No | Not needed to reopen or query |
| Query workspace, winner scratch, response vectors and timers | Per-query mutable state | No | Caller creates and reuses `NativeWorkspace` |
| Host permission gate and source provider | Access and source resolution | No | Caller supplies at resolution time |

The exact field inventory is implemented in `kernel/direct_runtime/refinery_snapshot.rs`. The serializer sorts dictionary keys before writing. Posting and positional data are emitted from the existing runtime records, not recomputed with a new retrieval algorithm.

## Native operation path

1. `NativeIndex::build` validates a `GenerationSpec`, sorts inputs by document ID, rejects duplicate IDs, hashes each input's exact UTF-8 bytes, and invokes the existing source builder.
2. `NativeIndex::search` reuses a caller-owned workspace and returns the original hit order, source binding, and exact score bits.
3. `write_compiled` serializes query-sufficient state and source/configuration metadata to a create-new file.
4. `open_compiled` maps the file read-only for framing and digest checks, validates metadata and positional structures, and restores owned state without calling the source builder.
5. `resolve_source_slice` asks the caller's provider for the exact revision, checks length and BLAKE3, validates UTF-8 boundaries and the half-open byte range, checks permission before reading and again before returning bytes.

## Scope limits and source delta

The format resolver accepts the five W1-H / IDX-P1 configuration IDs listed in `refinery_config.rs`. W1-E remains a source-rebuild regression alternative; it is not a compiled-snapshot configuration in this version. One generation contains at most one selected revision per `doc_id`; selecting historical revisions and publishing a generation remain host responsibilities. The API accepts host-supplied revisions, but the measurement fixture is small and synthetic. No live corpus, production host, or broad lifecycle claim is made.

The 324-file A002 reference copy matches its pinned hashes. Eleven of the thirteen inherited frozen kernel files remain byte-identical; `direct_runtime.rs` and `pipeline.rs` have only additive snapshot plumbing (55 and 4 inserted lines, no deletions). Other additive API, format and workspace files are separately recorded. The original freeze manifest was not changed. See `receipts/RF0102-KERNEL-DELTA-V01.json` and `receipts/RF0102-PROTECTED-PARENT-VERIFICATION-V01.json`.

## Evidence pointers

- `receipts/RF0102-LIFECYCLE-REPEATS-V01.json`
- `receipts/RF0102-GOLDEN-REOPEN-SOURCE-BOUND-20261204T222602Z.json`
- `receipts/RF0102-W1E-GOLDEN-20261204T222734Z.json`
- `receipts/RF0102-INDEPENDENT-DECODER-SOURCE-BOUND-V01.json`
- `crates/genesis-core/src/native.rs`
- `crates/genesis-core/src/compiled_format.rs`
