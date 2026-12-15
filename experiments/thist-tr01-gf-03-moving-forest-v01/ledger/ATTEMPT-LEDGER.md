# GF03 attempt ledger (thist-tr01-gf-03-moving-forest-v01)

Each attempt keeps its own identity. A superseded attempt is kept, not overwritten.

| attempt | status | what | identity |
|---|---|---|---|
| a001 | superseded | checkpoint execution: frame anatomy, aggregate distortion, observer atlas v1 (first TC family used a non-orthogonal rotation), lazy sample | `research-run-thist-tr01-gf-03-moving-forest-v01-checkpoint-a001` |
| a002 | completed | continuation execution: 52 tests; exact v2 reference; rapidity, interval and adaptive studies; mutation lifecycle; SO+ gauge; resource receipts | `research-run-thist-tr01-gf-03-moving-forest-v01-continuation-a002` |
| a003 | completed (closeout, not an experiment) | preservation, custody, claim reconciliation, handoff | `research-run-thist-tr01-gf-03-moving-forest-v01-closeout-a003` |

## Defects found and corrected (append-only; not hidden)
1. TC family in the checkpoint atlas used a non-orthogonal rotation; corrected family in v2. a001 numbers for TC are superseded.
2. Naive two-precision adaptive rule silently wrong on 3 of 42 fixtures; kept as a control; conditioning-aware rule replaces it for the study.
3. Naive norm overflows above distance about 355 (NC family); scaled norm added as O3R.
4. `f64::max` ignored NaN in the scaled norm (silent zero in the uncompiled rapidity observer); fixed and pinned by test a09.
5. Tree constructor panicked on an out-of-range parent; fixed with validation (test a01).
6. Interval square and sqrt clamp defects (negative lower bound); fixed.
7. Interval rapidity merge never fired (normalisation width defeated the parallel test); replaced with an exact Fraction test.
8. Mutation rollback test did not inject a failure (cycle on the mutated forest); corrected.
9. Lazy timing included scene reconstruction; restricted to observer queries.
10. Exhaustive census corrects the checkpoint claim that all sampled GF02 edges are reflections: 1,850 SO+ (direction e1) and 6,637 reflections.
11. Rapidity cancellation unit test tolerance relaxed from 10⁻¹⁵ to 10⁻¹³ (measured residual 1.3·10⁻¹⁵); the atlas criterion unchanged.
12. The Python int-to-string limit (4300 digits) on exact Z export; fixed with `sys.set_int_max_str_digits(0)`.

## Reproduction
`scripts/reproduce.py` ran all 13 steps with exit codes all zero (`receipts/RESOURCE-RECEIPTS.json`).
