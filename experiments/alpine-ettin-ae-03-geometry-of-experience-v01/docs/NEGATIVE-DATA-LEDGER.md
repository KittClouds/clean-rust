# Negative data ledger — AE-02R and AE-03

## Scientific negatives
1. The learned acquisition proposal did not earn its cost in any tested territory.
2. At held-out arity (n=8) it needed 43–50 % more observations than exact selection.
3. Learned + exact scoring failed for one of three seeds at n=8 (+40 %). One proposal seed failed to learn the one-shot design (+85 % in T0).
4. Against a good fixed design, adaptive selection saves nothing when outputs are exact and complete.
5. Task-risk selection is worse than entropy selection when the goal is full identification (2.77 against 2.00).
6. "Cheapest informative action first" is the worst costed policy.
7. A sparse bank of 256 hypotheses from the prior never retains a survivor at n=8.
8. The learned scorer cannot report that no hypothesis fits.
9. No constant hazard meets both preservation and adaptation bounds.
10. No learned developmental specimen matches either reference on twins (≤ 0.29).
11. A hand two-strike rule matches the learned controller.
12. Selective recruitment under noise loses 3.5–10.5 points of accuracy.
13. Content-based dedup destroys genuine corroboration.
14. Likelihood division is not retraction under a change model.
15. Out-of-family detection under noise is weak at short horizons (content guard: 12 % after 4 observations).

## Implementation and evaluation defects, with repairs
| Defect | Effect | Repair |
|---|---|---|
| Learned developmental specimens trained and tested on one fixed event schedule | apparent oracle-level trust | stress on other schedules; successor with random times; v1 claims withdrawn |
| Exact selector ignored frozen-noise repeats (T4) | learned appeared to beat exact by 28 % | successor T4r; same rule for random control |
| Edge scorer failed on an empty history | run crashed | fixed before any result |
| T4 successor crashed on an exhausted pool | run crashed | pool-empty means defer |
| First twin design replayed evidence in the "once" history | would have confounded twins | replaced with uninformative ticks before the run |
| First coherence table scored U1 by a random MAP hypothesis | not the Bayes decision | predictive-mode column added; first table kept in `manifests/superseded/` |
| AE-02R: new continuity harness compared tuples with lists | every arm showed 100 % mismatch | normalised and re-run |
| AE-02R: cost script needed an absent module; wrong call signature | conditions errored | fixed; failed receipts kept |

## Findings against AE-02 (detail in the AE-02R report)
Mislabelled continuity arms; unauthenticated state; "delayed feedback" that was filtered out; hand-assigned trust inputs; circular reference labels; program prior that is not a program prior; C7 selected on an exposed population.

## Limits of all AE-03 claims
- One author, one model. No independent scientific review, no custodian, no protected confirmation.
- All populations are synthetic and from shared generators. Different seeds are not independent domains.
- Developmental results are for one function with n=3.
- "Exact" selection is one-step greedy, not an optimal multi-step design.
- Timings are provisional.
- Posterior concentration thresholds (0.95) are per coordinate; whole-function error can be higher (up to 9 % false identification at n=12 with noise).
