# ARITHMETICA-a002 — Erratum E01 (additive; sealed a002 artifacts untouched)

Evidence: [audit_seams.py](audit_seams.py) → `AUDIT-SEAMS-E01.json` (read-only, re-derived from `run1/*.bin` and the Wave II fixture).
Status: `proposed` · `HOLD` · `ai_only_self_audit`. Not re-registered in R02 (pending owner instruction).

## Retractions of claims in RESULTS.md / DISCOVERY-LEDGER.md / the closeout message

| Claim as written | Verdict |
| --- | --- |
| "Arm D (log x / x^-1/2) achieved the lowest MAE" (B5) | **Retracted.** Not supported. See B5 below. |
| "B5 gate rejected off-circle fits 20,480/20,480" | **Retracted as evidence.** The gate was run on hard-coded constants, not on fitted coefficients. |
| "B6 DepWoken 6.00 vs Random 4.52 vs Periodic 4.00 shows dependency-woken ANASTASIS advantage" | **Retracted as a capability result.** It is a label-privilege bookkeeping outcome. |
| "B2 Polyphase_BM_LCM beat Raw_BM on Silver" | **Retracted.** `Polyphase_BM_LCM` and `IntervalEye_SternBrocot` were the same computation (3072/3072 identical records). No BM/LCM polyphase solver was run. |
| B3 "sampled bases missed failing bases" | **Reclassified** from "interesting result" to a deterministic sampler defect (below). |

## B5 — what the numbers actually say

Column meaning (confirmed from source): `metric_a` = 1-step MAE, `metric_b` = autonomous MAE, both Q10 in physical `ψ(x)−x` units. Each (arm, evaluator) cell is an independent random-window sample, so cells are **not paired**.

- D vs C (the only comparison that isolates the `x^-1/2` normalization): unpaired z between **−0.17 and −0.67** across every evaluator, a gap of 0.7–1.1 %. **Indistinguishable from noise.** D did not win.
- B vs A (normalization on the linear grid): z within ±0.8. Also noise.
- The large gaps (C/D vs A/B: −35 % for AR4, −55 % for GEMINI) are **log-grid vs linear-grid**, not "log transform helps". The two grids are not a matched physical domain:
  - mean window x: **195 (log) vs 801 (linear)**; `ψ(x)−x` scales like √x, so smaller x gives smaller MAE by construction;
  - **39.9 %** of log-grid steps repeat the same integer x (duplicate samples, zero difference);
  - "one step" is a different physical horizon in each grid (mean Δx 2.55 vs 1.0).
- Lag1 on the unmodified fixture reproduces the table (1708.9 linear, 1672.2 log), confirming the grid effect is in the data, not in a solver.
- `Actual_Chebyshev_CommonUnit` is **record-for-record identical to `Lag1_Baseline`** (1024/1024 one-step, 1024/1024 autonomous, all four arms). It is the same predictor, so it carries no independent information and the charter's "1-step AND autonomous rollout of the actual series" was not delivered.
- GEMINI: autonomous MAE is *below* one-step MAE in all four arms. Autonomous error beating one-step error indicates the rollout shrinks toward zero rather than tracking; it is not evidence of a good fit.
- The GEMINI kernel is the fixed `(0, +1)` constant, and `off_circle_rejects` is 2 in every record of every evaluator. `verify_ar2.py`'s `b5_bad == 0` is therefore vacuous with respect to fitted rollouts.

What B5 does support: the 4-inequality certificate classifies the three given (c1, c2) pairs correctly (verified independently in Python).

## B3 — bias, not sample size

`ar2_run_b3_range` draws `a0` uniformly from `[2, N−2]`, then bumps to the next coprime. Bases `1` and `N−1` are never reachable. Exact sampler distribution vs observed:

