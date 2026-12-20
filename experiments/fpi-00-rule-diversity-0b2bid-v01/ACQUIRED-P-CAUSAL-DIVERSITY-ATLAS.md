# FPI-00 Stage 0B.2B-I-D — Acquired-`P` Causal Diversity Atlas (`CI-A vs CI-B vs CI-C`)

Causal post-support Zero-`P` (`CI-B`) and throughout Zero-`P` (`CI-C`) evaluation across `L4` (`S2`), `S135` (`TRAIN`), and `DEV_TUNE` (`TUNE_orig` + `TUNE_fullrank`) at fixed milestones `120..600`.

## 1. Causal `P` Utility in Seen (`L4 / S2`) vs Unseen (`E1 / TUNE`) Domains

| Arm (`u600`) | `L4` `A0` -> `CI-B` Acc (`Drop`) | `S135` `A0` / `CI-B` / `CI-C` Acc | `TUNE_orig all` `A0` vs `CI-B` CLL (`95% CI`, Diff=`A0-CIB`) | `TUNE_fr` `A0` vs `CI-B` CLL (`95% CI`) |
|---|---|---|---|---|
| `D0 s20261204` | `0.99479 -> 0.08681` (`-0.908`) | `0.3581 / 0.3343 / 0.3350` | `1.1354 vs 1.1076` (`+0.02776 [+0.0102, +0.0546]`) | `1.1103 vs 1.1060` (`+0.00432 [-0.0026, +0.0120]`) |
| `D1 s20261204` | `0.99653 -> 0.48438` (`-0.512`) | `0.3574 / 0.3396 / 0.3428` | `1.1954 vs 1.1162` (`+0.07917 [+0.0285, +0.1526]`) | `1.1365 vs 1.1201` (`+0.01645 [-0.0117, +0.0564]`) |
| `D2 s20261204` | `0.35069 -> 0.40191` (`+0.051`) | `0.3516 / 0.3340 / 0.3319` | `1.1354 vs 1.1039` (`+0.03152 [+0.0028, +0.0621]`) | `1.1094 vs 1.1039` (`+0.00556 [-0.0027, +0.0159]`) |
| `D0 s20261205` | `0.97917 -> 0.34983` (`-0.629`) | `0.3697 / 0.3470 / 0.3488` | `1.1417 vs 1.1070` (`+0.03466 [+0.0186, +0.0588]`) | `1.1077 vs 1.1003` (`+0.00736 [+0.0028, +0.0127]`) |
| `D1 s20261205` | `0.99653 -> 0.43316` (`-0.563`) | `0.3458 / 0.3266 / 0.3308` | `1.1993 vs 1.1062` (`+0.09311 [+0.0492, +0.1555]`) | `1.1269 vs 1.1071` (`+0.01986 [+0.0032, +0.0399]`) |
| `D2 s20261205` | `0.59462 -> 0.40972` (`-0.185`) | `0.3479 / 0.3401 / 0.3375` | `1.1087 vs 1.1024` (`+0.00626 [-0.0013, +0.0161]`) | `1.1002 vs 1.1018` (`-0.00160 [-0.0032, -0.0000]`) |

## 2. Scientific Verdict on Acquired `P` Causality

1. **`P` actively executes high-frequency seen anchors (`S2/L4`):** Removing `P` (`CI-B`) crashes `D0`/`D1` `L4` accuracy from `97.9–99.7%` down to `8.7–48.4%`, and shows small positive attribution on `S135` overall (`+0.018 to +0.024` acc over `CI-B`, concentrated in `S2/S6/S18`).
2. **`P` actively *hurts* out-of-distribution `DEV_TUNE` proper loss!** On `5/6` runs (`D0`/`D1` both seeds + `D2 s20261204`), **`CI-B` Post-Zero-`P` has significantly BETTER (`lower`) NLL on `TUNE_orig` than native `A0`** (`A0 - CI-B = +0.028 to +0.093 nat`, positive sign means `A0` has higher loss)! Even on `D2 s20261205`, `-0.0016 nat` on `TUNE_fr` sits > `10x` below the `>= 0.02 nat` causal acquisition screen. Thus acquired `P` encodes rule-specific over-trained bias rather than a generalizable `GF(3)` inference rule.
