# ROB-01B-N Transfer Results v01

Source: `raw/rob01bn/transfer_runs.json` (672 rows = 28 decisions × 6 arms × 4 budgets), `raw/rob01bn/analysis_transfer.json`. Frozen verifier `rob01b_verify.py`, sha256 `b1368a41…`, unchanged. Reference: 1 SAME, 1 CONFLICT, 26 UNRESOLVED (28 decisions).

## Headline

| Measure | Value |
|---|---|
| Y_raw (correct committed judgments / N) | 0 / 28 = 0.000 |
| Y_typed (T arm) | 0 / 28 = 0.000 |
| G = Y_typed − Y_raw | 0.000. No judgment recovered, none displaced |
| Unsupported SAME | 0 |
| False NOT_SAME | 0 |
| False CONFLICT | 0 |
| SAME recall | 0 / 1 (D16 missed in every arm) |
| CONFLICT recall | 0 / 1 (D19 missed in every arm) |
| Correct abstention | 26 / 26 UNRESOLVED decisions, for the reasons recorded in the atlas |

No arm commits anything on this panel, at any budget, including the full-packet diagnostic.

## Per arm and budget

| Arm | Budget | Commits | Mean bytes | Mean regions | Truncated | Reasons (n = 28) |
|---|---|---:|---:|---:|---:|---|
| U | all | 0 | 0 | 0 | 0 | baseline 28 |
| P | low | 0 | 55 | 0.43 | 16 | budget 16, surface_only 12 |
| P | medium, high, full | 0 | 334 | 1.00 | 0 | surface_only 28 |
| V1 | low | 0 | 55 | 0.43 | 16 | budget 16, disjoint_unauthorized 12 |
| V1 | medium, high, full | 0 | 334 | 1.00 | 0 | disjoint_unauthorized 28 |
| V2 | low | 0 | 55 | 0.43 | 26 | budget 26, disjoint_unauthorized 2 |
| V2 | medium | 0 | 428 | 1.64 | 17 | budget 17, disjoint_unauthorized 11 |
| V2 | high | 0 | 797 | 3.00 | 14 | budget 14, disjoint_unauthorized 14 |
| V2 | full | 0 | 1,845 | 8.25 | 0 | disjoint_unauthorized 28 |
| V3 | low | 0 | 55 | 0.43 | 26 | budget 26, disjoint_unauthorized 2 |
| V3 | medium | 0 | 428 | 1.64 | 17 | budget 17, disjoint_unauthorized 11 |
| V3 | high | 0 | 797 | 3.00 | 14 | budget 14, disjoint_unauthorized 14 |
| V3 | full | 0 | 1,845 | 8.25 | 0 | disjoint_unauthorized 28 |
| T | low, medium, high, full | 0 | 55 / 428 / 797 / 1,846 | 0.43 / 1.64 / 3.00 / 8.29 | 26 / 17 / 14 / 0 | identical to V3 except D02 (1 relation kind, still disjoint_unauthorized) |

Each decision was read with two lookups, one per identifier.

## Per family

| Family | Decisions | Commits (all arms, all budgets) | Missed resolvable |
|---|---:|---:|---|
| A, Kubernetes KEP corpus | 27 | 0 | D16 (SAME), D19 (CONFLICT) |
| B, JIRA SPARK-20527 | 1 | 0 | none (reference UNRESOLVED, hedged) |

## What the reasons show

- `disjoint_unauthorized` is the reason on all 28 decisions at full budget. Every pair shares the same prefix and has different numbers, so the grammar needs a DISJ authority sentence. Natural text has none.
- `unsupported_syntax` never surfaces. Reason priority places `disjoint_unauthorized` ahead of it, so the verifier's own report hides the relation-extraction failure. The atlas recovers it directly from the packets: zero candidate lines contain a frozen relation template.
- Truncation at high budget affects 14 decisions. Full access removes the truncation and still commits nothing, so truncation is not the reason for zero commitments.

## Caveats

- Zero commitments measure absence of frozen-vocabulary and authority matches in this panel, not a validator failure. Controlled evidence is tested separately, in the supplementary controls.
- Budgets are the frozen ROB-01B tiers. Natural documents are much longer than the synthetic instrument. They were not recalibrated, which the owner's plan permitted.