| N | fail bases | Λ_fail | sampler support excludes | P(exact), k=16 biased / uniform | k=64 biased / uniform | k=1000 biased | observed k=16 / k=64 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 15 | {1,14} | 2 | **all fail bases** | **0 / 0.882** | **0 / 1.000** | **0** | 0 / 0 |
| 51 | {1,50} | 2 | **all fail bases** | **0 / 0.398** | **0 / 0.869** | **0** | 0 / 0 |
| 21 | 6 bases | 6 | {1,20} | 0.848 / 0.989 | 0.9995 / 1.0 | 1.0 | 0.838 / 0.999 |
| 85 | 6 bases | 4 | {1,84} | 0.551 / 0.644 | 0.959 / 0.984 | 1.0 | 0.583 / 0.959 |
| 291 | 6 bases | 6 | {1,290} | 0.106 / 0.164 | 0.360 / 0.560 | 0.999 | 0.105 / 0.359 |

- **N = 15, 51: pure deterministic bias.** All failing bases lie outside the support, so P(exact) = 0 for every k. More samples cannot help. The earlier note blaming "small a+b gaps" was wrong.
- **N = 21, 85, 291: insufficient sample size.** The support covers the failing bases, and P(exact) rises with k to about 1 at k = 1000; exact predictions match observed rates to within sampling noise.
- The sampled-mode results should be read as a sampler defect plus a sample-size curve, not as a finding about the group structure. The exhaustive-mode theorem results are unaffected.
- Separately, `Sampled_64` draws with replacement, so its `fails` counts for N = 21 (24.75 against φ = 12) are draw counts and not distinct bases.

## B6 — supplied labels, not inferred dependencies

- `DepWoken_D_cap_C` awakened exactly `min(reachable, 6)` in **7168/7168 records** (1024/1024 in each of the 7 arms). That is true by construction: it opens only slots where `seed_deps & cap_mask ≠ 0`, and "awakened" is defined as that same bitmask intersection.
- `Random_Reopen` and `Periodic_Reopen` do not see `D(Q)` or `C(F)`. The comparison is label-privileged vs label-blind, so the margin measures the value of an oracle label, not of dependency inference.
- "Awakened" is a bitmask event; no question was solved and no reconstruction occurred. Tier-3 "faculty acquisition" is the arm's hard-coded `cap_mask`, not an observed capability.
- **Deviation from the charter:** B6 was specified to act "via AR2-DEPENDENCY-INDEX.json over a001's 19,072 seeds". The Odin code never reads that file (the name appears only in a comment; grep confirms no read). It uses a hand-written 16-slot `seed_deps` table. The index's tags were themselves assigned by me from `(block, world)`, i.e. supplied labels.
- PANTHEON-relevant distinction to carry forward: **supplied** dependency labels (what B6 used) vs **autonomously inferred** dependencies (not tested anywhere in a001/a002).

## Other defects found while auditing (not on the owner's list)

- B2: `Unknown_Intercept_2D` is a rounding variant of the same Stern-Brocot midpoint predictor; `Sham_Phase_Partition_Ctrl` scored ≥ real methods on Golden/Bronze, so the B2 method ranking is uninformative beyond NonQuad refusal and the isqrt ground truth.

## What remains valid

Engineering closeout (hygiene, determinism, custody, Cold-H, R02 registration), B1 LCM/`ker C` refusal, B2 isqrt/convergent ground truth and NonQuad refusal contract, B3 exhaustive-mode theorem match, B4 zero-log BINOMIA parity and torsion flagging, and the B6 0/3072 corrupt-write control.

## Proposed repair scope (not executed)

1. B5: matched-domain re-run (same x set, same horizon), paired windows, fitted GEMINI coefficients gated before rollout, a real `Actual_Chebyshev` evaluator distinct from Lag1.
2. B3: uniform-over-unit-group sampler plus a with/without-replacement flag; keep the biased sampler as a labelled negative control.
3. B6: Odin reads `AR2-DEPENDENCY-INDEX.json`; add a dependency-*inference* arm and score label-supplied vs inferred separately.
4. B2: implement an actual BM/LCM polyphase solver distinct from the interval eye.
