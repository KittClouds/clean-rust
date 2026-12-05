# Stage 0B.2 Acquired Computational Functionality — Scientist & Owner Design Handoff

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01`
- **Science Lead:** Scientist 1 (`note_9ee822f456614344`)
- **Operator:** Antigravity
- **Authorization Posture:** **`DESIGN_ONLY`** (`execution_authorized: false`)
- **Qualification:** **`HOLD`**

> [!IMPORTANT]
> This commission delivers the complete reconciled Stage `0B.1 -> 0B.2` design, transplant, information-boundary, metric, and feasibility specification package **without executing any training, frozen transfer run, checkpoint modification, `QUAL`/`EVAL` contact, parent mutation, or sibling integration**.

---

## 1. Stage 0B.1 Reconciliation Summary (Non-Retrospective)

All eight reconciliation points requested by Scientist 1 (`note_9ee822f456614344`) are documented cleanly in [STAGE-0B1-RECONCILIATION.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/STAGE-0B1-RECONCILIATION.md) while preserving all Stage `0B.1` artifacts and `34` frozen checkpoints byte-identical:
1. **`CMM_MatchedFixedP_T4` exact parameter census:** Reconciles the `442`-element typo in `MATCHED-ARCHITECTURE-ATLAS.md`: checkpoint state dicts verify `CMM_MatchedFixedP_T4` has **`43,899` (`W64`) / `16,667` (`W32`) fixed trainable params** (`+512 fixed_P`) + `96 M` = **`43,995` (`W64`) / `16,763` (`W32`) total** (`70` fewer than `PlasticCTM`'s `44,065` / `16,833` due to omitting `w_e` `64` + `w_g` `6`), and notes `W32_s0` `CMM_MatchedFixedP` gained `+0.722 pp` over `CMM_Ctrl`.
2. **Gate `04` retry chronology & pre-`Gate03` pause:** Clarifies that the `681.52 MiB` pre-`Gate03` RAM guard halted **idle pre-spawn** (`0.0 s` wasted CPU); and documents Gate `04` as a **locked-checkpoint retry (`+305.0 s` conservatively billed for aborted telemetry `KeyError` attempt #1 before any file write or score exposure, followed by `653.875 s` clean retry #2)**, totaling `8,670.845 / 10,800.0 CPU-s`.
3. **Actual per-arm lifecycle CPU/wall table:** Reports complete per-arm `TRAIN + CONFIRM` costs (`PlasticCTM_W64`: `1,117.52 s` across `s0+s1` = `~2.14x` `CMM_Ctrl`'s `523.42 s`, explicitly making no cost-superiority claim).
4. **Effective-rank definition:** Exact formula `exp(-sum p_i log p_i)` over **linear** singular values `p_i = sigma_i / sum sigma_j`, adding squared-energy `eff_rank_2` and per-block energy fractions in Stage `0B.2` and distinguishing rank concentration from functional abstraction.
5. **Reconciled `CI-06`, `CI-07`, `CI-09`, `CI-10`:** Restores `CI-06` naming cleanly to `CMM_MatchedFixedP` (separating `ANAT-01`), records `CI-07`'s null single-item source-key result (`0.73030 vs 0.73333`) and `M/h/P` confound, distinguishes Stage `0B.1` global `ZeroP` (`CI-09`) from targeted `ctx0`-only perturbation (`CI-09b`), and qualifies `CI-10` (`s0` only, missing `12`-cluster CIs and history-depth matching, while `B8` reached `0.95226`).

---

## 2. Complete Stage `0B.2` Design Package Inventory (`10` Files)

| File | Purpose |
|---|---|
| [STAGE-0B1-RECONCILIATION.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/STAGE-0B1-RECONCILIATION.md) | Non-retrospective reconciliation of Stage `0B.1` census, retry chronology, per-arm costs, effective rank, and `CI-06..10` limits. |
| [STAGE-0B2A-FROZEN-TRANSFER-PROTOCOL.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/STAGE-0B2A-FROZEN-TRANSFER-PROTOCOL.md) | Zero-retraining transfer on `E2-T` using untouched `34` Stage `0B.1` checkpoints (`A0` lexical invariance vs `A1` unseen graphs, `A2` experience horizon/density, `A3` schedule, `A4` correspondence). |
| [STAGE-0B2B-ACQUIRED-OPERATION-DESIGN.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/STAGE-0B2B-ACQUIRED-OPERATION-DESIGN.md) | Controlled rule-learning instrument (`E2-OP`) with disjoint support/query identities, anti-episodic-lookup guarantee (`<=0.35`), 3 rule generalization strata, and explicit separation of zero-retraining vs offline-trained meta-rule experiments. |
| [CONTROLLED-TRANSPLANT-SPEC.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/CONTROLLED-TRANSPLANT-SPEC.json) | Machine specification of `T0..T5` donor/recipient `P` & `M` transplants, Haar-spectrum sham parity (`<=1e-6`), and `C0..C3` factorial content/trace resets. |
| [CONTROLLED-TRANSPLANT-PROTOCOL.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/CONTROLLED-TRANSPLANT-PROTOCOL.md) | Protocol requiring same-checkpoint gauge lock, disjoint identities, frozen `P` during query scoring, zero compatibility leaks, and explicit donor cost accounting. |
| [INFORMATION-BOUNDARY-AND-METRICS-SPEC.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/INFORMATION-BOUNDARY-AND-METRICS-SPEC.json) | Machine contract for `ID_UNIQUE_SUPPORT` vs `ID_AMBIGUOUS_TWINS`, dual `eff_rank_1`/`eff_rank_2`, targeted `ctx0` perturbation, per-seed + `12`-cluster bootstrap CIs. |
| [INFORMATION-BOUNDARY-AND-METRICS.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/INFORMATION-BOUNDARY-AND-METRICS.md) | Detailed statistical protocol distinguishing Bayes optimum under declared $\Omega_{\text{decl}}$ from universal information limits. |
| [RESOURCE-FEASIBILITY-AND-DEFERRED-SCOPE.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/RESOURCE-FEASIBILITY-AND-DEFERRED-SCOPE.md) | Explicit deferral of eligibility traces, rank compression, and update-law redesigns; projected CPU-only budgets (`~2,400 s` cap `0B.2A`; `~6,500 s` `W64` `0B.2B-Meta`). |
| [STAGE-0B2-DESIGN-AUTHORIZATION-BOUNDARY.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/STAGE-0B2-DESIGN-AUTHORIZATION-BOUNDARY.json) | Hard `DESIGN_ONLY` / `Qualification: HOLD` machine guard (`execution_authorized: false`). |
| [SCIENTIST-0B2-DESIGN-HANDOFF.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/SCIENTIST-0B2-DESIGN-HANDOFF.md) | This summary handoff awaiting Scientist 1 review and explicit Owner authorization decision. |

---

## 3. Recommended Owner Sequence (Pending Review)

1. Approve **Stage `0B.2A`** (`DESIGN_ONLY` -> bounded `CPU-only`, `<= 2,400 CPU-s`, **strictly zero retraining** of existing Stage `0B.1` checkpoints) first to measure frozen learning-mechanism transfer across unseen `E2-T` transition topologies & experience distributions (`A0..A4` + `CI-09b`).
2. Independently authorize or refine **Stage `0B.2B-Meta`** (`<= 6,500 CPU-s` `W64` / `10,800 CPU-s` `W64+W32`) as a separate new-ABI rule-acquisition & `P`-transplant diagnostic campaign.
