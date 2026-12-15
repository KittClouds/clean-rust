# Frozen Competence vs. Matched Retraining (`Stage E`: `T00/T01/T10/T11`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipt:** `artifacts/receipts/STAGE-E-FACTORIAL.json`

## 1. Exact Factorial Attribution Decomposition

Over a common gold entity population, recall decomposes multiplicatively:
$$R_{\text{entity}} = P(A) \cdot P(D \mid A), \qquad R_{\text{joint}} = P(A) \cdot P(D \mid A) \cdot P(T \mid D, A)$$
All new spans in `T01` and `T11` without a matched `A1` pattern explicitly encode `pattern_id = u32::MAX` (never hallucinating a pattern match). `T11` trains under identical `S32` grounded supervision (`160` seeds) plus `789` audited proposer-derived negatives (`<= 5` per seeded `Acquisition` doc, vs `592` in `P0`).

### `R5_EXPOSED` Factorial (`320` Gold Entities)

| Treatment | `P(A)` | `P(D \| A)` | `P(T \| D,A)` | Exact `TP` | `P` | `eF1` | `jF1` | Novel `R` | `neFA` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `T00_P0_FROZEN_A3` | `0.4000` | `1.0000` | `0.5000` | `128` | `1.0000` | `0.5714` | `0.2857` | `0.40` | `0` |
| **`T01_P6_UNION_FROZEN_A3`** | **`1.0000`** | **`1.0000`** | `0.4500` | **`320`** | `0.7619` | **`0.8649`** | **`0.3892`** | **`1.00`** | `0` |
| `T10_P0_RETRAINED_A3` | `0.4000` | `1.0000` | `0.5000` | `128` | `1.0000` | `0.5714` | `0.2857` | `0.40` | `0` |
| **`T11_P6_UNION_RETRAINED_A3_RAW050`** | `1.0000` | `1.0000` | `0.4000` | **`320`** | **`0.7921`** | **`0.8840`** | `0.3536` | `1.00` | `0` |
| `T11_P6_UNION_RETRAINED_A3_CAL` | `1.0000` | `0.6000` | `0.5000` | `192` | **`1.0000`** | `0.7500` | `0.3750` | `0.60` | `0` |

### `AR_FRESH` Factorial (`1,040` Overall Gold Entities = `960 <=6` + `80 >6`)

| Treatment | `P(A)` | `P(D \| A)` | `P(T \| D,A)` | Exact `TP` | `P` | `eF1` | `jF1` | Novel `R` | `neFA` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `T00_P0_FROZEN_A3` | `0.1346` | `0.4286` | `0.2500` | `60` | `0.4615` | `0.1026` | `0.0256` | `0.06` | `0` |
| **`T01_P6_UNION_FROZEN_A3`** | **`0.8942`** | `0.5161` | `0.1875` | **`480`** | `0.4286` | **`0.4444`** | `0.0833` | **`0.44`** | `0` |
| `T10_P0_RETRAINED_A3` | `0.1346` | `0.4286` | `0.2500` | `60` | `0.4615` | `0.1026` | `0.0256` | `0.06` | `0` |
| **`T11_P6_UNION_RETRAINED_A3_RAW050`** | `0.8942` | `0.5161` | `0.2042` | **`480`** | **`0.5581`** | **`0.5053`** | **`0.1032`** | `0.44` | `0` |
| `T11_P6_UNION_RETRAINED_A3_CAL` | `0.8942` | `0.2366` | `0.2045` | `220` | **`1.0000`** | `0.3492` | `0.0714` | **`0.18`** | `0` |

## 2. Attribution Conclusions

1. **`AR-H06: SUPPORTED_WITHIN_SCOPE` (FPI Observation Delivery Confirmed):** Merely upgrading proposals to `P6_UNION` with **zero discriminator retraining (`T01`)** raises exact `TP` from `128 -> 320` on `R5` (`eF1: 0.5714 -> 0.8649`) and `60 -> 480` on `AR_FRESH` (`eF1: 0.1026 -> 0.4444`)!
2. **`AR-H07: NOT_SUPPORTED` Under Calibrated Thresholding (Honest Limitation):** At raw `tau = 0.50`, retraining (`T11_RAW050`) suppresses trailing partial FPs cleanly (`420 -> 160` on `AR_FRESH`, `16 -> 0` on `R5`, lifting `eF1` to `0.5053` and `0.8840`). However, applying `Split::Calibration`-optimal `tau_exist = 0.80` (`0.9845` on Cal / `0.9805` on `DEV_ORIGINAL`) over-abstains on `AR_FRESH` (`P=1.0000`, `R=0.2115`, `novel_R=0.18`, **`AR-G4` failed**), showing downstream admission calibration does not transfer identically across unseen syntactic regimes.
