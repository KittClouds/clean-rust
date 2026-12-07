# DV-00A.2R Admission Residual Atlas (`R1`)

**Receipt:** [`artifacts/receipts/R1-ADMISSION-RESIDUALS.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02r-anatomy-of-admission-v01/artifacts/receipts/R1-ADMISSION-RESIDUALS.json)  
**Scope:** Occurrence-level classification of **every** joint false positive (`FP_joint`) and false negative (`FN_joint`) across `960` locked `Eval` docs (`784` gold entities, `7,796` native `A1` candidates at `S32`).

---

## 1. False-Positive & False-Negative Occurrence Taxonomy (`S32`)

| Model | Pred | `TP_j` | `FP_j` | `FN_j` | `Dup` | `CondType` | `GoldNonEnt` | `LeftExp` | `RightExp` | `BothExp` | `PartialSpan` | `Overlap` | `Disjoint` | `FN_AccLoss` | `FN_Reject` | `FN_Type` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`A3_LOGISTIC`** | 885 | 775 | **110** | **9** | 0 | 0 | 0 | 0 | 0 | 0 | **110** | 0 | 0 | 0 | **9** | 0 |
| `A3_PERCEPTRON` | 947 | 766 | 181 | 18 | 0 | 2 | 0 | 1 | 0 | 0 | **178** | 0 | 0 | 0 | 16 | 2 |
| `A2_GLOBAL_COSINE` | 489 | 485 | 4 | 299 | 0 | 0 | 0 | 0 | 0 | 0 | 4 | 0 | 0 | 0 | **299** | 0 |
| `A4_GLOBAL` | 2,113 | 738 | 1,375 | 46 | 0 | 25 | 64 | 79 | 49 | 0 | **1,126** | 0 | 32 | 0 | 21 | 25 |
| `A4_CONTEXTUAL` | 5,929 | 784 | 5,145 | 0 | 0 | 0 | 149 | 1,019 | 1,447 | 32 | 1,400 | 58 | 1,040 | 0 | 0 | 0 |
| `A4_BACKOFF` | 3,052 | 757 | 2,295 | 27 | 0 | 27 | 106 | 520 | 398 | 0 | 1,211 | 0 | 33 | 0 | 0 | 27 |
| `A4_BOUNDED` | 5,101 | 782 | 4,319 | 2 | 0 | 2 | 136 | **890** | **1,305** | 31 | **1,345** | 33 | 577 | 0 | 0 | 2 |

### Boundary-FP Co-Occurrence vs. Displacement Mechanism

| Model | Total Boundary FPs | Co-Occurring Alongside Admitted Gold | Co-Occurring While Gold Rejected | Gold Absent From Native Cands |
|---|---:|---:|---:|---:|
| **`A3_LOGISTIC`** | 110 | **110 (100%)** | 0 | 0 |
| `A3_PERCEPTRON` | 179 | **179 (100%)** | 0 | 0 |
| `A2_GLOBAL_COSINE` | 4 | 4 (100%) | 0 | 0 |
| `A4_GLOBAL` | 1,254 | 1,213 | 41 | 0 |
| `A4_CONTEXTUAL` | 3,956 | 3,810 | 88 | 0 |
| `A4_BACKOFF` | 2,129 | 2,112 | 17 | 0 |
| `A4_BOUNDED` | 3,604 | 3,536 | 35 | 0 |

---

## 2. Empirical Findings (Direct Occurrence Evidence)

1. **Every single `A3_LOGISTIC` FP (`110/110`) is a trailing-subtoken `partial_span` co-occurring alongside the ALREADY-ADMITTED gold mention:**  
   Examples: `gold='Marbryn Mirtarn'` + redundant sub-span `'Mirtarn'`, `gold='Chyrvulkzyph Brix'` + `'Brix'`. Zero `A3_LOGISTIC` FPs come from left/right boundary expansion, disjoint phrases, conditional typing mistakes, duplicates, or `NONENTITY` admission (`0`). Because multi-token entities produce both the full span `L1 *{2} R1` and the single trailing sub-token `L1_or_first *{1} R1` inside `A1`, `R1` context alone makes both look entity-like.
2. **All `9` `A3_LOGISTIC` FNs are `incorrect_entity_rejection` on polysemy/case/homonym outliers:**  
   Six stem from `F02_polysemy` ordinary-looking tokens (`'common repair fitting'`, `'routine repair manifest'`, `'primary repair checklist'`, `'monthly cleaning checklist'`), two from single-word homonyms (`'Jordan'`, `'Atlas'`), and one from lowercase (`'hesgar tarnver'`).
3. **Why `A4` precision collapses at occurrence level (`4,319` FPs in `A4_BOUNDED`):**  
   `A4_BOUNDED` suffers `890` left-boundary expansions (`'witness Marbryn Mirtarn'`), `1,305` right-boundary expansions (`'Marbryn Mirtarn testified'`), `1,345` partial spans, `577` disjoint fragments (`'oath during'`), `33` cross-edge overlaps, and `136` ordinary `NONENTITY` admissions (`3,536` co-occurring with already-admitted gold!). Additive/damped positive log-odds lack negative weights on shifted boundary tokens (`L1='witness'`, `R1='testified'`), whereas discriminative `A3` suppresses them cleanly (`0` left/right/disjoint FPs!).
