# INTERVENTION-CONTRACT · `CLAUDIA-GF-A01`

1. **Disentangled Hierarchy:** Accessibility (Exp 03.2) $\neq$ Causal participation (Exp 03.3) $\neq$ Functional separability (Exp 03.4) $\neq$ Native extraction (Exp 05) $\neq$ Independent-host portability (out of scope: `A02`).
2. **State Isolation:** Every comparison arm receives an independent deep copy / fresh state allocation and reset PRNG stream; shared-tensor aliasing is blocked by `NC-A01`.
3. **Mandatory Controls for Causal Interventions:** Every targeted activation/weight/seam substitution compares: (a) native unmodified pass, (b) instrumented sham pass, (c) semantically matched counterfactual swap, (d) random replacement, and (e) norm-matched perturbation, plus deterministic public reference where applicable.
4. **Dual Measurement:** Every intervention logs BOTH **target intended effect** ($\Delta_\text{target}$) and **protected unrelated output preservation** ($\Delta_\text{protected}$). Interventions that indiscriminately break all heads do not count as localized computational control.
5. **Local vs Cumulative Trajectory Separation (`FIREFLY IV`):** Single-step shadow interventions are never extrapolated to multi-step recurrence without running independent cumulative unrolled arms (`Exp 04.3`).
6. **Negative Results Preserved:** If native extraction or causal separation fails due to hidden coupling/metadata/normalization dependencies, document exact blockers rather than forcing parity with learned adapters.
