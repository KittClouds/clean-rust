# incremental-fst · Changelog and compatibility (CHRYSALIS first flight, v0.1.0)

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-07 · Date: 2026-12-06
Baseline: starting commit `08c04d90` (see `FFQ-00-STARTING-STATE-V01.md`). Release identities: `FIRST-FLIGHT-RELEASE-MANIFEST.json`.

This changelog covers the FFQ work packages. It was written against the commits in the release manifest. The FFQ-06 changelog draft (`FFQ-06-CHANGELOG-AND-COMPATIBILITY-V01.md`) is kept unchanged on record.

## Breaking or behaviour-changing for existing consumers

1. **Default features changed.** `default` was `["serde", "mmap"]`. It is now `["serde"]`. Consumers that relied on the `mmap` constructors being available by default must enable the feature explicitly. The qualified configuration excludes `mmap`, so production builds should not enable it.
2. **Bulk ingestion is rewritten.** `bulk_insert` plans the whole call against the pending changes and writes the buffer in one pass (FFQ-04 correction, commit `72972a17`). Logical results match sequential inserts. The equivalence test `tests/ff04_bulk_equivalence.rs` checks counters and contents across seeds.
   - Each bulk call copies the buffer once. At the envelope's buffer size this is within T-BULK (maximum 14.3 ms). The cost grows with the buffer, so a caller that never calls `finish_bulk_operations_and_rebuild_if_needed` pays more per call as the buffer grows.
3. **`compactions` counter during bulk ingestion.** The rewritten buffer contains only the live entries and tombstones, so it carries no dead bytes from cancelled keys. The compaction rule (dead bytes above half the arena) therefore fires less often after bulk calls. The `compactions` metric reports fewer events for bulk-heavy workloads than the starting commit did. Contents and change types are unchanged. Consumers that alarm on this counter should recalibrate it.

## Added

- `IncrementalFstError::InvalidConfig` for invalid configuration values (FFQ-02, decision D-07). The error enum is `#[non_exhaustive]`, so existing matches need a wildcard arm.
- `#![cfg_attr(not(feature = "mmap"), forbid(unsafe_code))]`: the default build contains no unsafe code (FFQ-05).
- Test suites: `ff01_independent_oracle.rs` (BTreeSet and BTreeMap models over arbitrary bytes, keys to 256 bytes, the full `u64` range, bulk to 4,096, search); `ff02_malformed_and_persistence.rs`; `ff03_concurrency.rs`; `ff04_bulk_equivalence.rs`; `g4_search_enumeration.rs` (match-all, match-none and substring automata; cardinality; hit and miss requirements per seed).
- `rust-toolchain.toml` pins Rust 1.96.0 with `rustfmt` and `clippy`.
- The qualification harness examples `ff04_qualification.rs` and `ff04_search_stream.rs`.

## Changed

- `rust-version` in `Cargo.toml` is `1.96.0`, the verified compiler. It was `1.85`, which was not verified (commit `e19c5d36`).
- The crate README describes the lock model, the persistence procedure (digest, base bytes, buffer), the feature flags, and the bulk finish requirement. It no longer describes behaviour the crate does not have.
- The toolchain pin comment points to the residual ledger.

## Internal (not public API)

- The `MutationBuffer` trait gains `arena_len` and `push_entry`. The bulk path uses them. Both are `pub(crate)`.
- `plan_insert` is split into `plan_insert_from` for the bulk path.
- The rollback helper used by the old bulk path is removed. The tests that exercise rollback behaviour still pass against the rewritten path.

## Unchanged public API

The public method lists of `IncrementalFstSet` and `IncrementalFstMap` are identical to the starting commit (`new`, `from_data`, `from_checkpoint`, `from_persisted_file`, `from_persisted_mmap` (unsafe), `insert`, `remove`, `bulk_insert`, `finish_bulk_operations_and_rebuild_if_needed`, `force_rebuild`, `contains`/`get`, `len`, `is_empty`, `stream`, `search`, `checkpoint`, `persisted_fst_as_bytes`, `buffers_snapshot`, `get_metrics`, `pulse_stats`, `pulse_counters`).

## Not changed

- Persisted format: the base is the `fst` format, and the buffer serialises through `serde` as before.
- Single-key `insert` and `remove` logic and their change types.

## Compatibility summary

| Consumer uses | Status |
|---|---|
| Default features, single-key mutations, search, streams, checkpoints | compatible. Check `compactions` if you alarm on it |
| `bulk_insert` | compatible in results. Call the finish method after each batch (see the guide) |
| `mmap` constructors | enable the feature explicitly. Outside the qualified configuration |
| Pattern matches on `IncrementalFstError` | add a wildcard arm (`#[non_exhaustive]`) |
| Rust below 1.96.0 | out of contract; the crate declares 1.96.0 |
