# N9-ARENA-FIX-PASS-V01

Finding addressed: **N9** (new in this pass). A failed mutating call left the bytes it had appended to the arena. Recorded as an append-only entry in `TERMINAL-GATE-RECONCILIATION-V01.md` section 15.
Base candidate: `f53ee8e3` (HEAD before this pass). Branch: `lexicon-chrysalis-v02-2026-12-05`. Local only; not pushed.

## Outcome

- **N9 confirmed and fixed.** A failed call now leaves the arena length exactly as it was. The logical state, base identity, pending entries, rebuild flags, revision and outcome counters were already unchanged on failure. They are now pinned by tests.
- **Owner decision followed.** Per-call guarantees are kept. There is no cross-call all-or-nothing and no mandatory transaction machinery. The 4 GiB arena is not run; the limit is lowered for the tests.
- **N1 stays withdrawn.** Nothing here reopens it. See `N1-FIX-PASS-V01.md` and reconciliation section 14.
- **Disposition unchanged:** `CHRYSALIS_PARTIAL`.

## The finding (N9)

The per-call probe was written before any engine change. It asserts the logical state and then the arena length after a failed call. Three probes failed on the arena assertion, and the logical assertions held:

| Probe | Arena before | Arena after the failed call | Logical state |
|---|---|---|---|
| set `insert("bb")`, rebuild fails | 1 | 3 | unchanged |
| map `insert("bb")`, rebuild fails | 1 | 3 | unchanged |
| set `remove("a")` (tombstone for a base key), rebuild fails | 1 | 2 | unchanged |

**Cause.** `undo_status` restored the span record and never appended. It did not reclaim the key bytes that `apply_status` had appended for a new span. Compaction never runs inside a call, so the dead bytes stayed until a later successful compaction, which needs at least 4 KiB and a dead majority.

**Effect.** The mutation-outcome contract says a failed call leaves the buffer "exactly as before". The arena length and `size_in_bytes()` differed. Nothing logical changed.

**Found by** the per-call probe, not by the earlier reconciliation. The earlier reconciliation did not reach the arena undo path.

## The fix

1. **`core::admit_append(start, len, limit)`.** Checked addition, then a comparison with `limit`. A refusal reports the length it would have needed (saturated at `usize::MAX`) and the limit it was checked against. It is a pure function and has its own tests.
2. **`core::arena_limit()`.** Production returns `ARENA_LIMIT` (`u32::MAX`). A `cfg(test)` thread-local override lets tests lower it, in the same pattern as `FAIL_REBUILDS`. Only the append path calls it.
3. **`ArenaLimit` carries its limit,** so `ArenaLimitExceeded { requested, limit }` reports the effective limit. Before this change it always reported `ARENA_LIMIT`.
4. **`release_tail(span)`.** When undo removes a span that the apply had created, the arena is truncated to that span's start. This is valid because undo runs in reverse order of apply, and compaction does not run inside a call. A `debug_assert` checks the tail invariant on every such undo. This costs O(1) and needs no new undo state: the span record already holds the start offset.
5. **No preflight.** A single mutation is refused in `apply` before anything changes, so it needs no undo. For a bulk call, the existing undo log (one entry per applied key, already present before this pass) is the bounded state, and rewinding each entry is O(1). An exact preflight would plan every key twice, doubling the lookups, and would still need the undo for duplicate keys within one call. It is not needed.
6. **Test-only accessors.** `arena_bytes()` on both arenas, `core_for_test()` on both containers, and `generation` and `revision` made `pub(crate)` on `Core`. All are used only by the tests.

**Hot path.** The success path changes in one place: the new-key append now calls `admit_append(…, arena_limit())`. In production `arena_limit()` is the constant `ARENA_LIMIT`, so the comparison is the same one as before. Lookups, overrides, cancellations, planning, commits and compaction are unchanged. `release_tail` runs only in undo, which runs only on failure. The benchmarks were **not** re-run in this pass.

