# R04-B · DAG order, dimension and chain indexes

Campaign `thist-tr01-gf-05-multiple-realities-v01` · exploratory research · authority: proposed · qualification: HOLD · review: AI only

Evidence: `results/r04b.json`. Regenerate with `scripts/build_deliverables.py`.

## Exhaustive check of the dimension recogniser

Every naturally labelled strict order up to eight elements, against an independent bit-matrix search.

| n | orders | dim ≤ 2 | dim ≥ 3 | longest obstruction | disagreements or bad certificates |
|---|---|---|---|---|---|
| 2 | 2 | 2 | 0 | 0 | 0 |
| 3 | 7 | 7 | 0 | 0 | 0 |
| 4 | 40 | 40 | 0 | 0 | 0 |
| 5 | 357 | 357 | 0 | 0 | 0 |
| 6 | 4824 | 4794 | 30 | 7 | 0 |
| 7 | 96428 | 91206 | 5222 | 13 | 0 |
| 8 | 2800472 | 2289971 | 510501 | 13 | 0 |

A positive answer carries two linear extensions whose intersection is the order. A negative answer carries a forcing chain that can be checked without rerunning the search.

## Where dimension two holds

| population | n | result | recognise ms | witness length |
|---|---|---|---|---|
| standard_S2 | 4 | dim <= 2 | 0.00 | - |
| standard_S3 | 6 | dim >= 3 | 0.01 | 7 |
| standard_S4 | 8 | dim >= 3 | 0.01 | 7 |
| standard_S5 | 10 | dim >= 3 | 0.01 | 7 |
| standard_S6 | 12 | dim >= 3 | 0.02 | 7 |
| standard_S7 | 14 | dim >= 3 | 0.02 | 7 |
| standard_S8 | 16 | dim >= 3 | 0.03 | 7 |
| standard_S16 | 32 | dim >= 3 | 0.10 | 7 |
| standard_S32 | 64 | dim >= 3 | 0.34 | 7 |
| standard_S64 | 128 | dim >= 3 | 1.29 | 7 |
| planted_dim2 | 64 | dim <= 2 | 0.34 | - |
| planted_dim2 | 64 | dim <= 2 | 0.25 | - |
| planted_dim2 | 64 | dim <= 2 | 0.36 | - |
| planted_dim2 | 128 | dim <= 2 | 1.35 | - |
| planted_dim2 | 128 | dim <= 2 | 1.19 | - |
| planted_dim2 | 128 | dim <= 2 | 1.02 | - |
| planted_dim2 | 256 | dim <= 2 | 4.31 | - |
| planted_dim2 | 256 | dim <= 2 | 4.94 | - |
| planted_dim2 | 256 | dim <= 2 | 4.93 | - |
| planted_dim2 | 512 | dim <= 2 | 21.89 | - |
| planted_dim2 | 512 | dim <= 2 | 21.69 | - |
| planted_dim2 | 512 | dim <= 2 | 21.52 | - |
| planted_dim2 | 1024 | dim <= 2 | 111.75 | - |
| planted_dim2 | 1024 | dim <= 2 | 116.86 | - |
| planted_dim2 | 1024 | dim <= 2 | 108.38 | - |
| random_p_0.05 | 64 | dim >= 3 | 0.52 | 7 |
| random_recursive_tree | 64 | dim <= 2 | 0.65 | - |
| tree_plus_2pct_edges | 64 | dim <= 2 | 0.32 | - |
| random_p_0.05 | 128 | dim >= 3 | 2.05 | 7 |
| random_recursive_tree | 128 | dim <= 2 | 2.07 | - |
| tree_plus_2pct_edges | 128 | dim <= 2 | 2.08 | - |
| random_p_0.05 | 256 | dim >= 3 | 4.39 | 7 |
| random_recursive_tree | 256 | dim <= 2 | 5.55 | - |
| tree_plus_2pct_edges | 256 | dim >= 3 | 8.81 | 7 |
| random_p_0.05 | 512 | dim >= 3 | 14.70 | 7 |
| random_recursive_tree | 512 | dim <= 2 | 41.55 | - |
| tree_plus_2pct_edges | 512 | dim >= 3 | 47.02 | 7 |

