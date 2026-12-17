# THIST-BASELINE-FRONTIER-V01

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Qualification: HOLD · Review: single AI engineer, exploratory.

Sources:

- `results/T01-HELDOUT-METRICS-V01.json`: held-out split, scored **once**, arms frozen by `results/T01-SELECTION-V01.json` under lock §7.
- `results/T01-GRID-METRICS-V01.json`: dev and selection.
- `results/T02-TABLES-V01.md`: full tables.

Latency is best-of-3 per query, single query, CPU, with 2 Rayon threads. Recall@10 is tie-robust against exact f64.

## 1. Arms

| ID | What | Stored per row (FOX) |
|---|---|---|
| B0 | Exact scan, f64 accumulation (reference) and f32 | 3,072 B |
| B1 | **First Breath incumbent**: live PHXTQ001 payload bytes, owned kernel, approx / exact-refined depth 32 / 128, per Hall generation, merged | ≈397 B (+3,072 B exact backing for refined) |
| B2 | Global PCA, fp32 coordinates: approx / shortlist32+exact / certified | 4r B + certs |
| B2q8 | B2 with int8 coordinates | r+4 B + certs |
| B3 | First Breath codec (4-bit) on global PCA coordinates | r/2+4 B |
| B4 / B4q8 | k-means regional charts, local PCA | as B2 / B2q8 |
| B5 | First Breath codec on regional chart coordinates | r/2+4 B |
| B6 | Query-aware global basis (Grassmann descent on dev TQ second moment) | as B2 |
| B7 / B7q8 | Certified regional charts with envelopes (B4 basis) | as B4 + certs |
| B8 | Shared + chart-specific basis (r/2 global + r/2 per chart) | as B2 |

## 2. Held-out frontier, FOX (15,932 rows, 143 TQ / 143 TD / 300 DQ queries)

| Arm (selected) | TQ R@10 | TD R@10 | DQ R@10 | TQ KI hit@10 | TQ p50 / p99 ms |
|---|---:|---:|---:|---:|---:|
| B0-f64 | 1.000 | 1.000 | 1.000 | 0.727 | 8.50 / 12.83 |
| B0-f32 | 1.000 | 1.000 | 1.000 | 0.727 | 4.64 / 5.32 |
| **B1 First Breath refined32** | **1.000** | **1.000** | **1.000** | **0.727** | **2.02 / 2.44** |
| B1 First Breath refined128 | 1.000 | 1.000 | 1.000 | 0.727 | 2.83 / 3.43 |
| B1 First Breath approx | 0.929 | 0.918 | 0.953 | 0.727 | 1.74 / 2.16 |
| B2 r32 cert / B6 r32 cert / B7 m04 r32 cert / B8 m08 r32 cert | 1.000 | 1.000 | 1.000 | 0.727 | 12.0–13.0 / 14–20 |
| B3 r192 approx | 0.645 | 0.659 | 0.843 | 0.503 | **0.54 / 0.62** |
| B5 m08 r192 approx | 0.675 | 0.700 | 0.840 | 0.413 | 1.58 / 2.16 |
| B4q8 m08 r192 approx | 0.678 | 0.713 | 0.851 | 0.413 | 3.91 / 4.33 |
| B2q8 r192 approx | 0.653 | 0.673 | 0.850 | 0.510 | 2.96 / 3.40 |
| B6 r96 approx | 0.468 | 0.480 | 0.647 | 0.413 | 1.35 / 1.44 |
| B4 m08 r96 approx | 0.488 | 0.520 | 0.723 | 0.308 | 1.84 / 2.26 |
| B8 m08 r96 approx | 0.448 | 0.493 | 0.723 | 0.315 | 1.66 / 1.74 |
| B2 r96 approx | 0.416 | 0.450 | 0.714 | 0.343 | 1.38 / 1.43 |

## 3. Held-out frontier, LIB and NB (512 rows each; LIB 37 TQ, NB 160 TQ)

| Arm | LIB TQ R@10 | LIB p50 ms | NB TQ R@10 | NB p50 ms |
|---|---:|---:|---:|---:|
| B0-f32 | 1.000 | 0.113 | 1.000 | 0.113 |
| **B1 refined32** | **1.000** | **0.105** | **1.000** | **0.105** |
| B1 approx | 0.949 | 0.088 | 0.973 | 0.087 |
| Certified atlas arms | 1.000 | 0.277–0.302 | 1.000 | 0.275–0.278 |
| Best approx atlas arm | 0.746 (B2q8 r128) | 0.121 | 0.805 (B6 r96) | 0.085 |
| B3 approx | 0.735 (r128) | 0.078 | 0.776 (r96) | 0.059 |

At 512 rows every arm runs in about 0.1 ms. Latency carries no decision here.

## 4. Frontier statement

On every population and query family, **B1 (First Breath refined, depth 32) dominates** every Atlas arm:

- the same exact top-10 as B0 (Recall 1.000, zero ordered-list difference);
- 2.3× faster than f32 exact on FOX;
- 6× faster than any certified atlas;
- 8× less hot storage than f32.

The only arm faster than B1 is B3 (First Breath codec on PCA r192, 0.54 ms), and it pays with a third of the top-10 and 30% of known-item hits.

Effects that are real but small, and do not change the frontier:

- query-aware basis B6 vs PCA B2: +5 points R@10 at r96 on FOX;
- regional charts: +4 to +7 points at r96 to r192;
- int8 vs fp32 coordinates: no ranking loss, 4× smaller coordinates.

## 5. Selection and lock

The arms in section 2 are those §7 of the evaluation lock selects from the selection split, frozen in `results/T01-SELECTION-V01.json` **before** held-out scoring. Held-out was run once. Deviations are listed in lock addendum A (D-01: dev timing 1 repetition; A-FIT-01: B6 gradient fix before any evaluation).
