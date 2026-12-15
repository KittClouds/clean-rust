# Admission & Ranking Atlas (`Stage M0.1–M0.3 · CAL-O Feasibility`)

**Artifact:** [STAGE-M0-ANATOMY.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M0-ANATOMY.json)

## 1. Parent Candidate & Occurrence Parity (`M0.1`)

- **Frozen `AR_FRESH` `P6_UNION_B02` candidates:** `12,726 / 12,726` (`ar_fresh_p6_b02_parity_exact = true`).
- **Accessible supported gold mentions (`1..=6` tokens):** `930 / 960` (`1,000` novel gold mentions total; `1,040` total mentions in `AR_FRESH`).
- **Frozen `R5` `P6_UNION_B02` candidates:** `6,020` (`320` accessible gold mentions; `R5` 5-class argmax TP `= 304` vs `q_joint >= 0.50` TP `= 320` per `M0.4`).

## 2. Retrospective `CAL-O` Threshold Sweep on `AR_FRESH` (`M0.3`)

Both frozen parent (`T01_FROZEN_A3`) and retrained parent (`T11_RETRAINED_A3`, `789` union-derived negatives) fail **`AR-G4` (`precision >= 0.80` AND `novel_recall >= 0.60`)** at **every single scalar threshold `tau in [0.00, 1.00]`**:

- **`T01_FROZEN_A3`:** `retrospective_cal_o_diagnosis = RANKING_LIMITED`, `any_retrospective_tau_satisfies_arg4 = false`. Best F1 `= 0.6076` at `tau = 0.70` (`tp = 480`, `P = 0.8889`, `novel_R = 0.4400`). Best novel recall subject to `P >= 0.80` is `0.4400` at `tau = 0.69`.
- **`T11_RETRAINED_A3`:** `retrospective_cal_o_diagnosis = RANKING_LIMITED`, `any_retrospective_tau_satisfies_arg4 = false`. Best F1 `= 0.6154` at `tau = 0.63`, best novel recall subject to `P >= 0.80` is `0.4400` at `tau = 0.61`.

| `T01` Threshold `tau` | Preds | Exact TP | Precision | Novel Recall | Exact F1 |
|---:|---:|---:|---:|---:|---:|
| `0.00` | `12,726` | `930` | `0.0731` | `0.8900` | `0.1351` |
| `0.20` | `2,250` | `640` | `0.2844` | `0.6000` | `0.3891` |
| `0.50` | `1,120` | `480` | `0.4286` | `0.4400` | `0.4444` |
| `0.70` | `540` | `480` | `0.8889` | `0.4400` | `0.6076` |
| `0.85` | `160` | `160` | `1.0000` | `0.1200` | `0.2667` |

## 3. Occurrence Score Separation Diagnostics (`AR_FRESH`, `T01 / T11`)

| Occurrence Bucket | Count | `T01` Median (Max) | `T11` Median (Max) | Diagnosis |
|---|---:|---:|---:|---|
| `EXACT_MENTION_ADMITTED_AT_050` | `480` | `0.8239` (`0.9567`) | `0.7902` (`0.9561`) | Cleanly separated high tier |
| `EXACT_MENTION_REJECTED_AT_050` | `450` | `0.0633` (`0.2697`) | `0.1704` (`0.2602`) | **Inversion:** sits *below* max partial/disjoint FP! |
| `INCORRECT_PARTIAL_SPAN` | `3,691` | `0.1042` (`0.8253`) | `0.0830` (`0.7308`) | `3,691` partials outscore lowercase/nested gold |
| `BOUNDARY_EXPANSION` | `3,509` | `0.0030` (`0.6865`) | `0.0028` (`0.6071`) | Heavy right tail (`0.607–0.687`) |
| `DISJOINT_FALSE_POSITIVE` | `4,436` | `0.0028` (`0.6968`) | `0.0010` (`0.6289`) | High-confidence FPs up to `0.6968` |
| `EXPLICIT_NON_ENTITY` | `160` | `0.2258` (`0.2826`) | `0.2192` (`0.2727`) | Ranks higher than `EXACT_REJECTED` median |
| `VALID_NESTED` (`T01`) | `160` | `0.2697` (`0.2697`) | — | Suppressed by competing overlap/threshold |
| `LOWERCASE_GOLD` (`T01`) | `130` | `0.0633` (`0.0666`) | — | Collapsed near zero by capitalization bias |

**Conclusion:** Parent `A3` failure is **strictly `RANKING_LIMITED`**, not `calibration_limited`: `450` accessible exact mentions (`median 0.0633 / 0.1704`) are ranked below `INCORRECT_PARTIAL_SPAN` (`max 0.8253 / 0.7308`), `DISJOINT_FALSE_POSITIVE` (`max 0.6968 / 0.6289`), and `EXPLICIT_NON_ENTITY` (`median 0.2258 / 0.2192`).
