# DRAGONFLY-CHRYSALIS-INTEGRATION-CONTRACT-V01

Status: DA-04 contract, AI-only engineering review. Owner decisions are listed in section 9 and are not taken here.

Scope: the `dragonfly-chrysalis` crate (`rust/dragonfly/crates/dragonfly-chrysalis`), which connects the Chrysalis dictionary (`rust/incremental-fst`, crate `incremental-fst` 0.1.0, protected and read-only here) to the Alex exact recognition path (`dragonfly-alex`) and the kernel (`dragonfly-aho`).

## 1. Components

| Component | Role |
| --- | --- |
| `LexiconStore` | Owns a Chrysalis `IncrementalFstMap` and an in-memory catalog. Serializes all mutations under one writer lock. |
| `Snapshot` | A coherent read view: revision, Chrysalis checkpoint, and catalog. Coherence is checked when the surface records are taken. |
| `Generation` | A compiled recognition bundle: kernel automaton plus Alex inventory, with digests. |
| `Publisher` | Compare-and-publish of generations. Readers keep the generation they hold. |

## 2. Consumer obligations (Chrysalis section 8)

| Obligation | How the crate meets it |
| --- | --- |
| At most 200,000 live keys | `MAX_LIVE_KEYS = 200_000`. Mutations that would exceed it return `StoreError::KeyLimit` before any write. The `KeyLimit` path is not exercised by a test (see the report, R-DA04-05). |
| Keys at most 256 bytes | Enforced by Alex admission (`TooLong`, divergence H-2). Refused candidates are reported, not stored. |
| At most 4,096 keys per bulk batch | `MAX_BULK_KEYS = 4_096`. Larger batches return `BatchTooLarge` before any write. Tested. |
| Finish after bulk | `bulk_insert` is followed by `finish_bulk_operations_and_rebuild_if_needed`. A failed finish leaves the batch committed and visible, and reports `deferred_rebuild`; `reconstruct()` clears it. Tested. |
| Serialized mutation | All mutations take the writer `Mutex`. Reads take snapshots without the writer. |
| Trusted persisted representations | The crate does not load persisted maps. Reconstruction (`reconstruct()`) rebuilds the map from the catalog. |
| Coherent checkpoint pairing | `Snapshot` pairs the checkpoint with the catalog of the same revision. `surface_records()` fails with `StoreError::Incoherent` on any disagreement. |
| No mmap, no pulse in production | `incremental-fst` is used with default features. The `pulse` feature is a dev-dependency of `dragonfly-chrysalis` only, used by the failure-injection tests. `cargo tree -e features` shows only `default` and `serde`. |

## 3. Authority (directive section 36): a judgment for owner review

Chrysalis is authoritative for which normalized surfaces exist and for their stable surface identifiers. The in-memory catalog is authoritative for the references (which entry carries a surface, with which source rank) and for the entries themselves. The references live beside the map, not inside it, because the Chrysalis value type is a plain map of bytes to `u64` and carries no per-surface reference set.

This is a deliberate split with these controls:

- Both are changed under one writer lock, in one change set.
- A failed map operation rolls the map back in reverse order. If rollback itself fails, the store is poisoned: it refuses snapshots, revisions and mutations.
- Every snapshot checks that the map and catalog agree (`surface_records`). Disagreement is `Incoherent`, and no generation is built from it.
- A surface with no references is incoherent. Garbage collection of unreferenced surfaces runs once at the end of each change set.

Owner decision needed (see section 9, item 1): whether the reference set should move into the Chrysalis value, which would make the map the single authority at the cost of a different value type.

## 4. Entry identity and input handling

- An entry is identified by `EntryKey { entity_id, scope }`.
- Upserting an existing identity replaces its label, aliases, kind and scope. An identical upsert is `Redundant` and does not advance the revision.
- An empty `entity_id` is refused. A batch that contains the same identity twice is refused before any write (`DuplicateEntry`).
- Each refused candidate (for example, a surface that Alex admission rejects) is returned in `MutationReport.refused` with its reason. Nothing is silently dropped.

## 5. Surface identifiers

