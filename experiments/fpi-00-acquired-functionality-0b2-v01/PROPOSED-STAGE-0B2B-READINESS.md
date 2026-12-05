# Proposed Stage 0B.2B Readiness Assessment (`DESIGN_ONLY` — Execution NOT Authorized)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01`
- **Document Role:** `DESIGN_ONLY` Readiness & Pre-Specification Assessment for Stage `0B.2B` (`Controlled Transplantation & Compositional Acquisition`, `E2-OP`)
- **Authorization Status:** `execution_authorized: false`, `Qualification: HOLD`
- **Governing Preservation:** All Stage `0B.1` (`34` checkpoints) and completed Stage `0B.2A` frozen-transfer deliverables are preserved completely untouched. No `Stage 0B.2B` training, transplantation, or `E2-OP` code has been executed.

---

## 1. Scientific Readiness Basis Established by Stage 0B.2A

Stage `0B.2A` settled the Stage `0B.2B` prerequisite: does the Stage `0B.1` fast-weight plasticity rule generalize beyond its training regime *before* attempting to transplant acquired operations?

1. **Positive Mechanism Transfer Established (`A1`, `A2`, `A0`, `A4`):**
   - All `4` untouched `PlasticCTM_FastP_T4` checkpoints beat both matched fixed-operator controls (`CMM_Ctrl_T4` and `CMM_MatchedFixedP_T4`) on proper clipped log-loss across every axis with `12`-cluster `95%` CIs bounded below zero on `ALL` (`-0.035 to -0.068 nats`), `A1_GRAPH_STRUCT` (`-0.020 to -0.075 nats`), and `A2_EXPERIENCE_DIST` (`-0.039 to -0.116 nats`).
   - Crucially for `Stage 0B.2B`, **plastic updates dynamically outperform stale frozen `P_t` (`CI-02a` / `CI-02b`)**: on `A1` and `A2`, leaving an old `P_t` matrix frozen post-switch degrades performance below `CI-01 ZeroP` (`NEG-0B2A-03`). This directly previews why **blind `P` transplantation between mismatched episodes or incompatible context scaffolds can actively harm rather than help**, validating `STAGE-0B2B-ACQUIRED-OPERATION-DESIGN.md` and `CONTROLLED-TRANSPLANT-PROTOCOL.md`.
2. **Boundary Limits Identified (`NEG-0B2A-01..04`):**
   - Long-delay credit assignment (`DELAYED12` on `A3`) shows flat freeze slopes (`W64_s0: +0.0008 nats`), confirming no implicit eligibility trace exists across `12`-step lag gaps.
   - `CI-09b` reveals nonzero shared-trunk leakage (`0.0053–0.0130 KL` into `ctx1` from `ctx0` perturbation), meaning any `Stage 0B.2B` transplantation test MUST measure **aligned vs misaligned trunk-plus-`P` pairing** and **canonical vs non-canonical coordinate transplantation**, as pre-specified in `CONTROLLED-TRANSPLANT-PROTOCOL.md`.
   - `A1` NLL calibration (`PlasticCTM` losing `0.021–0.069 nats` to `B8_Bayes`) must be tracked as a primary guardrail on any transplanted `P` rule.

---

## 2. Proposed Entry Gates Before Any `OWNER:GO · Stage 0B.2B` Authorization

No `Stage 0B.2B` execution may begin without an explicit Scientist 1 review + Owner `OWNER:GO` authorization enforcing:

1. **Parent Checkpoint Purity:** Keep all `34` Stage `0B.1` checkpoints read-only if running frozen `E2-OP` transplantation probes first, or isolate any `E2-OP` fine-tuned children into a new separate checkpoint registry (`checkpoints_0b2b/`) with independent `SHA-256` custody ledger.
2. **Minimum Controlled Transplant Matrix (`CONTROLLED-TRANSPLANT-SPEC.json`):** Evaluate strictly matched `(P_source, trunk_target)` cells:
   - `Self-Reattach` (canonical identity),
   - `Matched-Rule Donor` (different entity/episode lexical surface, same latent operator `f*`),
   - `Inverted / Shuffled-Rule Donor` (wrong operator negative control — expected to degrade cleanly vs `ZeroP` given `NEG-0B2A-03`),
   - `Orthogonally-Rotated P Donor` (`U P V^T` coordinate mismatch check vs `P` canonical alignment),
   - `Matched-Control Donor` (`CMM_MatchedFixedP` / `ZeroP` controls).
3. **Explicit Negative-Control Acceptance Criterion:** A claimed "acquired reusable operation" in `Stage 0B.2B` is invalid unless **Matched-Rule Donor** outperforms both `ZeroP` AND `Inverted-Rule Donor` *without* relying on same-episode slow `h/M` warmup hints.
4. **CPU & Scope Discipline:** Pre-register deterministic preflight + CPU cap (`<= 2,400 CPU-s`, single-shot orchestration) before any run. No protected `QUAL`/`EVAL`/`128-JEV` contact.

---

## 3. Proposed Disposition (`Stage 0B.2A -> Stage 0B.2B`)

- **Stage 0B.2A Outcome:** Recommended **`PASS_STAGE_0B2A_PROPOSED_POSITIVE_FROZEN_TRANSFER_WITH_EXPLICIT_CALIBRATION_AND_DELAY_LIMITS`** (qualification remains `HOLD`).
- **Stage 0B.2B Posture:** **`DESIGN_ONLY` / Ready for Scientist 1 Scientific Review**. Awaiting explicit Owner decision on whether to authorize a bounded `Stage 0B.2B` `E2-OP` transplantation expedition.
