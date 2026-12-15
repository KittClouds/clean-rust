# CASTING-NEGATIVE-AND-RESIDUAL-LEDGER-V01

Attempt `genesis-foundry-i-casting-20261205-v01` · Directive §17

This ledger preserves every failed attempt, every partial result and every unresolved responsibility. Nothing here has been rewritten to look cleaner. Items are either failures that happened, limits of what was measured, or inherited items the directive asked to carry forward.

## 1. Failed and partial executions

All entries are from `receipts/resource/execution-ledger.jsonl` (39 records: 33 passed, 5 failed, 1 timed out). Each failed run is retained; none was removed.

| Ledger label | Status | Exit | What happened | Disposition |
|---|---|---|---|---|
| `initial-v2-check` | failed | 101 | First compile of the v2 module failed (E0499, E0502, E0583 in `compiled_format/v2.rs`) | Repaired by `compile-repair-01` and `compile-repair-02`. Failed attempt retained. |
| `independent-scale100k-decoder` | timed_out | 1460 | Full Python validation of SCALE100K v1 and v2 did not finish in 901 s. Logs empty. | Not completed. Retained. Full independent validation at 100K is unresolved (R-03). |
| `independent-scale100k-compare-r2` | failed | −1 | Comparison failed after 134 s. Exit `4294967295`, no runner error, logs empty. | Cause not established. Retained (R-03). |
| `independent-scale100k-compare-r3` | failed | −1 | Comparison failed after 248 s. Same signature as r2, logs empty. | Cause not established. Retained (R-03). |
| `native-regression-slipstream-features` | failed | 101 | Parallel run: `refinery_tests::gnrf_v2_round_trips…` panicked at `refinery_tests.rs:149`. 65 passed, 1 failed. | Serial re-run passed 66 of 66. Flaky test not fixed (R-02). |
| `release-reproduction-golden-v2-dense` | failed | 1 | Reproduction attempt 1. Cargo reused the attempt binary (`Finished in 0.47 s`), so it was not a rebuild. Then `artifact I/O: The file exists (os error 80)`, because the output directory was not empty. | Retained. Re-run with a fresh target and an empty directory succeeded (`release-reproduction-golden-v2-dense-fresh-target`). |

Negative results that are not failures of execution:

- **SCALE100K full independent validation has not passed.** Only the comparison-only run passed.
- **Bounded staging (C2) is not established.** The writer's peak transient bytes fall by 8.0% at SCALE100K.
- **Query latency has no established direction.** Two SCALE100K runs disagree (v2 p95 7.5 ms earlier, 21.6 ms staging).
- **LONGPROSE retained memory is higher under v2 in the staging run** (3.38 MB against 2.86 MB for v1). Unexplained.
- **The 1M population was not run,** and no v1 comparator exists at 1M.

## 2. Residual responsibilities

