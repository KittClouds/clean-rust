# Calibration Transport & Exposed Regression Report (`Stage M7/M9 · GA-G7`)

**Artifact:** [STAGE-M1-M9-RESULTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M1-M9-RESULTS.json)

## 1. Calibration Transport Ablation on `M4` (`GA_CAL -> GA_MECHANISM_FRESH`)

| Calibration Policy | Exact P | Exact R | Exact F1 | Brier | NLL | ECE | AP |
|---|---:|---:|---:|---:|---:|---:|---:|
| `CAL0_RAW_050` (`scale=1, shift=0, tau=0.50`) | `0.8873` | **`0.9130`** | **`0.9000`** | `0.0290` | `0.1477` | `0.0434` | `0.7769` |
| `CAL3_SHIFTED_PLATT` (`GA_CAL` Platt fit) | **`0.9078`** | `0.8563` | `0.8813` | **`0.0200`** | **`0.0857`** | **`0.0398`** | `0.7769` |
| `CAL4_GROUP_COND` (obs-group conditioned) | **`0.9078`** | `0.8563` | `0.8813` | **`0.0200`** | **`0.0857`** | **`0.0398`** | `0.7769` |

`CAL3_SHIFTED_PLATT` cuts probability Brier (`0.0290 -> 0.0200`) and NLL (`0.1477 -> 0.0857`) cleanly while raising exact precision from `0.8873` to `0.9078`. Ranking order (`AP = 0.7769`) is invariant under monotonic calibration (`GA-H09`).

## 2. Per-Observation-Group Calibration (`M4_BALANCED_BC3`)

| Observable Group | `n` | Brier | NLL | ECE | AP |
|---|---:|---:|---:|---:|---:|
| `obs_group = 0` | `0` | `0.0000` | `0.0000` | `0.0000` | `0.0000` |
| `obs_group = 1` | `36` | `2.21e-7` | `0.00047` | `0.00047` | `0.0000` |
| `obs_group = 2` | `8,428` | `0.0203` | `0.0874` | `0.0405` | `0.7769` |
| `obs_group = 3` | `126` | `3.34e-7` | `0.00055` | `0.00055` | `0.0000` |

## 3. Exposed Regression Benchmarks (`M4 + CAL3`, No Retraining on Source) — **`GA-G7 = FAIL`**

| Exposed Population | Precision | Exact F1 | Joint F1 | Parent Reference / Status |
|---|---:|---:|---:|---|
| **`DEV_ORIGINAL`** | `0.9887` | **`0.9405`** | `0.9405` | **FAIL (`GA-G7`):** vs parent `0.9805` (`-0.0400`, exceeds `<= 0.02` tolerance) |
| **`R5_EXPOSED`** | `1.0000` | `0.5116` | `0.2000` | Uncalibrated for source-domain prior/vocabulary shift |
| **`AR_FRESH`** | `0.9609` | `0.6331` | `0.1380` | Exposed regression baseline |

**Finding:** Fitting `CAL3_SHIFTED_PLATT` solely on shifted `GA_CAL` raises probability quality on unfamiliar cohorts (`ECE = 0.0398`), yet causes **`-0.0400` exact-F1 regression (`0.9405` vs `0.9805`) on `DEV_ORIGINAL`**, failing **`GA-G7`**. Known-source retention either requires multi-source mixture calibration or preserving `DEV` lexical/source weighting during acquisition updates.
