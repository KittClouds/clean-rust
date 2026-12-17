# GF-05 Ranking Frontier Atlas v01

## Exact score and order

Scores are exact signed i128 dot products over i8 coordinates. Total ranking key is score descending, canonical candidate identity ascending. Query, candidate set, update sequence and deterministic ties are part of the frozen V03 contract.

Across three populations, 17,536 candidates and 144 updates, the implementation checked 1,151,232 query comparisons with zero exact ordering mismatches. The independent verifier independently checked all 144 updated rankings.

## Acquisition

| Method | Coordinate products | One-run time |
|---|---:|---:|
| Full oracle | 73,678,848 | 119,413,700 ns |
| Anchored dirty-count reserve | 4,350,848 | 3,994,700 ns |
| Boundary-anchored frontier | 2,253,824 | 164,400 ns |

The reserve had two full fallbacks. Frontier had zero fallback/refill, peak 28 entries, and a 224-byte key lower bound. A deliberately naive rolling-shortlist control was falsified. Twelve invalidation controls were checked.

These are logical exact coordinate-product counts, not source bytes read. The timings are single-run host observations. Frontier cap exhaustion, large mutation bursts, frontier linear growth, and actual source I/O were not measured. No production proof checker or executable economic selector was admitted. Unknown/incomplete changes must reconstruct or refuse.
