# FPI-00 Stage 0B.2B-I-L — Support Information Transport Atlas

Evaluated on `24` paired full-rank episodes (`k_supp=8, rank=5, k_qry=16`) constructed strictly from authorized `DEV_TRAIN_0B2B` rules `81 = ((1,0,0,0),0)` and `83 = ((1,0,0,0),2)` with identical support inputs, query inputs, timing, and public context, swapping **only authoritative support labels**.

## 1. Support-to-Query Label-Swap Divergence (`best_tune` vs `ep8`)

| Checkpoint | Step `t=7` `||Δh||_2` | Step `t=7` `||ΔM||_2` | Step `t=7` `||ΔP||_F` | Mean `||Δz||_2` | Mean `||Δe||_2` | `g_upd` / `alpha` | `Qry Prob TV` under Swap | Hard Pred Flip Rate |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `P0 s20261204 best (ep2)` | `0.44988` | `0.62811` | `0.0` | `0.04825` | `0.0` | `0.0 / 0.0` | `0.001505` | `0.04167` |
| `P0 s20261204 ep8` | `1.14554` | `1.49058` | `0.0` | `0.33469` | `0.0` | `0.0 / 0.0` | `0.014338` | `0.16406` |
| `P0 s20261205 best (ep1)` | `0.41570` | `0.47034` | `0.0` | `0.03737` | `0.0` | `0.0 / 0.0` | `0.000961` | `0.00521` |
| `P0 s20261205 ep8` | `1.36284` | `1.47555` | `0.0` | `0.32168` | `0.0` | `0.0 / 0.0` | `0.014354` | `0.15625` |
| `P1 s20261204 best (ep1)` | `0.51233` | `0.68055` | `2.02163` | `0.22159` | `3.36732` | `0.6677 / 0.2337` | `0.025482` | `0.41667` |
| `P1 s20261204 ep8` | `1.65440` | `2.98067` | `2.31197` | `0.52276` | `4.28550` | `0.6902 / 0.2416` | `0.101888` | `0.69792` |
| `P1 s20261205 best (ep1)` | `0.43691` | `0.48704` | `0.88459` | `0.07802` | `3.47725` | `0.3046 / 0.1066` | `0.004732` | `0.09375` |
| `P1 s20261205 ep8` | `1.30086` | `1.59344` | `1.78224` | `0.39247` | `4.64917` | `0.4263 / 0.1492` | `0.087921` | `0.55729` |

## 2. Mechanistic Conclusion on Information Transport

1. **Support feedback transport is strongly active:** Changing only authoritative support labels propagates cleanly into `fb_vec` (`||Δfb||_2 = 1.41421`), error targets (`||Δe||_2 = 3.37–4.65`), plastic updates (`||ΔP||_F = 0.88–2.31`), `M` (`0.47–2.98`), `h` (`0.42–1.65`), and downstream query predictions (`P1 ep8` flips **`55.7–69.8%`** of hard predictions; even `best_tune s20261204` flips **`41.7%`**).
2. **`P1` transports much stronger label sensitivity than `P0`:** `P0 best_tune` shifts query probabilities by `TV <= 0.0015`, while `P1` shifts `TV = 0.0255` (`ep1`) -> `0.1019` (`ep8`). Thus, the pilot failure cannot be explained by absent feedback encoding or zero label-conditioned transport; rather, transported state changes fail to encode a rule-generalizable invariant.
