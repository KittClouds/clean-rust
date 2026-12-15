# DV-00A.2 Candidate Accessibility Atlas (`CANDIDATE-ACCESSIBILITY-ATLAS`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Receipt:** [`artifacts/receipts/CANDIDATE-ACCESSIBILITY.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/CANDIDATE-ACCESSIBILITY.json)  
**Seed / Budget:** `seed = 101`, `S32` grounded acquisition (`109` compiled CSR patterns + `TrainLexicon` strictly over `S32` seen training entities; zero evaluation leakage).

---

## 1. Candidate Proposal Ceilings vs. Native Accessibility (`960` Locked Eval Docs)

- **Locked gold mentions:** `1,040` total (`784` entities + `256` non-entity mentions)
- **Exhaustive `1..=6` token enumerator:** **`1,040 / 1,040` (`100.00%`)**, averaging **`95.14` candidates/doc** *(diagnostic reference ceiling ONLY — never counted as native extraction)*
- **Native `A1` + `TrainLex` proposer (`S32`):** **`1,016 / 1,040` (`97.69%`)**, averaging **`7.93` candidates/doc** (`12.0×` candidate pruning vs. exhaustive enumeration)
  - **`NativeSlot` CSR patterns:** `1,012 / 1,040` (`97.31%`) — drives both familiar and novel-surface discovery without memorizing entity strings
  - **`TrainLexicon` (`A0` over `S32` surfaces):** `4` unique additional hits (`0` matches on all `520` `US_FC`/`US_UC` novel mentions per `NC2_ZERO_LEXICON_EVAL_MATCH`)

---

## 2. `2×2` Surface × Context Cohort Accessibility

| Cohort | Description | Gold | Native `A1` | Native Rate | Exhaustive `1..=6` |
|---|---|---:|---:|---:|---:|
| `FS_FC` | Familiar surface + Familiar context | 260 | 259 | **99.62%** | 260 (100%) |
| `FS_UC` | Familiar surface + Unfamiliar context | 260 | 250 | **96.15%** | 260 (100%) |
| `US_FC` | Unfamiliar surface + Familiar context | 260 | 259 | **99.62%** | 260 (100%) |
| `US_UC` | Unfamiliar surface + Unfamiliar context | 260 | 248 | **95.38%** | 260 (100%) |

---

## 3. Per-Family Breakdown (`F01`–`F12`)

| Family | Gold | Native `A1` | Native Rate | Exhaustive `1..=6` |
|---|---:|---:|---:|---:|
| `F01_novel_names` | 80 | 78 | 97.50% | 80 |
| `F02_polysemy` | 80 | 80 | 100.00% | 80 |
| `F03_homonyms` | 80 | 78 | 97.50% | 80 |
| `F04_mixed_domain` | 80 | 78 | 97.50% | 80 |
| `F05_case_orthography` | 80 | 79 | 98.75% | 80 |
| `F06_boundaries_quotes` | 80 | 78 | 97.50% | 80 |
| `F07_singleton_longtail` | 80 | 77 | 96.25% | 80 |
| `F08_ordinary_slot_fillers` | 80 | 80 | 100.00% | 80 |
| `F09_wrong_seed_perturbation` | 80 | 77 | 96.25% | 80 |
| `F10_duplicates_cycles` | 160 | 156 | 97.50% | 160 |
| `F11_context_shift` | 80 | 80 | 100.00% | 80 |
| `F12_revision_order` | 80 | 80 | 100.00% | 80 |

---

## 4. Oracle Separation (`GoldOracle` vs. Native Candidates on `S32`)

- On exact gold candidate spans (`GoldOracle`, `STAGE-C-COMPARISON.json`), `A3_LOGISTIC` reaches **`eF1 = 0.9910`, `jF1 = 0.9910`** (`neFAR = 0.0000`) and `A3_PERCEPTRON` reaches `eF1 = 0.9871`, `jF1 = 0.9858`.
- On native `A1` candidates (`7.93` candidates/doc including shifted boundary overlaps), `A3_LOGISTIC` achieves **`eF1 = 0.9287`, `jF1 = 0.9287`** (`P = 0.8757`, `R = 0.9885`), isolating `-0.0623` F1 strictly due to spurious candidate boundaries proposed by `A1` rather than contextual typing error (`conditional_typing_acc = 1.0000`).