## Tests

New module `src/arena_failure_tests.rs` (`cfg(test)`, 18 tests). Set and map each have coverage.

- **Checked arithmetic:** `admit_append_accepts_up_to_and_including_the_limit`, `admit_append_refuses_one_byte_past_the_limit`, `admit_append_refuses_overflow_without_wrapping`, `admit_append_enforces_the_u32_limit_in_production` (64-bit only).
- **A single mutation refused at a small limit (nothing changes, then a retry succeeds):** `set_insert_refused_at_the_limit_changes_nothing`, `map_insert_refused_at_the_limit_changes_nothing`, `set_remove_refused_at_the_limit_changes_nothing`, `map_remove_refused_at_the_limit_changes_nothing`, `map_override_of_a_live_key_is_admitted_at_the_limit`.
- **A bulk call that fails after earlier keys of the same call were applied:** `set_bulk_refused_mid_call_undoes_the_call_and_keeps_earlier_calls`, `map_bulk_refused_mid_call_undoes_overrides_cancels_and_appends`. Each covers an override (map), a cancelled tombstone, an append, and the refused key. Each checks that earlier committed calls stay committed, and that the retry succeeds.
- **A single mutation whose rebuild fails after the buffer change (the undo path):** `failed_set_insert_leaves_the_arena_as_it_was`, `failed_map_insert_leaves_the_arena_as_it_was`, `failed_set_remove_of_a_base_key_leaves_the_arena_as_it_was`, `failed_map_remove_of_a_base_key_leaves_the_arena_as_it_was`, `failed_map_override_restores_the_previous_value_in_place`, `failed_set_remove_cancelling_a_pending_insert_restores_it`, `failed_map_resurrection_restores_the_tombstone`.

