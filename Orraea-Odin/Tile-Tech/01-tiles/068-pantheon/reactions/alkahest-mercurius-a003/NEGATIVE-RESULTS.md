# MERCURIUS-a003 · First-Class Negative Results

1. **Storm Regime (`evals_per_mut = 4`):** `M02` (`77.7 us`) is **`3.68x` slower** than `C00` direct (`21.1 us`), and `C01` full rebuild (`268.0 us`) is **`12.7x` slower** than `C00`. When mutations dominate evaluations, incremental or full refactoring does NOT pay.
2. **Quiescent Regime (`evals_per_mut = 1,024`):** `M02` (`3.164 ms`) and `M03` (`3.175 ms`) trail immediate full crystallization `C01` (`1.775 ms`) by **`1.78x`**, because keeping a pending delta buffer adds evaluation overhead across 1,024 calls.
3. **Scope Boundary:** No cubic/higher-degree promotion; no donor modifications; no creature integration; `ai_only_self_audit`.
