# DV-00A.2 Calibration & Abstention Report (`CALIBRATION-AND-ABSTENTION-REPORT`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Receipts:** [`artifacts/receipts/CALIBRATION-REPORT.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/CALIBRATION-REPORT.json), [`artifacts/receipts/STAGE-C-COMPARISON.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/STAGE-C-COMPARISON.json)  
**Anti-Tuning Discipline:** Temperatures (`T`) and coverage margin cutoffs (`tau`) were fitted strictly on the `480`-document `Split::Calibration` partition and frozen prior to touching `Split::Eval`. No thresholds were adjusted using locked evaluation outcomes.

---

## 1. Frozen Calibration Fit (`Split::Calibration`, `S32`)

| Model | Frozen Temp `T` | Calibration 10-bin ECE | Calibration Brier | Cal Accuracy (`100%` Cov) |
|---|---:|---:|---:|---:|
| `A2_GLOBAL_LINEAR` | 0.25 | 0.1367 | 0.1899 | 0.8599 |
| `A2_GLOBAL_COSINE` | 0.25 | 0.5727 | 0.4593 | 0.9748 |
| `A2_CLUSTERED` | 0.25 | 0.5312 | 0.4120 | 0.9685 |
| `A3_PERCEPTRON` | 3.00 | **0.0165** | 0.0513 | 0.9606 |
| **`A3_LOGISTIC`** | 0.50 | **0.0167** | **0.0306** | **0.9756** |
| `A4_GLOBAL` | 3.00 | 0.0585 | 0.2341 | 0.8441 |
| `A4_CONTEXTUAL` | 5.00 | 0.3607 | 0.9027 | 0.4135 |
| `A4_BACKOFF` | 3.00 | 0.0668 | 0.3658 | 0.7185 |
| `A4_BOUNDED` | 5.00 | 0.0853 | 0.6293 | 0.5249 |

- **Effect of `A4_BOUNDED` group damping:** Per-lane `1/sqrt(n_lane)` damping and `[-2.8, +2.8]` clipping improved log-odds probability calibration markedly (`ECE`: `0.3607` → `0.0853`, `4.23×` reduction; `Brier`: `0.9027` → `0.6293`).
- **Discriminative `A3` probability fit:** Softmax cross-entropy (`A3_LOGISTIC`) achieved `ECE = 0.0167`, `Brier = 0.0306`, outperforming prototype cosine scores whose uncalibrated dot ranges leave `ECE > 0.53`.

---

## 2. Locked Evaluation Risk-Coverage Curves (`S32`, Frozen Thresholds)

Applied verbatim from `CALIBRATION-REPORT.json` onto `960` locked `Eval` docs:

### `A3_LOGISTIC` (`T = 0.50`)

| `CAL` Target Cov | `CAL` Margin Cutoff `tau` | `Eval` Actual Cov | `Eval` Abstention Rate | `Eval` Exact F1 | `Eval` Joint Typed F1 | `NONENTITY` FA |
|---:|---:|---:|---:|---:|---:|---:|
| 1.00 | -1.0000 | 1.0000 | 0.0000 | **0.9287** | **0.9287** | 0 |
| 0.90 | 0.9951 | 0.8982 | 0.1018 | 0.9012 | 0.9012 | 0 |
| 0.75 | 0.99982 | 0.7605 | 0.2395 | 0.6633 | 0.6633 | 0 |
| 0.50 | 0.99998 | 0.5480 | 0.4520 | 0.0594 | 0.0594 | 0 |
| 0.25 | 0.999999 | 0.2918 | 0.7082 | 0.0000 | 0.0000 | 0 |

### `A3_PERCEPTRON` (`T = 3.00`)

| `CAL` Target Cov | `CAL` Margin Cutoff `tau` | `Eval` Actual Cov | `Eval` Abstention Rate | `Eval` Exact F1 | `Eval` Joint Typed F1 | `NONENTITY` FA |
|---:|---:|---:|---:|---:|---:|---:|
| 1.00 | -1.0000 | 1.0000 | 0.0000 | **0.8873** | **0.8850** | 0 |
| 0.90 | 0.9462 | 0.9025 | 0.0975 | 0.8412 | 0.8412 | 0 |
| 0.75 | 0.9945 | 0.7709 | 0.2291 | 0.4943 | 0.4943 | 0 |
| 0.50 | 0.99956 | 0.5440 | 0.4560 | 0.1725 | 0.1725 | 0 |
| 0.25 | 0.99992 | 0.3202 | 0.6798 | 0.1199 | 0.1199 | 0 |

---

## 3. Crucial Calibration Finding: Pooled 5-Class Margin vs. Entity-Conditional Abstention

Why does `Eval` Exact-Span F1 **decrease** (`0.9287` → `0.6633` → `0.0000`) when abstaining by pooled 5-class top1−top2 margin?

Because ~`89%` of native `A1` candidates (`~6,827 / 7,611` candidates) are boundary-shifted or common-noun `NONENTITY` spans, and `A3_LOGISTIC` rejects easy `NONENTITY` slots with higher softmax margin (`>= 0.99998`) than novel positive entities (`~0.995` on `US_UC`). Consequently, thresholding **pooled 5-class margin** drops genuine positive entity detections first while retaining confident `NONENTITY` rejections!

**Next-phase recommendation (post-`DV-00A.2`):** Do not pool `NONENTITY` and entity predictions into one symmetric abstention quantile; instead gate abstention on **admitted-entity conditional confidence** (`1 - P(NONENTITY | x)` / entity-type margin conditioned on `pred != NONENTITY`) fitted on `Calibration`.
