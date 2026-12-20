# CASTING-NATIVE-EXACTNESS-RECEIPT-V01

Stage C-05 (The Calibration) · Attempt `genesis-foundry-i-casting-20261205-v01`

Question: does the native engine, after activation from a GNRF v2 artifact, reproduce the inherited golden behaviour exactly?

## 1. Compiled-reopen golden suite through GNRF v2

`genesis-refinery-golden verify <dir> --compiled-format v2` writes the retained artifacts into `<dir>` (create-new), reopens them through the v2 path, and compares the result with the golden expectations. The binary is a verification executable, not a serving interface.

| Execution profile | Golden checks | Mismatches | Receipt directory | Ledger label |
|---|---:|---:|---|---|
| Dense raw-exact W1-H / IDX-P1, GNRF v2 | 7,120 | 0 | `receipts/golden/v2-dense` | `golden-v2-dense` |
| Slipstream W256, GNRF v2 | 7,120 | 0 | `receipts/golden/v2-w256` | `golden-v2-w256` |
| Slipstream W2048, GNRF v2 | 7,120 | 0 | `receipts/golden/v2-w2048` | `golden-v2-w2048` |
| Slipstream W16384, GNRF v2 | 7,120 | 0 | `receipts/golden/v2-w16384` | `golden-v2-w16384` |
| Dense, GNRF v1 comparator | 7,120 | 0 | `receipts/golden/v1-dense` | `golden-v1-dense-pair` |

The four v2 rows are four executions of the same inherited suite, totalling 28,480 golden executions. They are not 28,480 independent cases.

## 2. Release-copy reproduction

The dense v2 golden run was repeated from the versioned release copy (`release/VERSIONED-SOURCE/workspace`), with a fresh target directory (`target-release-repro`), into an empty output directory (`receipts/reproduction/golden-v2-dense-from-release`).

- Build: `cargo run --locked --offline --release`, features `refinery_diagnostics,slipstream`. Finished in 1 m 47 s.
- Result: `checked 7120, mismatches 0, compiled_format 2`.
- Artifact identity: all five retained artifacts match the original run byte for byte. The SHA-256 values below are from `sha256sum`, and the same values appear in `receipts/golden/v2-dense`:

- `gen.gnr2` `c67ca70076860421070d31c4e152403646a5630962825517145f2d76731ab8e4`
- `gen-acq-v01.gnr2` `36f8bd2ccb93260edca48f4707af1c0bdc43b94adf2c8df2866abc14dab8785b`
- `gen-acq-v01.1.gnr2` `03983025844633c134f2a0e2fd6f924bc5897e96224ea0efe5980c5c74bddd83`
- `gen-acq-v02.gnr2` `c2c6e370adb9f25653e7a3b8e052c91b7cf02ce254e00fa2943fd94983784039`
- `gen-acq-v02-plus-meta.gnr2` `557a1959997aa8bbdffed528a5744891f24a394e9d328900166d1de13ea69f19`

A first reproduction attempt (ledger `release-reproduction-golden-v2-dense`, exit 1) is retained as failed. It did not rebuild: cargo reported `Finished in 0.47 s` and reused the attempt binary. It then failed with `artifact I/O: The file exists (os error 80)`, because the output directory already contained the original artifacts. The successful run used a fresh target and an empty output directory. An empty `.scratch-…` directory left in `receipts/golden/v2-dense` by that first failed run is retained and not removed.

## 3. Native regression suites

Counts are the sum of the `test result` lines in each run's stdout log.

| Configuration | Ledger label | Result | Count |
|---|---|---|---|
| Default features, `genesis-core` | `native-regression-genesis-core` | passed | 61 of 61 |
| `refinery_diagnostics,refinery_a1p`, serial | `native-regression-a1p-serial` | passed | 66 of 66 |
| Slipstream features, parallel | `native-regression-slipstream-features` | **1 failed** | 65 passed, 1 failed, of 66 |
| Slipstream features, serial | `native-regression-slipstream-features-serial` | passed | 66 of 66 |
| v2 round-trip under Slipstream features | `v2-roundtrip-isolated-slipstream-features` | passed | 2 of 2 |

The single parallel failure is `refinery_tests::gnrf_v2_round_trips_exact_queries_and_fails_closed_on_bad_identity_or_limits`, which panicked at `crates/genesis-core/src/refinery_tests.rs:149`. The same test passes when the suite runs serially. The cause was not determined. This is a test-isolation or timing defect in a test added by this attempt. It is not fixed, and it is carried as residual R-02 in `CASTING-NEGATIVE-AND-RESIDUAL-LEDGER-V01.md`. It is not represented as passing under parallel execution.

## 4. Source-builder call count

The source-to-index builder is not called during compiled activation. `builder_calls_during_open` is 0 in all 12 economics records (`receipts/CASTING-ECONOMICS-EXTRACT-V01.json`). `fresh_process_exact_query_parity` is true in all 12, and the query-result digest for each population is identical between v1 and v2 (S01 `91b12056…`, LONGPROSE `5c5f5592…`, SCALE100K `de376b99…`).

## 5. Not executed

- Clippy and lint review were not run in this attempt. The directive's separation of inherited from newly introduced warnings therefore cannot be made. This is residual R-15.
- A1-P golden qualification (the full suite) was not run. Only affected-path regression was executed (see `CASTING-PROFILE-COMPATIBILITY-MATRIX-V01.md`).
- Source-permission and source-resolution regression receipts: the source-resolution code paths are unchanged, and the inherited tests in the native suites cover them. No separate receipt was produced for this attempt.

## 6. Conclusion

Demonstrated: the dense raw-exact golden suite, the three Slipstream window widths and the v1 comparator all pass through GNRF v2 activation with zero mismatches, and the dense result is reproduced from the release copy with byte-identical artifacts.

Not demonstrated: default-feature parallel stability of the new v2 test (one failure under parallel Slipstream features), A1-P full golden qualification, and Clippy cleanliness.
