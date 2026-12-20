# Discovery Virus II · Contextual Field Research Charter (`DV-00A.2`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Authorized by:** `OWNER:GO · DISCOVERY VIRUS II` (`DV-00A.2 · The Contextual Field`, 2026-12-05)  
**Parent baseline:** DV-00A V02 (`research:run:discovery-virus-dv-00a:dv-00a-v02-closeout:a001`, preserved unmodified)  
**Authority status:** Proposed exploratory research only — no canonical entity promotion, no production integration (`Alex`, `Phoenix`, `GENESIS`, `Firefly`, `FPI`, `Kestrel`, `Foundry` untouched), no pretrained weights/embeddings/external inference, no protected evaluation contact.

---

## 1. Mission & Scientific Question

DV-00A V02 established that native single-threaded Rust `A1_COMBINED` (`A0` lexical pass + shared tokenization + CSR variable-slot matching + span reconciliation) completes on `shortrun.md` (`159,398 B`, `P64`) in `5.52 ms` p50 / `6.54 ms` p95 (`4.32 / 5.11 ms` slot-only) under provisional partial isolation, and hits `100%` accessibility (`186/186`) on `F01–F12` engineering fixtures.

`DV-00A.2` investigates what minimal **corpus-native contextual signal** around variable-slot and lexical candidates actually enables **entity vs. non-entity discrimination, conditional typing, calibration/abstention, and unfamiliar-surface generalization** without transformers, pretrained parameters, or oracle domain labels — and what that discrimination costs in CPU latency, allocations, memory, and training/first-contact overhead.

## 2. Experimental Scope (Stages A–C & Terminal Boundary)

1. **Stage A (Population & Accessibility Instrument):**
   - Construct the `3,840`-doc independently scored synthetic population (`12` families × `80` counterfactual roots × `4` variants) across deterministic generator seeds (`101` primary, `202`/`303` multi-seed check), partitioned strictly `40` acquisition / `10` pattern qualification / `10` calibration / `20` locked developmental evaluation roots per family (`1,920 / 480 / 480 / 960` docs).
   - Separate familiar vs. unfamiliar surface and context conditions into explicit `2×2` evaluation cohorts (`FS_FC`, `FS_UC`, `US_FC`, `US_UC`).
   - Enforce nested grounded seed budgets `S8 ⊂ S32 ⊂ S128` per class (`PERSON`, `ORG`, `PLACE`, `NAMED_ARTIFACT`, `NONENTITY`), plus explicit qualification and calibration supervision ledgers and zero eval-vocabulary/IDF leakage checks.
   - Separate native `A1` candidate accessibility from exhaustive `1..=6` token enumeration and gold-span oracle classification (`oracle` spans are never counted as native extraction).

2. **Stage B (Contextual Representation Anatomy):**
   - Extract deterministic sparse features over the shared `TokenSpan` stream across `C0` (surface/shape/boundary, separating `C0_SURFACE` from `C0_SHAPE`), `C1` (directional `L1..L3` / `R1..R3` lexical windows), `C2` (bounded relational frames), `C3` (masked sentence environment), and `C4` (masked section environment).
   - Quantify standalone, cumulative, and leave-one-lane-out marginal utility, empirical feature-equivalent label collisions (`CONTEXTUAL-COLLISION-ATLAS.md`), materialized-arena vs. reusable-scratch vs. streamed accumulation economics, and V02 vs. curly-quote sentence-boundary geometry (`CONTEXT-GEOMETRY-ATLAS.md`).

3. **Stage C (Matched Discrimination Mechanisms & Evaluation):**
   - Implement over identical candidate populations and permissible `C0..C4` features:
     - **`A2`:** Direct class-conditioned contextual prototype discrimination (global & clustered/context-conditioned).
     - **`A3`:** Feature-matched averaged multiclass perceptron (`A3_PERCEPTRON`) + bounded L2-regularized multinomial logistic comparator (`A3_LOGISTIC`).
     - **`A4`:** Corpus-native pattern & feature log-odds reliability (`A4_GLOBAL`, `A4_CONTEXTUAL`, `A4_BACKOFF`, `A4_BOUNDED` group-damped combination).
   - Explicitly test algebraic equivalence vs. non-linear divergence across `A2`, `A3`, and `A4` linear reductions.
   - Evaluate exact-span P/R/F1, joint typed F1, conditional typing accuracy, novel-surface and singleton recall, `NONENTITY` false admissions, calibration/abstention risk-coverage (`100%/90%/75%/50%/25%` + `CAL`-frozen thresholds), paired `5,000`-resample root bootstrap CIs, and G2 proposed developmental targets (`+0.05` exact-span F1 vs. `A1`, novel recall `>= 0.60`, precision `>= 0.80`, full-path latency vs. `50 ms` design target on `159,398 B` synthetic scale panels and performance-only `shortrun.md`).

4. **Terminal Boundary (Hard Stop):**
   - Stop strictly after `DV-00A.2`. Do **not** implement `A5` selective escalation, `A6` identity partitioning, generational pattern promotion, circular self-training propagation, or production edits.
