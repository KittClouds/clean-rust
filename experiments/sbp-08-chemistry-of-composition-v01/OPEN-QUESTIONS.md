# OPEN-QUESTIONS · FIREFLY X (`SBP-08`)

1. **Global Freshness Synchronization Under Unseen Invalidations:** When invalidation occurs off-lane between prepare/ACK and commit (`0B`, `A7`, `B2`), synchronous or quorum fence costs must be bounded explicitly if strict global staleness (`global_stale = 0`) is ever required in future Camp IV work.
2. **Borderline Short-Horizon Ambiguity Calibration:** In `C5` (`T=10`), borderline noisy-margin events (`wrong_uncond = 0.1094`) hurt short-horizon utility even with `0.00` protected corruption; sharper asymmetric margin deferral calibration on `DEV` could reduce short-horizon false positives.
3. **Independent Proof Audit of Nov 24, 2026 Spectral Paper:** `Stage E` verified finite `R`/`F2` matrix/tensor constructions directly, leaving asymptotic multi-copy spectral theorem proofs un-audited as documented.
4. **Beyond Camp III:** Cyclic adaptive routing and multi-agent learned shared substrates (`XI` / `XII`) remain explicitly outside `SBP-08` scope.