| ID | Residual | Evidence | Disposition |
|---|---|---|---|
| R-01 | `NativeIndex::capabilities()` reports `compiled_format_version: 1` for v2-opened indexes | Found after measurement; `supported_compiled_format_versions()` is correct | Not repaired to keep the measured source frozen. Fix in successor. |
| R-02 | Parallel-execution failure of `gnrf_v2_round_trips_exact_queries_and_fails_closed_on_bad_identity_or_limits` (`refinery_tests.rs:149`) under Slipstream features | Parallel run failed; serial run passed 66 of 66 | Cause not determined. Not fixed. Not claimed as passing in parallel. |
| R-03 | SCALE100K independent validation not completed | Full validation timed out at 901 s. r2 and r3 failed with empty logs. r4 comparison-only passed. | Open. C-G4 partial at scale. |
| R-04 | Negative controls and decoded-allocation refusal not run at scale | Controls are `not_run_at_scale`. No refusal test at 452.6 MB. | Open (G-2, G-4 in the malformed-controls report). |
| R-05 | Writer fault injection not executed; no atomic publication | Cleanup on error is coded but not tested. Writer writes to the final path directly. | Open. A crash can leave a partial file at the final path; the opener rejects it. |
| R-06 | Bounded staging (C2) not established | `DenseState` second copy; 8.0% peak reduction at SCALE100K | Not retained. Stable owned-byte path is the retained activation path. |
| R-07 | Query latency has no established direction | 32 to 40 samples per row; SCALE100K tails disagree between runs | Open. No latency claim. |
| R-08 | Cold-storage activation not measured | No controlled cold-cache protocol | Open. Warm-cache results only. |
| R-09 | Activation stages 3 to 7 not separated; activation-side allocator not measured | One `open_ns` interval; writer-side allocation only | Open. |
| R-10 | Memory reading in the atlas was overstated | Erratum E-1 in the atlas: after-open figures include the input buffer. Retained reduction at SCALE100K is 29%, not 39%. | Corrected by erratum. LONGPROSE staging inversion (+18%) unexplained. |
| R-11 | Candidate delta identity missing | Expected `2e32d069…` not found in predecessor files. Local differential receipt differs and was not substituted. | Open. C-G0 partial. |
| R-12 | Attempt's `reference/parent-workspace` is not byte-identical to the protected parent | Protected parent workspace matched its snapshot: 48 files, 0 mismatches | The non-identical copy is not used for any claim. |
| R-13 | `$ph` predecessor protocol receipt unavailable | Not found in the predecessor's files | Identity cannot be established. Not substituted. |
| R-14 | Historical 98-versus-95 regression-count discrepancy | Inherited | Carried forward. Not resolved. Not rewritten. |
| R-15 | Clippy and lint not run | No lint receipt | Inherited warnings and newly introduced warnings are not separated. |
| R-16 | W1-E qualification limitation | Inherited | Carried forward unchanged. |
| R-17 | Slipstream unsupported configurations and population-dependent workspace | Inherited | Carried forward unchanged. |
| R-18 | Unqualified concurrent-reader throughput, operational-corpus behaviour, production lifecycle and direct mapped serving | Not measured | Not claimed. |
| R-19 | Morph, stem and compound channels are empty in all three populations | Dictionary cardinality 0 | Non-empty behaviour is unmeasured. |
| R-20 | Single platform | Windows 11 Pro 10.0.26300, x86-64, Python 3.13 | No portability claim beyond this environment. |
| R-21 | Writer digest needs a full re-read; no directory synchronization | Stated in the encoder contract | Storage cost is included in the economics. No power-loss claim. |
| R-22 | SCALE100K v1 section BLAKE3 not recomputed in comparison | `section_blake3_recomputed: false` | Open with R-03. |
| R-23 | Retained residue of a failed attempt | Empty `.scratch-39176-…` directory left in `receipts/golden/v2-dense` by reproduction attempt 1 | Retained, not removed. Carries no evidence. |
| R-24 | Small samples and a single machine | Two runs per population; 32 to 40 queries; one host | Economic conclusions are scoped to this host. |
| R-25 | Two sections instead of the provisional twelve | Justified by the flat state stream | Recorded as a deviation. |
| R-26 | Two directive deliverables exist as spec sections | `GNRF-V2-SECTION-DIRECTORY-CONTRACT-V01` and `GNRF-V2-LOGICAL-CORRESPONDENCE-V01` are sections 3 and 8 of the format specification | Recorded as a deviation. |
| R-27 | Admission estimate is a model | 452.6 MB estimate against 145.1 MB logical runtime; not an allocator bound | Conservative by construction. Not a memory limit. |
| R-28 | Passport superseded | `RESOURCE-PASSPORT-V01-superseded-36-records.json` | Superseded by the 39-record passport. Kept for history. |

## 3. Inherited warnings and inherited limits

Carried forward from the predecessor, unresolved, and listed as the directive requires:

- The 98-versus-95 regression count (R-14).
- W1-E qualification limits (R-16).
- Inherited Clippy warnings (R-15). None were run in this attempt, so none were separated.
- The unavailable `$ph` protocol receipt (R-13).
- Previously corrected parent-manifest naming distinctions. No new naming issue was found.
- Slipstream unsupported configurations and population-dependent workspace (R-17).
- Unqualified concurrent-reader throughput, operational-corpus behaviour, production lifecycle and direct mapped serving (R-18).

## 4. Newly introduced limitations

- Parallel-execution instability in one new test (R-02).
- Writer publication is not atomic (R-05).
- `capabilities()` misreports the v2 format version (R-01).
- The admission budget is a model (R-27).
