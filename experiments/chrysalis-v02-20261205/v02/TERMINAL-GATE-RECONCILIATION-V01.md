# TERMINAL-GATE-RECONCILIATION-V01

Directive: `LEXICON-CHRYSALIS-V02` (terminal evidence reconciliation)
Candidate: `rust/incremental-fst` at commit `2ea87fc2`, branch `lexicon-chrysalis-v02-2026-12-05`.
Status of candidate: local only. No upstream. Not pushed. Not promoted. Not integrated into Phoenix or GENESIS.

Scope: evidence mapping and disposition only. No crate implementation, no test or benchmark execution, no push, no promotion, no production integration, and no V02-C work was performed in this pass. Test results are carried from the registered receipts. Source reads, log parsing, hash checks and Library read-backs were performed in this pass.

---

## 1. Proposed disposition

**Primary disposition: `CHRYSALIS_PARTIAL`.**

Required responsibilities remain incomplete:

- CH-G3 is PARTIAL: the persisted FST base is admitted on a header check only (F14).
- CH-G5 is PARTIAL: the bulk-finish error path breaks the stated `Err` contract (finding N1).
- CH-G7 is PARTIAL: no treatment is isolated by ablation.
- CH-G9 is NOT_EXECUTED: no consolidation-policy investigation was run.
- CH-G13 is PARTIAL: the evidence needed for a clean checkout is not in version control.

The conditional gates CH-G10, CH-G11 and CH-G12 were not executed.

The successfully demonstrated candidate capabilities are listed separately in section 6. They are not a substitute for the incomplete required gates.

No disposition in this pass authorizes production integration.

---

## 2. Method

1. Read the registered design and summary artifacts: CH-00 audit, V02 closeout, shell contract, quickening atlas, mutation-outcome contract, checkpoint receipt, admission controls and mmap audit.
2. Read the source paths that carry each responsibility: `core.rs` (mutate 546–572, bulk 578–620, rebuild_if_due 634–690) and `set/mod.rs`, `map/mod.rs` (checkpoint, bulk insert, bulk finish, mmap constructors).
3. Inventoried the test sources (`rollback_tests.rs`, `tests/e2e.rs`, `tests/v02_contracts.rs`, `tests/v02_differential.rs`) by function name.
4. Parsed all 70 benchmark result lines (35 per version) and recomputed medians, ranges and checksum agreement.
5. Recomputed SHA-256 of the 16 registered artifact files and checked each against the server-linked hash for attempt `a002`.
6. Compared the V01 scratch copy used for the V01 benchmark with the pinned V01 commit `aeb19021`, with CRs removed.

Not performed: `cargo test`, `cargo clippy`, the benchmarks, and a clean-clone build.

---

## 3. Gate matrix

Status vocabulary: `PASS`, `PASS_SCOPED`, `PARTIAL`, `FAIL`, `NOT_EXECUTED`, `NOT_APPLICABLE`. No gate was assigned `PASS` because every gate has at least one stated scope limit.

