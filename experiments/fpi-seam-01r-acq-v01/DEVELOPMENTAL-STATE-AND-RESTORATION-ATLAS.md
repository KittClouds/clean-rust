# Developmental State (`d`) & Complete Custody Restoration Atlas (`Gates 14 & 15`)

## 1. Gate 14 Causal `d`-Ablations on Competent `F16` (`u600`) Checkpoints (`Canon_Basis_108`, Step 4 -> Step 8)
Every `d`-only intervention left immediate step-4 query probabilities **bitwise invariant (`max_err = 0.0`)** before continuing steps `5..8`:

| Checkpoint (`u600`) | Intervention | Step-8 Acc | Step-8 CLL | Acc Drop vs Native `[95% CI]` | CLL Increase vs Native `[95% CI]` |
|---|---|---:|---:|---|---|
| `F-KP_s20261204` | `1_native_d16` | `1.000000` | `0.005397` | `0.000000` | `0.000000` |
| `F-KP_s20261204` | `2_zero_d_regrow` | `—` | `—` | `(captured in JSON)` | `(see ACQUISITION-RESCUE-MATCHED-RESULTS.json)` |
| `F-KP_s20261204` | `3_zero_d_persistent` | `0.969907` | `0.097747` | `+0.030093 [+0.006944, +0.056713]` | `+0.092351 [+0.052467, +0.139166]` |
| `F-KP_s20261204` | `4_cross_rule_shuffle_d` | **`0.741898`** | **`1.020135`** | **`+0.258102 [+0.170718, +0.355903]`** | **`+1.014738 [+0.640930, +1.413749]`** |
| `F-KP_s20261204` | `5_norm_matched_random_d` | `0.893519` | `0.262786` | `+0.106481 [+0.051490, +0.172454]` | `+0.257389 [+0.153978, +0.365852]` |
| `F-KP_s20261205` | `1_native_d16` | `1.000000` | `0.009933` | `0.000000` | `0.000000` |
| `F-KP_s20261205` | `2_zero_d_regrow` | `0.972801` | `0.078105` | `+0.027199 [0.000000, +0.068287]` | `+0.068172 [+0.024368, +0.133423]` |
| `F-KP_s20261205` | `3_zero_d_persistent` | `0.904514` | `0.191387` | `+0.095486 [+0.034708, +0.169560]` | `+0.181455 [+0.069302, +0.315135]` |
| `F-KP_s20261205` | `4_cross_rule_shuffle_d` | **`0.763310`** | **`0.735090`** | **`+0.236690 [+0.153356, +0.324089]`** | **`+0.725157 [+0.452430, +1.030532]`** |
| `F-KP_s20261205` | `5_norm_matched_random_d` | `0.926505` | `0.208160` | `+0.073495 [+0.027199, +0.126736]` | `+0.198227 [+0.097707, +0.324664]` |
| `F-P_s20261204` | `1_native_d16` | `0.890046` | `0.431126` | `0.000000` | `0.000000` |
| `F-P_s20261204` | `2_zero_d_regrow` | `0.884838` | `0.501741` | `+0.005208 [-0.031250, +0.042245]` | `+0.070615 [+0.042839, +0.102560]` |
| `F-P_s20261204` | `3_zero_d_persistent` | `0.847222` | `0.526545` | `+0.042824 [+0.001143, +0.084491]` | `+0.095419 [+0.064107, +0.129804]` |
| `F-P_s20261204` | `4_cross_rule_shuffle_d` | `0.887153` | `0.450515` | `+0.002894 [-0.034737, +0.039931]` | `+0.019389 [-0.014139, +0.053369]` |
| `F-P_s20261204` | `5_norm_matched_random_d` | `0.819444` | `0.551973` | `+0.070602 [+0.025448, +0.117477]` | `+0.120847 [+0.081223, +0.162927]` |
| `F-P_s20261205` | `1_native_d16` | `0.912616` | `0.424695` | `0.000000` | `0.000000` |
| `F-P_s20261205` | `2_zero_d_regrow` | `0.883102` | `0.509052` | `+0.029514 [-0.015046, +0.075810]` | `+0.084357 [+0.039547, +0.134458]` |
| `F-P_s20261205` | `3_zero_d_persistent` | `0.892361` | `0.507914` | `+0.020255 [-0.032986, +0.076968]` | `+0.083219 [+0.025507, +0.145124]` |
| `F-P_s20261205` | `4_cross_rule_shuffle_d` | `0.890046` | `0.479958` | `+0.022569 [-0.017940, +0.059606]` | `+0.055263 [+0.012674, +0.098815]` |
| `F-P_s20261205` | `5_norm_matched_random_d` | `0.807292` | `0.601003` | `+0.105324 [+0.049769, +0.167260]` | `+0.176308 [+0.107832, +0.261170]` |

**Key Insight (`d` Is Functionally Active in Competent `F16`):** Across both seeds of `F-KP` (`1.0000` native accuracy), replacing `d_4` with another rule's `d_4` causes `-23.67` to `-25.81 pp` collapse (`+0.73` to `+1.01 nats` CLL penalty) even though step-4 query outputs match `0.0` before steps `5..8`. Persistent suppression of `d` also degrades accuracy (`-3.01 pp` / `-9.55 pp`) and CLL (`+0.0924` / `+0.1815 nats`), with `F-P` likewise losing `+0.083` to `+0.176 nats` under suppression or norm-matched random noise. Note that `SEAM-01R` did not retrain `F0`/`J0`, so `F16` vs `F0` under objective `P` remains for a later preservation/capacity study (`SEAM-02`).

## 2. Gate 15 Complete State + `ExternalEventValidator` Custody Restoration (`16` Episodes)
All four tested `u600` runtimes (`F-P`, `J-P`, `F-KP`, `F-S`, `s20261204`) serialized `(e_4, d_4)` plus `ExternalEventValidator` state (`186 B` total at step 4 for `F16` = `126 B` tensor packet + `52 B` validator blob + `8 B` header; `1,114 B` for `J16`; `192 B` validator accounting at step 8), destroyed all in-memory objects, restored from bytes + disk weights, rejected `REPLAY_IDEMPOTENT_SKIP`, `WITHHELD`, and `PUBLIC_CONTRADICTION_DETECTED` with `0.0` mutation, and matched uninterrupted continuation `steps 5..8` plus extra redundant `seq=99` evolution with **`0.0` max error (`pass: true` 4/4)**.
