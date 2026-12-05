# PROPOSED-STAGE-0B-READINESS · `fpi-00-adaptive-frontier-0a3t-v01`

> **POSTURE: `DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD`**  
> This document is strictly a non-executing architectural & scientific proposal conditioned on Owner review and separate explicit `OWNER:GO` authorization. No Stage `0B` code or training has been authorized or executed.

---

## 1. Empirical Justification From Stage `0A.3-T`

Stage `0A.3-T` cleanly separated two fundamental failure modes across the CPU baseline frontier (`DEV_CONFIRM`, `73,728` events + `G0_LEGACY`, `24,576` events):
1. **Rigid Non-Neural Addressing (`B2`, `B3`, `B5`, `B8`)** preserves immutable `Context 1` (`0.9994–1.0000`), separates `SWAP`/`MISMATCH` (`0.806–0.836`), and maintains **`0.8271` zero-drop OOD continuity on `G0_LEGACY`**, yet cannot cross-generalize unvisited relational symmetry prior to first observation (`pre_evidence = 0.0000` vs `Diag 0.8224`, leaving a `+13.6 pp` Bayes-filter-to-causal ceiling gap) and relies on hand-crafted transition matrices/Dirichlet pseudo-counts.
2. **Monolithic Dense Recurrence (`B7_GRU_W64`)** achieves strong schedule exploitation (`GLOBAL_RULE = 0.9224–0.9265`, `pre_evidence = 0.690–0.708`, well-calibrated `ECE = 0.010–0.013`), **yet suffers severe structural failure whenever address isolation, unaffected retention, or clock shift invariance is required:**
   - `-18.4 to -19.7 pp` drop from `GLOBAL_RULE` (`0.922–0.926`) to `CONTEXT_BOUND` (`0.730–0.739`)
   - `16.6–17.1%` forgetting/corruption on unaffected `Context 1` (`0.829–0.834` vs `B8 0.9994`)
   - `-10.7 pp` OOD collapse on `G0_LEGACY` (`0.7207` vs `0.8281`)
   - Weak `DELAYED8` single-delivery credit gain (`+0.074–0.075` vs `B8 +0.466`, `B6 +0.309–0.313`)

---

## 2. Proposed Architectural Hypothesis for Future Stage `0B` Review (`DESIGN_ONLY`)

Any future **Stage `0B` (Selective Modifiable / Addressable Plastic Interface over Frozen Computation)** proposal must directly target the exact double-dissociation exposed in Stage `0A.3-T` by testing:
1. **Explicit Addressable Plastic State (`M_k` keyed slots) + Learned Selective Gating:** Instead of an unstructured global recurrent vector `h_t` overwriting unchanged contexts (`Context 1` loss), plastic state updates must route strictly by public canonical key/context address (`observed_address` at `observe`, `source_key` at `on_feedback`) while using learned transition/coupling rules only to coordinate genuine global/context-linked phase changes.
2. **Pre-Registered Promotion Gates for Any Candidate Stage `0B` Mechanism (`DESIGN_ONLY`):**
   - Must **preserve** `B8_PublicBayesFilter`'s `Context 1` retention (`>= 0.98`, blocking monolithic GRU's `0.83` interference),
   - Must **exceed** `B8_PublicBayesFilter` (`0.8272`) by **`>= +2.0 pp` paired whole-cluster accuracy** AND improve clipped log-loss (`< 0.45`) on `DEV_CONFIRM`,
   - Must **improve `DELAYED8` source-time credit** above simple FIFO `B6` (`+0.31`) without memorizing `DEV_TRAIN` fixed offsets (`G0_LEGACY` OOD retention drop `< 2.0 pp`, rejecting `B7_GRU`-style `-10.7 pp` clock overfit).

---

## 3. Hard Boundary Statement

- `Stage 0A.3-T` ends cleanly at `HOLD`.
- **No neural binding architecture, CTM/CMM/Plastic CTM model, GPU job, LFM3 contact, or `QUAL`/`EVAL` slice access is authorized without a separate explicit Owner decision.**
