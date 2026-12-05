# Presentation Order & Basis Sensitivity Atlas (`FPI-SEAM-01G`)

## 1. Master Roster Comparison (`Fresh_Canon_Full_108`, Unseen `DEV_TUNE` Arbitrary Rank-5 Support)
`Empty_Uniform`: `0.3247 / 1.0986`; `Withheld_Baseline`: `0.3247`; `Exact_GF3_30B`: `1.0000 / 0.0000`; `Det_Additive_J_Beta8`: `1.0000 / 0.0010`.

| Arm | Policy & Order | `F-KP` `s20261204` Acc / CLL | `F-KP` `s20261205` Acc / CLL | `F-P` `s20261204` Acc / CLL | `F-P` `s20261205` Acc / CLL | `Hist_K_M11` (`04/05`) Acc |
|---|---|---:|---:|---:|---:|---:|
| `G00` | Orig coords, Orig order | `0.3397 / 1.4318` | `0.3432 / 1.5650` | `0.3385 / 1.0998` | `0.3409 / 1.0984` | `0.3374 / 0.3368` |
| `G01` | Orig coords, Basis first | `0.3478 / 1.4490` | `0.3275 / 1.6452` | `0.3281 / 1.1094` | `0.3420 / 1.0990` | `—` |
| `G02` | Lex frame, Orig order | `0.5521 / 2.0385` | `0.4369 / 2.2368` | **`0.8808 / 0.4974`** | **`0.9149 / 0.3873`** | `0.5671 / 0.5110` |
| **`G03`** | **Lex frame, Canon first** | **`0.9948 / 0.0115`** | **`1.0000 / 0.0061`** | `0.8970 / 0.4279` | `0.9317 / 0.3208` | `0.5677 / 0.4983` |
| `G04` | Arrival frame, Orig order | `0.9809 / 0.0419` | `0.9925 / 0.0332` | `0.8906 / 0.3884` | `0.9196 / 0.3380` | `—` |
| **`G05`** | **Arrival frame, Canon first** | **`1.0000 / 0.0072`** | **`1.0000 / 0.0065`** | `0.8791 / 0.3970` | `0.9126 / 0.3581` | `—` |
| `G06` | Fixed scramble, Orig order | `0.3333 / 1.4624` | `0.3374 / 1.5115` | `0.3351 / 1.0991` | `0.3218 / 1.0999` | `—` |
| `G07_p0` | Axis perm `(1,0,2,3)`, sync | `1.0000 / 0.0161` | `1.0000 / 0.0056` | `0.9051 / 0.4264` | `0.8877 / 0.3795` | `—` |
| `G07_p1` | Axis perm `(1,2,3,0)`, sync | `1.0000 / 0.0108` | `1.0000 / 0.0054` | `0.9346 / 0.3520` | `0.9334 / 0.3095` | `—` |
| `G07_p2` | Axis perm `(2,3,0,1)`, sync | `1.0000 / 0.0097` | `0.9925 / 0.0114` | `0.9178 / 0.3867` | `0.9416 / 0.3231` | `—` |
| `G07_p3` | Axis perm `(3,2,1,0)`, sync | `1.0000 / 0.0054` | `1.0000 / 0.0048` | `0.8993 / 0.3671` | `0.9514 / 0.2953` | `—` |
| `G08` | Lex frame, Shuffled order | `0.5324 / 1.9689` | `0.4583 / 2.3398` | `0.8270 / 0.5304` | `0.9323 / 0.3954` | `—` |
| `G09` | Canon event ref (`== G03`) | `0.9948 / 0.0115` | `1.0000 / 0.0061` | `0.8970 / 0.4279` | `0.9317 / 0.3208` | `—` |

## 2. Clean Causal Separation of Geometry vs Presentation Scheduling (`Gate 12`)
1. **Reordering Without Frame Normalization (`G01 vs G00`) Fails (`0.3275–0.3478`):** Reordering raw operands gives zero benefit without mathematical normalization.
2. **Invertible Transformation Without Basis Alignment (`G06`) Fails (`0.3218–0.3374`):** Random bijections do not enter the canonical regime.
3. **Scheduling Contributes Decisively to `F-KP` Under Lex Frame (`G03 vs G02`):**
   - `F-KP` (`Arb108` `4,000`-rep cluster diff): **`+0.4427 [+0.3929, +0.4884]`** (`s04`) and **`+0.5631 [+0.5052, +0.6146]`** (`s05`); **`+0.5215 [+0.4329, +0.6022]`** / **`+0.5896 [+0.5347, +0.6458]`** on `Strict_Novelty_Lex` (`n=67`).
   - By contrast, under **Arrival-order `G04`** (where step 0 is automatically mapped to `0` and basis differences precede remaining points closely in time), `F-KP` ALREADY clears **`0.9809 / 0.9925`** without explicit buffering/reordering (`G05 - G04 = +0.0191 / +0.0075`), though `G05` tightens CLL from `0.0419/0.0332` down to `0.0072/0.0065`.
4. **Synchronized Basis Permutations (`G07_p0..p3`) Preserve Near-`1.0` Accuracy (`mean_tv vs G03 = 0.0107–0.0167`, `hard_agree = 0.9948`), Whereas `G08` Post-Frame Shuffling Collapses `F-KP` (`mean_tv = 0.4886`, `hard_agree = 0.5324`)!**
5. **`F-P` Is an Order-Flexible Coordinate Specialist (`Decision D`):** `F-P` achieves **`0.8808 / 0.9149`** on `G02` (Lex, **zero reordering!**) and **`0.8270 / 0.9323`** on `G08` (`G03 - G02` cluster diffs `+0.0162 [-0.0405, +0.0741]` `s04` and `+0.0168 [-0.0203, +0.0556]` `s05`).

## 3. Complete `81`-Operand Execution & Across-Frame Trajectory Discrepancies (`Gate 09 & Gate 10`)
- **All-`81` Domain Execution on `G03` (`Fresh_Canon_Full_108`):**
  - `F-KP_s20261204`: `all81_acc = 0.993827`, **`99.07%` (`0.990741`) exact complete `81/81` operations**, `seen8 = 0.9954`, `unseen73 = 0.9937`.
  - `F-KP_s20261205`: **`all81_acc = 1.000000` (`100.00%` exact `81/81` operations!)** (`Geom648`: `0.9985` `s04`, `1.0000` `s05`).
  - `F-P`: `all81_acc = 0.8980 / 0.9383` (`complete_op_exact = 0.8426 / 0.8981`).
- **Developmental-State `||d||_2` Divergence Across Equivalent Normalized Frames (`Gate 10`):**
  - `G03 vs G09` gives `0.0` `d_l2` discrepancy (identical mapped event stream), whereas `G03 vs G05` yields `||d_G03 - d_G05||_2 = 3.7316` (`F-KP_s04`) and `3.7537` (`F-P_s04`) despite `0.9948 / 1.0000` execution parity — proving two distinct normalized frames yield divergent `d` trajectories even when reaching the same functional solution!
