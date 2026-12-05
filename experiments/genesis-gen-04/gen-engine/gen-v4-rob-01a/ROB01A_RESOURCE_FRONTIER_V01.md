# ROB-01A Resource Frontier v01

Pareto frontier over (newly inspected relevant pairs, posting units, source bytes, peak temporary records). Maximise NR; minimise the other three. No weighted composite. Audit split, 100 queries. Source: `raw/rob01a/analysis_audit.json` (`pareto_frontier`).

## Points

| Arm | Budget | NR | Posting units | Source bytes | Peak temp records | Frontier? |
|---|---|---|---|---|---|---|
| I | low / medium / high | 48 | 768 | 16,306 | 6 | yes (identical at all budgets) |
| F | medium / high | 52 | 1,130 | 44,157 | 15 | yes |
| F | low | 41 | 1,130 | 38,647 | 15 | no (dominated by I) |
| C_PARTIAL | low | 37 | 1,130 | 38,655 | 15 | no (dominated by I) |
| C_ORDER | low | 45 | 1,130 | 38,791 | 15 | no (dominated by I) |
| C_WRONG | all | 0 | 768 | 2,478 | 1 | yes, on minimal bytes and temp records only (NR 0; it is a control, not a candidate) |

The frontier is two non-dominated routes: I (cheap, 48) and F (expensive, 52). Ties at medium and high are not counted as domination, so C_PARTIAL and C_ORDER at medium and high appear on the frontier with F.

## Cost reading

- I uses 0.37× the source bytes of F (16,306 vs 44,157) and 0.68× the posting units (768 vs 1,130) for 48/52 of the relevant pairs F reaches.
- I's MIP is 2.4× F's (0.466 vs 0.191). I inspects fewer untouched passages per relevant hit.
- F's extra 4 pairs are PARTIAL-only witnesses (F6 qC).

## Limits

- These are work counts, not latency. Reduced candidate count alone is not a latency claim (directive constraint). No index optimisation or latency qualification was done.
- The instrument is small (100 audit queries, 66 inaccessible pairs). The byte and posting ratios are measured on this instrument only.
- The 768 posting units for I are the same at all budgets because the cap never binds for I (max 6 discovered per query).
