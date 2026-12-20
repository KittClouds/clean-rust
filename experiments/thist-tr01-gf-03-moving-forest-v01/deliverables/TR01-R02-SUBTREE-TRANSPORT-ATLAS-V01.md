# TR01-R02-SUBTREE-TRANSPORT-ATLAS-V01 · Active relocation and dependency rule

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: measured on the real tree; sampled. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Operation
Active relocation replaces one attachment isometry (the edge or edges of the moved subtree). Internal geometry of the subtree is untouched; subtree anchors are immutable (control c21).

## Lazy relocation study (sampled, 300 trials × 200 pairs; not exhaustive)
| property | result |
|---|---|
| internal pairs: trials passing | 300 / 300; max absolute difference 0.00e+00 |
| lazy versus eager evaluation: trials passing | 300 / 300; max absolute difference 1.08e-13 |
| changed pairs outside the dependency set | 0 violations |
| cycle attempts refused | 134 |
| crossing pairs changed (sampled) | 52; of which outside the dependency set: 0 |

## Targeted categories (mutation lifecycle, A2)
Dependent pairs changed: 20000 of 20000. Internal pairs changed: 0 of 6060. External pairs changed: 0 of 19997. Subtree sizes in the sample: 1 to 82.

## The GO's "rigid isometry" clause
The GO states that a rigid isometry of the subtree preserves internal and external pair distances. Here the replacement attachment is a general isometry chosen by the caller. Internal pairs are preserved (verified). External pairs change whenever the attachment changes (verified by the dependency rule). External pairs are preserved only for trivial reattachment. The general clause is **not** realised and is recorded as a deviation.

## Not done
Root-fixed rotation boundary study as a standalone bin (the descendant displacement formula is checked in a control only).
