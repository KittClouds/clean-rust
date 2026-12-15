# ES-00H Persistent inventory atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Design.** Inventories of R ∈ {16 … 16384} admitted AE-04R problems, each solved by the cold DP. Ordinary memo (exact key) is compared with
the AE-04R canonical memo (hit on admissible relabelling, verified by exact row comparison). The query stream has 2000 queries: 30 % repeats,
30 % relabellings, 30 % fresh problems and 10 % invalidating variants (changed prior, budget or masked action). Misses fall back to the cold DP
and are charged. For R ≤ 4096 the inventory is serialized as HMAC-authenticated files on the D: bank, a sample of ≤ 64 is restored and
revalidated, and a generation bump is tested (it must be refused).

**Construction.** Building the inventory costs R cold solves (137 s at R = 16384 ordinary; canonical 116 s plus 20.6 s of canonicalization).
Retained canonical bytes reach 146 MB at R = 16384 (2.7 GiB process peak, which completed at 4096 MiB after a RESOURCE_STOP at 1024 MiB).

**Lookup.** An ordinary lookup costs 20–29 µs. A canonical lookup costs 1.1–1.9 ms, because canonicalization happens on every query.
Canonical hits cover relabellings (hit rate 0.60–0.64 vs 0.30), with zero wrong reuse in the audit. Fresh-query hits rise with R (0 → 0.118 at
R = 16384) as the inventory begins to cover the problem space.

**Amortization.** Per 2000-query stream, ordinary reuse saves ~1.3–7 s against cold solving, and canonical saves a further 0.8–1.6 s. At
R = 16384, recovering the 137 s construction takes ~22 streams (~44k queries) for ordinary reuse. The extra 20.6 s of canonicalization takes
~17 streams. At R = 16 it takes under one stream. Break-even depends on the query mix; that mix is a design choice, not a measured
workload.

**Maintenance.** Restore takes 0.16–0.78 s per sample of ≤ 64, revalidation takes 5–26 ms, and generation-bumped artifacts were refused in
100 % of tests. No maintenance-dominated regime was reached. The bank files were deleted after each cell.

---

## Persistent inventory

| R | ordinary_entries | canonical_entries | canonical_duplicates_at_build | build_canonical_s | canonicalise_at_build_s | retained_bytes_canonical | lookup_ord_median_us | lookup_can_median_us | hit_rate_ordinary | hit_rate_canonical | stream_total_s_ordinary | stream_total_s_canonical | stream_total_s_cold_only_estimate | serialise_s | disk_bytes | restore_s | restore_ok | restore_sample | generation_bump_refused | cell_peak_commit_mib |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 16 | 16 | 16 | 0 | 0.117 | 0.027 | 144213 | 25.200 | 1365.100 | 0.300 | 0.600 | 13.991 | 13.172 | 15.336 | 0.418 | 147781 | 0.161 | 16 | 16 | 16 | 19.473 |
| 64 | 64 | 64 | 0 | 0.597 | 0.116 | 678494 | 28.200 | 1939.400 | 0.300 | 0.600 | 16.922 | 15.469 | 19.244 | 0.339 | 692766 | 0.781 | 64 | 64 | 64 | 31.367 |
| 256 | 256 | 256 | 0 | 2.202 | 0.392 | 2524895 | 24.000 | 1424.600 | 0.300 | 0.601 | 14.012 | 13.060 | 18.538 | 0.883 | 2581983 | 0.593 | 64 | 64 | 64 | 66.289 |
| 1024 | 1023 | 1003 | 21 | 12.897 | 2.072 | 9625146 | 28.600 | 1743.700 | 0.300 | 0.602 | 16.689 | 15.105 | 23.779 | 2.178 | 9848815 | 0.688 | 64 | 64 | 64 | 194.320 |
| 4096 | 4085 | 3861 | 235 | 41.998 | 7.010 | 38146554 | 25.400 | 1420.600 | 0.300 | 0.608 | 13.672 | 12.320 | 20.927 | 12.004 | 39007557 | 0.545 | 64 | 64 | 64 | 704.164 |
| 16384 | 16192 | 14412 | 1972 | 116.319 | 20.564 | 146088808 | 19.800 | 1139.300 | 0.301 | 0.638 | 10.721 | 9.508 | 16.876 | — | — | — | — | — | — | 2666.543 |

## Ladder stops

| ladder | last_ok | first_stop | outcome | not_executed |
|---|---|---|---|---|
| H:inventory | 4096 | 16384 | RESOURCE_STOP | — |
