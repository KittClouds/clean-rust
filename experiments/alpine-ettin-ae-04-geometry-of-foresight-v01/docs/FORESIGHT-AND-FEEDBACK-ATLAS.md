# Foresight and feedback atlas (AE-04A, AE-04B)
Status: exact verification run. Proposed evidence. Qualification HOLD. Single AI agent, not independently reviewed.

Covers the commissioned FORESIGHT-AND-FEEDBACK-ATLAS, GREEDY-REGRET-REPORT, ZERO-VALUE-OF-ADAPTIVITY-ATLAS and PLANNING-POLICY-COMPARISON (consolidated here).

Sources: `manifests/ANALYTICAL-WITNESS-VERIFICATION.json` (47 checks, 0 mismatches), `manifests/PLANNING-POLICY-COMPARISON.json`, `manifests/ZERO-VALUE-AND-STOP-WITNESS.json`, `manifests/APPROXIMATE-PLANNING-REGRET.json`, `manifests/INDEPENDENT-VERIFICATION-RECEIPT.json`.

## 1. Two estimands, reported separately
- **Feedback gap** `Δ_feedback = J_fixed* − J_adaptive*` (here: accuracy, so `adaptive* − fixed*`).
- **Myopia gap** `Δ_myopia = J_greedy − J_adaptive*` (accuracy form: `adaptive* − greedy`).

A positive myopia gap does not establish a feedback gap, and the reverse. Both are reported below.

## 2. Mandatory witnesses (exact rational arithmetic; enumerator and DP agree)
| Witness | Result | Reading |
|---|---|---|
| A2 target-risk myopia (T, K fair; A noisy T at 0.75; B = K; C = T⊕K) | greedy 3/4; fixed {B,C} = 1; adaptive = 1 | Greedy risk reduction takes A, after which B and C have zero one-step value. Myopia gap 1/4. |
| A3 whole-hypothesis information myopia (H uniform on 8; A, B, C as in the commission) | I(H;A) = 1 bit > I(H;B) = h₂(3/8) = 0.954434 bits; greedy total 1.405639 bits; fixed {B,C} carries 1.75 bits | Entropy-greedy picks A first. Greedy MAP accuracy 3/8, but the best fixed design {B,C} and the optimal adaptive policy both reach 1/2. Myopia gap 1/8. |
| A4 feedback advantage (T = A if G=0 else B) | greedy 3/4; fixed 3/4; adaptive 1 | Feedback gap 1/4. Observe G, then the relevant variable. |
| A5 zero adaptive value (position code, worst-case count) | h* = ⌈log_q(n+1)⌉ reproduced; fewer queries cannot separate n+1 hypotheses | Worst-case count bound only. Not an expected-cost claim. |
| A6 joint confidence | 0.95¹² = 0.540360…; dependent-joint Fréchet range [2/5, 19/20] | Coordinate confidence is not whole-function confidence. Both bounds are attained by constructed joints. |

## 3. Zero adaptive value (G3)
Exact DP and exhaustive enumeration on the position-code fixtures give feedback gap exactly 0 in every case tested:

| n | q | h* | adaptive | fixed | policies enumerated |
|---|---|---|---|---|---|
| 5 | 2 | 3 | 1 | 1 | 244 |
| 5 | 3 | 2 | 1 | 1 | 13 |
| 8 | 2 | 4 | 1 | 1 | 238,145 |
| 11 | 3 | 3 | 1 | 1 | 4,684 |

Boundary: this holds for complete, noiseless observations of a hidden source index with the position code. It does not hold in general: the random atlas below has positive feedback gaps.

## 4. Stop-myopia witness (cost contract, A2 fixture)
Per-observation cost c; objective = expected risk + expected cost; optimal over stopping policies.

| c | J* (optimal) | J_greedy (one-step net-gain stopping) | cost myopia |
|---|---|---|---|
| 1/20 | 1/10 (B then C) | 3/10 (takes A, then stops) | 1/5 |
| 1/10 | 1/5 | 7/20 | 3/20 |
| 1/5 | 2/5 | 9/20 | 1/20 |
| 1/4 | 1/2 | 1/2 | 0 |

A one-step stopping rule stops before the valuable pair B, C because each has zero individual value. Verified by an independent cost evaluator in the verifier.

## 5. Random exact-world atlas
40 instances per territory, worlds of 4, 6 or 8 hypotheses, 4–5 actions (3 in the restricted territory), prior uniform. Dev block 5000; held-out block 6000 (same generators, so this is a replication, not an independent domain). Bootstrap 95 % CI by instance, 2000 replicates, seed 7. "pos" = instances with a positive gap.

