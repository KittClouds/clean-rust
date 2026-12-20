# WM-01D Research Recommendation (`Phase IV Mathematical & Systems Priorities`)

> **Scope Boundary (Section 30):** Recommendations only. Zero Phase D learned training, zero OOF fitting, zero `DA-FRESH` access, and zero production activation have been executed in `WM-01C`.

1. **Make Zero-Copy `DD4` (`AQ0 + AQ2 + AQ7`) + Lossless `AT1`/`AT2` the Phase D Exact Substrate:**
   - Exact `AQ0+AQ2+AQ7` delivers `92.12%` of derived relationships, cuts `DA-SELECT` damage `24 -> 15` (`-37.5%`), hits `31.59 ms p50` on `W1_shortrun`, and keeps `0` extra steady-state heap allocations across all `24/24` workloads.
   - Any learned Phase D gating (`W/R/I` weights or residual correction parameters trained via grouped out-of-fold CV on `DA-REG`) should execute directly on `DemandScratchArena` / `BorrowedCandidate` rather than owned `OperationalDocument` (`53.88 ms` controller overhead eliminated).
2. **Learn Calibrated `G1` Write & `G2` Read Gates Rather Than More Deterministic Surface Heuristics:**
   - `48.9%` (`819/1,675`) of `DA-REG` errors lack any deterministic `DD4`/`C4_F1`/`C4_F2` anchor, and deterministic `C4_F1` appositive rules proved noisy (`D +11`).
   - Rather than expanding hand-crafted edge rules, Phase D should learn grouped-OOF reliability & regime gating over the observable `G1/G2/G4` vector (`c_w`, `best_tp`, `type_margin`, `pass1_ooo_fraction`, `repeat_fraction`, `PhysicalOccurrenceGroup` counts) — where our `RG-C0..C7` factorial already showed distinct causal levers (eliminating CRAFT FPs `2 -> 0`).
3. **Hardening Against `MISLEADING_CONFIDENCE` Deferred Corruption:**
   - While `SP7` blocks wrong anchors from corrupting confident predictions, deferred spans (`EntityTypeUnknown`) remain vulnerable under `20%–35%` confidence-spoofing corruption (`D_prop = 55`). Phase D should investigate learned multi-cue corroboration / cross-sentence consistency features on deferred targets.
4. **If True End-to-End Streaming Causality Is Required Beyond `sid <= k_P - 3`:**
   - Replace frozen `DVRVGEN2`'s `+2`-sentence `C4_SECTION` lookahead, `+1`-token `RF3` right-boundary lookahead, and doc-global `P5 < 48` cap in a future sensing generation (explicitly separated from Phase D if P6/sensing is touched).
5. **Keep `AM6` Parked Unless Associative Damage Drops Below `2x Exact`:**
   - Exact `DD4` fits in `< 330 KB` max peak arena and already beats `AM3_D128` on latency (`31.59 ms` vs `37.37 ms`) with `9.6x` lower damage (`15` vs `144`). Reopen `AM6` only if ultra-tight `< 16 KB` per-doc memory ceilings are required with learned interference suppression.
6. **Confirm Quiet-Host Economics (`<= 15%` CPU) Before Promoting Economic Qualification:**
   - Re-run `wm01c_c6_bench` on an idle host (`all 3 child processes <= 15%`) prior to any Phase E `DA-FRESH` / qualification review.
