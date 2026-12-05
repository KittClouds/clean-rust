# Core-Action Calibration Atlas (`Gates 03, 06, 07`)

All core-action operators were calibrated strictly on disjoint `TRAIN` rank-4 prefix traces (`ALIGN_FIT`: `584` episodes / `108` rules) using clean H0 continuation operands (`step 0` from `(h=0, M=0, P_pref)`), and pre-qualified on disjoint `ALIGN_CHECK` (`115` episodes / `27` rules).

## 1. Operand & Alignment Diagnostics on `ALIGN_FIT` (`584` Rank-4 Episodes)

- `paired_z_G_in_rel_mismatch` (`||Z_R - Z_D G_{in}^T|| / ||Z_R||`): **`0.472209`** in both directions (substantial single-step operand divergence even after rank-4 support).
- `clean_H0_vs_native_hm_z_rel_diff` (clean H0 step-0 `z` vs Camp III full native `(h_4, M_4)` step-4 `z`): **`0.423478`** (`04 -> 05`) and **`0.367048`** (`05 -> 04`).

## 2. Disjoint `ALIGN_CHECK` (`27` TRAIN Rules) Qualification Results (`Gate 07`)

Predeclared Gate 07 criterion required **`>= 10%` relative reduction** in `W_{R,P}` core-action residual vs `D02_G10_Hybrid_Bridge` on admissible Check items (`115/115` `04->05`, `114/115` `05->04`):

| Direction | Arm | Mean `||P||` | Paired Raw `Pz` Rel | Paired Core `W_{R,P}` Rel | Bank Core `W_{R,P}` Rel | Bank Core Red. vs `D02` | Gate 07 (`>=10%`) | Step-0 `h_1` Err vs `R` |
|---|---|---:|---:|---:|---:|---:|---|---|
| `04->05` | `D01_G09` | `1.765` | `1.0684` | `1.0617` | `1.0813` | baseline-min | — | `1.2703` |
| `04->05` | `D02_G10` | `2.653` | `0.7114` | `0.6979` | `0.7224` | `0.000%` | Ref | `1.3140` |
| `04->05` | `D03_G05` *(no H0)* | `2.378` | `0.5792` | `0.5730` | `0.4518` | `+37.5%` | Non-H0 | `0.6897` |
| `04->05` | `D04_Dual_Raw` | `4.000` | `0.4619` | `0.4756` | `0.5563` | **`+22.99%`** | **PASS** | `0.9373` |
| `04->05` | `D05_Dual_Core` | `4.000` | `0.5999` | **`0.4593`** | **`0.5181`** | **`+28.29%`** | **PASS** | **`0.8567`** |
| `04->05` | `D06_Core_Hybrid` | `4.000` | `0.6003` | `0.4599` | `0.5181` | **`+28.28%`** | **PASS** | `0.8586` |
| `04->05` | `D08_Direct_Ridge` | `2.529` | `0.7460` | `0.7350` | `0.7600` | `-5.20%` | FAIL | `0.9682` |
| `05->04` | `D01_G09` | `1.971` | `1.0804` | `1.0619` | `1.1007` | baseline-min | — | `1.5037` |
| `05->04` | `D02_G10` | `2.764` | `0.7260` | `0.6873` | `0.7664` | `0.000%` | Ref | `1.2932` |
| `05->04` | `D03_G05` *(no H0)* | `2.306` | `0.5747` | `0.5730` | `0.4991` | `+34.9%` | Non-H0 | `0.5921` |
| `05->04` | `D04_Dual_Raw` | `4.000` | `0.5550` | `0.5353` | `0.5988` | **`+21.86%`** | **PASS** | `1.0331` |
| `05->04` | `D05_Dual_Core` | `4.000` | `0.6904` | **`0.5194`** | **`0.5692`** | **`+25.73%`** | **PASS** | **`0.9260`** |
| `05->04` | `D06_Core_Hybrid` | `4.000` | `0.6907` | `0.5198` | `0.5693` | **`+25.72%`** | **PASS** | `0.9287` |
| `05->04` | `D08_Direct_Ridge` | `2.723` | `0.7984` | `0.7522` | `0.7976` | `-4.08%` | FAIL | `1.1161` |

- `D04`, `D05`, and `D06` ALL passed Gate 07 (`+21.86% to +28.29%` bank reduction; `+22.11% to +34.19%` paired reduction) and cleanly reduced first-step Check hidden-state error `||h_1 - h_1(R)||` (`1.314 -> 0.857`, `1.293 -> 0.926`).
- Notably, `D08_Direct_TRAIN_Ridge` failed Gate 07 on `G_out P_D z_D` targets (`-5.2%` / `-4.1%`), yet lowered native recipient error `native_R_core_W_rel` (`0.5234` vs `D02` `0.6601` in `04->05`; `0.4623` vs `0.5562` in `05->04`), serving cleanly as an ordinary data-driven comparator.
