# DV-00A.2R — R3 Separate Entity-Existence and Conditional-Type Calibration Report

**Campaign:** `discovery-virus-dv-00a-02r-anatomy-of-admission-v01`  
**Receipt:** `artifacts/receipts/R3-SEPARATE-CALIBRATION.json`  
**Scope:** Developmental synthetic population (`Split::Calibration` `520` docs, `Split::Eval` `960` docs, `784` gold entities under `S32` `A3_LOGISTIC`)  
**Natural-language transfer claim:** `false` (`natural_language_transfer_claim: false`)

## 1. Summary

V01's pooled top-class confidence threshold degraded sharply across higher `tau` cutoffs because multi-class conditional probability dilutes entity-existence probability across `K` entity classes. Separating **Entity-Existence Calibration** (`1 - P(NONENTITY)`) from **Conditional-Type Calibration** (`P(type | entity)`) eliminates that pooled-margin inversion on the developmental synthetic panel.

## 2. Preserved V01 Pooled Baseline vs. Separate Existence Curve

- **Preserved V01 pooled top-class curve (`eF1`):** `0.9287` -> `0.9012` -> `0.6633` -> `0.0594` -> `0.0000`
- **Frozen Temperature Scalars (`Split::Calibration`):**
  - Entity-Existence (`frozen_t_exist`): `0.50` (`cal_ece_exist = 0.0259`, `cal_brier_exist = 0.0155`)
  - Conditional-Type (`frozen_t_type`): `0.25` (`cal_ece_type = 2.74e-7`, `cal_brier_type = 5.07e-12`)

### Separate Entity-Existence Operating Curve (`Split::Eval`, `784` gold entities)

| `tau_exist` | Admitted (`Cands`) | Precision (`P`) | Recall (`R`) | Exact-Span F1 (`eF1`) | Joint F1 (`jF1`) | Notes |
|---:|---:|---:|---:|---:|---:|---|
| `0.10` | `1,151` | `0.6777` | `0.9949` | `0.8062` | `0.8062` | Over-admits trailing sub-spans |
| `0.25` | `1,026` | `0.7602` | `0.9949` | `0.8619` | `0.8619` | Transition zone |
| `0.50` | `885` | `0.8757` | `0.9885` | `0.9287` | `0.9287` | Matches unthresholded V01 `S32` `A3_LOGISTIC` (`TP_j = 775`, `FP_j = 110`, `FN_j = 9`) |
| `0.70` | `803` | `0.9539` | `0.9770` | `0.9653` | `0.9653` | Prunes `82` FPs at minor recall cost |
| `0.85` | `771` | `0.9844` | `0.9681` | `0.9762` | `0.9762` | High precision regime |
| **`0.95`** | **`748`** | **`1.0000`** | **`0.9541`** | **`0.9765`** | **`0.9765`** | **Zero false positives (`36` gold entities abstained)** |
| `0.99` | `723` | `1.0000` | `0.9222` | `0.9595` | `0.9595` | Zero false positives; steeper recall drop |

## 3. Conditional-Type Calibration Behavior

Across all `tau_type` thresholds tested from `0.0` to `0.99` on the `tau_exist = 0.50` admitted slice (`885` candidates), conditional typing accuracy on true-positive spans remains invariant at **`1.0000`**. Type ambiguity is negligible once an `A1` span passes the entity-existence boundary on this synthetic distribution.

## 4. Scientific Interpretation

1. V01's apparent calibration collapse at high thresholds was an artifact of pooling existence confidence with class competition, not miscalibration of entity vs. non-entity log-odds.
2. Increasing `tau_exist` from `0.50` to `0.95` filters all `110` trailing subtoken `partial_span` false positives identified in `R1` without span-suppression post-processing, reaching `P = 1.0000` and raising `jF1` from `0.9287` to `0.9765` at a cost of `36` abstained gold entities.
3. This behavior is observed strictly on the DV-00A.2 synthetic developmental cohort (`natural_language_transfer_claim: false`) and does not establish cross-domain calibration stability on unseen templates (`UC1`) or unseen distributions (`R5`).
