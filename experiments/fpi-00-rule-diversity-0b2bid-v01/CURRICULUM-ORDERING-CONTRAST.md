# FPI-00 Stage 0B.2B-I-D — Curriculum Ordering & Exposure Contrast (`Gate 14`)

Rule-clustered `4,000`-resample bootstrap comparisons across fixed **`update_600`** checkpoints on common evaluation populations (`diag_S135` `135` rules / `270` eps; `DEV_TUNE` `27` rules / `96` rank-5 eps & `108` full-rank eps). Note `D0` and `D1` share an **exact identical `21,600`-episode multiset** (`min_freq 16–18, max_freq 3,223–3,255`), isolating batch ordering; `D2` uses uniform `S135` sampling (`min_freq 123–134, max_freq 188–196`).

## 1. `D0` (Progressive) vs `D1` (Exposure-Matched Shuffled) — Ordering Effect

| Seed | Comparison | `S135` `mean_a` vs `mean_b` (`95% CI`) | `TUNE_orig r5` `mean_diff` (`95% CI`) | `TUNE_fr` `mean_diff` (`95% CI`) |
|---|---|---|---|---|
| `20261204` | `D0 - D1` Acc | `0.35810 vs 0.35741` (`+0.00069 [-0.0171, +0.0194]`) | `-0.00391 [-0.0368, +0.0365]` | `+0.00463 [-0.0284, +0.0417]` |
| `20261204` | `D0 - D1` CLL | `1.08306 vs 1.09042` (`-0.00735 [-0.0199, +0.0039]`) | `-0.02074 [-0.0430, +0.0047]` | `-0.02624 [-0.0683, +0.0035]` |
| `20261205` | `D0 - D1` Acc | `0.36968 vs 0.34583` (`+0.02384 [-0.0044, +0.0528]`) | `+0.00977 [-0.0247, +0.0438]` | `-0.00116 [-0.0324, +0.0301]` |
| `20261205` | `D0 - D1` CLL | `1.08003 vs 1.09097` (`-0.01094 [-0.0326, +0.0081]`) | **`-0.03717 [-0.0829, -0.0044]`** | **`-0.01927 [-0.0406, -0.0006]`** |

## 2. `D0` vs `D2` and `D1` vs `D2` — Exposure Distribution Effect (`S2`-Heavy vs Uniform)

- **`D0 - D2` (`u600`):** Acc diffs span zero (`S135`: `+0.00648 [-0.0192, +0.0329]` `s20261204`, `+0.02176 [-0.0044, +0.0465]` `s20261205`; `TUNE_r5`: `+0.00846 [-0.0359, +0.0540]`, `+0.00260 [-0.0226, +0.0289]`). On `s20261205`, `D2` has slightly better (`lower`) `TUNE` CLL than `D0` (`D0 - D2 = +0.00957 [+0.0026, +0.0169]`) and much lower `TUNE` CLL than `D1` (`D1 - D2 = +0.04674 [+0.0141, +0.0924]`) because `D1`'s late-step `S2` over-confidence hurts held-out calibration.
- **L4 Binary World Dissociation:** While `D0` (`L4 = 0.99479 / 0.97917`) and `D1` (`L4 = 0.99653 / 0.99653`) both achieve ~`98–100%` on `L4` thanks to receiving `~3,223–3,255` presentations of each `S2` rule (`r81, r83`), uniform `D2` (`~123–196` presentations/rule) stays at `0.35069 / 0.59462`!
- **Decision Verdict (`Decision E`):** Curriculum ordering (`D0 vs D1`) produces slightly milder out-of-distribution CLL drift on `s20261205`, **neither** ordering nor cumulative rule diversity yields any transferable `E1` / `TUNE` acquisition improvement (`0.316–0.341` vs uniform `0.331`, all `95% CI` for accuracy near `0`).
