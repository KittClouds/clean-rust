# DV-00A.2R Minimal Relational Representation & Extended Collision Report (`R2`)

**Receipt:** [`artifacts/receipts/R2-MINIMAL-RELATIONAL.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02r-anatomy-of-admission-v01/artifacts/receipts/R2-MINIMAL-RELATIONAL.json)  
**Label-Independence Verified:** `features_label_independent_verified: true` (exact SHA-256 parity over `120` Eval docs before vs. after permuting `GoldMention` labels).

---

## 1. Decomposed `C2` & Matched Representation Ablations (`S32`, Identical Data/Candidates/Cal)

| Representation | Dim | `CAL` ECE | `A3_LOGISTIC` eF1 / jF1 | `A3_LOGISTIC` novR | `A3_PERCEPTRON` jF1 | `A2_COSINE` jF1 | `A4_BOUNDED` jF1 |
|---|---:|---:|---:|---:|---:|---:|---:|
| **`C2_TOKEN_PAIRS_ONLY`** | 995 | **0.0001** | **1.0000 / 1.0000** | **1.0000** | **0.9800** | **0.8934** | 0.3221 |
| `C2_PATTERN_ID_ONLY` | 52 | 0.0105 | 0.0000 / 0.0000 | 0.0000 | 0.0644 | 0.3536 | 0.3240 |
| `C2_NEGATION_ONLY` | 1 | 0.0355 | 0.0000 / 0.0000 | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| `C2_NO_PATTERN_ID` | 996 | 0.0003 | 0.9987 / 0.9987 | 0.9949 | **0.9974** | 0.8903 | 0.3275 |
| `C2_COMPLETE` | 1,048 | **0.0001** | **1.0000 / 1.0000** | **1.0000** | 0.9462 | 0.8697 | 0.3365 |
| `C1_WINDOW_ONLY` | 508 | 0.0127 | 0.9095 / 0.9095 | 0.9617 | 0.7951 | 0.4027 | **0.4225** |
| `C1_PLUS_C2_NO_PAT` | 1,504 | 0.0007 | 0.9975 / 0.9975 | 1.0000 | 0.9273 | 0.5501 | 0.2361 |
| `C1_PLUS_C2` | 1,556 | 0.0015 | 0.9949 / 0.9949 | 1.0000 | 0.9180 | 0.5501 | 0.2383 |
| `ALL_NO_PATTERN_ID` | 3,341 | 0.0071 | 0.9478 / 0.9478 | 0.9847 | 0.8592 | 0.7545 | 0.2685 |
| `FULL_ALL (C0..C4)` | 3,393 | 0.0167 | 0.9287 / 0.9287 | 0.9872 | 0.8850 | 0.7620 | 0.2658 |

- **Pattern ID carries zero discriminative necessity:** `C2_PATTERN_ID_ONLY` gets `0.0000` (`A3_LOGISTIC`), and dropping `pattern_id` (`ALL_NO_PATTERN_ID`) actually *improves* `A3_LOGISTIC` (`0.9287` → `0.9478`, ECE `0.0167` → `0.0071`) and raises `C2` `A3_PERCEPTRON` (`0.9462` → `0.9974`). Relational `C2_TOKEN_PAIRS` `(L1,R1)`, `(L2,L1)`, `(R1,R2)` drive the entire gain.

---

## 2. Unseen Counterfactual Controls (`UC1`–`UC3`) — Why `C2`-Only Breaks Under Transfer!

| Representation (`A3_LOGISTIC` `S32`) | `UC1_unseen_template_acc` (`adm/100`) | `UC2_unseen_anchor_pair_acc` (`adm/100`) | `UC3_class_flip_acc` (`adm/88`) |
|---|---:|---:|---:|
| `C2_TOKEN_PAIRS_ONLY` | **0.1200** (`0/100` ent adm) | **0.1200** (`0/100` ent adm) | **1.0000** (`88/88`) |
| `C2_COMPLETE` | **0.1200** (`0/100`) | **0.1200** (`0/100`) | **1.0000** (`88/88`) |
| `C1_PLUS_C2` | **0.1200** (`0/100`) | **0.1200** (`0/100`) | **1.0000** (`88/88`) |
| **`FULL_ALL (C0..C4)`** | **0.4400** (`64/100`) | **0.7600** (`64/100`) | 0.9091 (`80/88`) |

- **Critical Counterfactual Result:** While `C2_TOKEN_PAIRS_ONLY` scores `1.0000` when `(L1, R1)` or `(L2, L1)` circumfixes are present (`UC3 = 1.0000`), **`C2` and `C1+C2` fail completely (`0/100` entity admissions; `0.12` = only default `NONENTITY`)** when unseen syntactic templates (`UC1`) or unseen adjacent anchors (`UC2`) occur! Adding `C0_SHAPE` + `C3` + `C4` (`FULL_ALL`) restores **`64/100` admissions** (`0.76` accuracy on unseen anchors preserving sentence/section context `UC2`; `0.44` on unseen templates `UC1`).

---

## 3. Extended Contextual Collision Atlas (`23,591` Candidates Including `20,471` Shifted/Background)

| Representation | Total Cands | Distinct Vectors | Conflicting Eq. Classes | Conflicting Cands | Extended Bayes Ceiling |
|---|---:|---:|---:|---:|---:|
| `C0_SHAPE` | 23,591 | 55 | 7 | 9,672 | **0.9142** |
| `C0_SURFACE` | 23,591 | 8,192 | 54 | 1,484 | **0.9763** |
| `C1_WINDOW` | 23,591 | 4,780 | 0 | 0 | **1.0000** |
| `C2_TOKEN_PAIRS_ONLY` | 23,591 | 4,170 | 0 | 0 | **1.0000** |
| `C2_FRAME` | 23,591 | 4,298 | 0 | 0 | **1.0000** |
| `C3_SENTENCE` | 23,591 | 4,948 | 0 | 0 | **1.0000** |
| `C4_SECTION` | 23,591 | 9,976 | 0 | 0 | **1.0000** |
| `ALL` | 23,591 | 19,586 | 0 | 0 | **1.0000** |

*(Even `C3_SENTENCE` maps adjacent shifted spans to distinct vectors on exact token exclusion `[ts..te)` via removed span tokens, yet `A4` additive models fail because those vectors share `~90%` overlapping sentence words with the true entity rather than a hard key collision.)*
