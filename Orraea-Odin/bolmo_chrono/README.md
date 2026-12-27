# Bolmo ? CHRONO-DELTA | Byte-native temporal experiment a001

Proposed, HOLD. The standalone Odin experiment borrows the sealed a002 mixer for the verification digest and extracts Bolmo's original streaming functions through the a003 adapter. Both parents are read-only. Outputs are under C:/orraea-odin-target/bolmo_chrono. The machine was a Windows Ryzen 7 5800X3D. All latency and throughput numbers are diagnostics. No paired round passed the 15% host gate. The separate short-window retry admitted zero of 44 attempts.

## What was measured

Each call starts with resident bytes and ends with a caller-readable output. All arms charge byte decoding, required cuts, prefix arithmetic, worker dispatch where applicable and destination stores. No input vectors are prepared off the clock. Timing excludes data generation, independent verification, filesystem transfer and downstream consumption. Results are for a synthetic integer recurrence. No model inference, training, tokenizer compression or language accuracy is implied.

Input b contributes (b >> 6, b - 128, (b & 15) - 8). Composition rotates the first translation by the second turn before adding the second translation. The 1 MiB limit bounds either coordinate by 2^27. A delivered state is 16 bytes with signed coordinates, quarter-turn and exclusive end. All three outputs preserve order. Endpoint summaries alone cannot reconstruct interior states.

Bolmo uses features [b-128,64], threshold zero, deferred previous-byte cut and cap 16. bolmo_materialized runs the original streaming kernel, flushes, stores summaries and scans them. The specialized predicate (a-128)(b-128) < -4096 was checked against all 65,536 byte pairs. Parallel patch lanes start only on a mandatory natural cut, ensuring each cap counter is correct. A missing natural cut within 128 positions or a degenerate split falls back to serial. Six lanes include the caller. They scan independently, compose carries in order and adjust their local prefixes. Reduction arms deliver only the combined terminal state. Destination and scratch are disjoint from the source. Callers own a stable exclusive team.

## Mixed bytes at 1,048,576 bytes

| Output and arm | Warm p50 ms | Warm p95 ms | MiB/s | Fresh p50 ms | Peak working set MiB |
|---|---:|---:|---:|---:|---:|
| All, raw serial | 2.571 | 3.561 | 389 | 5.175 | 21.43 |
| All, raw six lanes with scratch | 1.624 | 1.936 | 616 | 3.173 | 37.50 |
| All, raw six lanes in place | 1.557 | 1.758 | 642 | 2.470 | 21.51 |
| All, patch six lanes in place | 2.524 | 2.725 | 396 | 3.418 | 21.51 |
| Endpoints, original Bolmo materialized | 5.039 | 6.098 | 198 | 5.919 | 12.14 |
| Endpoints, patch six lanes | 1.457 | 1.786 | 686 | 2.051 | 12.46 |
| Endpoints, raw six lanes | 1.323 | 1.688 | 756 | 1.777 | 12.43 |
| Endpoints, raw branchless six lanes | 1.260 | 1.505 | 794 | 1.800 | 12.49 |
| Final, raw six lanes | 0.490 | 0.609 | 2043 | 0.983 | 5.50 |
| Final, patch six lanes | 1.062 | 1.316 | 942 | 1.268 | 5.50 |

Raw endpoint arms compute the required Bolmo cuts while advancing one global recurrence. Patch arms explicitly fold local transforms. The warm winners at 1 MiB were direct raw scans for all three outputs. A patch representation may still be useful for later reuse. That amortization has not been tested.

## Scaling and tradeoffs

| Mixed bytes | Raw serial all MiB/s | Raw in-place six all | Patch six endpoints | Raw branchless six endpoints |
|---:|---:|---:|---:|---:|
| 1,024 | 391 | 260 | 44 | 296 |
| 8,192 | 330 | 235 | 255 | 279 |
| 32,768 | 418 | 419 | 480 | 555 |
| 131,072 | 367 | 567 | 588 | 678 |
| 524,288 | 398 | 626 | 668 | 773 |
| 1,048,576 | 389 | 642 | 686 | 794 |

The one-pass endpoint filter emits 219,957 mixed-byte states, 3,519,312 bytes compared with 16,777,216 for all prefixes. The implementation reserves worst-case capacity. Alternating 0/255 emits one patch per byte. Repeated multilingual UTF-8 bytes emit 199,729 patches. These are byte prefixes and can end inside a character. Branchless stores helped mixed bytes but lost to branching on repeated text. Packing reduced reserved summary scratch from 16 to 8 MiB but regressed warm latency from 5.039 to 5.407 ms. In-place carry adjustment eliminated 16 MiB scratch on full output. Working set comes from separate one-arm processes with the mixed input, includes runtime overhead and depends on touched pages. Exact buffer capacities and delivered lengths are separate in report.json.

## Evidence and reproduction

Preserve existing outputs before repeating fixed-name commands. From this directory run build.ps1, race.ps1, quiet.ps1, fresh.ps1, then python -B verify.py and python -B fresh_summary.py. Use Odin dev-2026-12 with speed, native, strict vet flags and bounds checks. No external packages. The main harness checks all states on every invocation after the clock stops. Python checks all and endpoint digests using arbitrary precision on 64 cases including short tails and a constant-byte fallback control. Each memory arm is checked against the requested output digest. Two native verification dumps agree byte for byte.

Warm timings use three processes, two warmups and 18 cyclically counterbalanced rounds per process. Each of 324 cells has 54 observations. Fresh measurements use 18 rotated trials per arm with new output, scratch and workers. Fresh timing begins after fixture creation and ends at output readiness. The additional scratch and worker release boundary is in fresh-summary.json. Outputs remain live for caller validation. The memory harness measures each process separately. The fresh harness reuses a process and does not claim cold storage or cache eviction.

The pilot and round2 directories preserve the 9-arm and 14-arm builds. The final comparison has 18 arms. Compile-only errors during development are retained in logs. CPU accounting logs cover the measured subprocesses, not every development shell or failed build. No production routing threshold is qualified.
