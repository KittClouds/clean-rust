# CHRYSALIS-SHELL-CONTRACT-V01

Directive: `LEXICON-CHRYSALIS-V02` · Branch: `lexicon-chrysalis-v02-2026-12-05`
Crate: `rust/incremental-fst` (V02 candidate, standalone, not integrated)
Predecessor: Incremental FST V01 at `aeb19021`, preserved in git and reproduced from `git archive`.

This contract states what a caller of V02 may rely on. Where V02 changes a V01 behaviour, the
V01 behaviour is recorded as superseded, not silently altered.

## 1. Logical model

A container's logical state is the persisted FST *as amended by* its mutation buffer. The buffer is
base-relative (see `QUICKENING-ATLAS-V01.md`): it stores only the difference from the persisted FST.

| Buffer entry | Meaning |
|---|---|
| `Some(Some(v))` | key live with value `v`; the persisted FST does not hold `(key, v)` |
| `Some(None)` | key absent; the persisted FST holds it |
| no entry | logical state equals the persisted FST |

Reads (`contains`, `get`, `len`, `is_empty`, `stream`, `search`) reflect the logical state exactly.

## 2. Guarantees

| ID | Guarantee | Evidence |
|---|---|---|
| S1 | A mutating call takes full effect or returns an error with no change. For `bulk_insert` and `finish`, the guarantee is per call: a committed `bulk_insert` is not undone by a failed `finish` (mutation-outcome contract, Bulk insert). | `rollback_tests` (7 tests, including `failed_finish_keeps_committed_bulk_keys_and_retries` and `failed_map_finish_keeps_committed_bulk_entries_and_retries`); `arena_failure_tests` (18 tests: a failed call leaves the arena length, logical state, base and pending entries as they were) |
| S2 | A redundant mutation reports `NoChange`, writes nothing, and triggers no rebuild. | `nc4_*`, `restore...` in `v02_contracts`; differential tests |
| S3 | `checkpoint()` captures base, buffer, generation and revision under one lock. | `nc1_checkpoint_keeps_a_mutation_across_a_rebuild` |
| S4 | A buffer restored from serialised form is validated before any field is read. | `restore_rejects_*`, `restore_accepts_*` |
| S5 | Arena offsets never exceed `u32` addressing; exhaustion is an error, not wraparound. | `admit_append` checked arithmetic and refusals at configured limits (`arena_failure_tests`: boundary, overflow, u32 limit); see residual R3 |
| S6 | A stream is a snapshot at creation, holds no lock, and does not block writers. | `live_stream_does_not_block_writers` (witness with timeout), `stream_is_a_snapshot_of_its_creation_time` |
| S7 | `len`/`is_empty` agree with the stream count without walking the FST. | `len_agrees_with_the_stream_without_walking_it`; differential tests |
| S8 | Owned activation (`from_persisted_file`) is available and copies the file. | `from_persisted_file_copies_the_file` |
| S9 | Engine results equal `BTreeSet`/`BTreeMap` on fixed-seed traces, including rebuilds, bulk loads and checkpoint round trips. | `v02_differential` (5 seeds per container type, 3,000 steps each, 10 runs in total; corrected from "6 seeds", finding N2) |

## 3. Error contract

`IncrementalFstError` gains two variants, both non-exhaustive additions:

- `MalformedBuffer(&'static str)`: a restored buffer violates a structural invariant, or a restore
  supplies an initial buffer alongside a checkpoint that already carries one.
- `ArenaLimitExceeded { requested, limit }`: a new key would push the arena past `u32` addressing.

`CompactArenaSet::insert`/`remove` and `CompactArenaMap::insert`/`remove` **panic** at that limit,
because their V01 signatures return `bool`. `try_insert`/`try_remove` return the error instead.
Container methods always return the error.

## 4. Superseded V01 behaviour

| V01 behaviour | V02 behaviour | Compatibility effect |
|---|---|---|
| `insert` of a key the base already holds returned `BuffersModified` and wrote a live entry | returns `NoChange`, writes nothing | callers that persist on any non-`NoChange` result now persist less often |
| `remove` of an absent key returned `BuffersModified` and wrote a tombstone | returns `NoChange`, writes nothing | same as above |
| `persisted_fst_as_bytes` + `buffers_snapshot` as a pair | still present; can straddle a rebuild and lose a mutation | **superseded**: use `checkpoint()` |
| `stream()` held a read lock for its lifetime | snapshot; no lock | writes during a stream are now allowed and not seen by that stream |
| `len()` walked the stream with an allocation per key | base count plus buffer probes | same result, different cost |
| `insert(Vec<u8>)` | `insert<K: AsRef<[u8]>>` | source-compatible for `Vec<u8>` and slices |
| `from_persisted_mmap` safe | `unsafe fn` with a documented contract | **breaking**: callers must add `unsafe` |

## 5. Residuals (not addressed in this pass)

- R1. The base FST is checked by header only (`fst::raw::Fst::new`). Malformed base bytes are not
  detected. Treat base bytes with the trust level of the file that holds them.
- R2. `search` still materialises results and scans the whole buffer; no prefix narrowing (CH-10).
- R3. The arena bound is exercised at configured small limits, and its arithmetic is checked at the
  `u32` limit. Reaching 4 GiB in a test was not practical, so the real boundary is not exercised
  at scale. The bulk-insert rollback on `ArenaLimitExceeded` is exercised at a small limit
  (`arena_failure_tests`).
- R4. Span layout is unchanged (`Span` 12 B, `MapSpan` 24 B). The compact-layout target (CH-07) was not done.
- R5. Streams still allocate an owned `Vec<u8>` per key. Stream creation copies the buffer.
- R6. `insert` still copies a new key into the arena. The borrowed-key change removes only the
  caller's allocation for no-op and slice-sourced keys.
- R7. Counters are per instance. A container restored from a checkpoint starts at generation 0.
