# N1-FIX-PASS-V01

Finding addressed: **N1**, bulk-finish error semantics, recorded in `TERMINAL-GATE-RECONCILIATION-V01.md` §9.
Candidate before this pass: `2ea87fc2`. Branch: `lexicon-chrysalis-v02-2026-12-05`. Local only; not pushed.

## Outcome

**N1 is withdrawn as a defect. No behaviour changed.**

The reconciliation described a contract breach: a failed `finish_bulk_operations_and_rebuild_if_needed` returns `Err` while bulk changes stay buffered. Re-examination shows the per-call contract already holds:

- `finish` changes nothing in the buffer or base when its rebuild fails. The rebuild injects its failure before any state change, and the persisted bytes are swapped only on success.
- The failed rebuild sets `rebuild_overdue` and increments `failed_rebuilds`. Those are metrics and the retry flag, not buffer state.
- The keys that remain buffered were committed earlier, by `bulk_insert` calls that returned `Ok`. V01 defined that behaviour: each call commits on `Ok`, and `finish` is the separate rebuild step. V01 test `bulk_insert_never_rebuilds_until_finished` covers it.

The gap was real but narrower: no test covered the failure path, and the doc comments did not state the cross-call boundary. Both are now addressed.

## Changes

| File | Change |
|---|---|
| `rust/incremental-fst/src/rollback_tests.rs` | Two tests added: `failed_finish_keeps_committed_bulk_keys_and_retries` (set) and `failed_map_finish_keeps_committed_bulk_entries_and_retries` (map). The module now has 7 tests. |
| `rust/incremental-fst/src/set/mod.rs` | Doc comments on `bulk_insert` and `finish_bulk_operations_and_rebuild_if_needed`: per-call commit, and what `Err` leaves behind. |
| `rust/incremental-fst/src/map/mod.rs` | Same doc comments for the map. |
| `v02/CHRYSALIS-MUTATION-OUTCOME-CONTRACT-V01.md` | Bulk section: per-call guarantee, `finish` failure semantics, and the explicit statement that there is no all-or-nothing guarantee across calls. |
| `v02/CHRYSALIS-SHELL-CONTRACT-V01.md` | S1 row: scope made per call; evidence cites the two new tests. |

Not changed: `core.rs`, both arena modules, the stream modules, metrics, and every code path that runs during an operation. The changed Rust lines are tests and doc comments only. The three files whose SHA-256 changed are `src/rollback_tests.rs`, `src/set/mod.rs` and `src/map/mod.rs`.

## Verification (this pass)

| Command | Result | Log |
|---|---|---|
| `cargo test --all-features --release` | 52 passed, 0 failed (was 50) | `receipts/n1-fix-test-all-features-release.log` |
| `cargo test --no-default-features --release` | 43 passed, 0 failed (was 41) | `receipts/n1-fix-test-no-default-features-release.log` |
| `cargo test --all-features` (debug, overflow checks on) | 52 passed, 0 failed | `receipts/n1-fix-test-all-features-debug.log` |
| `cargo clippy --all-targets --all-features --release -- -D warnings` | exit 0 | `receipts/n1-fix-clippy-all-features.log` |
| `cargo clippy --all-targets --no-default-features --release -- -D warnings` | exit 0 | `receipts/n1-fix-clippy-no-default-features.log` |

The two new tests were also run before the doc and contract edits, against the code of `2ea87fc2`. Both passed on that code, which is the evidence that the behaviour already held.

Not run in this pass: the benchmarks (no hot path changed) and a clean-clone build.

Source identity: `receipts/v02-n1-fix-source-manifest.sha256.txt` (22 entries, including `Cargo.lock`). The 22-entry manifest for `2ea87fc2` is kept as history.

## Decision left to the owner: all-or-nothing across calls

Not implemented. A sequence of several `bulk_insert` calls followed by `finish` has no all-or-nothing guarantee. Providing one would need either:

- a staged model, where keys are invisible until `finish` commits them. This changes V01 visibility, which is a breaking change; or
- undoing calls that already returned `Ok`. This retroactively invalidates results the caller has already received.

Neither is authorised by the directive as written, so the per-call guarantee stands.

## Status effects on the reconciliation

- N1 (§9) is withdrawn as a defect. RL-11 is closed. N8 (S1 evidence cites no bulk test) is closed.
- CH-G5, sub-responsibility "bulk finish: `Err` leaves no change for the call": FAIL becomes PASS_SCOPED, scoped to the call.
- CH-G5 stays PARTIAL. The arena-limit path and the bulk undo on a key-level failure are still untested.
- CH-04 and CH-08 stay PARTIAL for the same untested paths.
- The primary disposition is unchanged: `CHRYSALIS_PARTIAL`. CH-G3, CH-G7, CH-G9 and CH-G13 are unaffected by this pass.

The V02 closeout's counts (50 tests) describe `2ea87fc2`. This pass's counts (52 and 43) describe the fix revision.
