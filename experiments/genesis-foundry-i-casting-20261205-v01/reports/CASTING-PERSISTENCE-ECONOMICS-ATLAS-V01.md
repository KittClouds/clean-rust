# CASTING-PERSISTENCE-ECONOMICS-ATLAS-V01

Stage C-06 (The Furnace) · Attempt `genesis-foundry-i-casting-20261205-v01`

Matched comparison of GNRF v1 (C0, JSON persistence, owned activation) and GNRF v2 (C1, binary persistence, owned activation) on the three required populations. Every number in this atlas is taken from the raw measurement records through `scripts/casting_economics_extract.py`, whose output is `receipts/CASTING-ECONOMICS-EXTRACT-V01.json` (12 records: 3 populations × 2 formats × 2 runs). C2 bounded staging is reported separately in `CASTING-STAGING-ANATOMY-V01.md`.

## 1. Protocol

| Item | Setting |
|---|---|
| Build | `cargo build --release`, features `refinery_diagnostics`, `--locked --offline`, Windows x86-64 |
| Treatments | v1 `write_compiled` / `open_compiled`; v2 `write_compiled_v2` / `open_compiled_v2` (owned bytes) |
| Capacity treatment | `none` in every record (no post-open compaction) |
| Query schedule | 40 (S01), 36 (LONGPROSE), 32 (SCALE100K) queries, identical for v1 and v2 within each population |
| Activation probe | fresh process; `builder_calls_during_open = 0` in all 12 records |
| Parity | `fresh_process_exact_query_parity = true` in all 12 records |
| Runs | two independent runs per population and format: `earlier` (`measurements/`) and `staging` (`measurements/staging-v01/`) |
| Percentile method | nearest-rank over `query_results[].elapsed_ns` (p50 = ⌈0.50·n⌉-th smallest) |
| Cache state | warm (artifact file recently written, OS cache populated). Cold storage was not measured. |

The `staging` population labels for S01 and LONGPROSE carry an added `-staging` suffix, so their artifacts are 8 bytes larger than the `earlier` artifacts. Both runs agree on every size fact in section 2 to that offset.

## 2. Persistent size

| Population | Documents | v1 bytes | v2 bytes | Change | v1 metadata → v2 | v1 state → v2 |
|---|---:|---:|---:|---:|---|---|
| S01 | 150 | 374,057 | 263,996 | −29.4% | 38,833 → 15,441 | 335,068 → 248,364 |
| LONGPROSE | 101 | 1,726,229 | 967,744 | −43.9% | 26,248 → 10,400 | 1,699,825 → 957,160 |
| SCALE100K (historical) | 100,000 | 282,103,911 | 148,063,221 | −47.5% | 26,203,193 → 10,489,003 | 255,900,562 → 137,574,029 |

The v2 section sizes are measured (`sections` in the extract), and the independent size model reproduces them exactly for all three populations (`receipts/independent/*-v2-size-model.json`). The v1 metadata and state split for S01 and LONGPROSE comes from the exact-span walk of the v1 JSON; the v1 header is 156 bytes in each case.

The reduction is smaller at S01 because the fixed v2 framing (184 bytes) and the fixed-width vectors take a larger share of a small artifact.

## 3. Activation

Fresh-process open time (`open_ns`), milliseconds. This interval covers the owned-byte open of the artifact after its read; the read is reported separately.

| Population | v1 earlier | v2 earlier | v1 staging | v2 staging | v2 vs v1 (earlier) | v2 vs v1 (staging) |
|---|---:|---:|---:|---:|---:|---:|
| S01 | 4.21 | 2.55 | 4.59 | 2.18 | −39% | −52% |
| LONGPROSE | 18.94 | 8.09 | 14.79 | 9.75 | −57% | −34% |
| SCALE100K | 2,533.1 | 851.4 | 1,928.2 | 944.8 | −66% | −51% |

File read (`read_ns`), milliseconds: SCALE100K v1 148.3 (earlier) / 116.4 (staging); v2 62.7 / 98.5. Read times vary with the operating system cache and are not interpreted as a format effect.

