# FPI-00 Stage 0B.2B-I-CM — Scientist Handoff (`FPI-00-0B2BI-COMPOSITIONAL-V01`)

- **Disposition:** **`Decision B` + `Decision C` + `Decision D` (on `Branch K`) & `Decision F` (on `Branch R`)** | **`Qualification: HOLD`**
- **Authorization executed:** `BOUNDED_COMPOSITIONAL_ACQUISITION_TRAIN_TUNE_ONLY` (`16 fits × 300 updates`, `54` `DEV_CONFIRM` rules unmaterialized, zero native mutation/transplantation)
- **Resource compliance:** **`1,065.9064 / 2,800.0 CPU-s`** (`1,734.0936 s` unused; includes `65.0 CPU-s` billed honestly for `task-3824` & `task-3847`), `max_inc_rss = 155.32 MiB`, `transient_min_avail_ram = 739.55 MiB` (recovered `3,087–5,387 MiB`).

## 1. Central Scientific Answer

1. **`Branch K` Breakthrough With Explicit Structure + Aux Supervision (`K_M11`, `Decision B + C`):** Combining `C_omega(s_end)` + exact `conv3` compositional query execution with `0.20` offline auxiliary coefficient supervision achieves **unseen `DEV_TUNE_K` acquisition** in BOTH seeds (`0.63426` acc / `0.72854` CLL in `s20261204`, `0.55151` / `0.81193` in `s20261205`, `joint_omega_exact = 44.44% / 33.33%`, passing ALL advancement screens). Acquired fast-weight matrix **`P` is causally essential:** `CI-B` post-support `ZeroP` collapses `K_M11` back to uniform chance (`0.3594 / 0.3403`, **`+0.3697 / +0.2868` nats `P` contribution**, `joint_drop = 0.4444 / 0.3333`).
2. **Factorial Dissection (`M00, M01, M10, M11` on `K`):**
   - `K_M00` fails completely (`0.3160 / 0.3160`).
   - `K_M01` (`Decision D`): `C_omega` learns `96.3–100.0%` intercept `b` (`mean = 0.515 / 0.496`), yet native `out_head` only hits `0.3947 / 0.3941` (`< 0.45` screen), showing an execution-readout bottleneck.
   - `K_M10` (structure without aux): `0.4149 / 0.3252` (`< 0.45` screen), hitting the symmetric uniform saddle under `conv3`. Interaction CLIs confirm genuine super-additive structure×supervision synergy (`CLL interaction = -0.2998 [-0.487, -0.120]` & `-0.2501 [-0.417, -0.098]`).
   - **Oracle Separation (`Gate 10`):** `O0` oracle (`1.0000`) vs `O1` (`0.6343 / 0.5515`) vs `O2` hard (`0.6325 / 0.5515`) proves zero `conv3` execution loss; all residual error sits upstream in coefficient identification under support-order randomization (`perm TV = 0.0759 / 0.0715`).
3. **Complete Arbitrary-Basis Barrier (`Branch R` & `K -> R`, `Decision C + F`):** Even `K_M11` fails cross-regime arbitrary rank-`5` support (`TUNE_R = 0.3328 / 0.3374`), and ALL `8` models trained directly on `Branch R` stay at uniform chance (`0.3247–0.3403`). Arbitrary basis elimination remains unsolved (`PROPOSED-NEXT-EXPEDITION.md`).
4. **Gate 00 Reconciliations & Gate 12 Negative Controls:** Reconciled `B3` `0.534722` vs `0.539815`, `R3 B1` (`s_xy[:5]`), `char2d` `±3.456°` tanh warp, and exact `D0/D1` joint batch parity. On `Gate 12` twins, `pre_diff = 0.0`, `K_M11_s20261204` jumps `0.0 -> 1.0` upon revealing `e3`, while coupled `w0+w1 ≡ 0 mod 3` (`0.611 / 1.097` CLL) confirms factorized `C_omega` limitations.

## 2. All `22` Deliverable Files (`experiments/fpi-00-compositional-pilot-0b2bicm-v01/`)

1. `COMPOSITIONAL-PILOT-EXECUTION-CONTRACT.md`
2. `STRUCTURED-PREDECESSOR-RECONCILIATION.md`
3. `MATCHED-FACTORIAL-ARCHITECTURE.md`
4. `PARAMETER-AND-STATE-CENSUS.json`
5. `COMPOSITIONAL-POPULATION-LOCK.json`
6. `MODULAR-PROBABILITY-PARITY-RECEIPTS.json`
7. `GRADIENT-AND-INFORMATION-INTEGRITY.json`
8. `FACTORIAL-TRAINING-TRAJECTORIES.jsonl`
9. `MILESTONE-CHECKPOINT-INTEGRITY.json`
10. `CANONICAL-ARBITRARY-GENERALIZATION-ATLAS.md`
11. `COEFFICIENT-RECOVERY-AND-EXECUTION-ATLAS.md`
12. `ORACLE-VERSUS-ACQUIRED-EXECUTION-REPORT.md`
13. `FACTORIAL-MECHANISM-CONTRASTS.md`
14. `ACQUIRED-P-CAUSAL-ATLAS.md`
15. `PARTIAL-IDENTIFICATION-NEGATIVE-CONTROLS.md`
16. `COMPOSITIONAL-TRANSFORMATION-ANATOMY.md`
17. `COMPOSITIONAL-PILOT-MATCHED-RESULTS.json`
18. `RESOURCE-LEDGER.jsonl`
19. `NEGATIVE-DATA-LEDGER.md`
20. `COMPOSITIONAL-PILOT-DISPOSITION.json`
21. `PROPOSED-NEXT-EXPEDITION.md` (`DESIGN_ONLY`, `HOLD`)
22. `SCIENTIST-HANDOFF.md`