| Gate | Class | Status | Executed responsibility | Implementation location | Test or measurement evidence | Remaining limitation |
|---|---|---|---|---|---|---|
| CH-G0 | Required | PASS_SCOPED | V01 retained and reproducible | Commit `aeb19021` is an ancestor of HEAD and is contained in `origin/incremental-fst-2026-12-05`. V01 tree hash `249bce45…` matches CH-00 §1. | CH-00 §5 (19 e2e, 2 doctests on V01). CH-00 §6 (NC1–NC4 reproduced on V01). `receipts/v01-negative-controls-run-against-v02.log`: NC1 and NC2 panic as on V01; NC3 and NC4 fail, meaning the defects are gone. | V02 edits V01 files in place (12 modified, 5 new). `tests/e2e.rs` changed at unsafe and `insert` call sites. The scratch V01 copy used for the benchmark has two appended `#[cfg(test)]` layout probes (finding N5). |
| CH-G1 | Required | PASS_SCOPED | Complete source and operation audit | CH-00 §1–4: 18 V01 source files; 12 operation rows; findings F1–F15, each with source location and evidence. | Documentary audit with NC1–NC4 controls. Audit artifact is not among the 16 registered artifacts. | Single-author code reading. The operation table does not itemise `bulk_insert`, `force_rebuild`, `get_metrics` or the map `get` surface. Public `pub fn` count in `src`: 70 at V01, 84 at V02. |
| CH-G2 | Required | PASS_SCOPED | Coherent checkpoints | `set/mod.rs` `checkpoint()` takes one read lock and captures base, buffer, generation and revision (`checkpoint.rs`). | `nc1_checkpoint_keeps_a_mutation_across_a_rebuild`, `checkpoint_identifies_its_generation_and_revision`, `checkpoint_base_bytes_load_as_a_plain_fst`, `empty_checkpoint_round_trips`. Differential tests restore from checkpoints in the loop. | Single-threaded witnesses only. No concurrent-writer evidence; the directive forbids claiming concurrent qualification from these tests. Restored containers restart counters at generation 0 (shell contract R7). |
| CH-G3 | Required | PARTIAL | Validated restoration and bounded admission | `serde(try_from)` on `RawCompactArenaSet` and `RawCompactArenaMap`. `check_arena`: span bounds (checked addition), strict key order, no overlap, live count. Map tombstones must carry value 0. `from_checkpoint` refuses an initial buffer. | `restore_rejects_unsorted_keys`, `restore_rejects_overlapping_spans`, `restore_rejects_a_wrong_live_count`, `restore_rejects_a_map_tombstone_carrying_a_value`, `nc2_restore_rejects_an_out_of_range_span`, `restore_accepts_a_valid_snapshot_and_round_trips_it`, `restore_from_checkpoint_refuses_an_initial_buffer_in_options`. | Persisted FST base is checked by header only (F14, R1). Malformed base bytes are admitted and not tested. The arena-limit admission path is not exercised (R3). Serde-gated tests are excluded from the no-default-features run. |
| CH-G4 | Required for mapped support | PASS_SCOPED | Mapped-memory safety contract | `pub unsafe fn from_persisted_mmap` at `set/mod.rs:108` and `map/mod.rs:107`. Owned `from_persisted_file` (copies) at `set/mod.rs:91` and `map/mod.rs:90`. `SAFETY` comment at `tests/e2e.rs:540`. | `mmap_round_trip` under `unsafe`. `from_persisted_file_copies_the_file`. `CHRYSALIS-MMAP-SAFETY-AUDIT-V01.md` (registered). | File stability is caller-enforced and cannot be checked by the crate. No undefined-behaviour demonstration, as the directive requires. The V01 safe mmap constructor was removed, which is a breaking change. |
| CH-G5 | Required | PARTIAL | Explicit mutation and error semantics | `core.rs` `mutate`: plan, apply, `rebuild_if_due`, undo on `Err` (546–572). `rebuild_if_due` (634–690). Bulk undo log (578–620). | `rollback_tests` (5), `nc4_*` (2), `restoring_the_base_cancels_the_pending_entry`, `metrics_account_for_every_mutation`, differential suite. | **Defect (N1, FAIL for this sub-responsibility):** `finish_bulk_operations_and_rebuild_if_needed` (`set/mod.rs:171`, `map/mod.rs:170`) calls `rebuild_if_due(false)?`. A failed rebuild returns `Err` while the bulk changes stay buffered. The outcome contract says `Err` leaves no change. No test covers it. Arena-limit errors and the bulk undo on that limit are not exercised. |
| CH-G6 | Required | PASS_SCOPED | Exact independent differential behaviour | `tests/v02_differential.rs`: set against `BTreeSet`, map against `BTreeMap`. 5 seeds × 3,000 steps per type. Operations: insert, remove, bulk insert, force_rebuild, checkpoint and `from_checkpoint`, contains, len, stream order. Minimality check on base bytes. | 3 tests in the registered test log. Oracle is std, independent of the engine. | Key space is 259 keys (alphabet of 6, length 0–3): short keys only. Seeds are fixed. No failure injection in this suite. No V01-versus-V02 cross-run. The shell contract S9 says "6 seeds"; the code has 5 per type (finding N2). |
| CH-G7 | Required | PARTIAL | Attributable minimal-computation treatments | Counters `logical_mutations`, `noop_mutations`, `cancelled_entries`, `base_lookups`, `compactions`. Per-operation mechanisms in `QUICKENING-ATLAS-V01.md` §1. | `metrics_account_for_every_mutation` (asserts logical plus noop equals attempts, `failed_rebuilds == 0`, `num_rebuilds > 0`, `cancelled_entries > 0`). Benchmark buffer and rebuild counts (section 5). | No ablation. No run isolates cancellation, NoChange planning, compaction or the O(B) `len` path. The mixed-workload gain combines base-probe cost with buffer reduction. Rebuild key volume is counted in metrics but not in benchmark output. |
| CH-G8 | Required | PASS_SCOPED | Matched release-mode economics | `examples/bench_trace.rs` (SHA-256 `3614dbfb…`), identical in the V01 and V02 trees. 5 scenarios × 7 runs × 2 versions. Checksums and final lengths agree in every run. | `bench-v01-matched-trace-7run.log` and `bench-v02-matched-trace-7run.log` (70 lines). Section 5. | One Windows host. No CPU pinning recorded. Relative spread up to 0.98 of the median (V01 churn). The logs record neither build profile nor run order, so "interleaved" cannot be verified from them. Setup is excluded from timing in redundant, lookup and len. Whole-structure memory is not measured. |
| CH-G9 | Required | NOT_EXECUTED | Consolidation-policy investigation | None. V01 thresholds are retained unchanged: `DEFAULT_REBUILD_ADDS_COUNT` 10,000 and `DEFAULT_REBUILD_DELS_RATIO` 0.3 (`types.rs:49–51`). The V02 compaction floor (4 KiB) and half-dead rule were added without an investigation. V02-C is not implemented. | None. | Gate incomplete under the directive. Rebuild counts in the benchmark logs are observations, not a policy investigation. |
| CH-G10 | Conditional | NOT_EXECUTED | Snapshot-isolated consolidation | Not implemented. Consolidation runs inside the write-locked mutation path (`core.rs` 546–556, rebuild 634–690). Snapshot reads (checkpoint, stream) exist but are a different responsibility. | None. | Not represented as passed. The conditional trigger is not reproduced in the pasted directive, so this pass does not decide NOT_APPLICABLE. |
| CH-G11 | Conditional | NOT_EXECUTED | Immutable tiers | Not implemented. | None. | As CH-G10. |
| CH-G12 | Conditional | NOT_EXECUTED | Million-key scale demonstration | Not executed. Largest key count in any run: 200,000 (lookup base; churn fresh keys). | None. | No million-key run exists. |
| CH-G13 | Required | PARTIAL | Reproducible developmental release | Commit `2ea87fc2`, local only. `Cargo.toml` and `Cargo.lock` tracked. Corrected source-manifest receipt has 22 entries (SHA-256 `90fa4850…`). Superseded 21-entry receipt kept (`861cfdbf…`). | Library `a002` links 16 artifacts. All 16 local hashes match server hashes (checked in this pass; section 10). | Clean checkout cannot resolve receipt references: 10 `.log` and 4 `.txt` files in `receipts/` plus 1 `.log` in `ch00/receipts/` are ignored by `.gitignore` rules `*.log` and `*.txt` (finding N6, section 9). Toolchain `rustc/cargo 1.96.0` appears only in CH-00 §1. No `rust-toolchain` pin. No clean-clone build was run in this pass. Branch has no upstream. |

