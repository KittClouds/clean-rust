# CHRYSALIS CH-00 · Source audit, computational anatomy and baseline

Directive: `LEXICON-CHRYSALIS-V02` · Branch: `lexicon-chrysalis-v02-2026-12-05`
Protected predecessor: Incremental FST V01

## 1. CHRYSALIS-V01-SOURCE-MANIFEST

| Item | Value |
|---|---|
| V01 commit | `aeb19021` (pushed to `origin/incremental-fst-2026-12-05`) |
| V01 tree `rust/incremental-fst` | `249bce45e808be2433b1d6df861324ed5e8590c4` |
| Pristine export used for baseline | `git archive aeb19021 rust/incremental-fst` (outside the repo). The benchmark copy is not byte-identical to this export; see Correction N5 below the table. |
| Resolved `fst` | 0.4.7 (from `Cargo.lock`) |
| Toolchain | rustc / cargo 1.96.0 (`x86_64-pc-windows-msvc`) |
| OS | Windows 11 Pro 10.0.26300 |
| Verification receipt (V01 file hashes) | `experiments/incremental-fst-standalone-20261205/receipts/verification-receipt.json` |

> **Correction N5 (2026-12-05).** The V01 scratch copy used to build the V01 benchmark is not identical to `aeb19021`. It differs in two files, `src/set/arena.rs` and `src/map/arena.rs`. Each has an appended `#[cfg(test)]` module that prints layout sizes. Release examples do not compile these modules, so the benchmark numbers are not affected. An earlier note that the copy matched `aeb19021` ignoring CRLF was wrong. This note qualifies the baseline row above.

Source files: 18 files, 1,377 lines in `src/`, 722 lines in `tests/e2e.rs`, 138 lines in `examples/demo.rs`.

## 2. Operation inventory (CHRYSALIS-COMPUTATIONAL-ANATOMY-V01)

Complexity `B` is buffered descriptor count, `N` persisted key count, `k` key length.

| Operation | Traversal | Allocation | Lock | Expected work | Error / state behaviour | Finding |
|---|---|---|---|---|---|---|
| Set/map insert | Binary search over spans; key compare through arena slice; `Vec::insert` memmove | `data.extend` (arena growth), `Vec::insert` | write | `O(log B + B_move + k)` | Buffer mutated before fallible rebuild; an `Err` leaves the key inserted | F4, F9 |
| Set/map remove | Same as insert | Same; absent key still gets a tombstone | write | `O(log B + B_move + k)` | Same | F5 |
| Lookup / contains | Buffer binary search, then FST `get` | none | read | `O(log B + k)` + FST | none | — |
| `len` / `is_empty` | Full merged stream | Owned `Vec<u8>` per key | read held whole call | `O(N + B)` | none | F11 |
| Merged stream | `FstCursor` pages of 256 owned entries; re-seek with `range().gt(last)` | Owned `Vec<u8>` per key and per page | read held for stream lifetime | `O(N + B)` | Writes on the same thread deadlock while the stream lives | F10 |
| Automaton search | Full FST search materialised into `BTreeSet`/`BTreeMap`; full buffer scan | Result set and map | read | `O(N + B)` regardless of prefix | none | F12 |
| Rebuild | `MergeCursor` into `Builder<Vec<u8>>`; buffer cleared | Output `Vec` (doubling growth) | write | `O(N + B)` keys | Metrics sums increased before the rebuild, so a failed rebuild skews averages | F8 |
| `persisted_fst_as_bytes` | Copies FST bytes | Full copy | read (separate call) | `O(FST bytes)` | Not atomic with `buffers_snapshot` | F1 |
| `buffers_snapshot` | Clones buffer | Full copy | read (separate call) | `O(B)` | Not atomic with `persisted_fst_as_bytes` | F1 |
| Restore (`from_data`, `with_initial_buffer`) | `Fst::new` checks header only | none | none | `O(1)` plus unchecked buffer | Malformed buffer admitted | F2, F14 |
| Mapped activation | `unsafe` mmap inside a safe `pub fn` | mmap | none | `O(1)` | File may change under the mapping | F7 |

## 3. Findings register

Each finding names its source location and the evidence that reproduces it.

