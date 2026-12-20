# ASSAYER-NATIVE-REQUALIFICATION-V01

Successor: `experiments/genesis-foundry-i-b-assayer-return-20261205-v01`
Items: CR-04A (nonempty channels), CR-04B (golden requalification), CR-04C (format stability, see its receipt), CR-03B (parallel regression, see its report).

## Final-code provenance

Timestamps are local (UTC-5).

| Artifact | Time | Basis |
|---|---|---|
| Last non-test source edit (`kernel/direct_runtime.rs`) | 18:07:06 | `workspace/crates/genesis-core/src` mtimes |
| Clippy run (`cr03c-clippy-lib-2`) | 18:07:38 | after the last non-test edit |
| Golden binaries `slip` (18:08) and `a1p` (18:16) | 18:08–18:16 | after the last non-test edit |
| Golden binary used for economics (`target/debug/genesis-refinery-golden.exe`) | 18:26:58 | sha256 `5943e0d7…ab610`, equal to `bin/succ-golden.exe` |
| Last test-only source edit (`refinery_tests.rs`) | 18:26:17 | test-only; not compiled into the golden binary |
| Default lib test binary | 18:26:32 | after the last source edit |
| Diagnostics lib test binary | 18:55:15 | after the last source edit |

The final code is therefore the state at 18:26:17. Every result below was produced on or after that time, except the historical CR-03B pre-fix stress log, which is labelled as such.

## Results

| Check | Result | Evidence |
|---|---|---|
| Default lib suite | `genesis-core`: 64 passed, 0 failed. `genesis_types`: 2 passed. | ledger `cr05-default-lib-final-1`; `receipts/resource/logs/20261205T235557282Z-cr05-default-lib-final-1.stdout.log` |
| Diagnostics lib suite (`--features refinery_diagnostics`) | `genesis-core`: 64 passed, 0 failed. `genesis_types`: 2 passed. | ledger `cr05-diag-lib-final-1`; `receipts/resource/logs/20261205T235459760Z-cr05-diag-lib-final-1.stdout.log` |
| Parallel stress (40 repeats, diagnostics lib binary) | **40 of 40 passed** | `receipts/stress/cr05-diagnostics-stress-final-v01.log`; the count of `run N exit 0` lines in the file is 40 |
| Pre-fix stress (historical, CR-03B) | 36 runs recorded failing; see the parallel-regression report | `receipts/stress/cr03b-diagnostics-stress-v01.log` |
| No-rebuild tests (`lexical_channels_persist…`, `compiled_reopen_preserves…`, `gnrf_v2_round_trips…`) | passed under diagnostics | diagnostics stdout, lines 54, 62, 65 |
| Nonempty channels (`supported_configurations_populate_every_reachable_lexical_channel`) | passed on final default build; counts identical to the earlier run | `receipts/resource/logs/cr05-nonempty-channel-final-default-v2.log`; `ASSAYER-NONEMPTY-CHANNEL-RECEIPT-V01.json` |
| Golden requalification (dense, W256, W2048, W16384, A1-P modes; v1 and v2) | 9 of 9 runs: `checked 7120, mismatches 0` | `receipts/golden/runs/*.json` (run files dated 18:11–18:24) |
| Format stability (dense golden) | 10 of 10 artifacts byte-identical to Casting pins | `ASSAYER-FORMAT-STABILITY-RECEIPT-V01.json` |
| Negative controls (small fixtures) | S01 32/32, LONGPROSE 32/32 | `ASSAYER-NEGATIVE-CONTROLS-V01.json` |
| Matched economics | no slowdown observed at this resolution; not attributable | `ASSAYER-ECONOMIC-NONREGRESSION-V01.json` |
| Clippy, `genesis-core` lib | 30 warnings (inherited, unchanged scope) | `receipts/resource/logs/20261205T230738465Z-cr03c-clippy-lib-2.stderr.log` line 355 |

## Test count change

The earlier CR-02/CR-03A default run recorded 62 tests. The final run records 64. The two added tests are `refinery_tests::lexical_channels_persist_in_v1_and_v2_and_answer_identically_without_rebuild` and `refinery_tests::supported_configurations_populate_every_reachable_lexical_channel`. Both are in the final run and pass.

## Limits

- The no-rebuild assertions are inert in default builds, because `source_index_build_count` returns 0 when the counter is compiled out. They are meaningful only in the diagnostics run, which passed (R-7).
- The golden `verify` timing and results include source build, v2 write, reopen, and the full query matrix. The golden tests are behavioural checks on the dense corpus, not on SCALE100K.
- The 40-repeat stress shows absence of the race under the test schedule used. It does not prove absence in general.
- Clippy warnings are carried forward unchanged. They were not introduced by this closure, and the count was not re-measured after the final edit beyond the 18:07 log.
- The runner's stdout does not return the cargo exit code; the execution ledger is the authority for pass or fail. This was observed in the session and is recorded here so the reviewer does not rely on the console output alone.

## Sources

- `receipts/resource/execution-ledger.jsonl` (run labels `cr05-*`)
- `receipts/resource/logs/*cr05-*`
- `receipts/stress/cr05-diagnostics-stress-final-v01.log`
- `receipts/golden/runs/*.json`
- `receipts/ASSAYER-NONEMPTY-CHANNEL-RECEIPT-V01.json`, `receipts/ASSAYER-FORMAT-STABILITY-RECEIPT-V01.json`, `receipts/ASSAYER-NEGATIVE-CONTROLS-V01.json`, `receipts/ASSAYER-ECONOMIC-NONREGRESSION-V01.json`