**Compared state.** The comparison (`Observed`) reads, under one lock: the logical entries (through the rebuild's own merge cursor); the pending entries with their tombstone flags; the base identity (address and length of the persisted bytes); the arena length; `generation`; `revision`; `buffer_touched`; `rebuild_overdue`; and the outcome counters `logical_mutations`, `noop_mutations` and `cancelled_entries`. Two counters are deliberately not compared, because they count work and failures by design: `base_lookups` (incremented while planning) and `failed_rebuilds` (incremented by the failure itself).

**Mutation check.** With the arena rewind disabled in both arenas, 6 of the 18 tests fail: the four rebuild-failure tests that append (insert and remove, set and map), and both bulk tests. The 12 that pass are the ones where nothing is appended (cancellations and overrides) or where the refusal happens before any change. The failing run is saved as a failed-attempt receipt, `receipts/n9-probe-rewind-disabled-FAILED.log` (12 passed, 6 failed). Its failures are the same residue the probe showed. The pre-fix probe run itself was not saved to a file, so this log is the saved receipt for that failure mode.

## Verification

| Command | Result | Log (under `receipts/`) |
|---|---|---|
| `cargo test --all-features --release` | 70 passed: lib 25, e2e 19, contracts 21, differential 3, doc 2 | `n9-fix-test-all-features-release.log` |
| `cargo test --no-default-features --release` | 61 passed: lib 25, e2e 16, contracts 15, differential 3, doc 2 | `n9-fix-test-no-default-features-release.log` |
| `cargo test --all-features` (debug, overflow checks on, `debug_assert`s active) | 70 passed | `n9-fix-test-all-features-debug.log` |
| `cargo clippy --all-targets --all-features --release -- -D warnings` | exit 0, 0 warnings | `n9-fix-clippy-all-features.log` |
| `cargo clippy --all-targets --no-default-features --release -- -D warnings` | exit 0, 0 warnings | `n9-fix-clippy-no-default-features.log` |
| Rewind disabled (mutation check) | 6 failed, 12 passed, exit 101 | `n9-probe-rewind-disabled-FAILED.log` |

The rewind was restored after the mutation check. A search for the mutation marker finds nothing, and the 18 tests pass again.

Source identity: `receipts/v02-n9-arena-fix-source-manifest.sha256.txt` (23 entries: the 22 of the N1 fix, plus the new `src/arena_failure_tests.rs`). The N1-fix manifest is kept as history.

## Not exercised

- **The real 4 GiB boundary** is not run at scale. The arena limit is exercised at configured small limits, and the arithmetic is checked at the `u32` limit. RL-07 stays open for a scale run.
- **Concurrency.** Every test is single-threaded. No concurrent-writer stress was run.
- **Benchmarks** were not re-run. The changed success-path code is the new-key admission, with the same comparison as before.
- **Cross-call all-or-nothing** is not implemented, by owner decision.
- **Clean-clone build** was not run.

## Status effects (proposed, for independent review)

- **CH-G5** sub-responsibilities: single mutation remains PASS_SCOPED, and now includes the arena length on failure. Bulk insert, all-or-nothing on a key-level failure: PARTIAL to PASS_SCOPED, at small limits. Bulk finish: PASS_SCOPED (N1 unchanged). The CH-G5 gate therefore moves from PARTIAL to PASS_SCOPED, scoped to the per-call guarantee.
- **CH-04** and **CH-08:** PARTIAL to PASS_SCOPED, with the same scope.
- **RL-08** (bulk undo on the arena limit): closed at small limits.
- **RL-07** (4 GiB boundary): stays open, status PARTIAL at small limits.
- **CH-G3** stays PARTIAL, for F14 (base validation). The bounded-admission sub-part now has tests, but F14 is still open.
- **Disposition** stays `CHRYSALIS_PARTIAL`. CH-G3 (F14), CH-G7 (no ablation), CH-G9 (NOT_EXECUTED), CH-G13 (clean clone and toolchain pin), CH-07 and CH-10 (deferred), the concurrency and million-key evidence, and V02-C (not started) remain as stated in sections 3, 7 and 8 of the reconciliation.
- **N2–N8 corrections** are still not applied. They are a separate batch (reconciliation RL-23).

## Clarification (appended 2026-12-05, evidence-hygiene pass)

This clarification is appended. It does not change the record above. It applies the owner's decision on the mutation check and the arena measures.

1. **The rewind-disabled run is a failed control, and a proxy for the defect.** `receipts/n9-probe-rewind-disabled-FAILED.log` (12 passed, 6 failed) is a run on the post-fix code with the rewind removed. It shows that the four rebuild-failure tests that append, and the two bulk tests, depend on the rewind. It is a proxy for the original N9 defect. It is not the original pre-fix probe execution receipt. That probe ran before the fix and its output was not saved to a file. Where this document calls the log "the saved receipt for that failure mode", read it as a proxy receipt.
2. **Arena length is restored. Allocated capacity is not.** The guarantee in this document covers the arena length (`data.len()`), the logical state, the base identity, the pending entries and the rebuild flags. It does not cover allocated capacity. `size_in_bytes()` in `set/arena.rs` and `map/arena.rs` counts `data.len()` plus `spans.capacity()` times the record size. `Vec::truncate` and `Vec::remove` do not release capacity. After a failed call, `size_in_bytes()` can therefore be larger than before the call. Where this document says "exactly as it was" or "exactly as before", it means the arena length and the logical state. It does not mean capacity. Tracked as RL-24 in `GATE-MATRIX-AND-LEDGER-CURRENT-V01.md`.
3. **No performance claim.** The success path now calls `admit_append`. The matched benchmarks were not rerun after that change, so no measured non-regression is claimed from source inspection. Tracked as RL-25.
4. **Status text.** The sentence above that says the N2 to N8 corrections "are still not applied" was true when it was written. Those corrections were applied in the evidence-hygiene pass. See `EVIDENCE-CORRECTIONS-V01.md`.
