# PARALLEL-REGRESSION-INVESTIGATION-V01

Successor: `experiments/genesis-foundry-i-b-assayer-return-20261205-v01`
Item: CR-03B. Two refinery tests fail intermittently under parallel execution when the `refinery_diagnostics` feature is on.

**Status: root cause identified and fixed. Verified on final code: 40 of 40 stress repeats passed (`receipts/stress/cr05-diagnostics-stress-final-v01.log`). The earlier after-fix log (`cr03b-diagnostics-stress-v01-after.log`) is empty and is not used as evidence.**

## Symptom

Running the diagnostics-feature test binary repeatedly in parallel, two tests fail intermittently:

| Test | Failing assertion | Line |
|---|---|---:|
| `refinery_tests::compiled_reopen_preserves_order_score_bits_and_source_identity_without_building` | `assert_eq!(NativeIndex::source_index_build_count(), before)` | `workspace/crates/genesis-core/src/refinery_tests.rs:113` |
| `refinery_tests::gnrf_v2_round_trips_exact_queries_and_fails_closed_on_bad_identity_or_limits` | `assert_eq!(NativeIndex::source_index_build_count(), before)` | `workspace/crates/genesis-core/src/refinery_tests.rs:149` |

Both assertions compare a build-counter delta taken across a test body. Both failed with `assertion left == right failed`.

## Evidence (pre-fix)

Source: `receipts/stress/cr03b-diagnostics-stress-v01.log`.

- 36 runs are recorded with `exit 101` and a failing test line.
- Runs 10, 12 and 38 have no failure line in the log.
- Run 40 is truncated. Its failure block appears without its `run 40 exit` line.
- The counts are read directly from the file with a line-anchored search. The earlier summary figure of "4/40" is not supported by the log and is not used here.

## Root cause

The build counter was a process-wide `AtomicU64`, incremented by every source-index build in any thread. Parallel test threads build indexes concurrently. A test that reads the counter before and after its own work also picks up builds from other threads, so its delta is nonzero and the zero-delta assertion fails. The failure depends on scheduling, which is why it is intermittent and why it appears only under parallelism.

The counter is compiled only under `refinery_diagnostics`. In default builds `source_index_build_count()` returns 0, so these assertions pass trivially and provide no evidence. This limitation is stated in the residual ledger.

## Fix (code)

- `workspace/crates/genesis-core/src/kernel/direct_runtime.rs`: the counter is now `thread_local! { static REFINERY_SOURCE_BUILDS: Cell<u64> }`. Build increments it on the current thread; `refinery_source_build_count()` reads it on the current thread.
- `workspace/crates/genesis-core/src/native.rs`: `source_index_build_count` is documented as per-thread.
- The affected tests build and reopen on one thread with no intervening threads, so a per-thread count is the correct observable for them.

Side effect fixed in the same change set: removing the atomic import left a dangling `#[cfg(feature = "refinery_diagnostics")]` attribute on the following `use hashbrown::HashMap;` line. The default build then failed with 65 errors (`cannot find type HashMap`). The diagnostics build did not catch it. The dangling attribute was deleted. The default build must always be checked as well as the diagnostics build.

## Verification status

| Check | Result | Evidence |
|---|---|---|
| Pre-fix stress | 36 failing runs recorded, see above | `receipts/stress/cr03b-diagnostics-stress-v01.log` |
| Post-fix stress (40 repeats, final code) | **40 of 40 passed** | `receipts/stress/cr05-diagnostics-stress-final-v01.log` (count of `run N exit 0` lines in the file is 40) |
| Diagnostics lib tests on final code | 64 passed, 0 failed (+2 in `genesis_types`) | ledger `cr05-diag-lib-final-1` |
| Default lib tests on final code | 64 passed, 0 failed (+2 in `genesis_types`) | ledger `cr05-default-lib-final-1` |
| Earlier after-fix log (`cr03b-…-after.log`) | empty; not evidence | withdrawn; superseded by the `cr05` log |

The earlier claim of "40/40 after the fix" is withdrawn. No artifact on disk supports it. It will be replaced only by a fresh run on the final code, with the log written and its counts read back.

## Limits

- The thread-local counter only counts builds that happen on the same thread as the reader. Builds on other threads are not counted. The two affected tests do not need cross-thread counting, but any future test that does will need a different mechanism.
- The counter is diagnostic only. It does not affect results.
- Repeated runs of one test binary are not independent samples of scheduling. The stress count shows absence of the race under the test schedule used, not a proof of absence.

## Completed steps

1. Diagnostics lib tests on final code: passed.
2. 40-repeat stress on final code: 40 of 40 passed, logged per run and counted from the file.
3. Default lib tests on final code: passed.
4. Counts recorded in `reports/ASSAYER-NATIVE-REQUALIFICATION-V01.md`.

## Sources

- `workspace/crates/genesis-core/src/kernel/direct_runtime.rs` (counter)
- `workspace/crates/genesis-core/src/native.rs` (`source_index_build_count`)
- `workspace/crates/genesis-core/src/refinery_tests.rs:113,149` (failing assertions)
- `receipts/stress/cr03b-diagnostics-stress-v01.log`
- `receipts/stress/cr03b-diagnostics-stress-v01-after.log` (empty)
- `receipts/resource/logs/*cr03b-diag-build*` (diagnostics builds)
