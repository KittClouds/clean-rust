# GENESIS-GEN · GEN-02 Phase 1 Append-Only Scientific Errata (`PF6`)

**Document ID:** `GEN-02-PHASE1-ERRATA-V01`  
**Status:** `APPEND_ONLY_CORRIGENDUM`  
**Immutability Verification:** Preserves `GEN_02_SCIENTIST_PREDICTIONS_V01.json`, `GEN_02_SCIENTIST_PREDICTIONS_ADDENDUM_V02.json`, `GEN_02_PHASE1_CAUSAL_ABLATION_REPORT.md`, `gen02_phase1_grid_results_v01.json`, `gen02_phase1_causal_ablation_report_v01.json`, and `gen02_phase1_execution_receipt_v01.json` bit-for-bit untouched.

---

## E1 — `M06.1` `G3` Outcome Attribution Correction

- **Correction:** Within `OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META`, both `M06.1_hard_filter` and `M06.1_soft_floor_0p05` achieved **`G3` `Comp@B = 0.2000` (`+0.20`, `8/40` queries rescued)** alongside `G3` `stale_evidence_exclusion_rate = 0.2000`, while leaving the remaining `32/40` `G3` queries at `0.0000` without `M01`.
- **Reconciles:** Any prose summary phrasing implying `G3` remained `0.0000` under `M06.1`; verified directly against `gen02_phase1_grid_results_v01.json` and `GEN_02_PHASE1_CAUSAL_ABLATION_REPORT.md` line 58.

## E2 — `M06.2` `G3` vs. `G6` Stale-Exclusion Distinction

- **`G3` (`0.0000 -> 0.2000` stale exclusion & `Comp@B` at `f=0.10`):** Demoting self-labeled `Superseded`/`Deprecated` drafts removed stale foils from the packed budget on `8/40` `G3` queries.
- **`G6` (`stale_evidence_exclusion_rate = 0.0000` unchanged):** `M06.2` raised `G6_IMPLICIT` `nDCG@10` from `0.5000 -> 1.0000` (restoring rank-1 authoritative precedence), yet greedy `budget=24` packing still packed the lower-ranked stale drafts whenever total candidates `<= 24`; meanwhile on `G6_EXPLICIT`, `M06.2` intentionally stood down on `revision_*`/`as_of_*` queries (`1.0000` witness delivery, `0.0000` exclusion).

## E3 — Prediction Provenance & Authorship Reconciliation

- **Timestamped Scientist Inputs:** Scientist 1's architectural & `M01.1` (`H-QPS-SET-COVERAGE-01` / `note_b1bea6a906034b3e`) review requirements (`R1–R6`), Scientist 2's explicit pre-Phase-1 ratification & `0.00–0.70` `M01.1`/`M01.3` `G3` interval (`OWNER GO · GEN-02 Phase 1`), and Dual-Scientist Phase 1 Concurrence (`PF1–PF6`) originate from scientist prompts/reviews.
- **Engineer-Synthesized Artifacts:** `GEN_02_SCIENTIST_PREDICTIONS_V01.json` (`sha256=a9236a90...`) and `GEN_02_SCIENTIST_PREDICTIONS_ADDENDUM_V02.json` (`2026-11-28T05:46:00Z`, linked to `note_25caa8e8a6e64408` authored by `antigravity` at `2026-11-28T05:30:46Z`) were operationalized/synthesized by the Antigravity implementation agent before Phase 1 execution, not written verbatim sentence-by-sentence by Scientist 1 or Scientist 2.

## E4 — `C1_PHRASE_ZERO` Retrieval Equivalence vs. Computational Effect

- Setting `phrase_weight = 0.0` (`C1_PHRASE_ZERO`) left aggregate `GEN-00 v02` retrieval endpoints unchanged (`Comp@B=0.6731`, `nDCG@10=0.6981`, `Sens=0.8000`).
- This establishes **empirical masking on `GEN-00 v02`** (adjacent pairs already separate via `w_order=0.15` + `w_prox=0.35`), NOT that contiguous phrase scoring (`w_phrase=0.30`) is computationally inert across general contiguous-vs-split contrasts.

## E5 — Corrected Phase 1 Descendant Eligibility (`PF1` Audit Repair)

- Preserving `gen02_phase1_execution_receipt_v01.json` (`52/52` diagnostic execution passes) intact as historical evidence, the repaired fail-closed auditor (`gen02_phase1_corrected_eligibility_receipt_v02.json`) enforces all `GEN_01_COMPETENCE_PRESERVATION_CONTRACT.md` structural, semantic, `SemanticFoilTopKRate@budget`, invariance, and `<= 88.8 us` dense runtime floors: **`37/52` eligible, `15/52` disqualified** (correctly rejecting `C0_ORDER_ZERO`, `M05.1_max_seg_win6`, `M02.2_f0p10` `G4` foil spikes, and `M01.2`/`M03.1_da0p25`/`M02.1` `G5_LEN` `SemanticFoilTopKRate@budget` spikes above `0.8000`, while `A0_INCUMBENT`, `M01.3`, `M03.1_da0p50`, `M04.1`, `M04.2`, `M05.2`, `M06.1`, `M06.2` pass cleanly).
