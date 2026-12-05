# Training Horizon, Objective & Geometry Atlas (`Gates 11–13`)

## 1. Master Step-8 Accuracy & CLL Matrix Across Geometries (`u300` & `u600`, Two Seeds Listed Explicitly)
Unseen `DEV_TUNE` (`27` rules; `0 DEV_CONFIRM` touched):

| Arm (`Seed`) | Horizon | `Arbitrary_108` Acc / CLL | `Coord_G1_108` Acc / CLL | `Canon_Basis_108` Acc / CLL | `Hist_tune_K_108` Acc / CLL | Screen |
|---|---|---:|---:|---:|---:|---|
| `Exact_GF3_30B` | `—` | `1.0000 / 0.0000` | `1.0000 / 0.0000` | `1.0000 / 0.0000` | `1.0000 / 0.0000` | Oracle |
| `Det_Additive_Beta8` | `—` | `1.0000 / 0.0010` | `1.0000 / 0.0005` | `1.0000 / 0.0007` | `1.0000 / 0.0004` | Deterministic |
| `Empty_Uniform` | `—` | `0.3247 / 1.0986` | `0.3438 / 1.0986` | `0.3229 / 1.0986` | `0.3304 / 1.0986` | Baseline |
| `Hist_K_M11` (`s04` / `s05`) | `u300` | `0.3374 / —` ; `0.3368 / —` | `—` | `0.6366 / —` ; `0.5752 / —` | `0.6343 / 0.7285` ; `0.5515 / 0.8119` | Historical |
| `F-S` (`s04` / `s05`) | `u600` | `0.3391 / 1.1001` ; `0.3235 / 1.0987` | `0.3287 / 1.1007` ; `—` | `0.3281 / 1.0988` ; `0.3252 / 1.0988` | `0.3137 / 1.0985` ; `0.3345 / 1.0988` | FAIL |
| `F-D` (`s04` / `s05`) | `u600` | `0.3299 / 1.1002` ; `0.3484 / —` | `0.3397 / 1.0994` ; `—` | `0.3171 / 1.0993` ; `0.3553 / —` | `0.3218 / 1.0985` ; `0.3380 / —` | FAIL |
| `F-P` (`s04` / `s05`) | `u300` | `0.3519 / 1.0993` ; `0.3212 / 1.1062` | `0.3530 / 1.0972` ; `0.3385 / 1.0994` | `0.3090 / 1.0964` ; `0.3194 / 1.1284` | `0.3333 / 1.1042` ; `0.3247 / 1.1061` | `u300` Pre-liftoff |
| **`F-P` (`s04` / `s05`)** | **`u600`** | `0.3385 / 1.0998` ; `0.3409 / 1.0984` | `0.3333 / 1.0951` ; `0.3299 / 1.0970` | **`0.8900 / 0.4311`** ; **`0.9126 / 0.4247`** | **`0.7755 / 0.6327`** ; **`0.8987 / 0.4628`** | **CANONICAL PASS (2/2 seeds)** |
| `F-KD` (`s04` / `s05`) | `u600` | `0.3212 / —` ; `0.3304 / —` | `—` | `0.3391 / —` ; `0.4780 / —` | `0.3362 / —` ; `0.4178 / —` | Single-seed partial |
| `F-KP` (`s04` / `s05`) | `u300` | `0.3281 / 1.1626` ; `—` | `—` | **High on TRAIN (`0.94/0.99`)** | `—` | Rising |
| **`F-KP` (`s04` / `s05`)** | **`u600`** | `0.3397 / —` ; `0.3432 / —` | `—` | **`1.0000 / 0.0054`** ; **`1.0000 / 0.0099`** | `0.5260 / —` ; `0.4606 / —` | **CANONICAL PASS (2/2 seeds)** |
| `J-S` (`s04` / `s05`) | `u600` | `0.3044 / —` ; `0.2975 / —` | `—` | `0.3038 / —` ; `0.3160 / —` | `0.3079 / —` ; `0.2998 / —` | FAIL |
| `J-D` (`s04` / `s05`) | `u600` | `0.2917 / —` ; `0.2951 / —` | `—` | `0.3015 / —` ; `0.3073 / —` | `0.3131 / —` ; `0.3061 / —` | FAIL |
| `J-P` (`s04` / `s05`) | `u600` | `0.3090 / —` ; `0.3084 / —` | `—` | `0.2986 / —` ; `0.3067 / —` | `0.3079 / —` ; `0.2940 / —` | FAIL (`DEV_TUNE`; see TRAIN gap) |

