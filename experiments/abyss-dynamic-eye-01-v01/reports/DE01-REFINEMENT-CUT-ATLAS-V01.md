# DE-01 Refinement Cut Atlas

The weighted bipartite vertex-cover oracle is evaluated on 24 bounded 4×4 synthetic obligation graphs. Native min-cut cost is checked against exhaustive subset enumeration; the independent Python Dinic implementation recomputes the optimum and cover validity. All 24 native cases agree.

| Seed | Native min-cut | Exhaustive | Result |
|---:|---:|---:|---|
| 0 | 13 | 13 | PASS |
| 1 | 14 | 14 | PASS |
| 2 | 17 | 17 | PASS |
| 3 | 16 | 16 | PASS |
| 4 | 14 | 14 | PASS |
| 5 | 15 | 15 | PASS |
| 6 | 16 | 16 | PASS |
| 7 | 10 | 10 | PASS |
| 8 | 16 | 16 | PASS |
| 9 | 9 | 9 | PASS |
| 10 | 18 | 18 | PASS |
| 11 | 22 | 22 | PASS |
| 12 | 15 | 15 | PASS |
| 13 | 17 | 17 | PASS |
| 14 | 17 | 17 | PASS |
| 15 | 12 | 12 | PASS |
| 16 | 14 | 14 | PASS |
| 17 | 16 | 16 | PASS |
| 18 | 12 | 12 | PASS |
| 19 | 16 | 16 | PASS |
| 20 | 20 | 20 | PASS |
| 21 | 16 | 16 | PASS |
| 22 | 17 | 17 | PASS |
| 23 | 19 | 19 | PASS |

The production-like candidate scales are not claimed to be 4×4; the cut controls test the reduction only. The recovered historical 576-instance package was not available, so there is no historical replay claim. Executable selectors are separate and never receive realized scores or the ex-post oracle output.
