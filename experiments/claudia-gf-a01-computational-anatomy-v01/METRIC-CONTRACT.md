# METRIC-CONTRACT · `CLAUDIA-GF-A01`

1. **Zero Composite Scalarization:** No weighted aggregate score across capabilities, domains, extractions, or economics. Report separate vector coordinates and Pareto frontiers.
2. **Family-Clustered Inference:** Roots/renders within a world family are correlated; family-level aggregates and paired bootstrap confidence intervals (over families, not inflated render counts) are used for Expedition 02 comparisons.
3. **Strict Conditional vs Unconditional Denominator Discipline (`BANK-v4`/`BANK-v5` & `PZU`):**
   - Report unconditional `roots`, `mode_acc`, `act_vs_ask_acc` (`ACT`/`ASK` subsets), `act_argmax_in_opt`, `act_set_exact`, `v5_ask_argmax_in_opt`, `v5_ask_set_exact`, and `root_exact_grounding`.
   - Separate **true-mode conditioned** (`gold ACT` -> optimal action set; `gold ASK` -> optimal request set), **predicted-mode conditioned**, and **unconditional** metrics cleanly, reconciling `BANK-v5` `PZU` counts (`512` `DEV` partial roots with `unresolved_count == 0`: `284` `ACT`, `222` `ASK`, `6` `ABSTAIN` / non-`ACT/ASK` or exact distribution verified directly from cache!).
4. **Missing / Masked / Abstain Discipline (`NC-A04`):** Invalid, masked, empty, or missing predictions never receive valid class credit through `argmax(zeros)` default class 0.
5. **Tolerance Pre-Registration:** On CPU `float32` vs original CUDA `float32` replays (`Exp 00`), declare numerical logit tolerance (`<= 1e-4` typical float32 cross-device reduction drift; exact `0.0` decision/hash match expected except tie boundaries, any decision flip localized explicitly). On same-CPU `Exp 05` native extraction parity: `<= 1e-5` logit max diff and `100.0%` decision agreement.