### 3.1 Sub-responsibility status for CH-G5

| Sub-responsibility | Status |
|---|---|
| Single mutation: NoChange, BuffersModified, FstRebuilt, Err with undo | PASS_SCOPED |
| Bulk insert: all-or-nothing on key-level failure | PARTIAL (undo path on key failure untested; arena-limit untested) |
| Bulk finish: `Err` from failed rebuild leaves no change | FAIL (N1) |

---

## 4. Treatment matrix (CH-00 to CH-14)

Columns: Implemented, Tested, Measured, Rejected, Deferred, Unexecuted. No treatment was built, measured and then rejected by a documented test, so no entry is marked Rejected.

| Flight | Responsibility | Implemented | Tested | Measured | Status | Note |
|---|---|---|---|---|---|---|
| CH-00 | Source and computational audit | Yes (document) | n/a | Layout sizes (V01): Span 12 B, MapSpan 24 B | PASS_SCOPED | CH-G1 |
| CH-01 | Coherent checkpoints | Yes | 4 tests plus differential round trips | No | PASS_SCOPED | Single-threaded witnesses |
| CH-02 | Validated restoration, bounded admission | Buffer validation yes; base validation no | 6 restore tests (nc2 and five `restore_*`) | No | PARTIAL | F14 open; arena limit untested |
| CH-03 | Mapped-memory safety | Yes (unsafe API, owned alternative) | mmap round trip; copy test | n/a | PASS_SCOPED | UB not tested, by design |
| CH-04 | Mutation outcome semantics | Yes | 5 rollback tests; metrics test | n/a | PARTIAL | Bulk-finish defect N1 |
| CH-05 | Mutation elision and cancellation | Yes (plan, NoChange, cancel to base, residue removal) | `nc3_*`, `nc4_*`, restore cancels pending, cancelled tombstone rollback | Yes: redundant 5.29×; churn 1.84×; churn residue 200,000 entries to 0 | PASS_SCOPED | Retained |
| CH-06 | Borrowed-key interfaces | Partial: `insert<K: AsRef<[u8]>>` | Existing tests | Not isolated | PARTIAL | Deferred remainder: arena still copies new keys (R6) |
| CH-07 | Compact navigational records | No | None | None | Deferred (NOT_EXECUTED) | Spans still 12 B and 24 B. Proposed optimisation, not a mandatory gate. Omission stays visible. |
| CH-08 | Batch admission | Yes (undo log; separate finish step) | `bulk_insert_reports_change_and_skips_redundant_keys` (success path only) | No | PARTIAL | Undo on key failure untested; finish defect N1 |
| CH-09 | Borrowed streaming and single-pass consolidation | Partial: owned lock-free snapshot streams (S6). Rebuild merge is V01 behaviour, not a V02 treatment. | `live_stream_does_not_block_writers` (single-thread witness with timeout); `stream_is_a_snapshot_of_its_creation_time` | No | PARTIAL | Borrowed streaming not implemented (R5, deferred) |
| CH-10 | Minimal-computation automaton search | No (search unchanged) | None | None | Deferred (NOT_EXECUTED) | F12 open |
| CH-11 | Consolidation economics | Instrumentation only (per-rebuild metrics, success only) | Metrics test | Rebuild counts in logs | Unexecuted (analysis) | No economics analysis |
| CH-12 | Arena retention policy | Yes (compaction at ≥4 KiB with dead×2 > len) | `compaction_bounds_arena_growth_under_churn` | Churn buffer bytes 6,400,000 (V01) to 1,600 (V02) | PARTIAL | Policy alternatives not investigated |
| CH-13 | Snapshot-isolated consolidation | No (snapshot reads only) | n/a | n/a | Unexecuted (conditional) | CH-G10 |
| CH-14 | Conditional immutable tiers | No | n/a | n/a | Unexecuted (conditional) | CH-G11 |

Deferred treatments: CH-07, CH-10, the borrowed-key remainder of CH-06, borrowed streaming of CH-09, and V02-C Metabolism (not listed as a flight).

---

## 5. Benchmark evidence

### 5.1 Operation schedules (from `examples/bench_trace.rs`)

| Scenario | Schedule | Timed region |
|---|---|---|
| mixed | 200,000 operations over a 50,000-key space: 40% insert, 40% remove, 20% contains. Starts empty. | From empty set |
| redundant | 10,000 preloaded keys plus force_rebuild, then 200,000 operations: half re-insert present keys, half remove absent keys. | After setup |
| churn | 200,000 fresh-key inserts, each removed immediately (400,000 mutations). Starts empty. | From empty set |
| lookup | 200,000 inserts plus force_rebuild, then 2,000,000 contains over keys drawn from 400,000 (about half present). | After setup |
| len | 100,000-key base plus force_rebuild; 500 random inserts over 500 candidate keys (about 315 live pending entries); 200 `len` calls. | After setup |

