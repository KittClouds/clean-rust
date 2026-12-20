# DV-00A.2 Matched Discriminator Comparison Report (`A2` / `A3` / `A4`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Receipt:** [`artifacts/receipts/STAGE-C-COMPARISON.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/STAGE-C-COMPARISON.json)  
**Control:** All models share identical frozen native `A1` candidates (`7.93` cands/doc at `S32`), identical `C0..C4` feature streams, and identical locked `960`-doc `Split::Eval` mentions (`784` entities, `256` `NONENTITY`, `520` novel `US_*` surfaces).

---

## 1. Primary `S32` Overall Evaluation (`dim = 3,393`)

| Model | Prec | Rec | Exact F1 | Joint Typed F1 | Cond Type Acc | Novel Rec | Novel Prec | Singleton Rec | `NONENTITY` FAR | G2 Target (`+0.05` vs `A1`, `novR>=.60`, `P>=.80`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `A1_NATIVE_BASELINE` | 0.1006 | 1.0000 | 0.1828 | 0.0503 | 0.2755 | 1.0000 | 0.0539 | 1.0000 | 1.0000 | Baseline |
| `A2_GLOBAL_LINEAR` | 0.4835 | 0.9694 | 0.6452 | 0.5968 | 0.9250 | 0.9770 | 0.3205 | 0.9667 | 0.1367 | Partial (Prec < .80) |
| `A2_GLOBAL_COSINE` | **0.9918** | 0.6186 | 0.7620 | 0.7620 | **1.0000** | 0.6862 | 0.9853 | 0.5667 | **0.0000** | **PASS (`+0.5792`)** |
| `A2_CLUSTERED` | **0.9977** | 0.5510 | 0.7099 | 0.7099 | **1.0000** | 0.5995 | **0.9958** | 0.4583 | **0.0000** | Edge (`novR=0.5995`) |
| `A3_PERCEPTRON` | 0.8110 | 0.9796 | 0.8873 | 0.8850 | 0.9974 | 0.9847 | 0.6832 | 0.9833 | **0.0000** | **PASS (`+0.7046`)** |
| **`A3_LOGISTIC`** | **0.8757** | **0.9885** | **0.9287** | **0.9287** | **1.0000** | **0.9872** | **0.7787** | **0.9917** | **0.0000** | **PASS (`+0.7459`)** |
| `A4_GLOBAL` | 0.3611 | 0.9732 | 0.5268 | 0.5095 | 0.9672 | 0.9796 | 0.2240 | 0.9583 | 0.2500 | Preserved neg precision |
| `A4_CONTEXTUAL` | 0.1322 | 1.0000 | 0.2336 | 0.2336 | 1.0000 | 1.0000 | 0.0717 | 1.0000 | 0.5820 | Preserved neg precision |
| `A4_BACKOFF` | 0.2569 | 1.0000 | 0.4088 | 0.3947 | 0.9656 | 1.0000 | 0.1496 | 1.0000 | 0.4141 | Preserved neg precision |
| `A4_BOUNDED` | 0.1537 | 1.0000 | 0.2664 | 0.2658 | 0.9974 | 1.0000 | 0.0844 | 1.0000 | 0.5313 | Preserved neg precision |

---

## 2. Supervision Slope Across Nested `S8 → S32 → S128` Budgets

| Model | `S8` Exact / Joint F1 | `S32` Exact / Joint F1 | `S128` Exact / Joint F1 | `S128` Novel Rec / Prec |
|---|---:|---:|---:|---:|
| `A2_GLOBAL_COSINE` | 0.6451 / 0.6400 | 0.7620 / 0.7620 | 0.7845 / 0.7845 | 0.7092 / 1.0000 |
| `A2_CLUSTERED` | 0.5754 / 0.5754 | 0.7099 / 0.7099 | 0.7948 / 0.7948 | 0.6837 / 1.0000 |
| `A3_PERCEPTRON` | 0.8334 / 0.6849 | 0.8873 / 0.8850 | 0.8777 / 0.8777 | 1.0000 / 0.6447 |
| **`A3_LOGISTIC`** | **0.8306 / 0.7135** | **0.9287 / 0.9287** | **0.9905 / 0.9905** | **1.0000 / 0.9631** |
| `A4_BACKOFF` | 0.3897 / 0.3201 | 0.4088 / 0.3947 | 0.5708 / 0.5708 | 1.0000 / 0.2495 |
| `A4_BOUNDED` | 0.2198 / 0.1836 | 0.2664 / 0.2658 | 0.4032 / 0.4032 | 1.0000 / 0.1445 |

- **Sample efficiency & cluster inflection:** `A3_LOGISTIC` achieves `0.8306` Exact F1 (`0.7135` Joint F1) from just **8 examples/class**, climbing cleanly to `0.9287` (`S32`) and **`0.9905`** (`S128`). Similarly, `A2_CLUSTERED` lags `A2_GLOBAL_COSINE` on `S8`/`S32` (smaller per-cluster sample sizes) before overtaking at `S128` (`0.7948` vs. `0.7845`) once clusters stabilize.

---

## 3. `2×2` Familiar / Unfamiliar Cohort Matrix (`S32` Exact F1 / Joint F1)

| Model | `FS_FC` | `FS_UC` | `US_FC` | `US_UC` |
|---|---|---|---|---|
| `A1_NATIVE_BASELINE` | 0.176 / 0.058 | 0.189 / 0.043 | 0.178 / 0.058 | 0.188 / 0.042 |
| `A2_GLOBAL_COSINE` | 0.762 / 0.762 | 0.644 / 0.644 | **0.923 / 0.923** | 0.680 / 0.680 |
| `A3_PERCEPTRON` | 0.945 / 0.945 | 0.914 / 0.910 | 0.802 / 0.802 | 0.902 / 0.898 |
| **`A3_LOGISTIC`** | **0.975 / 0.975** | **0.982 / 0.982** | **0.875 / 0.875** | **0.892 / 0.892** |

---

## 4. `A3_LOGISTIC` (`S32`) Per-Family Residuals (`F01`–`F12`)

| Family | Gold Ent | Pred Ent | Exact F1 | Joint F1 | Cond Acc | `NONENTITY` FA |
|---|---:|---:|---:|---:|---:|---:|
| `F01_novel_names` | 64 | 75 | 0.9209 | 0.9209 | 1.0000 | 0 / 16 |
| `F02_polysemy` | 80 | 95 | **0.8571** | **0.8571** | 1.0000 | 0 / 0 |
| `F03_homonyms` | 64 | 62 | 0.9841 | 0.9841 | 1.0000 | 0 / 16 |
| `F04_mixed_domain` | 64 | 73 | 0.9343 | 0.9343 | 1.0000 | 0 / 16 |
| `F05_case_orthography` | 64 | 70 | 0.9254 | 0.9254 | 1.0000 | 0 / 16 |
| `F06_boundaries_quotes` | 64 | 74 | 0.9275 | 0.9275 | 1.0000 | 0 / 16 |
| `F07_singleton_longtail` | 64 | 72 | 0.9412 | 0.9412 | 1.0000 | 0 / 16 |
| `F08_ordinary_slot_fillers` | 0 | 0 | — *(no false pos)* | — | — | **0 / 80** |
| `F09_wrong_seed_perturbation` | 64 | 72 | 0.9412 | 0.9412 | 1.0000 | 0 / 16 |
| `F10_duplicates_cycles` | 128 | 150 | 0.9209 | 0.9209 | 1.0000 | 0 / 32 |
| `F11_context_shift` | 64 | 73 | 0.9343 | 0.9343 | 1.0000 | 0 / 16 |
| `F12_revision_order` | 64 | 69 | 0.9624 | 0.9624 | 1.0000 | 0 / 16 |

---

## 5. `5,000`-Resample Paired Root Bootstrap CIs (`240` Eval Roots, `S32`)

| Model | Δ Exact F1 vs `A1_NATIVE` (95% CI) | Δ Joint F1 vs `A2_GLOBAL_LINEAR` (95% CI) |
|---|---|---|
| `A2_GLOBAL_COSINE` | **`+0.5792`** `[+0.5487, +0.6085]` | **`+0.1652`** `[+0.1259, +0.2029]` |
| `A2_CLUSTERED` | **`+0.5272`** `[+0.4973, +0.5576]` | **`+0.1132`** `[+0.0776, +0.1468]` |
| `A3_PERCEPTRON` | **`+0.7046`** `[+0.6877, +0.7216]` | **`+0.2883`** `[+0.2725, +0.3039]` |
| **`A3_LOGISTIC`** | **`+0.7459`** `[+0.7344, +0.7580]` | **`+0.3319`** `[+0.3149, +0.3491]` |
| `A4_BACKOFF` | `+0.2260` `[+0.2156, +0.2372]` | `-0.2021` `[-0.2199, -0.1841]` |
| `A4_BOUNDED` | `+0.0837` `[+0.0780, +0.0895]` | `-0.3310` `[-0.3468, -0.3156]` |

**Secondary generator seed reproducibility (`seed = 202`, `S32`):** `A3_LOGISTIC` achieves `eF1 = 0.9570`, `jF1 = 0.9570`, `novR = 0.9770`, `novP = 0.8784`; `A3_PERCEPTRON` `0.8679 / 0.8679`; `A2_GLOBAL_COSINE` `0.7293 / 0.7293`; `A4_BOUNDED` `0.2761 / 0.2746`.

---

## 6. Algebraic Equivalence Proof & Gold-Oracle Separation (`S32`)

1. **Exact linear reduction verified (`cal_docs`):**
   - `A2_GLOBAL_LINEAR` (`max_abs_diff = 1.33e-15`), `A3_PERCEPTRON` (`1.42e-14`), `A3_LOGISTIC` (`3.55e-15`), and additive `A4_CONTEXTUAL` (`1.42e-14`) all reduce algebraically (`1.0000` decision agreement) to a single zero-allocation sparse `LinearScorer::score_streamed` (`W · φ(x) + b`) dot product!
   - Non-linear mechanisms explicitly diverge as expected: `A2_CLUSTERED` (`max_abs_diff = 0.169`, `0.9872` agreement due to per-instance L2 norm + `max` sub-prototype selection) and `A4_BOUNDED` (`max_abs_diff = 53.4`, `0.8859` agreement due to per-lane `sqrt(n)` damping and `[-2.8, +2.8]` clipping).
2. **`GoldOracle` vs. Native Candidates:** Evaluating directly on gold spans raises `A4_BOUNDED` from `0.2664` → **`0.9196` eF1 / `0.9173` jF1**, `A4_BACKOFF` from `0.4088` → `0.9367` / `0.9044`, and `A3_LOGISTIC` from `0.9287` → **`0.9910` / `0.9910`**, demonstrating conclusively that `A4`'s native loss comes from *shifted overlapping boundaries* rather than inability to type an isolated span.