## 4. Memory after open and after queries (private bytes)

| Population | v1 after open | v2 after open | v1 after queries | v2 after queries |
|---|---:|---:|---:|---:|
| S01 (earlier) | 1.93 MB | 1.58 MB | 2.06 MB | 1.65 MB |
| LONGPROSE (earlier) | 4.52 MB | 3.38 MB | 2.90 MB | 2.42 MB |
| SCALE100K (earlier) | 535.6 MB | 325.1 MB | 262.3 MB | 186.6 MB |
| S01 (staging) | 1.91 MB | 1.54 MB | 2.04 MB | 1.62 MB |
| LONGPROSE (staging) | 4.57 MB | 3.38 MB | 2.86 MB | 3.38 MB |
| SCALE100K (staging) | 535.8 MB | 325.1 MB | 262.7 MB | 186.6 MB |

The LONGPROSE v2 value after queries in the staging run (3.38 MB) is higher than in the earlier run (2.42 MB) and is reported as observed. It is not explained by this experiment.

Peak working set after open (SCALE100K, earlier): v1 480.7 MB, v2 328.0 MB. These are retained and post-open figures. They are not transient peaks; transient peaks are in `CASTING-STAGING-ANATOMY-V01.md`.

## 5. Query latency (fresh process, warm cache)

Absolute latency in microseconds (µs) or milliseconds (ms), with v2/v1 ratio at p50.

| Population (n) | Run | v1 p50 | v2 p50 | v1 p95 | v2 p95 | v1 p99 | v2 p99 | v2/v1 p50 |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| S01 (40) | earlier | 17.9 µs | 29.6 µs | 42.4 µs | 65.1 µs | 45.8 µs | 71.2 µs | 1.65 |
| S01 (40) | staging | 19.3 µs | 24.0 µs | 44.4 µs | 58.0 µs | 45.5 µs | 65.6 µs | 1.24 |
| LONGPROSE (36) | earlier | 159.9 µs | 152.5 µs | 394.0 µs | 430.3 µs | 443.3 µs | 623.6 µs | 0.95 |
| LONGPROSE (36) | staging | 133.0 µs | 141.0 µs | 396.2 µs | 532.0 µs | 423.2 µs | 698.1 µs | 1.06 |
| SCALE100K (32) | earlier | 4.99 ms | 5.26 ms | 9.55 ms | 7.50 ms | 10.39 ms | 7.73 ms | 1.05 |
| SCALE100K (32) | staging | 5.34 ms | 8.67 ms | 8.80 ms | 21.56 ms | 8.81 ms | 27.51 ms | 1.62 |

Reading. Query result identity is exact in every row (`fresh_process_exact_query_parity = true`). For latency:

- The p50 direction flips between runs at LONGPROSE, and the S01 and SCALE100K differences are of different size in the two runs.
- At SCALE100K the staging run shows a materially worse v2 tail (p95 21.6 ms against 8.8 ms; p99 27.5 ms against 8.8 ms), while the earlier run shows a better v2 p95 (7.5 ms against 9.6 ms). The two runs disagree in direction.
- Samples are 32 to 40 per row. Tail percentiles at these sizes are not stable, and the tail claims of directive section 13.7 require a much larger schedule.

Conclusion: no query-latency advantage or disadvantage is established for v2. This is unresolved, and it is not a claimed benefit of the Casting.

## 6. Construction and writing

| Population | Source build v1 / v2 record, ms (earlier) | Source build v1 / v2 record, ms (staging) | Write sync v1 / v2, ms (earlier) | Write sync v1 / v2, ms (staging) |
|---|---:|---:|---:|---:|
| S01 | 8.6 / 9.9 | 8.1 / 9.9 | 4.89 / 12.89 | 5.49 / 11.60 |
| LONGPROSE | 55.9 / 78.1 | 51.9 / 49.2 | 11.31 / 23.78 | 15.29 / 17.81 |
| SCALE100K | 6,184 / 4,787 | 5,579 / 6,296 | 1,330 / 794 | 1,949 / 1,077 |