Seeds are fixed per run index. Both versions see the same trace; checksums and final lengths agree on every run.

### 5.2 Timing (milliseconds, 7 runs each)

| Scenario | V01 min / median / max | V02 min / median / max | Ratio (median) | Ranges disjoint | Relative spread V01 / V02 |
|---|---|---|---|---|---|
| mixed | 264.66 / 275.99 / 306.47 | 221.32 / 241.45 / 248.27 | 1.14 | Yes | 0.15 / 0.11 |
| redundant | 233.64 / 313.60 / 468.04 | 54.18 / 59.28 / 80.31 | 5.29 | Yes | 0.75 / 0.44 |
| churn | 120.46 / 127.75 / 245.04 | 58.20 / 69.55 / 78.62 | 1.84 | Yes | 0.98 / 0.29 |
| lookup | 645.62 / 862.02 / 1038.62 | 635.42 / 859.55 / 972.18 | 1.00 | No | 0.46 / 0.39 |
| len (200 calls) | 4505.85 / 4704.55 / 5138.20 | 7.77 / 10.77 / 11.94 | 436.9 | Yes | 0.13 / 0.39 |

Per `len` call: V01 about 23.5 ms; V02 about 0.054 ms.

Interpretation: the mixed-workload ranges are disjoint, but the difference is 14% on a noisy host. It is an observation, not a universal improvement. Lookup is at parity.

### 5.3 Work evidence (counted, not timed)

| Scenario | Buffer entries, V01 median (range) | Buffer entries, V02 median (range) | Buffer bytes, V01 → V02 (median) | Rebuilds, V01 → V02 |
|---|---|---|---|---|
| mixed | 13,258 (314–13,975) | 3,771 (3,245–4,574) | 424,256 → 123,952 (3.42×) | 11 (11–12) → 4 |
| redundant | 5,595 (859–6,019) | 0 | 179,040 → 0 | 29 (29–30) → 2; setup accounts for 2 |
| churn | 200,000 | 0 | 6,400,000 → 1,600 | 0 → 0 |
| lookup | 0 | 0 | 0 → 0 | 21 → 21 (setup) |
| len | 315 (305–323) | 315 (305–323) | 10,080 → 10,080 | 1 → 1 |

Reading the table:

- **Redundant** shows the clearest reduction in consolidation work: operational rebuilds drop from 27–28 to 0.
- **Churn** shows the removal of tombstone residue: 200,000 entries become 0, with 1,600 bytes of dead arena left below the 4 KiB compaction floor.
- **Mixed** shows about 3.4× fewer buffer bytes at the median and about 3× fewer operational rebuilds. The atlas's "about 4×" came from run 0 alone (3.9×).
- **len** changes the per-call cost from a stream walk to a buffer count. The operation count is not logged.
- **Lookup** has no reduction. The code path is unchanged.

---

## 6. Demonstrated candidate capabilities

These are supported by the cited evidence, within the scopes stated in section 3:

- Checkpoint capture under one read lock. A checkpoint taken before a rebuild keeps the pending mutation (single-threaded witness).
- Structural admission of a restored buffer: sort, bounds, overlap, live count, map tombstone value.
- Single-mutation atomicity when the rebuild fails: the buffer change is undone and the caller gets `Err`. Shown with an injected failure.
- Redundant mutations report `NoChange`, write nothing and trigger no rebuild.
- Absent-key residue is removed and pending entries cancel against the base. Churn: 0 buffer entries.
- Snapshot streams hold no lock, and a writer on the same thread does not deadlock (single-thread witness with timeout).
- `len` and `is_empty` run in O(B) without walking the base, and agree with the stream count in the tests.
- Rebuild metrics are recorded on success only, with a separate failure counter.
- The mmap constructor is `unsafe`, and an owned file activation is available.

Not demonstrated: persisted base validation, concurrent-writer behaviour, the arena limit, search narrowing, compact layout, consolidation policy, immutable tiers, million-key scale.

---

## 7. Known outstanding responsibilities (explicit reconciliation)

| Item | Status in this pass | Reconciliation |
|---|---|---|
| F14 FST base validation | OPEN | Header check only. Documented as a trust boundary (R1). Not closed. Affects CH-G3. |
| CH-07 descriptor layout | DEFERRED | Not implemented. Targets of 8 B and 16 B (CH-00 §4) remain unmet. Not a mandatory gate. |
| CH-10 search narrowing | DEFERRED | F12 open. Not a mandatory gate. |
| Unimplemented V02-C Metabolism | NOT_EXECUTED | No policy investigation. Affects CH-G9, and therefore the gate remains incomplete. |
| NC2 replacement | RESOLVED AS REPLACEMENT | `nc2_restore_rejects_an_out_of_range_span` (serde-gated) is the specific control. The V01 NC2 probe still passes on V02, but for a different reason (a panic at the new rejection). The V01 control is recorded as superseded, not as passing. |
| Concurrent-writer stress testing | NOT_EXECUTED | Only one single-thread witness exists. No concurrent qualification is claimed. |
| 4 GiB arena boundary | NOT_EXERCISED | Code inspection only. A future test could exercise checked arithmetic with synthetic spans against a small arena, without allocating 4 GiB. Its scope would have to be stated accurately. Not implemented here. |
| Incomplete admission or malformed-state controls | OPEN | Base bytes (F14); arena-limit admission; no corruption or fuzz tests of serialised form; bulk-finish defect N1. |
| Million-key demonstration | NOT_EXECUTED | Largest run: 200,000 keys. |

