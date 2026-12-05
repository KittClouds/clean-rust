# FPI-00 Stage 0B.2B-I-D — Structural Operation Diversity Atlas (`Gate 02`)

Prospective deterministic nested hierarchy `S2 c S6 c S18 c S54 c S135` constructed inside authorized `DEV_TRAIN_0B2B` strictly from mathematical rule properties ([NESTED-RULE-DIVERSITY-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-rule-diversity-0b2bid-v01/NESTED-RULE-DIVERSITY-MANIFEST.json)), anchored on `S2 = {81: ((1,0,0,0),0), 83: ((1,0,0,0),2)}`. Zero `DEV_CONFIRM` rules imported.

## 1. Structural & Algebraic Properties Across Nested Sets

| Nested Set | Rules | Distinct Slopes | Intercepts | Same-Slope Groups | `GF(3)` Span Rank | Active Coord Weights (`0/1/2/3/4`) | Operand Coverage (`x0..x3`) | Hamming Dists (`1..5`) | Support-Free Bayes Acc / NLL |
|---|---:|---:|---:|---:|---:|---|---|---|---|
| **`S2`** | `2` | `1` | `2` | `1` | `1` | `0 / 2 / 0 / 0 / 0` | `[2, 0, 0, 0]` | `1:1` | `0.50000 / 0.69315` |
| **`S6`** | `6` | `5` | `3` | `1` | **`4`** | `0 / 2 / 0 / 0 / 4` | `[6, 4, 4, 4]` | `1:1, 3:6, 4:4, 5:4` | `0.51852 / 0.93389` |
| **`S18`** | `18` | `17` | `3` | `1` | `4` | `0 / 3 / 0 / 4 / 11` | `[15, 13, 15, 16]` | `1:1, 2:33, 3:57, 4:44, 5:18` | `0.44856 / 1.04366` |
| **`S54`** | `54` | `53` | `3` | `1` | `4` | `0 / 4 / 10 / 26 / 14` | `[39, 40, 40, 39]` | `1:25, 2:278, 3:470, 4:469, 5:189` | `0.39918 / 1.08053` |
| **`S135`** | `135` | `73` | `3` | `48` | `4` | `2 / 10 / 40 / 55 / 28` | `[95, 89, 90, 93]` | `1:371, 2:1492, 3:2985, 4:2978, 5:1219` | `0.36031 / 1.09535` |

## 2. Domain Label Distributions & Structural Warnings

- Label frequencies (`0 / 1 / 2`) over all `81` domain inputs are exact uniform `(0.33333, 0.33333, 0.33333)` on `S2, S6, S18, S54` and `(0.33580, 0.32840, 0.33580)` on full `S135`.
- Notice that `GF(3)` slope-space span rank reaches **full rank `4` already at `S6`**, whereas same-slope intercept-contrast pairs jump from `1` (`S2..S54`) to `48` at `S135`—confirming rule count (`2 -> 135`) and algebraic span rank (`1 -> 4`) are distinct dimensions.
- Also notice the non-trivial input-conditioned support-free Bayes ceiling (`0.5000 -> 0.5185 -> 0.4486 -> 0.3992 -> 0.3603`): naive chance `0.3333` underestimates what an input-only slow prior can obtain on sparse sub-families!
