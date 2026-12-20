# Stage L1–L11 Instrument Preparation & Verification (`Pre-Admission`)

**Implementation:** [src/rendezvous_l_prep.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-linguistic-acquisition-v01/src/rendezvous_l_prep.rs)  
**Controls Receipt:** [NEGATIVE-CONTROL-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-linguistic-acquisition-v01/NEGATIVE-CONTROL-RECEIPT.json) · [INDEPENDENT-REPLAY-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-linguistic-acquisition-v01/INDEPENDENT-REPLAY-RECEIPT.json)

While natural-language training/evaluation (`L1–L11`) is **halted fail-closed by `ATLAS_ACQUISITION_ADMISSION_HOLD`**, all deterministic Rust instrumentation required for `DV-00A.3b-L` is implemented and math-verified (`41/41` unit tests pass, Clippy `0` warnings):

1. **Stage L1.2 Accessibility Taxonomy:** `AccessibilityResidual` 12-variant classifier distinguishing exact spans, coordinate/token mismatches, `>6` length limits, sentence barriers, anchor/endpoint losses, budget truncation, and representable-not-proposed misses.
2. **Stage L2.4 Factorial Kernel:** `FactorialAttribution::compute(f00, f01, f10, f11)` computing `delta_data`, `delta_mechanism`, interaction `I`, `F11 - F01`, and `F11 - F10` (unit-tested).
3. **Stage L3.2 Partial-Label Marginal Loss:** `partial_label_loss_and_grad(z_type, allowed_mask)` computing exact `-log sum_{y in Y_allowed} P(y|x)` over allowed class masks with finite-difference max error **`1.063e-10 < 1e-7`** and strict **`0.0` gradient** when unconstrained (`0x0F`).
4. **Stage L8.2 Sixth-Channel Ontology-Support Head (`u(x)`):** `ontology_support_loss_and_grad` verified via finite differences (`< 1e-7`) and strict `0.0` gradient masking when `support_available = false`.
5. **Stage L10.1 Memory Accounting:** `StateMemoryBreakdown` struct enforcing complete `11`-component functional accounting beyond weights alone.
6. **Negative Controls (`RV-NC01..NC30`):** **`24 / 24`** executable harness/math/adapter/firewall/lock controls **`PASS`**; **`6`** natural-corpus partition/budget/permutation controls (`RV-NC15, 16, 17, 19, 21, 25`) are explicitly recorded as **`BLOCKED_BY_LA01R_ADMISSION_HOLD`**.
