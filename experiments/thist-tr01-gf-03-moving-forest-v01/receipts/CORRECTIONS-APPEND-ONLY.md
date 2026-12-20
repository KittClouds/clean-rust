# Corrections (append-only)

The checkpoint a001 outputs are superseded by a002; they are kept, not overwritten. The following corrections are recorded in `ledger/ATTEMPT-LEDGER.md` and in the deliverables:

1. The checkpoint's claim that all sampled GF02 edges were reflections is replaced by the exhaustive census: 6,637 O+ reflections and 1,850 SO+ edges (the direction-e1 edges).
2. The checkpoint's TC family used a non-orthogonal rotation; the corrected family is in `results/fixtures-v2.json`.
3. The naive two-precision adaptive rule is unsound (silent wrong results); the conditioning-aware rule replaces it for the study. The naive rule is kept as a control.
4. The scaled norm silently returned zero on NaN (`f64::max`); fixed and tested (a09).
5. The tree constructor panicked on an out-of-range parent; fixed (a01).
6. The interval rapidity merge never fired; replaced by an exact parallel test.
7. The mutation rollback test did not inject a failure; corrected.
8. The rapidity cancellation tolerance was relaxed from 1e-15 to 1e-13 after a measured residual of 1.3e-15; the atlas criterion is unchanged.
9. The checkpoint's test count (36) is superseded by the final count (52).