**Feedback gap (budget 2 / budget 3, accuracy)**
| Territory | dev budget 2 pos, mean | held-out budget 2 pos, mean | dev budget 3 pos, mean | held-out budget 3 pos, mean |
|---|---|---|---|---|
| T1 noiseless identify | 3/40, 0.019 | 3/40, 0.016 | 14/40, 0.050 | 10/40, 0.035 |
| T2 noiseless query | 8/40, 0.032 | 12/40, 0.050 | 1/40, 0.003 | 0/40, 0 |
| T3 noisy identify | 9/40, 0.025 | 5/40, 0.013 | 14/40, 0.020 | 11/40, 0.013 |
| T4 noisy query | 15/40, 0.016 | 18/40, 0.016 | 13/40, 0.006 | 25/40, 0.009 |
| T5 restricted noisy query | 6/40, 0.006 | 10/40, 0.011 | 0/40, 0 | 0/40, 0 |

**Greedy target-risk myopia (budget 2 / budget 3, accuracy)**
| Territory | dev budget 2 | held-out budget 2 | dev budget 3 | held-out budget 3 |
|---|---|---|---|---|
| T1 | 10/40, 0.057 | 11/40, 0.057 | 10/40, 0.040 | 7/40, 0.026 |
| T2 | 13/40, 0.058 | 18/40, 0.086 | 5/40, 0.023 | 3/40, 0.009 |
| T3 | 7/40, 0.018 | 15/40, 0.040 | 10/40, 0.016 | 11/40, 0.017 |
| T4 | 15/40, 0.019 | 18/40, 0.019 | 15/40, 0.007 | 25/40, 0.014 |
| T5 | 6/40, 0.007 | 10/40, 0.013 | 0/40 | 0/40 |

**Entropy-greedy myopia (identification territories only, budget 2 / budget 3).** Positive in 0–2 of 40 instances per cell (mean ≤ 0.004). Whole-world information greedy is rarely far from optimal on these fixtures.

**Cost-sensitive stopping myopia (cheap c = 1/20 / expensive c = 1/8).** Cheap: T1 21/40 (mean 0.006), T2 15/40 (0.058), T3 38/40 (0.015), T4 14/40 (0.007), T5 9/40 (0.006). Expensive: T1 25/40 (0.156), T2 15/40 (0.032), T3 23/40 (0.024), T4 0/40, T5 0/40. Held-out replicates are of the same order.

Reading: adaptive feedback and greedy regret are both nonzero on random noisy, partial and restricted worlds. Neither is zero in general. Positive values appear in roughly 0 to 60 % of instances depending on cell, budget and gap type (for example, T4 at budget 3 on the held-out block is 25 of 40). The held-out block replicates the dev pattern in direction, though not always in size.

## 6. Receding-horizon approximations (G4)
Budget 3, same instances as the atlas (T1, T3, T4 only). R1 = depth-1 exact lookahead; R2 = depth-2 exact lookahead. Regret = exact optimum − planner value.

| Cell | R1 zero-regret, mean regret | R2 zero-regret, mean regret |
|---|---|---|
| dev T1 | 30/40, 0.040 | 35/40, 0.016 |
| dev T3 | 24/40, 0.020 | 36/40, 0.005 |
| dev T4 | 15/40, 0.029 | 30/40, 0.003 |
| held-out T1 | 33/40, 0.026 | 38/40, 0.006 |
| held-out T3 | 14/40, 0.026 | 35/40, 0.007 |
| held-out T4 | 8/40, 0.035 | 25/40, 0.005 |

No negative regret occurs, which is consistent with the DP optimum. Over 240 instances, R2 is worse than R1 in 1 and better in 99. **A first run had a defect** (the lookahead ignored the remaining budget and reported a non-monotone result: R2 worse in 94 of 240). It is kept as `manifests/superseded/APPROXIMATE-PLANNING-REGRET.r0-budget-unbounded-lookahead.json`. The corrected run supersedes it.

## 7. What this atlas establishes and does not
- Established on exact small worlds: both feedback and greedy regret are real and separable; greedy myopia can be strict even when the fixed design is optimal; one-step stopping can lose value; depth-2 receding horizon nearly recovers the optimum on these fixtures.
- Not established: scaling beyond 8 hypotheses; approximate planners from the literature (ECE2, DRD, BINOCULARS) which were **not implemented**; amortised planning; any claim beyond the generator family.
- Not executed: F6/F7 exact multi-step planners beyond the DP; F4, F5 as named literature comparators; net-of-computation accounting (the DP and lookahead costs were not charged as wall time or memory).