Each record builds the source population itself, so the build column is not a format effect; its run-to-run spread is up to about 30% at SCALE100K. Write times at S01 and LONGPROSE are dominated by the synchronization call on small files and are not interpreted. At SCALE100K, v2 wrote faster in both runs (−40% and −45%). That is a single-machine, two-run observation.

Staging write allocations (gross bytes, peak transient bytes) are in `CASTING-STAGING-ANATOMY-V01.md`.

## 7. Persistence lifecycle, descriptive

Measured lifecycle costs at SCALE100K, across the two runs:

| Cost | v1 | v2 |
|---|---:|---:|
| Write (synchronization) | 1.33–1.95 s | 0.79–1.08 s |
| Activation (fresh-process open) | 1.93–2.53 s | 0.85–0.94 s |

Per reopen, the activation saving is 0.99 to 1.68 s (the difference between the closest and farthest pairs). Per generation, the write saving is 0.54 to 0.87 s. A generation written once and reopened once is cheaper in v2 on both runs. This is a descriptive comparison: no single break-even ratio is reported, because the two runs differ by about as much as the saving; the write and activation costs are both measured on one machine with warm storage. Assumptions and scope follow directive section 13.9, and no break-even claim is generalised beyond this population and this machine.

## 8. Economic conclusion (C-G7)

Established, with stated scope:

- v2 reduces persisted bytes by 29% to 48% across the three populations, and the reduction is reproduced by an independent size model.
- v2 reduces fresh-process activation time at all three populations in both runs, by 34% to 66%.
- v2 reduces post-open private memory at SCALE100K by 39% and at LONGPROSE by 25%. At S01 the reduction is 18%.
- v2 wrote faster than v1 at SCALE100K in both runs, and the difference at the smaller populations is not interpreted.

Unresolved:

- Query latency: no direction is established (section 5).
- Cold-storage activation: not measured (no controlled cold-cache protocol was available).
- Bounded-staging economics: not established (`CASTING-STAGING-ANATOMY-V01.md`).
- The Slipstream synthetic populations (100K recommended, 1M conditional) were not included in this matched comparison.

## 9. Erratum E-1 (appended 2026-12-05; corrects the memory reading in §4 and the §8 memory claim)

The "after open" private-memory figures in §4 are correct as measured, but they include the artifact input buffer. The buffer is read into memory before open (`memory_after_read`: 283.4 MB for SCALE100K v1, 149.1 MB for v2) and is released after queries. The §8 reductions of 39% (SCALE100K), 25% (LONGPROSE) and 18% (S01) therefore combine a transient input-buffer difference with any retained difference. They must not be cited as retained-memory reductions.

Retained private memory, measured after queries when the input buffer has been released, is the comparison to cite:

| Population | Run | v1 retained | v2 retained | Change |
|---|---|---:|---:|---:|
| S01 | earlier | 2.06 MB | 1.65 MB | −20% |
| S01 | staging | 2.04 MB | 1.62 MB | −21% |
| LONGPROSE | earlier | 2.90 MB | 2.42 MB | −17% |
| LONGPROSE | staging | 2.86 MB | 3.38 MB | +18% |
| SCALE100K | earlier | 262.3 MB | 186.6 MB | −29% |
| SCALE100K | staging | 262.7 MB | 186.6 MB | −29% |

Corrected statement: retained private memory after queries is lower under v2 at SCALE100K (−29% in both runs) and at S01 (−20% and −21%). At LONGPROSE the two runs disagree (−17% earlier, +18% staging). The LONGPROSE staging v2 value is not explained. The §8 line "reduces post-open private memory by 39% / 25% / 18%" is withdrawn.

The runtime component accounting is not the source of the difference. Logical and capacity sizes of the runtime structures after open are the same in both formats (SCALE100K: 145.1 MB logical, 165.4 MB capacity, 20.3 MB slack, from `index_allocation_components_after_open`).