So two-dimensional coordinates should be **tried by recognition**, not by search. The inherited studies used a random greedy search with forced reversals and Pass II rejects naive random search as a default. Our simpler version, without forced reversals, does not finish even where two extensions suffice:

| n | extensions drawn | extensions that helped | pairs still unseparated | extensions the recogniser needs |
|---|---|---|---|---|
| 64 | 100000 | 121 | 5 | 2 |
| 128 | 100000 | 392 | 97 | 2 |
| 256 | 100000 | 1064 | 1384 | 2 |

## Chain indexes at n = 4096

Threshold table: for each element and chain, the first position reachable. Bytes include the chain id and rank per element.

| population | minimum chains | ancestor-greedy chains | greedy ms | minimum ms (needs closure) | packed closure B | dense B (2-byte ranks) | dense B (narrow ranks) | sparse B | interval index B |
|---|---|---|---|---|---|---|---|---|---|
| random_tree | 2086 | 2086 | 34.3 | 5 | 2097152 | 17104896 | 8560640 | 100456 | 65540 |
| tree_plus_5pct | 1988 | 1989 | 30.8 | 4 | 2097152 | 16302080 | 8159232 | 108940 | 72724 |
| planted_dim2 | 116 | 166 | 8.6 | 455 | 2097152 | 966656 | 491520 | 1457152 | 910108 |
| narrow_8_chains | 8 | 13 | 0.9 | 1973 | 2097152 | 81920 | 81920 | 162216 | 194188 |
| wide_n/8_chains | 512 | 632 | 15.7 | 9 | 2097152 | 4210688 | 2113536 | 159204 | 235868 |
| layered_2_parents | 546 | 600 | 10.2 | 177 | 2097152 | 4489216 | 2252800 | 3522836 | 635956 |
| random_sparse | 1726 | 1839 | 41.7 | 5 | 2097152 | 14155776 | 7086080 | 89696 | 122452 |
| random_dense | 37 | 48 | 33.1 | 1835 | 2097152 | 319488 | 167936 | 625724 | 355076 |
| serial_diamonds | 2 | 2 | 0.5 | 59 | 2097152 | 32768 | 32768 | 65524 | 76460 |
| standard_example | 2048 | 2048 | 4766.5 | 149 | 2097152 | 16793600 | 8404992 | 16801796 | 114644 |

Readings:

- **"Narrow versus wide" does not decide the representation.** Sparse thresholds and the tree-cover interval index stay far below the closure on very wide tree-like orders, because most entries are unreachable.
- The interval index (Agrawal, Borgida, Jagadish 1989) needs no closure, is the smallest form on 4 of 10 populations and never more than 2.4 times the smallest. It is the baseline a chain method has to beat.
- One-byte rank entries halve the dense table when chains are shorter than 255.
- Greedy ancestor covering needs no closure; its width was up to about 60% above the minimum. Its time grows with edges × width: on the standard example it was far slower than the minimum cover.
- The standard example defeats both threshold forms; only the interval index stays small.

## Partial realizers: a negative filter, not an index

`k` linear extensions can prove "does not reach" and can never prove "reaches". No false rejection occurred at any `k`.

Share of negative queries settled at n = 2048:

