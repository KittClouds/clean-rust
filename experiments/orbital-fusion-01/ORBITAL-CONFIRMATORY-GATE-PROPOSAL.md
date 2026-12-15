# ORBITAL · Confirmatory Gate Proposal

**Status:** Proposal Only — **Not Executed** (`H1` untouched and sealed).  
**Owner Posture:** Handoff for independent evaluation if promoted; explicitly identifies why `H1` may not fit relational shift contracts.

---

## 1. Why H1 Must Be Checked Before Running

`H1` was constructed to qualify general span retrieval on real codebase prose, whereas Orbital's surviving computational organs split into **two distinct capability contracts**:
1. **Numerical Acquisition Speedup (`H1`-compatible contract):** Fast `q* -> unmodified TQ4 -> top-L exact/sidecar rerank` reproduces exact exhaustive weighted cosine $s_W$ (for ANY linear query warper $q^*$) in **`~315–365 µs`** on `N = 5,040` vs `4.16 ms` exhaustive, and TQ4 greedy projective reaches `0.9875–0.9917` Top-10 agreement in `1.87–2.00 ms`.
   - **Action on H1 (only if authorized later):** If `H1` already carries `.b4.phxq1` + `f32` query/span pairs, `H1` CAN directly confirm **numerical Top-10 oracle agreement & sub-ms latency** without label changes.
2. **Factual Relational Role Transfer (`H1` likely does NOT possess structured `(entity, role, template)` ground-truth pairs):**
   - If `H1` lacks explicit balanced source-to-target role annotations (`impl`, `sup`, `ref`, `hyp`, `corr`), **do NOT force-fit relational evaluation onto `H1`** and do **not** burn `H1` to test a task contract it wasn't built to measure. Instead, commission a dedicated fresh sealed split (`R-REL-CONFIRM-01`).

---

## 2. Proposed Pre-Registered Confirmatory Gates *(Zero Threshold Editing Permitted at Execution)*

| Gate ID | Target Organ & Population | Fixed Configuration | Pre-Registered Pass Threshold |
|---|---|---|---|
| **CG-01** | `WoodburyMetricW(r=64)` + `FP16 Sidecar` on unconsumed vector corpus (`N >= 5,000`) | Pre-specified `eta=0.05`, `r=64`, `L=40` exact FP32 rerank | `Recall@10_vs_exact_sW >= 0.990`, `p95_latency <= 650 µs` warm (`<= 1.0 ms` cold), `FP16 sidecar max_rel_err <= 1.5e-3` |
| **CG-02** | `tq4_anchored_static_m4_l20` (`LocalComplexStructure`) vs exhaustive 3-proj oracle | Unmodified `.b4.phxq1`, `M=4, L=20` | `Recall@10_vs_3proj >= 0.980`, `p95_latency <= 2.0 ms`, `>= 5x` speedup over exhaustive 3-projection F32 |
| **CG-03** | Non-oracle `ShiftRot + TwoBand(W)` (`relation_specific_dev` / `part_cond`) on fresh sealed relational benchmark (`R-REL-CONFIRM-01`, `>= 16` unseen entities x `>= 4` unseen templates, source kept in pool) | Zero tuning on confirmatory split; Gemma-family normalized producer (`>= 0.04` active participation) | `Hit@1_entity_role >= baseline + 0.30` (on Gemma DEV baseline `0.00 -> >= 0.35`), `stayed_root <= 0.40`, **`wrong_entity <= 0.25`** |
| **CG-04** | Abstention & Safety Boundary Check (`R-REL-CONFIRM-01` + `>= 25%` OOD distractors) | Paired participation + score/margin abstain gate | Zero undetected catastrophic regressions vs ordinary retrieval; all negative/null cases reported cleanly alongside positive pass rates |

---

## 3. Hard Non-Goals for Confirmatory Phase
- Do NOT re-test archived mechanisms ($J_0$, spherical log, GEVD $C_E$ suppression, Bargmann NLI, or cold F32 polygon).
- Do NOT report any exposed GF-I/II split (`train_dev`, `eval_entity`, `eval_final_reserved`) or Fusion I `fresh_holdout` (`F01..F08`) as confirmatory evidence.
- Keep `ORRÆA`, canonical geometry crates, and Transit / chart-bank research decoupled until the owner issues a separate commission.