- A surface identifier is a store-allocated `u64`. It is stable while the surface is referenced, never reused, and assigned above every identifier allocated before.
- A surface whose references are all removed is garbage-collected at the end of the change set. Its identifier is not reused.
- Alex's own pattern identifier is positional and unstable (contract H-7 for FNV). The store does not use it. The adapter reports `surface_id` as the store identifier, and reports Alex's FNV identifier only in the Alex-compatible mode.

## 6. Mutation outcomes and revisions

- `Applied` advances the lexical revision by one. `Redundant` does not.
- `MutationReport` carries `inserted`, `removed`, `refused` and `deferred_rebuild`.
- A mutation that fails part-way is rolled back completely. The revision does not advance and the snapshot is unchanged. Tested by `cancelled_mutation.rs` with injected rebuild failure.

## 7. Snapshot cost (directive section 38, measured)

Measured in `experiments/dragonfly-aho-v01/chrysalis-harness` (release build, counting allocator; see `benchmarks/DA04-CHRYSALIS-SCALE-V01.json`):

- Acquisition: median 0.0001 ms (100 ns) at 25k, 100k and 200k, over 41 captures.
- Retained bytes of one held snapshot: 0 at each scale. The snapshot shares the catalog and the checkpoint; it does not copy them.

Mutations do copy: see the report, R-DA04-01.

## 8. Alex divergences recorded for this contract

| Id | Alex behaviour | Dragonfly behaviour | Reason |
| --- | --- | --- | --- |
| H-2 | The exact path has no length refusal | Surfaces longer than 256 bytes are refused as `TooLong` | Consumer obligation, 256-byte keys |
| H-9 | Entity identifiers in the bucket's input order | Entity identifiers sorted ascending | Stable, comparable output. Found during DA-04: the first implementation reported bucket order, contradicting this contract. The independent recognizer check found it; it is fixed in `scan` and the parity test compares sorted lists. |
| Identity | Entries grouped by phrase-key bucket | Entries identified by `(entity_id, scope)`; duplicates in one batch refused | Store needs a key for upsert and removal |
| Refusals | Some refusals are dropped during planning | Every refusal is reported | Directive: refuse, do not hide |
| Surface id | Positional pattern id | Stored `u64` surface id, never reused | Stability under mutation |

The scope rule (H-5: an out-of-scope match consumes its span) and source ranks (Canonical < Alias < AutoAlias, minimum over occurrences) are unchanged.

## 9. Owner decisions (accepted in DA-06)

The owner accepted the following in the DA-06 acceptance record (`DRAGONFLY-OWNER-ACCEPTANCE-DA06-V01`, starting checkpoint `49fa32e0`). These are recorded here as decisions, not as open questions.

- D-04, authority split (section 3): accepted. Chrysalis is authoritative for normalized surface membership and allocated surface identifiers. The catalog is authoritative for reference sets, entries, scopes and related metadata. Coherent mutation, snapshot construction and failure handling are preserved across both. The Chrysalis value representation is not modified.
- D-01, identifier retention: Option A is accepted. A surface identifier is stable while its surface is referenced. Removal and re-admission within one change set preserves it. Removal and re-admission across committed change sets may allocate a new identifier and require recognition renewal. Retired identifiers are not recycled within a store lifetime. Retired-identifier retention is not introduced. These identifiers are not yet durable cross-store entity identities.
- D-02, catalog copy-on-write: accepted for the initial release. The measured mutation cost is recorded: about 518 ms for a recognition-relevant upsert and about 640 ms for a metadata-only upsert at 200,000 surfaces. Batch mutation is recommended for large populations. A catalog redesign is a future computational-economy investigation, not a release item.
- Identifier stability across reconstruction (former item 2): not decided separately. It follows from D-01, because reconstruction keeps the surface identifiers that the catalog carries.
- T-REUSE digest-share reading (former item 3): not decided by the owner. The reported share is recorded in the DA-06 reuse accounting and remains an open residual (R-DA04-03).
- Mutation and bulk-load cost (former item 4): recorded under D-02 for mutation cost. Bulk-load superlinearity (R-DA04-02) stays an open residual, not gated by the release.

## 10. Not in scope of this contract

- The discovery and scanner stop-word profile, and the cue path. The exact surface path only.
- Persisting generations to disk. Generations are in-memory.
- Streaming recognition. Scans take complete inputs.