| population | extensions | k = 1 | k = 2 | k = 4 | k = 8 |
|---|---|---|---|---|---|
| layered_2_parents | depth_first | 77.9% | 81.5% | 85.0% | 87.3% |
| layered_2_parents | depth_first_mirrored | 78.0% | 81.9% | 84.6% | 88.0% |
| layered_2_parents | random_order | 77.7% | 79.7% | 81.0% | 82.1% |
| narrow_8_chains | depth_first | 96.1% | 97.5% | 98.4% | 99.1% |
| narrow_8_chains | depth_first_mirrored | 96.1% | 97.9% | 98.8% | 99.5% |
| narrow_8_chains | random_order | 96.0% | 96.6% | 97.2% | 97.7% |
| planted_dim2 | depth_first | 66.5% | 73.8% | 90.2% | 95.1% |
| planted_dim2 | depth_first_mirrored | 66.4% | 75.0% | 84.5% | 99.1% |
| planted_dim2 | random_order | 66.6% | 69.3% | 72.2% | 74.7% |
| random_dense | depth_first | 93.9% | 95.4% | 96.7% | 97.6% |
| random_dense | depth_first_mirrored | 93.9% | 95.6% | 96.9% | 98.0% |
| random_dense | random_order | 93.8% | 94.8% | 95.6% | 96.3% |
| random_sparse | depth_first | 50.1% | 69.7% | 85.0% | 93.4% |
| random_sparse | depth_first_mirrored | 50.3% | 79.8% | 88.0% | 94.6% |
| random_sparse | random_order | 50.1% | 63.0% | 73.6% | 81.5% |
| random_tree | depth_first | 50.0% | 85.0% | 94.7% | 100.0% |
| random_tree | depth_first_mirrored | 50.3% | 100.0% | 100.0% | 100.0% |
| random_tree | random_order | 50.2% | 66.4% | 80.5% | 88.5% |
| serial_diamonds | depth_first | 100.0% | 100.0% | 100.0% | 100.0% |
| serial_diamonds | depth_first_mirrored | 100.0% | 100.0% | 100.0% | 100.0% |
| serial_diamonds | random_order | 100.0% | 100.0% | 100.0% | 100.0% |
| standard_example | depth_first | 66.5% | 82.9% | 96.0% | 99.8% |
| standard_example | depth_first_mirrored | 66.7% | 100.0% | 100.0% | 100.0% |
| standard_example | random_order | 66.7% | 82.9% | 95.9% | 99.7% |
| tree_plus_5pct | depth_first | 50.4% | 67.5% | 96.9% | 98.8% |
| tree_plus_5pct | depth_first_mirrored | 50.1% | 95.6% | 97.8% | 99.6% |
| tree_plus_5pct | random_order | 50.3% | 65.6% | 80.2% | 88.8% |
| wide_n/8_chains | depth_first | 50.4% | 68.8% | 82.3% | 91.1% |
| wide_n/8_chains | depth_first_mirrored | 50.4% | 74.4% | 84.3% | 91.6% |
| wide_n/8_chains | random_order | 50.5% | 59.0% | 67.2% | 74.8% |

## Chain-tight source maps

Construction after Felsner and co-authors (GD 2026); it is prior work, reimplemented and checked, not new here.

| population | n | width | maps | source-map errors | full-realizer errors | all linear | bytes | threshold bytes |
|---|---|---|---|---|---|---|---|---|
| planted_dim2 | 64 | 11 | 6 | 0 | 0 | True | 1664 | 1664 |
| random_p_0.05 | 64 | 24 | 12 | 0 | 0 | True | 3200 | 3328 |
| planted_dim2 | 128 | 18 | 9 | 0 | 0 | True | 4864 | 5120 |
| random_p_0.05 | 128 | 34 | 17 | 0 | 0 | True | 8960 | 9216 |
| planted_dim2 | 256 | 27 | 14 | 0 | 0 | True | 14848 | 14848 |
| random_p_0.05 | 256 | 36 | 18 | 0 | 0 | True | 18944 | 19456 |
| planted_dim2 | 512 | 43 | 22 | 0 | 0 | True | 46080 | 46080 |
| random_p_0.05 | 512 | 38 | 19 | 0 | 0 | True | 39936 | 40960 |

The maps cost the same storage as the thresholds they encode and need the closure to build. **No storage advantage was found.**
