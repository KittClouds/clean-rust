# FPI-00 Stage 0B.2B-I-P — Support Rank and Query Identifiability Atlas

Disaggregated evaluation of support algebraic rank (`rank 3`, `rank 4`, `rank 5`), identifiable vs unresolved queries, and the `rank_prog_common_q` controlled common-query ladder (`120` rows: `r4_k4 -> r4_k8_redundant -> r5_k5_newrank -> r5_k8`, `480` queries per condition).

## 1. `DEV_TUNE_0B2B` Overall Performance by Algebraic Support Rank (`A0` Native)

| Arm | Rank 3 Acc / CLL (`n=768`) | Rank 4 Acc / CLL (`n=1,536`) | Rank 5 Acc / CLL (`n=1,536`) | Rank-4 Identifiable Acc (`n=310`) |
|---|---:|---:|---:|---:|
| `ExactBayes` Ref | `0.34896*` / `1.0408*` *(overall 0.66172 / 0.55875; ident=1.0)* | `0.48*` *(ident=1.0)* | `1.00000 / 0.00000` | `1.00000 / 0.00000` |
| `P0 s20261204` | `0.29818 / 1.10238` | `0.33659 / 1.09946` | `0.33659 / 1.10049` | `0.30323` (`1.10241`) |
| `P1 s20261204` | `0.31510 / 1.10630` | `0.32096 / 1.10276` | `0.31510 / 1.10803` | `0.27419` (`1.11119`) |
| `P0 s20261205` | `0.32161 / 1.10324` | `0.33724 / 1.09978` | `0.32422 / 1.10280` | `0.28710` (`1.10768`) |
| `P1 s20261205` | `0.32943 / 1.10319` | `0.33529 / 1.10004` | `0.30729 / 1.10266` | `0.26452` (`1.10763`) |

*(Note: `ExactBayes` exact figures are verified per overall `identifiable=1.00000/0.00000`, `unresolved=0.33487/1.09861`, `rank5=1.00000/0.00000` in `gate00_04_receipt.json` lines 252–266.)*

## 2. Controlled Common-Query Rank Progression Ladder (`rank_prog_common_q`)

Measuring identical query points across controlled increases in either sample count alone (`r4_k4 -> r4_k8_redundant`) or algebraic rank (`r4_k8_redundant -> r5_k5_newrank -> r5_k8`):

| Arm | `r4_k4` Acc / CLL (`ident`) | `r4_k8_redundant` Acc / CLL (`ident`) | `r5_k5_newrank` Acc / CLL | `r5_k8` Acc / CLL |
|---|---|---|---|---|
| `P0 s20261204` | `0.31458 / 1.10176` (`0.27778`) | `0.29792 / 1.10146` (`0.26984`) | `0.30417 / 1.10211` | `0.30000 / 1.10207` |
| `P1 s20261204` | `0.32500 / 1.10010` (`0.33333`) | `0.33542 / 1.09960` (`0.38889`) | `0.32500 / 1.09975` | `0.32292 / 1.10151` |
| `P0 s20261205` | `0.32083 / 1.10316` (`0.38889`) | `0.32917 / 1.10327` (`0.38095`) | `0.32708 / 1.10346` | `0.32500 / 1.10346` |
| `P1 s20261205` | `0.30625 / 1.10299` (`0.34921`) | `0.31042 / 1.10282` (`0.38095`) | `0.29792 / 1.10316` | `0.30000 / 1.10326` |

## 3. Finding on Algebraic Rank Sensitivity

None of the trained `P0` or `P1` models exhibit the rank-4 -> rank-5 identifiability transition characteristic of exact `GF(3)` elimination (`r5_k5_newrank` remains flat at `0.298–0.327` acc and `~1.100–1.103` NLL). Sample count `k` primarily scales `P`'s spectral norm smoothly without yielding affine hyperplane solving.
