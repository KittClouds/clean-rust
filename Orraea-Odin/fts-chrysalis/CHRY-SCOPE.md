# Chrysalis Odin · inherited comparison contract

## Parent and custody

- Rust incumbent: `rust/incremental-fst`, release candidate `e19c5d36c0cd7d1008ba5ae73b1671be2640ccd3`.
- Parent disposition: `CHRYSALIS_PRODUCTION_QUALIFIED_SCOPED`, owner accepted 2026-12-06.
- Parent evidence: `experiments/chrysalis-first-flight-v01/`.
- Parent Rust source, Cargo files, production harness, tests and docs remain untouched by this project.
- The frozen manifest has 34 declared files. Current verification found one changed local test file (`tests/v02_differential.rs`); the crate implementation and the measured harness files match. This discrepancy is preserved and excluded from product identity claims.

## Functional envelope inherited from the Rust production contract

- Windows x86-64; Odin `dev-2026-12`; MSVC and Windows SDK.
- Byte-string set and `u64` map, arbitrary key bytes, sorted lexicographic enumeration, exact lookup, insertion, replacement, removal, bulk insertion, prefix search, match-all, match-none, unanchored byte-substring search, logical length, and snapshots/streams.
- Up to 200,000 base/logical keys, 256-byte operating key envelope, bulk calls up to 4,096 entries, 2 GiB live-heap ceiling.
- Immutable compact base plus a sorted base-relative mutation buffer. No-op mutations add no pending entry; returning to the base state cancels a pending entry.
- Default rebuild policy: 10,000 live pending additions or tombstones at 0.30 of persisted keys. No minimum rebuild interval. Compact the key arena at a 4,096-byte floor when dead bytes exceed half.
- Bulk insertion is all-or-none and does not rebuild until the explicit finish call. The finish call may rebuild.
- Errors from a mutation leave committed logical state unchanged. Checkpoints capture base, buffer, generation and revision coherently. Streams are point-in-time snapshots and do not hold a lock while consumed.
- Persistence belongs to the caller. The Rust implementation's base bytes are compatible with `fst` 0.4; Odin's representation may use its own versioned wire format. Cross-format binary compatibility is not assumed. Restore must validate the complete Odin representation before admitting it.
- At most four concurrent readers are in the inherited contract. Mutating ownership is serialized at the consumer boundary. Full-range search is allowed to block writers; bounded/prefix search is preferred when sufficient.
- Rust `mmap` and `pulse` features, external FST import, platforms other than Windows x64, and capacities above the envelope are excluded.

## Historical Rust observations (not a matched bake-off)

At base 200,000, the accepted Rust run reported: mutation p50 2.0 µs / p99 24.8 µs; rebuild-triggering mutation max 1,077.4 ms; 4,096-key bulk insertion p50 8.36 ms / max 14.28 ms; largest measured live heap 55.7 MiB; prefix search 0.206–0.387 ms for 302 hits; full-range search 210.89–217.69 ms. The latter held the shared lock and blocked a concurrent writer. These historical values are context only; the bake-off must use matched inputs and current paired runs.

## Bake-off rules

- Generate or freeze one deterministic workload trace and feed equivalent operations to Odin and Rust.
- Correctness/parity is a gate before comparing economics. Compare set/map contents, search results, lengths, checkpoint restore, no-op and rebuild decisions.
- Report construction, lookup, mutation, bulk, rebuild, prefix search, full enumeration, memory and checkpoint sizes separately. Do not compare different semantic work.
- Run one implementation at a time on C:, release/optimized builds, no concurrent compiles, with exact executable/source identities recorded.
- Preserve unsuccessful runs and report all denominators and exclusions. Historical Rust results remain unchanged.
- No automated claim that Odin wins. The result may show a tradeoff or a loss.
