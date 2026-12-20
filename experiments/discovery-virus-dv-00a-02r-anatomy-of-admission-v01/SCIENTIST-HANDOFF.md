# DV-00A.2R — Scientist Handoff & G2 Closeout Reconciliation

**Campaign:** `discovery-virus-dv-00a-02r-anatomy-of-admission-v01`  
**Disposition:** `RECONCILE_CONTEXTUAL_EVIDENCE__PRESERVE_V01__INVESTIGATE_ADMISSION_RESIDUALS`  
**Status:** Executed & verified (`cargo test --release`: `28 passed; 0 failed`; `cargo clippy --all-targets --release -- -D warnings`: `0` warnings; `dv00a2r all`: `DV00A2R_ALL_OK`)  
**Scope Boundary:** Preserves frozen V01 workspace (`discovery-virus-dv-00a-02-contextual-field-v01`) completely unmodified; stops strictly before `A5`/`A6` and before any generational or custody promotion.

## 1. Reconciliation & Erratum (`R0`)

- Exact reconstruction matches V01 `STAGE-C-COMPARISON.json` (`exact_match_with_v01_stage_c_json: true`) and population manifest `sha256: b718de066aa674cea2874d9e2a37305e64d370ea7eceb7b6cd51cd9b1a561e56`.
- **Append-Only V01 Erratum Issued (`DV00A2R-APPEND-ONLY-ERRATUM-FOR-V01.md`):** `CANDIDATE-ACCESSIBILITY-ATLAS.md` (`sha256: d7d4dfb982c28533538c00bc9ada46a3c8d124095eb3821595aea6e868427044`) and the V01 V3 registration summary carried stale intermediate values (`1,016 / 1,040`, `7.93` cands/doc from `task-542`), whereas authoritative V01 receipts (`CANDIDATE-ACCESSIBILITY.json`, `STAGE-C-COMPARISON.json`) and independent reconstruction establish **`1,040 / 1,040`** accessible mentions and **`7,796 / 960 = 8.120833...`** candidates/doc (`R = 1.0000`). V01 artifacts remain frozen; correction is linked append-only.

## 2. Executive Synthesis of `R1`–`R5`

1. **`R1` Occurrence-Level Residual Anatomy (`S32`, `784` gold entities):**
   - `A3_LOGISTIC` (`885` predicted; `TP_j = 775`, `FP_j = 110`, `FN_j = 9`, `eF1 = jF1 = 0.9287`): **all `110/110` false positives are co-occurring `partial_span` fragments** inside spans whose gold mention is simultaneously admitted (e.g., `'Mirtarn'` emitted alongside `'Marbryn Mirtarn'`), with `0` boundary expansions, `0` non-entity false admissions, and `0` typing errors. All `9/9` false negatives are `incorrect_entity_rejection`.
   - Contrast `A4_BOUNDED` (`5,101` predicted; `FP_j = 4,319`, `jF1 = 0.2658`): `890` left-boundary, `1,305` right-boundary, `31` both-sides expansions, `1,345` partial spans, `33` overlaps, `577` disjoint FPs, and `136` non-entity admissions (`3,536` co-occurring with admitted gold spans).
