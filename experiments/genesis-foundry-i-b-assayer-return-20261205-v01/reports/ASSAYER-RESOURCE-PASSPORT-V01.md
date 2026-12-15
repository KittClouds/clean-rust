# ASSAYER-RESOURCE-PASSPORT-V01

Successor: `experiments/genesis-foundry-i-b-assayer-return-20261205-v01`
Host snapshot taken 18:58 local (UTC-5), after the closure's cargo and timing runs.

## Host

| Item | Value |
|---|---|
| OS | Microsoft Windows 11 Pro 10.0.26300 |
| CPU | AMD Ryzen 7 5800X3D, 8 cores, 16 logical processors |
| RAM | 31.89 GiB total; 5.05 GiB free at snapshot |
| C: drive | 930.49 GiB total; 183.55 GiB free at snapshot |
| Shared workstation | yes; other processes were running during the runs |

## Cargo execution (from `receipts/resource/execution-ledger.jsonl`)

All closure entries were run through `scripts/Invoke-CastingBoundedCargo.ps1`, which enforces `--locked --offline`, a job-object commit ceiling, a C: growth ceiling and a diagnostic-output ceiling.

| Measure | Value |
|---|---|
| Closure ledger entries (labels `cr02`–`cr05`) | 13 |
| Passed | 12 |
| Not passed | 1: `cr03c-clippy-lib` (exit 101), superseded by `cr03c-clippy-lib-2` (passed) |
| Elapsed, closure entries, summed | 223 s |
| Highest process-group commit | 404.7 MiB |
| Highest C: growth recorded in one run | 778,600,448 bytes (≈ 742 MiB), within the 8 GiB ceiling |
| Cumulative supervised execution at last entry | 507,766 ms of 14,400,000 ms ceiling |
| Job-limit readback matched on every closure entry | yes |
| Process memory sampling | **unavailable** in the inherited job runner (`sampled_*` fields null; sample count 0) |

The failed entry `cr03c-clippy-lib` came from the dangling `#[cfg(feature = "refinery_diagnostics")]` attribute that broke the default build (negatives ledger N-4). It is not an open defect. Its rerun after the fix passed.

## Timing runs (outside the supervised runner)

| Run | Process memory measure | Note |
|---|---|---|
| Golden verify, PowerShell harness run 2 | peak working set sampled every 100 ms: 28.9–29.8 MiB per run | sampling can miss very short peaks |
| Golden verify, bash sessions | not measured | bash `time` gives wall only |
| Independent verifier, SCALE100K | peak working set 2,670 MiB during v1 state parse | from `receipts/verifier-v02/scale100k-full.json` |

The independent verifier runs were not under the supervised runner. Its memory figures come from its own progress records.

## Disk and output

| Item | Size |
|---|---|
| `target/` (cargo build output for this successor) | 0.43 GiB |
| `workspace/` source | 13.3 MiB |
| Receipts and reports | see `receipts/ASSAYER-RELEASE-MANIFEST-V01.json` for per-file hashes |

The partial golden directory `receipts/golden/out-dense-v2/` remains from an aborted background run (negatives R-14). It is not counted as evidence.

## Limits

- Memory sampling is unavailable for supervised cargo runs (`sampled_peak_process_group_*` null). Peak commit is the only supervised memory measure.
- Timing runs share the workstation and were not isolated from other processes.
- No runtime memory measurement exists for the Rust release build at SCALE100K (R-10).

## Sources

- `receipts/resource/execution-ledger.jsonl`
- `receipts/resource/logs/*`
- `receipts/verifier-v02/scale100k-full.json`
- `receipts/economics/ps-timings-run2.csv`
