# Active experience acquisition atlas (AE-03B)
Covers the commissioned ACTIVE-EXPERIENCE-ACQUISITION-ATLAS and EXPERIMENTAL-UTILITY-REPORT.
Evidence: `manifests/ACQUISITION-POLICY-COMPARISON.json`, `b_secondary_comparisons.json`, `b_t4_repair_summary.json`; 400 tasks per cell, same hidden functions across policies.

Utility: `U(x) = R(H) − E_y[R(H | x, y)] − λ C(x)`. R is entropy (exact EIG, A4) or expected query error (A5). Simulated outcomes are predictions; only the environment's answer updates the learner.

## Mean observations until solved

| Territory | passive | random | fixed design | exact | learned A6 | learned + exact A7 |
|---|---|---|---|---|---|---|
| T0 one-shot control (4 slots, 4 labels) | 5.04 | 2.20 | 1.00 | 1.00 | 1.28 | 1.00 |
| T1 repeated values (2 labels) | 11.9 | 4.05 | 2.00 | 2.00 | 2.00 | 2.00 |
| T2 half the outputs hidden | 25.7 | 10.14 | 8.05 | 6.16 | 6.25 | 6.16 |
| T3 noise 0.1 | 26.2 | 9.31 | 7.06 | 4.92 | 5.22 | 5.04 |
| T4r frozen noise, no repeats | — | 8.43 | — | 5.28 | — | — |
| T5 only 6 allowed inputs | 3.45 | 3.42 | 2.66 | 1.99 | — | — |
| T7 hidden guard (612 hypotheses) | — | 7.20 | 4.55 | 3.35 | — | — |
| T8 unknown composition | — | 2.71 | 2.84 | 1.86 | — | — |
| Q8 one query matters (n=8) | — | 3.22 | 1.96 | 1.97 EIG / **1.00 task-risk** | 2.58 | — |
| N8 held-out arity | 10.75 | 4.01 | 2.00 | 2.00 | 2.94 | 2.27 |
| N12 (3¹² actions) | — | 4.74 | 3.00 | 3.00 ascent | 3.88 | 3.05 |
| N12 noisy | — | 8.73 | 10.34 | 6.49 ascent | 7.40 | 6.69 |

Unsolved episodes count at the horizon. "Exact" is exhaustive EIG, or greedy coordinate ascent at n=12 (not guaranteed optimal).

## Experience saved (paired, 95 % CI)
- Against random lawful inputs: 26–53 % across constrained territories (T2 39 %, T3 47 %, T4r 37 % [32, 42], T5 42 %, T7 53 %, T8 31 %, N12-noisy 26 %).
- Against a good **fixed** design the gain is smaller and sometimes zero: noise-free full observation (T0, T1, N8, N12) 0 %; partial 23 % [21, 26]; noisy 30 % [28, 33]; constrained pool 25 % [22, 28]; guard 26 %; composition 35 %; query-specific with task risk 49 %; noisy n=12 37 %.

A binary-code schedule over slot positions is already optimal when outputs are exact and complete. Adaptivity pays when observations are noisy or partial, when actions are restricted, when the family is constrained, or when only part of the function matters.

## Deciding which uncertainty matters
In Q8 the entropy selector spends 1.97 observations learning the whole map; the task-risk selector needs 1.00. In T1, where the goal is full identification, task risk (2.77) is worse than entropy (2.00): it chases the sampled queries and not identification.

## Costs of actions (T6, cost = distinct labels used)
random 6.11 · cheapest informative 6.35 · exact EIG 4.00 · fixed 4.00 · EIG per cost 4.00. "Cheapest first" is the worst policy: cheap inputs reveal little.

## Unresolvable uncertainty (T9)
With two slots always equal, 86.8 % of episodes end in deferral, 13.3 % are identifiable and solved, and there were no false claims of identification.

## One-observation control
With distinct labels and full output, one observation identifies the whole map (T0). Investigations that allow this prove nothing about acquisition.

## Learned selection
- Training arity and alphabet (T1–T3): learned A6 is within 0–8 % of exact EIG; learned + exact within 3 %. T0 uses four labels, more than seen in training: one seed of three failed to use them (+85 %).
- Held-out arity: A6 needs 43–50 % more observations than exact at n=8 and 36 % more in Q8 (it optimises information, not the query). Learned + exact is exact for two seeds and 40 % worse for one.
- Where exhaustive search is impossible (n=12), coordinate ascent beats or matches both learned variants and plans faster. "32 random candidates, scored exactly" beats the pure learned proposal at a fraction of the cost.

**The learned proposal did not earn its cost in any territory tested.**

## Defect found and repaired
The first T4 run showed learned selection "beating exact" by 28 %. Cause: the exact selector scored an already-seen input as informative although frozen noise returns the same answer. Successor T4r forbids repeats for the exact selector and the random control alike. Original rows are kept.

## Planning cost per decision (provisional timings, shared host)
exact EIG 0.16–6 ms; ascent 3–8 ms; random-32 + exact ≈ 0.2 ms; learned 3–15 ms.