---

## 8. Residual ledger

| ID | Residual | Gates affected | Status | What would close it (not executed here) |
|---|---|---|---|---|
| RL-01 | F14 base FST validation | CH-G3 | OPEN | Structural verification of persisted bytes, or an owner decision to accept the trust boundary |
| RL-02 | CH-07 compact layout | CH-G7 (indirect) | DEFERRED | Implement 8 B and 16 B targets with checked arithmetic; measure |
| RL-03 | CH-10 search narrowing (F12) | none mandatory | DEFERRED | Prefix narrowing with differential prefix tests |
| RL-04 | V02-C Metabolism | CH-G9, CH-G10, CH-G11 | NOT_EXECUTED | Policy investigation on fixed traces; ablation; threshold choice |
| RL-05 | NC2 non-specific control | CH-G3 | REPLACED | Already replaced. V01 control kept as superseded history. |
| RL-06 | Concurrent-writer stress | CH-G2, CH-G10 | NOT_EXECUTED | Multi-threaded writers, readers and streams across checkpoint and rebuild |
| RL-07 | 4 GiB arena boundary | CH-G3, CH-G5 | NOT_EXERCISED | Synthetic admission tests at the boundary, scope stated |
| RL-08 | Bulk undo on arena limit | CH-G5, CH-08 | NOT_EXERCISED | Test once RL-07 approach exists |
| RL-09 | Malformed-state controls | CH-G3 | OPEN | Corruption tests on base and buffer; fuzzing of serialised form |
| RL-10 | Million-key demonstration | CH-G12 | NOT_EXECUTED | Matched release benchmark at 1,000,000 keys (not authorised here) |
| RL-11 | Bulk-finish error semantics (N1) | CH-G5, CH-04, CH-08 | DEFECT | Undo bulk changes on finish-rebuild failure, or amend the contract explicitly; add an injected-failure test |
| RL-12 | Consolidation-policy investigation | CH-G9, CH-G7 | NOT_EXECUTED | Same as RL-04 |
| RL-13 | Checkpoint generation resets on restore (R7) | CH-G2 | OPEN, documented | Define a restore identity, or document counters as container-local |
| RL-14 | Clean-checkout evidence gap | CH-G13 | OPEN | Owner decision on the allowlist (section 9) |
| RL-15 | Toolchain not recorded or pinned in V02 receipts | CH-G13 | OPEN | Record rustc and cargo versions in the V02 closeout; consider a toolchain file |
| RL-16 | Clean-clone build and test | CH-G13 | NOT_EXECUTED | Fresh clone of `2ea87fc2`, then test and clippy |
| RL-17 | Differential key space and seeds | CH-G6 | LIMITATION | Larger alphabets and key lengths; more seeds; failure injection; cross-version run |
| RL-18 | Benchmark host and profile | CH-G8 | LIMITATION | Pinned environment; record build profile, run order and timestamps; memory measurement |
| RL-19 | Per-treatment ablation | CH-G7 | NOT_EXECUTED | Ablation builds isolating cancellation, NoChange planning, compaction and O(B) len |
| RL-20 | Compaction policy investigation | CH-G9, CH-12 | NOT_EXECUTED | Sweep of the 4 KiB floor and half-dead rule on fixed traces |
| RL-21 | Borrowed-key and borrowed-stream remainders | CH-06, CH-09 | DEFERRED | Borrowed key path; borrowed stream without per-key allocation |
| RL-22 | Breaking API changes | disclosure | DOCUMENTED | Caller review: unsafe mmap; generic `insert`; `CompactArenaSet::insert` and `CompactArenaMap::insert` panic at the arena limit, which is untested |
| RL-23 | Evidence-hygiene corrections (N2–N8) | disclosure | OPEN | Apply corrections listed in section 11. Not applied here, to keep the candidate record stable. |

---

## 9. Findings from this pass

**N1: bulk-finish error semantics (defect).** `finish_bulk_operations_and_rebuild_if_needed` in `set/mod.rs:171` and `map/mod.rs:170` calls `rebuild_if_due(false)?`. If the rebuild fails, the call returns `Err`, but the bulk changes already buffered by `bulk_insert` remain. The outcome contract says `Err` means the buffer is exactly as before the call. No test covers this path. The rebuild still records `rebuild_overdue`, so a later mutation retries it. The defect is a contract breach, not data corruption in the evidence shown. Not fixed here.

**N2: seed count.** `CHRYSALIS-SHELL-CONTRACT-V01.md` S9 says "6 seeds". The differential code has 5 seeds per container type, 10 runs in total.

**N3: buffer memory claim.** `QUICKENING-ATLAS-V01.md` §3 says the buffer memory saving is "about 4×". That figure is run 0 only (3.9×). The median over seven runs is 3.42×, and V01's buffer ranges from 10 KB to 447 KB.

**N4: `len` pending count.** The atlas describes "500 pending". The trace inserts 500 random keys from a 500-key range, which leaves about 315 live pending entries.

