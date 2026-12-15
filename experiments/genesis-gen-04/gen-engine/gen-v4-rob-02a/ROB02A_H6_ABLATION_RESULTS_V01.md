# ROB-02A H6 Ablation Results v01

Post-run analysis of the frozen instrument (see `ROB02A_H6_ADDENDUM_V01.md`). Four responsibilities: P predicate, O ordered binding, S scope, E evidence. All 16 subsets evaluated. The full subset reproduces the frozen operator on every witness; this is recorded below. No native GENESIS claim. AI-only, single author.

## Full-subset reproduction against the frozen operator

- dev: 1209 witnesses, state and reason mismatches vs frozen operator: 0
- audit: 1233 witnesses, state and reason mismatches vs frozen operator: 0

## Bearing F1 by subset (audit; dev in the JSON)

| Subset | Precision | Recall | F1 | Hard-negative false bearing | State exact |
|---|---:|---:|---:|---:|---:|
| none | 0.254 | 1.000 | 0.406 | 340/593 | 649/1233 |
| E | 0.305 | 1.000 | 0.468 | 264/593 | 813/1233 |
| O | 0.315 | 1.000 | 0.479 | 252/593 | 761/1233 |
| P | 0.319 | 1.000 | 0.483 | 248/593 | 765/1233 |
| S | 0.319 | 1.000 | 0.483 | 248/593 | 785/1233 |
| OE | 0.397 | 1.000 | 0.569 | 176/593 | 925/1233 |
| OS | 0.414 | 1.000 | 0.586 | 164/593 | 897/1233 |
| PE | 0.397 | 1.000 | 0.569 | 176/593 | 929/1233 |
| PO | 0.420 | 1.000 | 0.592 | 160/593 | 877/1233 |
| PS | 0.426 | 1.000 | 0.598 | 156/593 | 901/1233 |
| SE | 0.403 | 1.000 | 0.574 | 172/593 | 997/1233 |
| OSE | 0.569 | 1.000 | 0.725 | 88/593 | 1109/1233 |
| POE | 0.569 | 1.000 | 0.725 | 88/593 | 1045/1233 |
| POS | 0.617 | 1.000 | 0.763 | 72/593 | 1013/1233 |
| PSE | 0.580 | 1.000 | 0.734 | 84/593 | 1113/1233 |
| POSE | 1.000 | 1.000 | 1.000 | 0/593 | 1233/1233 |

## Interaction analysis, bearing F1, audit

V(full POSE) = 1.000; V(empty) = 0.406; additive prediction = 0.697; **interaction I = +0.303**.

| Responsibility | Leave-one-out drop (V(full) − V(full without i)) | Single contribution (V({i}) − V(∅)) |
|---|---:|---:|
| P | +0.275 | +0.078 |
| O | +0.266 | +0.074 |
| S | +0.275 | +0.078 |
| E | +0.237 | +0.062 |

| Pair | Pairwise interaction |
|---|---:|
| PO | +0.035 |
| PS | +0.037 |
| PE | +0.023 |
| OS | +0.029 |
| OE | +0.027 |
| SE | +0.029 |

## Interaction analysis, bearing F1, dev

V(full POSE) = 1.000; V(empty) = 0.406; additive prediction = 0.697; **interaction I = +0.303**.

| Responsibility | Leave-one-out drop (V(full) − V(full without i)) | Single contribution (V({i}) − V(∅)) |
|---|---:|---:|
| P | +0.275 | +0.078 |
| O | +0.266 | +0.074 |
| S | +0.275 | +0.078 |
| E | +0.237 | +0.062 |

| Pair | Pairwise interaction |
|---|---:|
| PO | +0.035 |
| PS | +0.037 |
| PE | +0.023 |
| OS | +0.029 |
| OE | +0.027 |
| SE | +0.029 |

## Interaction analysis, state accuracy, audit

V(full) = 1.000; V(empty) = 0.526; additive prediction = 0.955; **interaction I = +0.045**.

## Interaction analysis, state accuracy, dev

V(full) = 1.000; V(empty) = 0.517; additive prediction = 0.954; **interaction I = +0.046**.

## Count-scale checks (audit; dev in the JSON)

F1 is a nonlinear function of the error counts, so an interaction on F1 can arise from the metric alone. These checks use error counts, which are linear. Gains are relative to the empty subset; J is the gain of the full subset minus the sum of single gains (J < 0 is sub-additive/overlap, J > 0 is super-additive).

**Hard-negative false bearing (FP)**: empty = 340, full = 0, removed by full = 340, sum of single removals = 348, **J = -8**.

| Pair | Pairwise J (count) |
|---|---:|
| PO | +0 |
| PS | +0 |
| PE | -4 |
| OS | -4 |
| OE | +0 |
| SE | +0 |

**State errors (witnesses not matching reference state and reason)**: empty = 584, full = 0, removed by full = 584, sum of single removals = 528, **J = +56**.

| Pair | Pairwise J (count) |
|---|---:|
| PO | +0 |
| PS | +0 |
| PE | +0 |
| OS | +0 |
| OE | +0 |
| SE | +48 |

**Joint requirement (audit):** minimal enabling subset size per witness, tally {"0": 649, "1": 528, "2": 48, "3": 4, "4": 4}; witnesses needing two or more responsibilities: 56.

By reference reason (those needing two or more): {"revision_ambiguous": 48, "applicable": 8}

By construction type: {"different_revision_disagreement": 48, "explicit_denial": 8}


## Natural panel (reported only; 33 witnesses)

| Subset | F1 | State exact |
|---|---:|---:|
| none | 0.357 | 5/33 |
| E | 0.357 | 5/33 |
| O | 0.370 | 5/33 |
| P | 1.000 | 33/33 |
| S | 0.357 | 5/33 |
| OE | 0.370 | 5/33 |
| OS | 0.370 | 5/33 |
| PE | 1.000 | 33/33 |
| PO | 1.000 | 33/33 |
| PS | 1.000 | 33/33 |
| SE | 0.357 | 5/33 |
| OSE | 0.370 | 5/33 |
| POE | 1.000 | 33/33 |
| POS | 1.000 | 33/33 |
| PSE | 1.000 | 33/33 |
| POSE | 1.000 | 33/33 |

Reading rule (fixed in the addendum): |I| below 0.02 is reported as no interaction beyond noise. This is a reporting convention, not a significance test. Interactions are partly constructed by the instrument (each hard negative differs in one field).
