# FIRST FLIGHT · Performance atlas

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-07 · Date: 2026-12-06
Measured commit: `5a24e3df`. Its `rust/incremental-fst/src` tree is `5cd86e4e`, identical at `6a178115` and at the release candidate. Targets: `FFQ-04-TARGETS-V01.md`, unamended.
Evidence: `receipts/ff07-performance-v01.json`. Raw logs are in the session scratchpad and are not committed. Their SHA-256 hashes are in the receipt.

## 1. Targets

| Target | Threshold | Frozen result | Verdict |
|---|---|---|---|
| T-MEM | peak live heap ≤ 2 GiB, each workload | largest peak 55.7 MiB (W0) | pass |
| T-LAT | p99 non-rebuild mutation ≤ 1 ms | p99 24.8 µs (p50 2.0 µs, max 356.7 µs; n = 319,983) | pass |
| T-PAUSE | max rebuild-triggering mutation ≤ 2.0 s | max 1,077.4 ms (p50 835.1 ms; n = 17; margin 1.86×) | pass |
| T-BULK | `bulk_insert` of 4,096 keys: median ≤ 50 ms, max ≤ 100 ms | median 8.36 ms, max 14.28 ms (40 calls; no rebuild during the calls) | pass |
| T-WL | W0 to W5 throughput | reported, below | recorded |
| T-SUST | 30 minutes, zero errors, end live ≤ 1.10 × minute 5, end throughput ≥ 0.80 × minute 5 | 0 errors; live ratio 1.000; throughput ratio 0.966 (last full minute) or 1.012 (partial minute 30) | pass |

T-BULK was the one target that failed in FFQ-04 (median 66.0 ms, max 122.5 ms). The FFQ-07 bulk correction changed the merge so that it rewrites the buffer once per call. The same pre-registered measurement now passes at about 8× the median speed-up. The FFQ-04 receipt is kept as pre-correction evidence.

## 2. Workloads (T-WL, reported)

Base 200,000. Each workload is one process, release profile.

| Workload | Ops | Seconds | Ops/s | Rebuilds | Final logical keys | Peak heap (MiB) |
|---|---|---|---|---|---|---|
| W0 growth | 400,000 | 56.36 | 7,097 | 40 | 600,000 | 55.7 |
| W1 redundancy | 400,000 | 0.75 | 531,611 | 0 | 180,094 | 14.9 |
| W2 transience | 799,161 | 0.52 | 1,531,010 | 0 | 200,839 | 12.9 |
| W3 revision | 400,000 | 14.58 | 27,430 | 20 | 200,000 | 23.5 |
| W4 retrieval (90% reads) | 400,000 | 3.23 | 123,728 | 4 | 240,201 | 33.9 |
| W5 phase shift | 400,000 | 23.18 | 17,256 | 21 | 200,000 | 39.3 |

Every workload finished with zero errors. W5 ends with 80,000 pending tombstones, which sits under the 3/7 residue bound in the operating contract.

## 3. Bulk arms

| Arm | Calls | p50 | max | Notes |
|---|---|---|---|---|
| `bulk_insert` only (T-BULK) | 40 × 4,096 | 8.36 ms | 14.28 ms | No rebuild reported. Final logical keys 363,840. |
| `bulk_insert` then `finish_bulk_operations_and_rebuild_if_needed` | 40 × 4,096 | 4.22 ms | 1,336.23 ms | 13 finish-triggered rebuilds. Reported, not gated. |

The no-finish arm never rebuilds, so its buffer grows across calls and the rebuild is paid at the next finish. The contract requires a finish call after each batch. The finish-triggered maximum of 1.34 s is within the 2.0 s rebuild target, but it is a rebuild of a whole batch, not a single mutation.

## 4. Rebuild pauses

| Mutation class | Count | Min | p50 | Max |
|---|---|---|---|---|
| Non-rebuild | 319,983 | — | 2.0 µs (p99 24.8 µs) | 356.7 µs |
| Rebuild-triggering | 17 | 627.5 ms | 835.1 ms | 1,077.4 ms |

The pre-correction FFQ-04 run measured a 1,272.6 ms maximum. The difference is run-to-run and host variation, not a change in the rebuild path. Both values sit inside the 2.0 s target.

## 5. Sustained run (T-SUST)

30-minute mixed run at base 200,000, one fresh key added and one oldest key removed per step.

| Measure | Value |
|---|---|
| Operations | 48,540,000 |
| Errors | 0 |
| Live heap, minute 5 → end | 17.87 MiB → 17.87 MiB (ratio 1.000) |
| Peak heap per minute | 27.85 to 27.86 MiB, flat |
| Rebuilds per minute | 65 to 97 |
| Ops/s, minute 5 | 24,976 |
| Ops/s, minute 29 (last full) | 24,116 (0.966 of minute 5) |
| Ops/s, minute 30 (partial) | 25,277 (1.012 of minute 5) |
| Mean ops/s, minutes 1–11 | 26,471 |
| Mean ops/s, minutes 12–29 | 27,350 (+3.3% against minutes 1–11) |

The FFQ-04 receipt reported a late decline of about 11%. That decline does not appear in this run, and host load was recorded for it. The earlier cause remains unestablished. The minute-30 gap in FFQ-04 is closed: the harness now prints the final partial minute.

Each minute's reporting (the print and heap read) runs between measured intervals. It takes about 0.3 s per minute and is excluded from every minute's rate. The whole run took 30 minutes of wall-clock time.

## 6. Supplementary measurements

- **Full-range search blocks writers.** A search matching every key, run beside one writer at base 200,000, held the shared lock for 210 to 218 ms per call. The writer waited 199 to 205 ms each time. This is owner decision 3 and residual R-SEARCH. It is not a target.
- **Prefix search.** 0.21 to 0.39 ms with 302 hits.
- **Stream memory.** A retained stream holds about 32 bytes per buffered entry (31.9 with 9,999 additions, 32.1 with 9,999 tombstones). This is residual R-STREAM.
- **Solo insert.** p50 0.3 µs, max 3.8 µs (n = 200).

## 7. Host load and method

- Sampler: `scratchpad/ffq07-host-load.ps1`, started before the release build and stopped after the sustained run. It logged 290 rows over about 34 minutes.
- CPU total: mean 34.6%, max 93.9%. The maximum falls in the window, probably the build, but the CSV has no phase markers, so no measurement can be tied to a host-load value.
- Available memory: 4,709 to 9,895 MB, mean 8,336 MB. Process count 413 to 442.
- **Sampler defect.** The memory column was written with thousands separators, so each row had five fields where four were intended. The receipt records the parse rule used. The raw CSV is kept unchanged. The sampler was corrected for later runs.
- Build order: release examples built first. Timed runs ran sequentially. The matrix ran before the timing run, not during it.

## 8. Not measured

- Process working set and page-file use. The targets exclude them, and the allocator counts heap only.
- Cold start and first build from an empty cache.
- Hardware other than this Windows x86-64 host. Each figure is a single run.
- Production-size arena limit (2³² bytes) at full size. The refusal path is tested with a lowered limit (FF-G5).
- Writer throughput under reader contention beyond the FFQ-03 figures.