**N5: V01 scratch copy.** CH-00 §1 describes the baseline as a pristine `git archive aeb19021` export. The V01 copy used to build the benchmark differs from `aeb19021` in two files, `src/set/arena.rs` and `src/map/arena.rs`. Each has an appended `#[cfg(test)]` module that prints layout sizes. These modules are compiled out of release examples, so the benchmark numbers are not affected. An earlier note that the copy matched `aeb19021` ignoring CRLF was wrong.

**N6: evidence not in version control.** `.gitignore` lines 13 (`*.log`) and 69 (`*.txt`) exclude the test, clippy, benchmark and negative-control logs, the source-manifest receipts (both versions), and the Library register outputs. The repository tracks no `.log` or `.txt` files. A clean checkout therefore cannot resolve the closeout's `receipts/` references.

**N7: F10 wording.** CH-00 F10 says "deadlock test not yet written". `live_stream_does_not_block_writers` now exists. It is a single-thread witness, so F10 is resolved for that case only.

**N8: S1 evidence.** Shell contract S1 cites `rollback_tests` (5 tests). None of those tests covers the bulk path (N1).

---

## 10. Library correspondence

| Attempt | Run key suffix | Request id | Relationship | Status recorded | Artifacts linked |
|---|---|---|---|---|---|
| a001 | `…:a001` | `local-f0eea6f7c79f43be84ba87da1579fc0f` | First accepted registration. Preserved. | None: no terminal status (`finished_ms` null) | 9 (receipts only). The 7 `v02/` documents were not linked. |
| a002 | `…:a002` | `local-da3d82844446435fbde26321d6bc39a8` | Retry of `a001` (`retry_of` and `retried_by` set both ways) | `succeeded`, `finished_ms` 1796512576134 | 16 (all manifest artifacts) |

Run key prefix: `research:run:lexicon-chrysalis-v02:chrysalis-v02-verify-20261205t231232z`.

- Authority: `proposed` on both attempts. Nothing was granted or promoted.
- Retention: `metadata_only`. Review: `ai_only`, no reviewers.
- `succeeded` describes execution status. It does not establish that any scientific gate passed.
- Rejected attempts are kept as receipts: `INVALID_ARGUMENT` (artifact class `doc`), and `CONFLICT` (create-only request id reused with different input).
- The superseded source-manifest receipt (`861cfdbf…`) is linked only by `a001`. The corrected receipt (`90fa4850…`) is linked by `a002`.
- This reconciliation pass has not been registered in the Library.

### 10.1 Local-to-server hash correspondence (checked in this pass)

| Manifest path | Class | Local SHA-256 | Linked by a002 |
|---|---|---|---|
| receipts/v02-test-all-features-release.log | log | 70a0080f579835a013bfdf348ad6befae878ec9484f153409410c22a3e75cd42 | yes |
| receipts/v02-test-no-default-features-release.log | log | cc9f25b6fd4623ec3478eecd3f1508436960d0666ca947e2992f8eda8b449d05 | yes |
| receipts/v02-test-all-features-debug.log | log | d9dcb85d8364f003e8ee51f691d879ae1ebf61e5da65adb5b0e1ec54ed410d74 | yes |
| receipts/v02-clippy-all-features.log | log | c7392da6a4b5525f6874c25af96e08e25b51a4249d8b12bb9edb6833094071b3 | yes |
| receipts/v02-clippy-no-default-features.log | log | 918171796f983224cde918a619c1a03e7a6128f5358af88f0167d0b33f24891b | yes |
| receipts/v01-negative-controls-run-against-v02.log | log | de9604e823420fc7ff194d66be9fe73a6e887907abd9fea10c798986022234a4 | yes |
| receipts/bench-v01-matched-trace-7run.log | log | c6319489a27f25a118739e6a19212c928ededff5902d5d88a4a093c76ab1ffbe | yes |
| receipts/bench-v02-matched-trace-7run.log | log | f775fc66298c8e93d6b791ef42d52a9f51847b1cd6af73282838d1c2f1a6883e | yes |
| receipts/v02-source-manifest.sha256.txt | receipt | 90fa4850ee9c1247166a9c7e485db39af7d53b220fa9b41fa87a04c454e2c215 | yes |
| v02/CHRYSALIS-V02-CLOSEOUT.md | summary | e70b26f9314f0b0c437d74ea25c338e2c771b324ade628cc8f3b4e8f74632975 | yes |
| v02/CHRYSALIS-SHELL-CONTRACT-V01.md | design | da1f36afb1f2aa27b8f401a47e80b0803e3b90feef7b31050e08e191ce36c342 | yes |
| v02/CHRYSALIS-CHECKPOINT-RECEIPT-V01.md | design | f80e88be5d166d5ff8a48478082f5119c6a86ede94ce8cd0ed6382b731222771 | yes |
| v02/CHRYSALIS-ADMISSION-CONTROLS-V01.md | design | 59c7c83cbb52f6647aaf827603a6d4f205aaed09f5c65cc2cb07b41503997778 | yes |
| v02/CHRYSALIS-MMAP-SAFETY-AUDIT-V01.md | design | cc4d469cbd4750124de4a843328ba1ac31f15dafd2c027d0804fdddb40de0fd5 | yes |
| v02/CHRYSALIS-MUTATION-OUTCOME-CONTRACT-V01.md | design | 4140fb82165095580d71192e3178b0f4537d04b14066d8da89063e56902a2156 | yes |
| v02/QUICKENING-ATLAS-V01.md | design | 4de8c14da4998a879033aa6f0354c32162c0a09fa4872f93b47c4299779efa32 | yes |

Result: 16 of 16 linked.

---

