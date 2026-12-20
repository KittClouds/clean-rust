# ROB-01A Pruning Ledger v01

Decision rules are those pre-registered in `ROB01A_PREREGISTRATION_V01.md` §9. Outcomes are recorded as written, without redefinition after results.

| Mechanism | Outcome | Basis |
|---|---|---|
| I (ordered intersection) as candidate observation route | **Advances as a candidate, with a caveat on rule 1** | Positive MIP (0.466). It does not exceed F on MAR (0.727 vs 0.788). Rule 1 asks for MAR increase over F, and F is the reference, so the rule cannot be satisfied as worded by any arm. This is recorded as an ambiguity in the pre-registration, not resolved here. |
| F (fragment union) as recall reference | **Advances as recall reference only** | Highest recall (52/66 MAR 0.788). Low MIP (0.191). Not a cheap route. |
| S (scope-aware) | **Not tested (no decision)** | S = I on every query. Rule 2 (S over I) cannot be evaluated. |
| C_WRONG (control) | **Control passes** | 0 relevant at all budgets. A wrong discriminator yields no relevant inspection, as expected. |
| C_PARTIAL (partial-first) | **Pruned as an ordering improvement** | 37 at low budget, dominated by I. At medium and high it ties F (set not changed by cap). |
| C_ORDER (random hash order) | **Pruned as an ordering improvement at low budget** | 45 at low budget, below I (48). Ties F at medium and high. |
| Mechanism closure (rule 3) | **Not triggered** | Rule 3 closes the mechanism only if no arm inspects a relevant pair in M beyond C_ORDER and C_PARTIAL, with 0 controls failing. I inspects more relevant pairs than both at low budget (48 vs 45 and 37), and no control fails (C_WRONG returns 0 as designed). |
| Natural-source transfer (rule 4) | **Not claimed** | Natural-source panel not constructed. |

## Notes

- The I-over-C_ORDER margin at low budget is 3 pairs (48 vs 45) on 66 inaccessible pairs and 100 queries. This is descriptive. No confidence interval was pre-registered, and the margin is small enough that it should not be read as a robust effect.
- At medium and high budget the ordering controls are not distinguishable from F, because the cap does not bind. Ordering can only matter when the budget binds.
- No mechanism is marked "closed". The instrument shows no failing control and no selectivity failure at the level the pre-registration asked about.
