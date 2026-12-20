# FPI-00 Stage 0B.2B-I-CM — Partial-Identification Negative Controls (`Gate 12`)

Evaluated across authorized `DEV_TUNE` rank-`4` twin fixtures (`TUNE_B3_rank4` lacking $e_3$, padded with `3–4` redundant canonical subspace combinations to `k_supp = 8`) and the rank-`4` coupled constraint witness (`w0 + w1 ≡ 0 mod 3`, `w2, w3, b` identified).

## 1. Key Findings Across All `16` Fits

| Fit | Pre-Res Twin Max Diff | Unresolved Acc (`CLL`) | Unresolved Mean Max Conf | Post-`e3` Acc (`CLL`) | Coupled `w0+w1≡0` `q0` Prob `[y=0,1,2]` (`CLL`) |
|---|---:|---:|---:|---:|---|
| `K_M00_s20261204` | `0.000000` | `0.2500` (`1.1038`) | `0.3785` | `0.0000` (`1.1851`) | `[0.249, 0.356, 0.394]` (`1.3889`) |
| `K_M01_s20261204` | `0.000000` | `0.0000` (`1.5244`) | `0.4287` | `0.5000` (`0.6668`) | `[0.294, 0.370, 0.336]` (`1.2247`) |
| **`K_M11_s20261204`** | **`0.000000`** | `0.0000` (`1.2367`) | **`0.3964`** | **`1.0000`** (**`0.1209`**) | **`[0.543, 0.180, 0.278]`** (**`0.6114`**) |
| `K_M01_s20261205` | `0.000000` | `0.0000` (`1.3257`) | `0.3835` | `0.5000` (`0.7055`) | `[0.253, 0.359, 0.389]` (`1.3751`) |
| **`K_M11_s20261205`** | **`0.000000`** | `0.5000` (`1.0934`) | `0.3358` | `0.0000` (`1.0844`) | `[0.334, 0.335, 0.331]` (`1.0966`) |
| `R_*` (All `8` models) | `0.000000` | `0.00–1.00*` (`1.04–1.11`) | `0.33–0.37` | `0.00–0.50` (`1.06–1.12`) | `[~0.33, ~0.33, ~0.33]` (`1.095–1.205`) |

## 2. Diagnostic Boundary Interpretation

1. **Exact Public History Symmetry Verified:** Across every model, `pre_resolution_twin_max_prob_diff == 0.0` (strictly public input adherence, zero label leakage).
2. **Resolution Upon Missing Canonical Basis Vector (`K_M11_s20261204`):** Before revealing `e3`, predictions on unresolved `e3`-dependent queries sit near chance with modest confidence inflation (`0.3964 > 0.3333`, `NLL = 1.2367 > 1.0986`). Immediately upon adding `(0,0,0,1)`, `K_M11_s20261204` jumps to **`1.0000` accuracy (`CLL = 0.12089`)** on those queries!
3. **Coupled Marginal Limitation Preserved:** Because `C_omega` factorizes `omega_probs` across `[5 x 3]` marginals (and `B3` rank-deficient supports were never added to `TRAIN` objective), even strong canonical models cannot track exact `chi(q)` joint dependencies (`0.6114` / `1.0966` vs ideal `0.0000`).
