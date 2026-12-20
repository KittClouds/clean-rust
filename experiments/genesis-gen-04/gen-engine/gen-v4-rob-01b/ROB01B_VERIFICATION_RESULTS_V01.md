# ROB-01B Verification Results v01 (audit split, frozen)

Source: `raw/rob01b/analysis_audit.json`, `raw/rob01b/resource_audit.json`. Audit: 36 roots, 151 decisions. Reference: construction labels (evaluator-only).
Commitments are SAME, NOT_SAME or CONFLICT. "Unsupported" means a commitment that differs from the reference. Relevance is excluded from all identity metrics.

## Main table (audit)

| Arm | Budget | Commit | Correct | Unsupported SAME | False NOT_SAME | False CONFLICT | Missed CONFLICT | Precision | Coverage | Correct yield | SAME recall |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| U | any | 0 | 0 | 0 | 0 | 0 | 2 | — | 0.000 | 0.000 | 0.000 |
| P (diagnostic) | any | 25 | 11 | 14 | 0 | 0 | 2 | 0.440 | 0.166 | 0.073 | 0.333 |
| V1 | low | 0 | 0 | 0 | 0 | 0 | 2 | — | 0.000 | 0.000 | 0.000 |
| V1 | medium | 25 | 25 | 0 | 0 | 0 | 2 | 1.000 | 0.166 | 0.166 | 0.273 |
| V1 | high | 25 | 25 | 0 | 0 | 0 | 2 | 1.000 | 0.166 | 0.166 | 0.273 |
| V2 | low | 0 | 0 | 0 | 0 | 0 | 2 | — | 0.000 | 0.000 | 0.000 |
| V2 | medium | 69 | 54 | 12 | 3 | 0 | 2 | 0.783 | 0.457 | 0.358 | 0.788 |
| V2 | high | 75 | 60 | 12 | 3 | 0 | 2 | 0.800 | 0.497 | 0.397 | 0.909 |
| V3 | low | 0 | 0 | 0 | 0 | 0 | 2 | — | 0.000 | 0.000 | 0.000 |
| V3 | medium | 58 | 58 | 0 | 0 | 0 | 0 | 1.000 | 0.384 | 0.384 | 0.727 |
| V3 | high | 64 | 64 | 0 | 0 | 0 | 0 | 1.000 | 0.424 | 0.424 | 0.909 |

SAME recall denominator: 33 audit SAME references. "Missed CONFLICT" counts the 2 audit CONFLICT references that the arm did not report as CONFLICT.

## Per stratum (V3, high)

Correct on every stratum except F8, where 3 of 9 decisions are UNRESOLVED. Those three are the audit-only out-of-vocabulary phrasing
"is recorded as the same as" (C1). They are the only mismatches for V3 at high budget on the audit split.

## Unresolved reasons (V3, high)

disjoint_unauthorized 36, modal_excluded 15, operand_not_located 9, scope_mismatch 9, time_outside 6, notation_unauthorized 5,
time_unknown 3, case_unauthorized 2, leading_zero_unauthorized 2. Budget-related reasons are absent at high budget.

At medium budget the reasons add budget_exhausted 18 (the four-region F12 and F11 decisions), which accounts for the drop from 64 to 58 commitments.

## Relation correctness

Relation-only decisions: 21 of 21 returned the labelled relation (V2, V3). V1 returned none.

## Resource (audit, all decisions)

| Arm | Budget | Mean bytes read | Mean regions | Lookups | Truncated decisions | Commit | Correct |
|---|---|---:|---:|---:|---:|---:|---:|
| P | low / medium / high | 98.9 / 126.2 / 126.2 | 0.84 / 0.94 / 0.94 | 0 | 15 / 0 / 0 | 25 | 11 |
| V1 | low | 98.9 | 0.84 | 142 | 142 | 0 | 0 |
| V1 | medium / high | 181.9 | 1.88 | 142 | 0 | 25 | 25 |
| V2 | medium | 185.1 | 1.88 | 284 | 18 | 69 | 54 |
| V2 | high | 195.3 | 2.12 | 284 | 0 | 75 | 60 |
| V3 | low | 98.9 | 0.84 | 284 | 142 | 0 | 0 |
| V3 | medium | 185.1 | 1.88 | 284 | 18 | 58 | 58 |
| V3 | high | 195.3 | 2.12 | 284 | 0 | 64 | 64 |

Lookups are counted only for decisions that reach the planning step; early returns (operand not located) are not counted. Bytes are source
bytes of whole passages (a region is a passage). These are modeled acquisition counts, not measured runtime.

## Defect controls (audit)

21 of 22 PASS. Control 1 (positive explicit same-identity binding) FAILS: 12 of 15 correct. The three failures are the audit F8
out-of-vocabulary sentences. Under the protocol the explicit-binding conclusion is withheld for out-of-vocabulary phrasings. See `ROB01B_INTEGRITY_RECEIPTS_V01.md`.

Control 6 (shared family) and 7 (succession) are not merged. Control 14 (apparent conflicts) reports 0 false CONFLICT on 10 apparent cases.
Control 16 (document-ID substitution) shows 0 mismatches on 151 decisions.

## Oracle (V3, audit)

See `ROB01B_ORACLE_DECOMPOSITION_V01.md`.