## 11. Evidence retention proposal (not applied)

This proposal needs owner approval. Nothing is force-added, no ignore rule is changed, and nothing is pushed.

**Proposed allowlist (not ignored, sanitised):**

- `v02/*.md`: the seven design and summary documents, `LIBRARY-REGISTRATION-V01.md`, and this document.
- `ch00/CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md`
- `ch00/negative-controls/chrysalis_negative_controls.rs`
- `manifest.json`
- `manifest.json.kammi-request.json` (contains request ids and run keys; no principal identifiers)
- `receipts/library-register-attempt2.json` (CONFLICT text only)

Of these, everything except this document is already in `2ea87fc2`.

**Requires an owner decision (excluded by `.gitignore`):**

- Test, clippy, benchmark and negative-control logs (10 in `receipts/`, plus 1 in `ch00/receipts/`).
- Source-manifest receipts (both versions) and Library register outputs (4 `.txt` files in `receipts/`).
- `ch00/receipts/v01-release-all-features.log` contains a personal scratch path. It must be sanitised before any retention.

Options for the owner: an explicit exception rule, a sanitised summary with hashes in a non-ignored format, or the current state (local files, registered by hash). Renaming the files to avoid the ignore rules would bypass repository policy, and is not proposed.

**Never retained in version control:**

- `receipts/library-receipt-a001.json`
- `receipts/library-receipt-a001-recheck.json`
- `receipts/library-receipt-a002.json`
- `receipts/library-register-a002.txt`

These contain principal and installation identifiers. They stay untracked on disk.

---

## 12. Recommended corrections (not applied)

1. Shell contract S9: "6 seeds" should read "5 seeds per container type, 3,000 steps each".
2. Shell contract S1: add the bulk-finish path to the evidence, or record it as an exception (N1).
3. Quickening atlas §3: replace "about 4×" with the median-based 3.4× and state that run 0 gave 3.9×.
4. Quickening atlas §2: replace "500 pending" with "500 random inserts, about 315 pending entries".
5. CH-00 §1: "pristine export" should note the two appended probe modules in the scratch copy used for the V01 benchmark (N5).
6. CH-00 F10: add that only a single-thread witness exists.
7. V02 closeout: add the toolchain version to the verification section (RL-15).
8. Closeout "Known limits": add N1 and the N6 evidence gap.

---

## 13. Terminal disposition

**Selected: `CHRYSALIS_PARTIAL`.** Useful engineering progress with incomplete required responsibilities.

Treatment-level statuses are given in section 4. The gate statuses are given in section 3.

Why not the other permitted dispositions:

- `CHRYSALIS_SHELL_QUALIFIED`: not available. CH-G3 is PARTIAL (F14). CH-G5 has a failing sub-responsibility (N1).
- `CHRYSALIS_MINIMAL_COMPUTATION_CANDIDATE`: the candidate reductions are demonstrated (section 6), but CH-G5 has a failing sub-responsibility and CH-G7 is PARTIAL. Under the directive, the result is partial where mandatory responsibilities remain incomplete.
- `CHRYSALIS_ADAPTIVE_CONSOLIDATION_CANDIDATE`: not available. CH-G9 is NOT_EXECUTED.
- `CHRYSALIS_SNAPSHOT_ISOLATED_CANDIDATE`: not available. CH-G10 is NOT_EXECUTED.
- `CHRYSALIS_WORKLOAD_SPECIALIZED`: the performance evidence is consistent with it: large gains on redundant, churn and len; modest on mixed; parity on lookup. It cannot be selected while mandatory gates are incomplete. It may be reconsidered after a later pass.
- `CHRYSALIS_V01_RETAINED`: not supported by the evidence. No measured regression appears in the V02 scenarios. V01's defects are confirmed by NC3 and NC4 and by the CH-00 findings. The API breaks are real (RL-22), but they do not outweigh the measured benefits.

Statements:

- No production integration is authorised by this disposition.
- The candidate is not promoted.
- V02-C has not been started.
- The local commit is not pushed and has no upstream. It must not be described as remotely available.
- The `succeeded` Library status describes execution, not scientific acceptance.

**Requested for independent scientific review:** the gate matrix (section 3), the treatment matrix (section 4), the residual ledger (section 8), and the proposed disposition (section 13).

---

## 14. Addendum: N1 re-examined in the fix pass

This addendum supersedes the N1 statements in sections 3, 3.1, 4, 8 (RL-11) and 9 (N1, N8). The rest of the reviewed record stands as written.

- **N1 is withdrawn as a defect.** A failed `finish` leaves the buffer and base unchanged. The keys it leaves buffered were committed by earlier `bulk_insert` calls that returned `Ok`, which is V01 behaviour. The per-call contract held in `2ea87fc2`. The gap was an untested path and an unstated cross-call boundary.
- **Pinned, not changed.** Two tests were added and pass on the pre-fix code. Doc comments and the two contract documents now state the per-call scope. Full detail, verification and the owner decision are in [N1-FIX-PASS-V01.md](N1-FIX-PASS-V01.md).
- **Status changes.** CH-G5 sub-responsibility "bulk finish `Err` leaves no change for the call": FAIL becomes PASS_SCOPED. CH-G5 remains PARTIAL, because the arena-limit path and the bulk undo on a key-level failure are untested. CH-04 and CH-08 remain PARTIAL for the same reasons. RL-11 is closed. N8 is closed.
- **Open decision.** Whether a bulk sequence should be all-or-nothing across calls. This needs a staged-visibility change, which is a V01-visible behaviour change, and is not made here.
- **Disposition unchanged:** `CHRYSALIS_PARTIAL`. CH-G3 (F14), CH-G7, CH-G9 and CH-G13 remain as stated in section 3.

