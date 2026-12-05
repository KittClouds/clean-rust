# FPI-00 Stage 0B.2B-I-L — Memory Collision & Query-Order Atlas (`DEV_TUNE_0B2B`)

Descriptive stratification of `DEV_TUNE_0B2B` (`3,840` queries) under public addressing `addr(x) = (27*x0 + 9*x1 + 3*x2 + x3) % 8` (`997` untouched queries `occ=0`, `1,056` single-write queries `occ=1`, `1,787` collided-bucket queries `occ >= 2`), plus sequential vs independent-fork vs reversed-query-order comparisons.

## 1. Stratified Query Accuracy & Order Sensitivity (`best_tune` vs `ep8`)

| Checkpoint | `occ=0` Seq Acc / Indep | `occ=1` Seq Acc / Indep | `occ >= 2` Seq Acc / Indep | Seq vs Indep TV | Seq vs Reversed TV |
|---|---|---|---|---:|---:|
| `P0 s20261204 best` | `0.33701 / 0.32798` | `0.32008 / 0.31439` | `0.32960 / 0.33632` | `0.010489` | `0.009051` |
| `P0 s20261204 ep8` | `0.32899 / 0.32397` | `0.31155 / 0.30682` | `0.32792 / 0.32848` | `0.047353` | `0.039088` |
| `P0 s20261205 best` | `0.32798 / 0.32698` | `0.36742 / 0.36080` | `0.30666 / 0.30106` | `0.008975` | `0.007581` |
| `P0 s20261205 ep8` | `0.34504 / 0.32999` | `0.30966 / 0.32008` | `0.33800 / 0.32680` | `0.058611` | `0.039105` |
| `P1 s20261204 best` | `0.32899 / 0.31996` | `0.33144 / 0.31818` | `0.30274 / 0.30778` | `0.005962` | `0.005900` |
| `P1 s20261204 ep8` | `0.32999 / 0.33801` | `0.30966 / 0.30019` | `0.31449 / 0.31505` | `0.059909` | `0.047906` |
| `P1 s20261205 best` | `0.31695 / 0.32598` | `0.35038 / 0.34091` | `0.31002 / 0.31449` | `0.008472` | `0.007893` |
| `P1 s20261205 ep8` | `0.29388 / 0.33501` | `0.29167 / 0.30208` | `0.30722 / 0.32345` | `0.083033` | `0.057588` |

*(Distinct-operand strata `distinct=1` (`1,056`) vs `distinct>=2` (`1,787`) match `occ=1` vs `occ>=2` identically because `DEV_TUNE` support sets contain distinct domain points per episode.)*

## 2. Key Observations (Descriptive Only)

1. **Uniform baseline floor even on clean `occ=1` slots:** Single-write non-collided buckets sit at `0.3097–0.3674` across all `8` checkpoints—proving that avoiding bucket collision alone does not unlock `GF(3)` affine execution in the predecessor checkpoints.
2. **Sequential query-order drift:** Between `best_tune` (`ep1/2`) and `ep8`, sequential-vs-independent-fork TV grows ~`6–10x` (`0.006 -> 0.060–0.083`), reflecting accumulated `h` evolution AND inherited `0.5*M_old + 0.5*obs_v` slot overwrites during `Phase B`. (Later in Gate 05–06 `L4`, this exact query-phase `M` erosion is seen directly degrading `P0` from `0.9158 indep` -> `0.6693 seq`, whereas `P1` bypasses it by storing the rule in query-frozen `P`.)
