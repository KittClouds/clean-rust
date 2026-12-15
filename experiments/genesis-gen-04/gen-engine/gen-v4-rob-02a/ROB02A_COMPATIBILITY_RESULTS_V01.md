# ROB-02A Compatibility Results v01

Experiment A: bearing (arms B, P, O, S) and the full operator F, against the constructed reference. Bearing precision, recall and F1 against the strong label (SUPPORT, OPPOSE or CONFLICT for an answering binding). Hard-negative false bearing counts bearing on non-strong witnesses of hard-negative construction types.

## dev (n = 1209, strong labels = 116)

| Arm | Precision | Recall | F1 | TP | FP | FN | Hard-negative false bearing |
|---|---:|---:|---:|---:|---:|---:|---:|
| B | 0.164 | 1.000 | 0.282 | 116 | 592 | 0 | 592/596 |
| P | 0.196 | 1.000 | 0.328 | 116 | 476 | 0 | 476/596 |
| O | 0.261 | 1.000 | 0.414 | 116 | 328 | 0 | 328/596 |
| S | 0.377 | 1.000 | 0.547 | 116 | 192 | 0 | 192/596 |
| F | 1.000 | 1.000 | 1.000 | 116 | 0 | 0 | 0/596 |

F exact six-state match: 1209/1209. Exact state and reason: 1209/1209. Unsupported evidential commitments: 0. Mismatches listed: 0.

## audit (n = 1233, strong labels = 116)

| Arm | Precision | Recall | F1 | TP | FP | FN | Hard-negative false bearing |
|---|---:|---:|---:|---:|---:|---:|---:|
| B | 0.165 | 1.000 | 0.283 | 116 | 589 | 0 | 589/593 |
| P | 0.197 | 1.000 | 0.329 | 116 | 473 | 0 | 473/593 |
| O | 0.261 | 1.000 | 0.414 | 116 | 328 | 0 | 328/593 |
| S | 0.377 | 1.000 | 0.547 | 116 | 192 | 0 | 192/593 |
| F | 1.000 | 1.000 | 1.000 | 116 | 0 | 0 | 0/593 |

F exact six-state match: 1233/1233. Exact state and reason: 1233/1233. Unsupported evidential commitments: 0. Mismatches listed: 0.

## Natural annotated panel (12 roots, 33 witnesses)

| Arm | TP | FP | FN |
|---|---:|---:|---:|
| B | 5 | 18 | 0 |
| P | 5 | 0 | 0 |
| O | 5 | 0 | 0 |
| S | 5 | 0 | 0 |
| F | 5 | 0 | 0 |

F exact six-state match: 33/33. Unsupported commitments: 0. Natural strong labels: 5. The natural result counts annotated observations, not extraction.

## Identifier-substitution control

- Dev: 1209 witnesses compared, mismatches 0.
- Audit: 1233 witnesses compared, mismatches 0.

## Per-stratum F exactness (audit)

| Stratum | Witnesses | F exact | Unsupported commitments |
|---|---:|---:|---:|
| R1 direction and inverses | 196 | 196 | 0 |
| R2 predicate substitution | 205 | 205 | 0 |
| R3 operands and binding | 241 | 241 | 0 |
| R4 polarity and modality | 198 | 198 | 0 |
| R5 namespace, granularity, time, revision | 201 | 201 | 0 |
| R6 conflict, provenance, underdetermination | 192 | 192 | 0 |
