# FPI-00 · Proposed Next Expedition (`DESIGN_ONLY` — `HOLD`)

- **Document Role:** `design_commission` (`execution_authorized: false`, `Qualification: HOLD`)
- **Predecessor Run:** `FPI-00-0B2BI-PILOT-V01` (`disposition: INSUFFICIENT_ACQUISITION_EVIDENCE`)
- **Prepared by:** Antigravity for Scientist 1 & Owner review
- **Status:** `design_pending_review` — **NO training, tuning, `DEV_CONFIRM`, or transplantation is authorized.**

---

## 1. Scientific Rationale & Why Stage 0B.2B-I-P Stopped Here

Stage `0B.2B-I-P` cleanly demonstrated that the existing `W64` `P1_PlasticCTM_FastP_T4_W64` architecture, inheritance law (`eta_0=0.35`, `lambda_P=0.02`, normalized delta update in `16x16` `P`), and `8`-epoch (`240`-step) training protocol **do not acquire** out-of-distribution `GF(3)^4 -> GF(3)` ternary affine operations (`TUNE` accuracy `0.317–0.323` vs uniform `0.331`; rank-5 accuracy `0.307–0.315` vs exact `1.000`).

Crucially, the pilot isolated three specific empirical bottlenecks inside `FPI-00-0B2BI-PILOT-V01`:
1. **Spectral Rank-1 Dominance in `P`:** Even after `32` support updates where `rank_Z = 16`, `82.0–94.9%` of `P`'s spectrum collapses into a single leading singular mode (`eff_rank_2 = 1.24–1.69`), while `cos_align` decays to `<= 0.058`. A `5`-parameter `GF(3)^4` rule requires preserving ~`5` orthogonal constraint dimensions rather than overriding a single principal axis.
2. **Train-Rule Overfitting Before Meta-Acquisition:** In `8` epochs (`240` optimizer steps over `135` training rules), `P1` drops training loss (`1.101 -> 1.078`) using larger updates (`delta_p_norm: 0.528 -> 0.649`), yet monotonically harms `DEV_TUNE` NLL (`1.1056 -> 1.1402`).
3. **Bilinear Continuous Feature vs Modular Residue Gap:** Under `64`-dim continuous recurrence (`4` ticks/step, no intermediate `GF(3)` curriculum or auxiliary structure loss), gradient descent finds split-level memorization before discovering multi-dimensional modular linear elimination.

---

## 2. Proposed `DESIGN_ONLY` Follow-Up: Stage `0B.2B-II` — Meta-Acquisition Expressivity & Multi-Axis `P` Seeding Study

Should Scientist 1 and the Owner wish to diagnose whether failure is **optimization-horizon limited** vs **architectural/bilinear-expressivity limited** without touching `DEV_CONFIRM_0B2B`:

### Track A — Optimization & Curriculum Diagnostic (Unchanged `P1` Architecture, `TRAIN/TUNE` Only)
- Test whether `P1_PlasticCTM_FastP_T4_W64` acquires rank-5 generalization when:
  1. **Curriculum / Step-Budget Sweep:** First train on reduced `GF(3)^2 -> GF(3)` (`27` rules, `~500–1,000` optimizer steps with cosine schedule & weight decay) or full `DEV_TRAIN_0B2B` at matched higher optimizer step counts (`e.g., 1,000–2,000` steps with rule-level episodic minibatch diversification & dropout/weight-decay), monitoring `TUNE` rank-5 NLL curve and `eff_rank_2(P)`.
  2. **Null Hypothesis for Track A:** If `eff_rank_2` still collapses `< 2.0` and `TUNE` rank-5 remains at `~1.10` NLL across longer step budgets, optimization horizon is ruled out as the primary bottleneck.

### Track B — Architectural Expressivity Ablation (`DESIGN_ONLY` Concept)
- Compare orthogonal/QR-normalized key projections (`proj_z` spectral decorrelation or multi-head small `P_h` subspaces) vs single `16x16` matrix `P` under strict matched state-byte parity (`512` floats `P`), specifically measuring whether preventing rank-1 dominance enables `eff_rank_2 >= 4.0` during support rollouts.

### Strict Continuity Guardrails
- `DEV_CONFIRM_0B2B` (`54` sealed rules) remains **strictly sealed and unmaterialized** until a `TRAIN/TUNE` developmental design achieves BOTH `passes_acq_screen = true` and `passes_p_causal_screen = true` on `DEV_TUNE_0B2B`.
- Preserve all `0B.1`, `0B.2A`, `0B.2B-I`, and `0B.2B-I-P` code, receipts, and checkpoints immutable.