| ID | Finding | Source | Evidence | Directive section |
|---|---|---|---|---|
| F1 | Persisted bytes and buffer are captured by separate calls; a rebuild in between loses a mutation | `set/mod.rs` `persisted_fst_as_bytes`, `buffers_snapshot` | NC1 | §9 CH-01 |
| F2 | Restored arena is admitted without validation; a read panics | `set/arena.rs`, `map/arena.rs` serde-derived `Deserialize`; `core.rs` `options_into_parts` | NC2 (panic at `set/arena.rs:124`) | §10 CH-02 |
| F3 | Unchecked `u32` addressing: `data.len() as u32`, `key.len() as u32`, `span.start + span.len` | `set/arena.rs` `push_span`, `key_of`; `map/arena.rs` same | Code inspection; no test | §10.2, §17.2 |
| F4 | Redundant mutations are buffered and reported as changes; no-op reported as `BuffersModified` | `set/mod.rs` insert; `map/mod.rs` insert | NC4 | §12, §15 CH-05 |
| F5 | Removing an absent key stores a tombstone; absent-key churn grows the arena without bound, and no rebuild reclaims it | `set/arena.rs` `remove`; `map/arena.rs` `remove` | NC3 (10,000 tombstones for a logically empty set) | §15.1 CH-05 |
| F6 | Cancelling a pending entry is impossible: spans are append-only and key bytes are never reclaimed | Arena design | Follows from F5 | §15.3 CH-05.3 |
| F7 | Safe public constructor wraps `unsafe { Mmap::map }` over a file the crate does not control | `core.rs` `persisted_from_mmap`; `set/mod.rs`, `map/mod.rs` `from_persisted_mmap` | Code inspection | §11 CH-03 |
| F8 | Failed rebuild skews metrics: `begin_rebuild` adds sums before the rebuild; `num_rebuilds` is incremented only on success | `core.rs` `rebuild_if_due`; `metrics.rs` | Code inspection | §12.2, §32.3 |
| F9 | Mutation applied before the fallible rebuild; an error leaves the mutation in place and the caller cannot tell | `set/mod.rs` insert/remove; `map/mod.rs` insert/remove | Code inspection | §12.2 CH-04 |
| F10 | Stream holds a read lock for its lifetime; a write on the same thread while a stream lives deadlocks; the docs say only "writers wait" | `set/stream.rs`, `map/stream.rs`; `set/mod.rs` `stream` | Code inspection; deadlock test not yet written. Correction N7 (2026-12-05): `live_stream_does_not_block_writers` now exists as a single-thread witness with a timeout. F10 is resolved for that case only; no concurrent-writer evidence exists (RL-06) | §25 CH-13 |
| F11 | `len` and `is_empty` walk the whole merged stream with an allocation per key | `set/mod.rs` `len`; `map/mod.rs` `len` | Code inspection | §14, §21 |
| F12 | Automaton search scans the whole buffer and materialises results; no prefix narrowing | `set/mod.rs` `search`; `map/mod.rs` `search` | Code inspection | §20 CH-10 |
| F13 | `insert(Vec<u8>)` forces an owned key allocation even for a no-op | `set/mod.rs`, `map/mod.rs` | Code inspection | §16 CH-06 |
| F14 | FST validation is the header check performed by `fst::raw::Fst::new`; there is no structural verification | `core.rs` `persisted_from_vec` | Code inspection | §10.4 |
| F15 | Serialised arena fields are public through `Deserialize`, so an arbitrary snapshot reaches the engine | `set/arena.rs`, `map/arena.rs` | NC2 | §10 CH-02 |

## 4. Layout measurements (target: x86_64-pc-windows-msvc, release)

| Type | Size | Align | Directive illustrative target |
|---|---|---|---|
| `set::Span` | 12 B | 4 | 8 B (`SetSpan`) |
| `map::MapSpan` | 24 B | 8 | 16 B (`MapSpan`) |
| `CompactArenaSet` (struct) | 56 B | 8 | — |
| `CompactArenaMap` (struct) | 56 B | 8 | — |

The `MapSpan` target of 16 B is reachable with `u32 start`, `u32 len_flags`, `u64 value`. The `SetSpan` target of 8 B is reachable with `u32 start`, `u32 len_flags`. Both require checked length arithmetic (F3) and are deferred to CH-07.

## 5. Baseline (CH-00 §7.3)

Command: `cargo test --release --all-features` against the pristine `aeb19021` export.

| Suite | Result |
|---|---|
| End-to-end | 19 passed, 0 failed |
| Doctests | 2 passed, 0 failed |
| Exit | 0 |

Log: `receipts/v01-release-all-features.log`.

## 6. Negative controls against V01

`negative-controls/chrysalis_negative_controls.rs`. Each test is `#[should_panic]` and passes only while its defect is present. Run against the pristine V01 export: all four pass.

| Control | Defect | Observed |
|---|---|---|
| NC1 | Split capture loses a mutation | Failed restore with `NC1: mutation lost across split capture` |
| NC2 | Out-of-range span admitted | Admitted at restore; panic at `src/set/arena.rs:124` on read |
| NC3 | Absent-key churn leaves tombstones | `NC3: absent-key churn left 10000 tombstones` |
| NC4 | Redundant insert reported as a change | `NC4: redundant insert reported as a change` |

These controls are the acceptance baseline for V02: each must stop reproducing its defect, and the V01 behaviour they describe must be recorded as superseded, not silently changed.

## 7. Scope note

No Kammi Library records were consulted. The directive's Notebook records (`note_*`) were not available from this session, so no historical claim is made beyond the source inspected here.
