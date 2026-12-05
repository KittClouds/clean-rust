# ROB-01A Family Manifest v01

Seed 20261203. 48 synthetic worlds: 24 dev, 24 audit. 1,778 passages in total. 200 queries in total (100 dev, 100 audit). The audit split has 280 relevant pairs, of which 66 are inaccessible to the native route (48 strong, 18 contextual).

Generator, worlds and labels hashes are in `receipts/ROB01A-INSTRUMENT-MANIFEST.json`:
- generator `1a9d7917576b2360c0953a84c8fd9a44c3808495394c38701c77a2f1440aaa2d`
- worlds `20a5be2f6f4ea7719ee93ec34d528ee16e991f80b5bbb8215cdc0ea383d973f9`
- labels `7ee0e408c8665d45fe1a448c6d4764cbc1d0b0ec30170d2d407c4e989aad3b89`

## Families

| Family | Identifier structure | Accessible by segment token? | Audit M (medium) | I NR / M (medium) | Notes |
|---|---|---|---|---|---|
| F1 | notation and separator variation (dot, underscore, three-part) | yes | 24 | 24/24 | includes namespace-free notation; the hardest notation case for surface classes |
| F2 | compact collisions (`AB-12` vs `A-B12`) | yes | 15 | 8/8 reachable | compact collisions classed COMPACT_COLLISION, not NOTATION |
| F3 | namespace collisions (scope via namespace metadata, qS) | yes | 8 | 8/8 | scope cannot change surface class; S = I |
| F4 | version and revision | — | 0 | 0 | every F4 target is natively touched, so the family does not test accessibility |
| F5 | prefix and ambiguity | yes | 11 | 8/8 reachable | prefix extensions classed PARTIAL |
| F6 | alias and source (Kestrel ↔ OCL-style code) | partly | 8 | 0 | 4 qA targets have no compound span (unreachable by design); 4 qC partial-only witnesses reached by F only |

Totals across families (audit, medium): M = 66 inaccessible relevant pairs.

## Query types

- `Summarise {X}.` (identifier target)
- `List {P} items.` (family-level, qB, no compound span)
- `Compare {X} with {Y}.` (comparison; the comparator's surface is not judged for identity, amendment A7)
- `Summarise {P}-n.` (no-target)
- `Summarise {X} in billing.` (F3 scope query, qS)

## Hidden twins

80 twin pairs. Twins share identical text and differ only in hidden premise. Identity is `unresolved` for both members. Observed classes for twins are identical (defect 11).

## Label keys

Relevance grades 0/1/2 (0 not relevant, 1 contextual, 2 strong). Identity labels: `same`, `distinct`, `related_non_equivalent`, `unresolved`. Labels are evaluator-only (`inputs/rob01a_labels_EVALUATOR_ONLY.json`) and joined after observation.

## Development-phase corrections (before audit)

Recorded in `ROB01A_PREREGISTRATION_V01.md` §12: A1 (query rewording), A2 (three label corrections), A3 (segment-index requirement dropped), A4 (per-field classes), A5 (strict boundaries), A6 (posting units charge probes), A7 (identity checks on target span only).

Note: the dev split was used to find these defects. The audit split was observed only after the amendments were frozen, but the amendments were chosen by looking at dev results. This is a disclosed limitation, not a clean holdout.
