# ROB-01A Accessibility Ledger v01 (audit split, 100 queries)

Denominators: 280 relevant pairs; M = 66 inaccessible relevant pairs (48 strong, 18 contextual). MAR = newly inspected relevant / |M|. MIP = newly inspected relevant / newly inspected untouched. Source: `raw/rob01a/analysis_audit.json`.

## Aggregate by arm and budget

| Arm | Budget | NR | MAR | MAR strong | MAR contextual | MIP | Posting units | Source bytes | Peak temp records | Budget-exhausted queries |
|---|---|---|---|---|---|---|---|---|---|---|
| F | low | 41 | 0.621 | 0.729 | 0.333 | 0.171 | 1130 | 38,647 | 15 | 11 |
| F | medium | 52 | 0.788 | 0.917 | 0.444 | 0.191 | 1130 | 44,157 | 15 | 0 |
| F | high | 52 | 0.788 | 0.917 | 0.444 | 0.191 | 1130 | 44,157 | 15 | 0 |
| I | low | 48 | 0.727 | 0.833 | 0.444 | 0.466 | 768 | 16,306 | 6 | 0 |
| I | medium | 48 | 0.727 | 0.833 | 0.444 | 0.466 | 768 | 16,306 | 6 | 0 |
| I | high | 48 | 0.727 | 0.833 | 0.444 | 0.466 | 768 | 16,306 | 6 | 0 |
| S | all | 48 | 0.727 | 0.833 | 0.444 | 0.466 | 768 | 16,306 | 6 | 0 |
| C_PARTIAL | low | 37 | 0.561 | 0.667 | 0.278 | 0.154 | 1130 | 38,655 | 15 | 11 |
| C_PARTIAL | medium | 52 | 0.788 | 0.917 | 0.444 | 0.191 | 1130 | 44,157 | 15 | 0 |
| C_WRONG | all | 0 | 0.0 | 0.0 | 0.0 | 0.0 | 768 | 2,478 | 1 | 0 |
| C_ORDER | low | 45 | 0.682 | 0.833 | 0.278 | 0.188 | 1130 | 38,791 | 15 | 11 |
| C_ORDER | medium | 52 | 0.788 | 0.917 | 0.444 | 0.191 | 1130 | 44,157 | 15 | 0 |

Observations:
- At medium and high budget, F, C_PARTIAL and C_ORDER inspect the same 52 relevant pairs. At those budgets the cap does not bind, so ordering cannot change the set inspected. The ordering controls differ only at low budget.
- I reaches 48 relevant pairs with 103 untouched inspections (MIP 0.466). F reaches 52 with 273 untouched inspections (MIP 0.191).
- I's 48 equal the segment-token-reachable NOTATION set. The 4 extra pairs F reaches are PARTIAL-only witnesses (F6 qC). Strong MAR: F 44/48, I 40/48. Contextual MAR is equal (8/18).

## Dev split, for comparison (medium)

| Arm | NR | MAR | Posting units | Source bytes |
|---|---|---|---|---|
| F | 52 | 0.800 | 1098 | 38,670 |
| I | 48 | 0.738 | 758 | 16,314 |
| C_ORDER | 52 | 0.800 | 1098 | 38,670 |
| C_PARTIAL | 52 | 0.800 | 1098 | 38,670 |
| C_WRONG | 0 | 0.000 | 758 | 2,468 |

Dev |M| = 65 (48 strong, 17 contextual). Dev and audit results agree in direction. The dev figures were used to make the A1–A7 corrections, so they are not an independent check.

## Per family (audit, medium)

| Family | F: NR / M (MAR) | I: NR / M (MAR) | I MIP |
|---|---|---|---|
| F1 | 24 / 24 (1.00) | 24 / 24 (1.00) | 0.50 |
| F2 | 8 / 15 (0.53) | 8 / 15 (0.53) | 0.50 |
| F3 | 8 / 8 (1.00) | 8 / 8 (1.00) | 0.42 |
| F4 | 0 / 0 (NA) | 0 / 0 (NA) | NA |
| F5 | 8 / 11 (0.73) | 8 / 11 (0.73) | 0.40 |
| F6 | 4 / 8 (0.50) | 0 / 8 (0.00) | NA |

F4 is excluded from accessibility conclusions: all F4 targets are natively touched. F6's gap in I is the 4 qC partial-only witnesses that only F reaches; the 4 qA targets are unreachable by any fragment arm by design.

## Scope (S)

S equals I on every query (28 scoped queries). The scope reordering never changed the inspected set, because the cap is not binding (I's maximum discovered candidates per query is 6). H3 is not testable on this instrument.

## Ledger integrity

Ledger violations: 0 (posting, document and byte caps; duplicate inspection; inspected touched) across all arms, budgets and queries.
