# PULSE-PARETO-FRONTIER-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-06 · Date: 2026-12-06
Status: ai-only, exploratory. Not human-adjudicated.

The directive asks for a Pareto comparison where policies present meaningful trade-offs, without a composite score with arbitrary weights. This document gives the frontier on the two deterministic work proxies, then places the responsiveness and resource measures beside it. Nothing is combined into a single score.

## 1. Objectives

- **Merged keys** (rebuild cost): keys written through rebuilds. Lower is better.
- **Span moves** (buffer cost): buffer records present before each applied mutation, summed. This is a count, not measured physical movement. Lower is better.
- **Responsiveness** (latency): reported separately, as the gate in `PULSE-POLICY-SELECTION-V01.md`. It is not folded into the frontier.

## 2. Frontier over the screening matrix

Totals over W0–W5, averaged over screening seeds 1–3 (from `PULSE-POLICY-SCREENING-ATLAS-V01.md` section 3).

| Base | Policy | Merged keys (M) | Span moves (M) |
|---|---|---|---|
| 50,000 | P0 | 1.99 | 3,205.8 |
| 50,000 | P1 | 7.34 | 1,455.4 |
| 50,000 | P2 | 1.17 | 4,623.8 |
| 50,000 | P3 | 3.24 | 2,119.6 |
| 200,000 | P0 | 28.57 | 23,878.4 |
| 200,000 | P1 | 113.52 | 15,127.4 |
| 200,000 | P2 | 14.22 | 31,075.2 |
| 200,000 | P3 | 14.68 | 29,796.2 |

**Result.** At both bases all four policies are non-dominated. P1 has the lowest span movement and the most merging. P2 has the least merging and the most span movement. P0 and P3 sit between them. No policy is eliminated by the work frontier.

## 3. Sensitivity points (P1 family, totals over 36 cells)

| Arm | Merged keys | Span moves | Work (A-02 sum) | Relation to P1 at 0.30 |
|---|---|---|---|---|
| Deletes ratio 0.15 | 366,349,152 | 31,710,176,116 | 32,076,525,268 | Merged +1.0%, span −36%. Neither strictly dominates P1 0.30. |
| Deletes ratio 0.30 (screening) | 362,591,457 | 49,748,407,190 | 50,110,998,647 | reference |
| Deletes ratio 0.45 | 362,816,457 | 68,873,407,190 | 69,236,223,647 | Merged +0.1%, span +38%. Dominated by 0.30 on both objectives. |

The compaction arms (floor 1,024, 4,096, 16,384 at ratio 1:2, and the 3:4 ratio) match production on merged keys and span moves in all 36 cells. They therefore lie on the same point. Their difference is in arena bytes, which are not an objective here. See `PULSE-ARENA-RECLAMATION-ATLAS-V01.md`.

## 4. Responsiveness and resource, beside the frontier

These are not frontier objectives. They are constraints and reporting measures, set out in `PULSE-POLICY-SELECTION-V01.md` section 4.

| Policy | Responsiveness gate, confirmation | Largest median single-operation maximum, any cell | Frontier position |
|---|---|---|---|
| P0 | passes (reference) | 1,131 ms (W0, base 200,000) | middle |
| P1 | fails at W4, base 50,000 (82 ms against 0.285 ms) | 1,158 ms (W0, base 200,000) | lowest span; most merging |
| P2 | fails at W1, base 200,000 (0.70 ms against 0.38 ms) | 1,145 ms (W0, base 200,000) | least merging; most span |
| P3 | fails at W4, base 50,000 (89 ms against 0.285 ms) | 880 ms (W0, base 200,000) | between |

The largest absolute pauses are at W0, base 200,000, and all four policies have one of similar size (880 to 1,158 ms). The gate does not compare these, because it is relative to P0 in each cell. The W4 failures of P1 and P3 are real pauses of 82 to 89 ms, but they are smaller than the W0 pauses that all four share. Read the gate outcome together with these absolute values.

## 5. Reading

- **Frontier shape.** The four policies form a trade-off between merging (rebuild cost) and span movement (buffer cost). The directive does not weight the two, and the frontier does not select between them.
- **Where P0 sits.** P0 is neither the work-best nor the merge-best policy. It is the only policy that passes the responsiveness gate in every cell, in both screening and confirmation.
- **Where P1 sits.** P1 is the work-best policy. It is excluded by the responsiveness gate, not by the frontier. The frontier does not show the W4 pause, which is why section 4 sets the gate beside it.
- **Deletion ratio.** Lowering it to 0.15 trades a 1% rise in merging for a 36% fall in span movement. Raising it to 0.45 is dominated by 0.30 on both objectives. The 0.15 arm is not selectable under A-03.

## 6. Limits

- Totals are sums over 36 cells, and are proxy counts. They are not measured time or measured computation.
- The frontier is computed from screening totals. Confirmation regret (`PULSE-POLICY-SELECTION-V01.md` section 3) is not a separate frontier.
- No objective weights are assumed, as the directive requires.
