# FPI-00 Stage 0B.2B-I-D — Query-Preservation Causal Audit (`Gate 01`: `Q0..Q4`)

Zero-fitting counterfactual audit on the frozen Stage `0B.2B-I-L` `L4` best checkpoints (`72` paired `A_r81 / B_r83` worlds = `1,152` queries), starting from identical native support-end states `(h_supp_end, M_supp_end, M_meta_end, P_supp_end)` (`P` always frozen during queries):
- `Q0`: Native sequential (`M` observation blend active + `h` sequential).
- `Q1`: `M` read-only (`M_supp_end` preserved across queries; `h` sequential).
- `Q2`: Recurrent reset (`h` reset to `h_supp_end` per query; `0.5*M + 0.5*obs_v` active).
- `Q3`: Both preserved (`h` reset + `M_payload` read-only; `M_meta` counter still advances).
- `Q4`: Complete independent-query reference (`h, M_payload, M_meta` all restored per query).

## 1. Accuracy, Clipped NLL & Query-Index Evolution (`Q0..Q4`)

| Checkpoint | `Q0` Native (`q0/q7/q15`) | `Q1` `M` Read-Only (`TV`) | `Q2` `h` Reset (`TV`) | `Q3` Both Preserved (`TV`) | `Q4` Indep Ref (`TV`) | `Q3 vs Q4` max diff |
|---|---|---|---|---|---|---:|
| `P0 s20261204` | `0.66927 / 0.61647` (`0.903/0.611/0.694`) | `0.62934 / 0.61072` (`0.0688`) | **`0.92708 / 0.40737`** (`0.1481`) | `0.76823 / 0.50407` (`0.1710`) | `0.91580 / 0.41216` (`0.1482`) | `0.49906` |
| `P0 s20261205` | `0.56250 / 0.67999` (`0.722/0.542/0.528`) | `0.57812 / 0.68133` (`0.0493`) | **`0.68316 / 0.53175`** (`0.1456`) | `0.69010 / 0.54586` (`0.1589`) | `0.66753 / 0.52522` (`0.1485`) | `0.39532` |
| `P1 s20261204` | **`0.99913 / 0.00330`** (`0.986/1.000/1.000`) | `0.99479 / 0.01640` (`0.0093`) | `0.99392 / 0.02328` (`0.0137`) | `0.98611 / 0.05122` (`0.0294`) | `0.99392 / 0.02245` (`0.0122`) | `0.80179` |
| `P1 s20261205` | **`1.00000 / 0.00074`** (`1.000/1.000/1.000`) | `0.99653 / 0.00700` (`0.0050`) | `1.00000 / 0.00489` (`0.0041`) | `0.97309 / 0.06495` (`0.0484`) | `1.00000 / 0.00501` (`0.0042`) | `0.77410` |

## 2. State Displacement, Collision Strata & Corrected Causal Localization

- **Crucial Empirical Correction on `P0` Sequential Collapse:** Simply disabling query-phase `M` writes (`Q1_M_readonly`, keeping `h` sequential) **does NOT rescue `P0`** (`0.6693 -> 0.6293` on `s20261204`, `0.5625 -> 0.5781` on `s20261205`), even though it freezes `pair_AB_M_diff` cleanly (`3.1629 -> 3.1629` vs dropping `3.10 -> 1.57` under `Q0`) and sets `m_disp = 0.0`. Instead, **resetting `h` alone (`Q2_h_reset`) restores ALL lost `P0` performance (`0.6693 -> 0.92708`, exceeding `Q4 = 0.91580`; and `0.5625 -> 0.68316`, exceeding `Q4 = 0.66753`)**!
- **Why `Q3` differs from `Q4` (`Q3_vs_Q4 max prob diff = 0.40–0.80`):** Both `P0` and `P1` checkpoints were trained with `_step_infer` executing its single-step `0.5*M_old + 0.5*obs_v(h, x_q)` pre-blend right before reading `m_q`. Suppressing that single-step pre-blend (`Q1`, `Q3`) removes learned self-query conditioning (`P0 s20261204`: `0.768` vs `Q4 = 0.916`; `P1 s20261205`: `0.973` vs `Q4 = 1.000`). Note `M_meta[:,:,2]` write counter does not enter `read_M` (zero effect).
- **Bucket Collision Strata (`Q0` on `P0 s20261204` -> `Q2`):** Untouched `occ=0` rises `0.6255 -> 0.9149` and seen `occ >= 1` rises `0.6994 -> 0.9355`. Meanwhile `P1` stays `>= 0.989` across all strata and `Q0/Q1/Q2/Q4` (`TV <= 0.0137`).