2. **`R2` Relational vs. Contextual Representation & `R5` Out-of-Distribution Check:**
   - Label independence holds (`features_label_independent_verified: true`). On the `23,591`-candidate collision atlas, `C0_SHAPE` (`0.9142`) and `C0_SURFACE` (`0.9763`) collide, whereas `C1`, `C2_TOKEN_PAIRS`, `C2`, `C3`, `C4`, and `ALL` reach `1.0000`.
   - **Critical Generalization Split:** On in-distribution `Split::Eval` (`S32`), `C2_TOKEN_PAIRS_ONLY` (`995` dims) achieves `eF1/jF1 = 1.0000` (beating `FULL_ALL`'s `0.9287`), **yet collapses completely to `0/100` admissions** on unseen templates (`UC1`) and unseen anchor pairs (`UC2`) and **`0.0000`** on `FRESH-EVAL-R5`. Conversely, `FULL_ALL` (`C0_SHAPE + C3 + C4`) achieves **`0.76` (`64/100`) on `UC2`**, `0.9091` on `UC3`, and **`eF1 = 0.9744` (`P=1.0000, R=0.9500`, `neFA=0`) under `GoldOracle`** on `FRESH-EVAL-R5`.
3. **`R3` Dual Calibration Eliminates Threshold Inversion:**
   - Separating Entity-Existence (`frozen_t_exist = 0.5`, `cal_ece_exist = 0.0259`) from Conditional-Type (`frozen_t_type = 0.25`, `cal_ece_type = 2.74e-7`) solves V01's pooled confidence collapse. At `tau_exist = 0.95`, `A3_LOGISTIC` achieves **`P = 1.0000, R = 0.9541, eF1/jF1 = 0.9765`** (`36` gold abstained), while conditional typing holds **`1.0000`** across `tau_type = 0.0..0.99`.
4. **`R4` Compute & Vocabulary Isolation (`PROVISIONAL_PARTIAL_ISOLATION`):**
   - Across `36` windows (`med 23.78%` background CPU), end-to-end `A3_LOGISTIC_COMBINED_R05` on `shortrun` (`159,398 B`) runs at **`28.10 ms` p50 / `36.99 ms` p95** (`max 39.67 ms <= 50 ms`) with exact preservation of `3,909` candidates and `1,364` R05 lexical matches (`100%` deterministic).
   - OOV symbol interning dominates vocabulary regime cost (`14` allocs / `1.46 MB` / `4.46 ms` familiar vs. `9,762` allocs / `2.46 MB` / `6.80 ms` empty on `shortrun_md`).
5. **`R5` Fresh Independent Panel Bottleneck (`seed = 777`, `480` docs, `0` dev surface overlap):**
   - Exhaustive `1..=6` covers `480/480`, but **native `A1` covers only `144/480` (`30.0%`)**, limiting native `A3_LOGISTIC_FULL` to `eF1 = 0.5714`, `jF1 = 0.2857` despite `P = 1.0000` (`neFA = 0`).

## 3. Recommended Decision Points for Scientist Review Before Any `DV-00A.3` / `A5` Work

1. **G2 Adjudication:** In-distribution `A3_LOGISTIC` (`0.9287` raw; `0.9765` at `tau_exist = 0.95`) passes internal entity discrimination without boundary expansion errors, with all `110` raw FPs isolated to co-occurring `partial_span` fragments (trivially addressable by nested span admission/suppression or existence thresholding).
2. **Primary Blocker for Next Phase (`OOD Accessibility + Type Shift`):** Before adaptive candidate discovery (`A5`), experiments must target why native `A1` falls from `100%` in-distribution to **`30.0%` on `FRESH-EVAL-R5`** while exhaustive `1..=6` stays at `100%`, and why `GoldOracle` `jF1` (`0.4103`) lags behind `eF1` (`0.9744`) when contextual type markers shift.
3. **Timing Caveat:** `R4` remains `PROVISIONAL_PARTIAL_ISOLATION` until re-measured on an unloaded host if hard latency gates require clean-host certification.

## 4. Frozen Build & Receipt Provenance

- `rustc`: `1.96.0 (ac68faa20 2026-05-25)`
- Executable SHA-256: `f5a415654e5e9d8010eb860ab0984fc3591c02dbd536c2590a9c0e68b29b3e90`
- Source Tree SHA-256 (`26` files): `363b9cd06eb39c634b90de17e6dd1044634da203709c9076b5ceeb4283be5a69`
- Receipts: `SOURCE-FREEZE.json`, `R0-RECONCILIATION.json`, `R1-ADMISSION-RESIDUALS.json`, `R2-MINIMAL-RELATIONAL.json`, `R3-SEPARATE-CALIBRATION.json`, `R4-COMPUTATIONAL-RECONCILIATION.json`, `R5-FRESH-EVAL.json`, `raw/r4-bench-raw.json`
