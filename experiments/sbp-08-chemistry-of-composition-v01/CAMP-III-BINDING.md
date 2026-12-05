# CAMP-III-BINDING · FIREFLY X (`SBP-08`)

## Lineage & Historical Baseline Binding

1. **Camp III Charter (`note_716cb2b363114534`):** Compositionality studies must separate *what distinctions are required* (`SBP-06`), *how those distinctions travel* (`SBP-07`), and *how independently characterized responsibilities compose* (`SBP-08`).
2. **FIREFLY VIII (`SBP-06`):** Exact behavioral quotient `Q(s)` verified on finite deterministic worlds; public observation ABI prevents oracle leakage; dual independent verification required.
3. **FIREFLY IX (`SBP-07`, `research:run:sbp-07:firefly9:20261202T0558Z`, `note_1034cc67d5dc4ed7`):**
   - Left two explicit open seams closed in `SBP-08 Stage 0`:
     - `0A`: Missing `2x2` factorial `{Direct Route, Typed Route} x {Full Payload, Sufficient Payload}` holding destination, topology, permissions, and decoder constant.
     - `0B`: Exact lifecycle audit of `T2 version+dedup (12B)`, `T5 bounded fence (16B)`, and `exact replay` under version exhaustion, nonreused generations, late duplicates, event retirement, reissue, rollback, and invalidation between validation/prepare and commit (separating *delivered correctness* from *global freshness*).
4. **FIREFLY V (`SBP-03`):** Preserved verified negative and boundary controls closed in `SBP-08 Stage 0C` and `Stage B/C`:
   - `art_d93df33ab0be9f07`: `C5_unified_calibrated` and `C8_indep_IVF_feasibility` achieve identical `harm = 0.0`, identical utility & coverage (`0.2167` symmetric / `0.1833` asymmetric), differing only in calibration (`Brier 0.0058` vs `0.0465` sym; `0.0060` vs `0.0392` asym) -> zero modular architectural superiority.
   - `art_499d0cd16f2f224e`: `V05_historical_anchor` raises `03_hist_valid_id_useful` accuracy `0.0 -> 1.0`, but causes `harm = 1.0` on `04_id_reassignment_invalidates_anchor`; `V06` reaches `1.0000` accuracy vs `V02` `0.5833` on `noisy_id`, but loses coverage (`0.8333` vs `0.9167`), making `H02` `passes_gate = False`.
   - `art_6fa1dc023f3221d7`: `IVF_1..IVF_5` feasibility vs validity dissociation (`blind_harm = 1.0` on `IVF_3/4`, `sparse_no_geom_acc = 0.0` on `IVF_2`).

## Scope Exclusions

- No adaptive routers or cyclic general shared-substrate memory (deferred beyond Camp III).
- No multi-task neural gradient training or large LLM claims.
- No promotion out of `Qualification: HOLD`.