*(All exact values across all `32` `u300`/`u600` checkpoints reside in `ACQUISITION-RESCUE-MATCHED-RESULTS.json`.)*

## 2. Contracted Gate 12 Mechanistic Contrasts (`4,000`-Rep Paired Rule-Cluster CIs)
| Contrast (`s20261204` ; `s20261205`) | Population | Acc Diff `[95% CI]` | CLL Diff | Mechanistic Conclusion |
|---|---|---|---|---|
| `F-S u600 - u300` | `Arbitrary_108` | `+0.0023 [-0.0301, +0.0347]` ; `-0.0012 [-0.0376, +0.0359]` | `-0.0012` ; `+0.0001` | Horizon alone (`600` steps) does **not** rescue `F-S`. |
| `J-S u600 - u300` | `Arbitrary_108` | `-0.0006 [-0.0156, +0.0150]` ; `-0.0098 [-0.0382, +0.0168]` | `+0.0012` ; `+0.0038` | Horizon alone does **not** rescue `J-S`. |
| `F-D - F-S` (`u600`) | `Arbitrary_108` | `-0.0093 [-0.0359, +0.0208]` ; `+0.0249 [-0.0150, +0.0666]` | `+0.0001` ; `-0.0002` | Dense query alone fails to escape saddle on `G-A`. |
| `J-D - J-S` (`u600`) | `Arbitrary_108` | `-0.0127 [-0.0249, +0.0000]` ; `-0.0023 [-0.0237, +0.0185]` | `-0.0001` ; `+0.0027` | Dense query alone does **not** rescue `J`. |
| `F-P - F-D` (`u600`) | `Arbitrary_108` | `+0.0087 [-0.0237, +0.0422]` ; `-0.0075 [-0.0399, +0.0243]` | `-0.0004` ; `-0.0004` | Null on non-canonical arbitrary rank-5 supports! |
| **`F-KP - F-KD` (`u600`)** | **`Canon_Basis_108`** | **`+0.6609 [+0.6429, +0.6788]`** ; **`+0.5220 [+0.4375, +0.5990]`** | **`-1.0938`** ; **`-0.9516`** | **Massive public-marginal state-supervision rescue!** |
| **`F-KP - F-P` (`u600`)** | **`Canon_Basis_108`** | **`+0.1100 [+0.0556, +0.1771]`** ; **`+0.0874 [+0.0295, +0.1545]`** | **`-0.4257`** ; **`-0.4148`** | Prefix curriculum `G-K` reaches exact `1.0000 / 0.0054–0.0099` vs `0.89–0.91`. |
| `F-KD - F-D` (`u600`) | `Canon_Basis_108` | `+0.0220 [-0.0058, +0.0475]` ; `+0.1227 [+0.0417, +0.2107]` | `-0.0001` ; `-0.1370` | Canonical prefix `0`-anchor partially breaks saddle (`1` seed). |

## 3. Step-by-Step Calibration & Redundant-Evidence Fidelity (`F-KP` & `F-P` on `Canon_Basis_108`)
- **`F-KP` (`s20261204` / `s20261205`)** exhibits near-oracle uncertainty calibration across all steps: step 0 (`acc=0.3229, cll=1.0986`), step 1 after `x=0` (`kl_regret=0.000114 / 0.000176`, `unr_conf=0.3349 / 0.3354`), step 2 (`det_acc=1.0, unr_kl=0.0011 / 0.0010`), step 4 (`det_acc=1.0, kl=0.0188 / 0.0211`), step 5 (`acc=1.0000, cll=0.0195 / 0.0213`), and step 8 after 3 redundant steps (`acc=1.0000, cll=0.0054 / 0.0099`, `state_kl=0.0017 / 0.0027`).
- **`F-P` (`s20261204` / `s20261205`)**, trained on shuffled canonical observations (`sK_idx81`), generalizes broadly across BOTH canonical prefix (`0.8900 / 0.9126`) AND unordered `Hist_tune_K_108` (`0.7755 / 0.8987` — beating `Hist_K_M11`'s `0.6343 / 0.5515` using strictly public evidence!), yet still fails arbitrary rank-5 `Arbitrary_108` (`~0.34`) and `Coord_G1_108` (`~0.33`).
