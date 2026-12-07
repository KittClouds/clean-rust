# Out-of-Distribution Transfer Report (`DEV_ORIGINAL` -> `R5_EXPOSED` -> `AR_FRESH`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipts:** `STAGE-A`, `STAGE-B`, `STAGE-E-FACTORIAL.json`, `INFORMATION-FIREWALL-RECEIPT.json`

## 1. Three-Tier Population Summary

| Tier | Docs | Gold Entities | Status | Firewall / Leakage |
|---|---:|---:|---|---|
| `DEV_ORIGINAL` (`Split::Eval`) | `960` | `784` | Frozen regression population | `DEV_ORIGINAL` cohort baseline (`1,040` mentions) |
| `R5_EXPOSED` (`seed = 777`) | `480` | `320` (`+160` NE) | **`EXPOSED_DEVELOPMENTAL_CHALLENGE`** | Zero dev surface overlap (`0`) |
| `AR_FRESH` (`seed = 2026`, `AR01..AR12`) | `960` | `1,040` (`960 <=6` + `80 >6`, `+160` NE) | **Prospectively frozen OOD panel** | `0` root, `0` template, `0` US surface overlap vs Train & R5 (`firewall_pass: true`) |

## 2. Transfer Across Tiers (`P6_UNION` + `A3_LOGISTIC`)

| Metric | `DEV_ORIGINAL` (`T11_CAL`) | `R5_EXPOSED` (`T01_FROZEN_A3`) | `R5_EXPOSED` (`T11_RAW050`) | `AR_FRESH` (`T00_FROZEN`) | `AR_FRESH` (`T01_FROZEN`) | `AR_FRESH` (`T11_RAW050`) |
|---|---:|---:|---:|---:|---:|---:|
| Overall Gold Acc `P(A)` | `1.0000` | `1.0000` | `1.0000` | `0.1346` | **`0.8942`** (`0.9688` `<=6`) | **`0.8942`** (`0.9688` `<=6`) |
| Admission Rate `P(D \| A)` | `0.9617` | **`1.0000`** | `1.0000` | `0.4286` | **`0.5161`** | `0.5161` |
| Exact Precision `P` | `1.0000` | `0.7619` | **`0.7921`** | `0.4615` | `0.4286` | **`0.5581`** |
| Exact-Span `eF1` | **`0.9805`** | **`0.8649`** | **`0.8840`** | `0.1026` | **`0.4444`** | **`0.5053`** |
| Cond Type `P(T \| D,A)` | `1.0000` | `0.4500` | `0.4000` | `0.2500` | `0.1875` | `0.2042` |
| Joint Typed `jF1` | `0.9805` | `0.3892` | `0.3536` | `0.0256` | `0.0833` | `0.1032` |

## 3. Core Transfer Conclusions

1. **Candidate accessibility transfers cleanly (`96.88%` on `1..=6` `AR_FRESH`, `100%` on `R5`)** when driven by `P6_UNION` (`BF5 + G1_SHAPE + P0`).
2. **Downstream boundary & existence admission fails gracefully on `R5` (`T01 = 0.8649 eF1`) yet remains bounded (`0.5053 eF1`) on harder `AR_FRESH` families** due to unseen lowercase (`AR03`), nested (`AR06`), long (`AR09`), and unfamiliar-margin distributions.
3. **Conditional typing collapses sharply under marker shift (`P(T|D,A) = 1.0000 -> 0.40–0.45 on R5 -> 0.19–0.25 on AR_FRESH`)**, directly establishing scientific justification for **Camp III-B.2 (`DV-00A.3b`)**.
