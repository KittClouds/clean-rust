# Development Report (`sbp-03-authority-of-change-v01`)

1. **Stage 0 Hygiene & Addendum Engineering:**
   - Implemented strict immutable `PublicObservation` vs `HiddenTruth` segregation (`__slots__`, negative `AttributeError` suite), reversed arm execution order parity (`accept_even`/`accept_all`), `UNKNOWN` sparse decoding (`safe_sparse_decode`), undefined conditional risk when coverage `== 0`, and atomic `TOCTOU` `Proposal` precondition commits (`0.049 s`).
   - Delivered `HISTORICAL-SCIENTIFIC-ADDENDUM.md` reconciling all 6 independent review items from `SBP-02`/`SBP-02R` (`note_e42eae2783dd405b`).
2. **Exploratory Iterations Recorded (`DEVELOPMENT-ITERATIONS.jsonl`):**
   - *Stage A fix:* Ensured `clean_id` `V06` checks `hist_anchor_id` active bit after reassignment (`0.9167 -> 1.0000`) and `V07_diagnostic` clears `val=None` cleanly on concurrent conflict (`0.9167 -> 1.0000`).
   - *Stage C unified comparator repair:* Removed leaky `sp["reg"] == 1` check in `C9` probe trigger (strictly observable `margin < 0.12` only) and upgraded `C5_unified_calibrated` from under-regularized linear weights (which collapsed to `0.0` coverage) to bilinear conjunction features (`0.2167 / 0.1833` coverage, `0.0058` Brier), yielding an unrigged falsification test for `H07`.
   - *Stage D byte clarity:* Corrected `S5 - S1` net metadata delta in report prose (`+252 B`).
3. **Runtime Compliance:** All 5 computational stages ran strictly serialized on CPU (`CUDA_VISIBLE_DEVICES="-1"`, `<= 2` threads, Windows `0x4000` priority, `< 11 s` total compute, `0` `__pycache__`).