---

## 15. Addendum: N9, arena bytes left by failed calls

This addendum adds to section 14. It does not rewrite it. Where it differs from sections 3, 3.1, 4, 8 and 9 as reviewed, this section governs. Section 14, and the N1 withdrawal in it, stand.

- **N9 (new).** A failed call left the bytes it had appended to the arena. `undo` restored the span record and did not reclaim the bytes. The logical state, base and pending entries were correct. Probe before the fix: arena 1 to 3 (set insert), 1 to 3 (map insert), and 1 to 2 (set tombstone of a base key). N9 was found by the per-call probe, not by the reconciliation.
- **Fixed.** Undo of a span that the apply created truncates the arena back to that span's start. Admission goes through `admit_append`, and a test can lower the limit. Details and evidence are in [N9-ARENA-FIX-PASS-V01.md](N9-ARENA-FIX-PASS-V01.md).
- **Per-call controls (owner decision).** Refusal at the arena limit, a bulk key-admission failure after earlier keys of the same call were applied, overrides, tombstones and cancellations, previously committed calls, the state comparison, and the retry are covered for set and map (`arena_failure_tests`, 18 tests). The limit is configured small. The 4 GiB boundary is not run at scale.
- **Status changes (proposed, for independent review).** CH-G5: single mutation PASS_SCOPED; bulk key-level undo PARTIAL to PASS_SCOPED; bulk finish PASS_SCOPED (N1 unchanged). CH-04 and CH-08: PARTIAL to PASS_SCOPED. RL-08 closed at small limits. RL-07 (4 GiB boundary at scale) stays open. Section 3 row CH-G5, and sections 3.1 and 4 rows CH-04 and CH-08, say "arena-limit untested". That is superseded by this section.

---

## 16. Addendum: evidence-hygiene pass (N2 to N8), 2026-12-05

This addendum adds to sections 14 and 15. It does not rewrite them. Where it differs from sections 3, 3.1, 4 and 8 as reviewed, this section governs for current status. The owner's decision of 2026-12-05 was applied: documentation-only corrections, historical records preserved, resolved findings not reopened, and disposition `CHRYSALIS_PARTIAL` retained.

- **Corrections applied, each in place with a dated note.** N2: shell S9 now reads 5 seeds per container type, 3,000 steps each, 10 runs in total. N3 and N4: the atlas states the 3.4× ratio of seven-run medians, with run 0 at 3.9×, and the `len` scenario has about 315 pending entries. N5 and N7: the CH-00 baseline note and the F10 witness. N8 was already resolved by the N1 fix pass and is not reopened. N6 is recorded, not edited. Register: `v02/EVIDENCE-CORRECTIONS-V01.md`.
- **Statistic stated (N3).** The 3.42 in section 9 is the ratio of the seven-run medians (424,256 / 123,952). The median of the paired per-run ratios is 3.31, and the paired ratios range from 0.08 to 4.2. The headline is the ratio of medians. `buffer_bytes` is read after the timed loop, so it depends on when the last rebuild ran.
- **Gate changes (owner decision).** CH-G5 PARTIAL to PASS_SCOPED, scoped to the per-call guarantee at small limits. CH-04 and CH-08 PARTIAL to PASS_SCOPED, same scope. CH-G3 stays PARTIAL, pending F14. CH-G13 stays PARTIAL. RL-08 CLOSED at small limits. RL-07 OPEN (the 4 GiB boundary is not run). RL-23 CLOSED by this pass.
- **Arena length and allocated capacity are different.** Undo restores the arena length and the logical state. It does not release allocated capacity, so `size_in_bytes()` can stay higher after a failed call. Recorded as RL-24, and noted in the mutation outcome contract.
- **The rewind-disabled run is a proxy.** It is a failed control on post-fix code. It is not the original pre-fix probe receipt, which was not saved. See the clarification appended to `N9-ARENA-FIX-PASS-V01.md`. Recorded as RL-26.
- **No performance claim.** The matched benchmarks were not rerun after the admission change. No non-regression is claimed from source inspection. Recorded as RL-25.
- **Evidence hygiene.** Identifier-bearing originals are unchanged. Sanitised derivatives are in `receipts/sanitized/`, with hashes in `SANITIZATION-MANIFEST.json`. The reproducibility allowlist is `v02/REPRODUCIBILITY-ALLOWLIST-V01.md`. No ignore rule was changed. The owner chooses how the non-identifier evidence is tracked (RL-14).
- **Current matrix.** `v02/GATE-MATRIX-AND-LEDGER-CURRENT-V01.md` gives the current gate matrix, the treatment changes and the residual ledger. It supersedes sections 3, 3.1, 4 and 8 for current status, to the extent of the changes listed here. The historical sections stand as reviewed.
- **Not done in this pass.** The 4 GiB experiment, the million-key campaign and V02-C were not started. Nothing was pushed or registered in the Library in this pass. The closeout's toolchain and known-limits edits (section 12, items 7 and 8) are outside N2 to N8 and were not made. RL-15 stays open.
- **Disposition unchanged:** `CHRYSALIS_PARTIAL`. CH-G3 (F14), CH-G7, CH-G9 and CH-G13 remain as stated in section 3.
