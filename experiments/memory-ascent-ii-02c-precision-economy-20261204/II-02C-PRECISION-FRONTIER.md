# II-02C · Precision Frontier

## Instrument

Frozen executable `II-02C-DEV-V04` replayed the pinned II-02A V03 synthetic 4,096 × 768 vector populations. The four geometries were isotropic, clustered, anisotropic, and near-tied; each had 32 queries. Each Q2/Q4 case therefore has 128 queries and 1,280 exact top-10 positions. The independent reference is row-wise f64 dot product with descending score and row-index tie break. The existing f32 exact kernel is the actual reranking contract. All 256 geometry/precision queries had no f64 top-10 boundary gap at or below 1e-6; f32 and f64 agreed on 2,560/2,560 exact top-10 positions across eight geometry/precision cases.

All tested shorter searches were verified as prefixes of the depth-128 ordered trace. Every query was retained. Exact refinement only reranked admitted candidates.

## Aggregate outcomes

Denominators: 1,280 exact top-10 positions and 128 queries per precision. “Raw” is direct compressed top-10; “refined” means the top-10 after exact f32 reranking within the specified candidate depth. Complete means all 10 exact neighbors are present.

| Bits | Depth | Raw exact positions | Raw complete sets | Exact-refined positions | Refined complete sets | Exact top-1 after refinement |
|---|---:|---:|---:|---:|---:|---:|
| Q2 | 10 | 857/1,280 (66.95%) | 0/128 | 857/1,280 | 0/128 | 127/128 |
| Q2 | 32 | 857/1,280 | 0/128 | 1,208/1,280 (94.38%) | 71/128 | 128/128 |
| Q2 | 64 | 857/1,280 | 0/128 | 1,265/1,280 (98.83%) | 113/128 | 128/128 |
| Q2 | 128 | 857/1,280 | 0/128 | 1,279/1,280 (99.92%) | 127/128 | 128/128 |
| Q4 | 10 | 1,136/1,280 (88.75%) | 30/128 | 1,136/1,280 | 30/128 | 128/128 |
| Q4 | 32 | 1,136/1,280 | 30/128 | 1,280/1,280 (100%) | 128/128 | 128/128 |
| Q4 | 64 | 1,136/1,280 | 30/128 | 1,280/1,280 | 128/128 | 128/128 |
| Q4 | 128 | 1,136/1,280 | 30/128 | 1,280/1,280 | 128/128 | 128/128 |

At depth 10, exact reranking changes ranking but cannot increase set coverage because the candidate set is already the returned ten. At greater depths it changes ordering within a larger admitted set. Q2 had one remaining exact-top-10 omission at depth 128; no reranking can recover it.

## Geometry-specific acquisition coverage

Entries are exact top-10 positions found in the approximate candidate set, out of 320 per geometry. Candidate depth L is shown.

| Geometry | Q2 L10 | Q2 L32 | Q2 L64 | Q2 L128 | Q4 L10 | Q4 L32 |
|---|---:|---:|---:|---:|---:|---:|
| Isotropic | 199 | 294 | 314 | 319 | 277 | 320 |
| Clustered | 219 | 307 | 318 | 320 | 292 | 320 |
| Anisotropic | 241 | 314 | 319 | 320 | 292 | 320 |
| Near-tied | 198 | 293 | 314 | 320 | 275 | 320 |

Q4 at depth 32 covered every exact top-10 set in all four geometries. For Q2, the near-tied and isotropic sets remained incomplete for one query each even at depth 128; clustered and anisotropic reached 32/32. The pooled 127/128 complete count is consistent with that pattern.

## Cost observations

Median of the four geometry-specific per-query p50 measurements:

| Precision | Search depth | Search p50 | Search p95, median of geometry p95s | Exact rerank p50 | Exact rerank p95, median of geometry p95s |
|---|---:|---:|---:|---:|---:|
| Q2 | 10 | 141.6 µs | 218.2 µs | 1.1 µs | 1.35 µs |
| Q2 | 32 | 146.3 µs | 237.6 µs | 3.3 µs | 4.0 µs |
| Q2 | 64 | 153.3 µs | 222.7 µs | 6.35 µs | 7.75 µs |
| Q2 | 128 | 165.5 µs | 250.5 µs | 12.15 µs | 15.1 µs |
| Q4 | 10 | 259.5 µs | 375.9 µs | 1.33 µs | 1.4 µs |
| Q4 | 32 | 267.0 µs | 429.8 µs | 3.98 µs | 4.3 µs |
| Q4 | 64 | 269.2 µs | 419.6 µs | 7.75 µs | 8.25 µs |
| Q4 | 128 | 291.7 µs | 582.5 µs | 15.03 µs | 19.65 µs |

Across the four geometries, mean per-case score MAE ranged from 0.0123–0.0135 for Q2 and 0.00306–0.00310 for Q4 across depths. The median of geometry p50 exact-scan times was 305.1 µs. These timings are descriptive in-process measurements, not a broad benchmark or a hardware-independent result.

At L32, refinement improved exact top-10 membership relative to direct output in 128/128 Q2 queries and 98/128 Q4 queries; no query worsened in these measured comparisons. At depth 64 and 128, Q2 similarly improved in all 128 queries with no observed worsening. Q4 direct results already had stronger set coverage; depth-32 refinement still made the remaining positions exact.

## Interpretation

1. **Acquisition and ranking are separate responsibilities.** Depth controls which candidates can be considered; exact scoring controls their ordering after admission.
2. **Q4 bought meaningful fixture-specific headroom.** It achieved complete exact top-10 sets by L32 at about twice Q2's approximate scoring time in these runs, while Q2 retained a smaller packed representation.
3. **Raw top-10 delivery is not equivalent to shortlist recall.** Q4's strong L32 acquisition became exact only after refinement; direct Q4 top-10 was 88.75% position recall and 30/128 complete sets.
4. **The remaining Q2 miss is an acquisition limit.** Exact reranking at L128 reached 1,279/1,280, not 1,280/1,280.

The measurements are numerical synthetic retrieval only. They do not establish semantic relevance, an optimal production shortlist depth, or a universal Q2/Q4 policy.

Raw data: `runs/ii-02c-dev-v04/II-02C-NUMERICAL-RECEIPT.json`; candidate-level traces: `II-02C-CANDIDATE-TRACES.json` in the same run directory.
