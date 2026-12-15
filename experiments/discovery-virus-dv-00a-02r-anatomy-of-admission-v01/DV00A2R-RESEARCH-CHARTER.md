# Discovery Virus II-B · Anatomy of Admission Charter (`DV-00A.2R`)

**Campaign:** `discovery-virus-dv-00a-02r-anatomy-of-admission-v01`  
**Disposition:** `RECONCILE_CONTEXTUAL_EVIDENCE__PRESERVE_V01__INVESTIGATE_ADMISSION_RESIDUALS`  
**Authorized by:** `OWNER:GO · DISCOVERY VIRUS II-B` (2026-12-05)  
**Parent Baseline:** `discovery-virus-dv-00a-02-contextual-field-v01` (`research:run:discovery-virus-dv-00a-02-contextual-field:dv-00a-02-contextual-field-v01:a001`, preserved unmodified on disk)  
**Authority:** Developmental research & verification reconciliation only — zero production changes, zero pretrained dependencies, no `A5`/`A6` escalation or generational promotion.

---

## Scope & Work Packages (`R0`–`R5`)

- **`R0` Evidence Reconciliation:** Reconcile `1,016/1,040` (`7.93`) vs `1,040/1,040` (`8.12`) across V01 markdown summaries and JSON receipts; reconstruct exact TP/FP/FN, novel-surface denominators, conditional typing, and 5,000-resample bootstrap CIs; issue append-only corrections preserving V01 untouched.
- **`R1` Admission Residual Atlas:** Classify every `A3_LOGISTIC`, `A3_PERCEPTRON`, `A2_GLOBAL_COSINE`, and `A4` (`GLOBAL`, `CONTEXTUAL`, `BACKOFF`, `BOUNDED`) FP and FN at occurrence level (`partial_span`, `left_exp`, `right_exp`, `disjoint`, `nonentity`, `cond_type`, `reject`), establishing whether boundary FPs co-occur alongside admitted gold mentions or displace them.
- **`R2` Minimal Relational Representation:** Decompose `C2` (`C2_TOKEN_PAIRS`, `C2_PATTERN_ID`, `C2_NEGATION`), prove strict label independence of `C0..C4`, execute controlled unseen-template / unseen-anchor / class-flip counterfactuals (`UC1–UC3`), and extend the collision atlas to all `23,591` native candidate proposals.
- **`R3` Separate Calibration Responsibilities:** Preserve V01's failed pooled-margin abstention curve and evaluate separate `Split::Calibration`-fitted Entity-Existence (`1 - P(NONENTITY)`) vs Conditional-Type (`P(type | entity)`) calibration without tuning thresholds on `Eval`.
- **`R4` Computational Reconciliation:** Reconcile full-path `A0`-preserving recognition (`A3_LOGISTIC_COMBINED_R05` retaining all `1,364` R05 hits + `reconcile_spans`), benchmark minimal `C2` vs `FULL_ALL` (`3×5×30` + continuous `GetSystemTimes` CPU), and measure one identical document under `familiar`, `acquisition_only`, and `empty` vocabulary conditions.
- **`R5` Supervision Audit & Independent Fresh Evaluation Panel:** Reconcile all grounded + derived negative + Qual/Cal supervision, construct an untouched 480-doc fresh synthetic panel (`FRESH-EVAL-R5`, `seed = 777`, zero dev overlaps, unfamiliar grammatical constructions), and evaluate frozen `S32` models without retraining.
