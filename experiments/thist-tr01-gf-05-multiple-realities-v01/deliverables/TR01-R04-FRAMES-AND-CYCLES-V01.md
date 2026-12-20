# R04-D · Frames, landmarks and cycle witnesses

Campaign `thist-tr01-gf-05-multiple-realities-v01` · exploratory research · authority: proposed · qualification: HOLD · review: AI only

Evidence: `results/r04d.json`, `results/r04d.before-pivoted-reflections.json`, `results/diag-reflections.json`, `results/fresh-lock.json`. Regenerate with `scripts/build_deliverables.py`.

## Exact alignment by reflections

See `derivations/DERIVATIONS.md`, result 1. Exact rationals, no square roots.

| m | landmark rank | trials | failures | max reflections | unresolved dimension | proper solutions | mean µs |
|---|---|---|---|---|---|---|---|
| 2 | 1 | 20 | 0 | 1 | 2 | 20 | 105 |
| 2 | 2 | 20 | 0 | 2 | 1 | 20 | 290 |
| 2 | 3 | 20 | 0 | 3 | 0 | 8 | 510 |
| 3 | 1 | 20 | 0 | 1 | 3 | 20 | 172 |
| 3 | 2 | 20 | 0 | 2 | 2 | 20 | 438 |
| 3 | 3 | 20 | 0 | 3 | 1 | 20 | 1069 |
| 3 | 4 | 20 | 0 | 4 | 0 | 10 | 1426 |
| 5 | 1 | 20 | 0 | 1 | 5 | 20 | 352 |
| 5 | 2 | 20 | 0 | 2 | 4 | 20 | 1016 |
| 5 | 3 | 20 | 0 | 3 | 3 | 20 | 2105 |
| 5 | 4 | 20 | 0 | 4 | 2 | 20 | 3227 |
| 5 | 5 | 20 | 0 | 5 | 1 | 20 | 5341 |
| 5 | 6 | 20 | 0 | 6 | 0 | 10 | 8162 |
| 8 | 1 | 20 | 0 | 1 | 8 | 20 | 966 |
| 8 | 2 | 20 | 0 | 2 | 7 | 20 | 2428 |
| 8 | 3 | 20 | 0 | 3 | 6 | 20 | 5987 |
| 8 | 4 | 20 | 0 | 4 | 5 | 20 | 8789 |
| 8 | 5 | 20 | 0 | 5 | 4 | 20 | 15680 |
| 8 | 6 | 20 | 0 | 6 | 3 | 20 | 19292 |
| 8 | 7 | 20 | 0 | 7 | 2 | 20 | 28180 |
| 8 | 8 | 20 | 0 | 8 | 1 | 20 | 33061 |
| 8 | 9 | 20 | 0 | 9 | 0 | 9 | 42417 |

Refused: a moved landmark (`Incompatible(0, 2)`), swapped correspondence, a point off the hyperboloid.
**Not detectable:** a wrong correspondence that respects the landmarks' own symmetry is accepted (`True`).
The landmarks cannot tell it apart; only other evidence can.

## Noisy data in H³ with FP64

Median relative matrix error against the true isometry.

| noise | landmarks | separation | naive_linear | reflections_fp64 | anchored_procrustes | centroid_procrustes | refined | reflections_pivoted |
|---|---|---|---|---|---|---|---|---|
| 1.0e-12 | 5 | 1.0e-06 | 1.4e-03 | 1.0e+00 | 1.4e-06 | 1.3e-06 | 1.3e-06 | 8.0e-04 |
| 1.0e-12 | 5 | 1.0e-05 | 1.2e-05 | 1.1e+00 | 1.1e-07 | 9.6e-08 | 9.6e-08 | 1.1e-05 |
| 1.0e-12 | 5 | 1.0e-04 | 2.1e-07 | 1.1e+00 | 1.2e-08 | 1.1e-08 | 1.1e-08 | 8.3e-08 |
| 1.0e-12 | 5 | 1.0e-03 | 3.2e-09 | 1.0e+00 | 1.1e-09 | 8.6e-10 | 8.6e-10 | 3.5e-09 |
| 1.0e-12 | 5 | 1.0e-02 | 3.1e-10 | 1.0e+00 | 1.3e-10 | 1.0e-10 | 1.0e-10 | 3.6e-10 |
| 1.0e-12 | 5 | 1.0e-01 | 3.1e-11 | 1.0e+00 | 1.1e-11 | 9.0e-12 | 9.0e-12 | 3.3e-11 |
| 1.0e-12 | 5 | 1.0e+00 | 3.4e-12 | 1.1e+00 | 1.4e-12 | 1.1e-12 | 1.1e-12 | 3.7e-12 |
| 1.0e-12 | 16 | 1.0e-06 | 5.6e-04 | 2.3e-04 | 7.9e-07 | 5.0e-07 | 5.0e-07 | 2.8e-04 |
| 1.0e-12 | 16 | 1.0e-05 | 5.5e-06 | 2.3e-06 | 8.4e-08 | 5.5e-08 | 5.5e-08 | 2.8e-06 |
| 1.0e-12 | 16 | 1.0e-04 | 6.5e-08 | 6.7e-08 | 8.6e-09 | 4.9e-09 | 4.9e-09 | 3.5e-08 |
| 1.0e-12 | 16 | 1.0e-03 | 1.1e-09 | 3.3e-09 | 8.1e-10 | 4.9e-10 | 4.9e-10 | 1.8e-09 |
| 1.0e-12 | 16 | 1.0e-02 | 8.8e-11 | 3.4e-10 | 7.5e-11 | 4.0e-11 | 4.0e-11 | 1.9e-10 |
| 1.0e-12 | 16 | 1.0e-01 | 9.9e-12 | 3.9e-11 | 7.4e-12 | 5.5e-12 | 5.4e-12 | 1.7e-11 |
| 1.0e-12 | 16 | 1.0e+00 | 1.1e-12 | 3.4e-12 | 1.0e-12 | 5.1e-13 | 5.1e-13 | 1.9e-12 |
| 1.0e-06 | 5 | 1.0e-06 | 2.7e+00 | 1.2e+00 | 8.2e-01 | 7.8e-01 | 7.8e-01 | 1.1e+00 |
| 1.0e-06 | 5 | 1.0e-05 | 2.6e-01 | 1.0e+00 | 1.2e-01 | 1.0e-01 | 1.0e-01 | 4.5e-01 |
| 1.0e-06 | 5 | 1.0e-04 | 3.8e-02 | 1.1e+00 | 1.1e-02 | 1.0e-02 | 1.0e-02 | 4.7e-02 |
| 1.0e-06 | 5 | 1.0e-03 | 2.9e-03 | 1.0e+00 | 9.4e-04 | 9.3e-04 | 9.3e-04 | 3.8e-03 |
| 1.0e-06 | 5 | 1.0e-02 | 2.9e-04 | 1.1e+00 | 1.2e-04 | 9.2e-05 | 9.2e-05 | 4.0e-04 |
| 1.0e-06 | 5 | 1.0e-01 | 2.7e-05 | 1.0e+00 | 9.6e-06 | 8.7e-06 | 8.7e-06 | 3.0e-05 |
| 1.0e-06 | 5 | 1.0e+00 | 3.5e-06 | 1.2e+00 | 1.5e-06 | 1.1e-06 | 1.0e-06 | 3.3e-06 |
| 1.0e-06 | 16 | 1.0e-06 | 1.0e+00 | 1.2e+00 | 6.6e-01 | 4.9e-01 | 4.9e-01 | 1.1e+00 |
| 1.0e-06 | 16 | 1.0e-05 | 9.7e-02 | 3.2e-01 | 7.9e-02 | 4.8e-02 | 4.8e-02 | 2.1e-01 |
| 1.0e-06 | 16 | 1.0e-04 | 9.7e-03 | 4.4e-02 | 7.2e-03 | 4.2e-03 | 4.2e-03 | 1.9e-02 |
| 1.0e-06 | 16 | 1.0e-03 | 9.5e-04 | 3.9e-03 | 7.9e-04 | 4.4e-04 | 4.4e-04 | 1.6e-03 |
| 1.0e-06 | 16 | 1.0e-02 | 1.0e-04 | 3.9e-04 | 6.5e-05 | 4.7e-05 | 4.7e-05 | 1.6e-04 |
| 1.0e-06 | 16 | 1.0e-01 | 9.9e-06 | 3.4e-05 | 8.4e-06 | 4.8e-06 | 4.8e-06 | 1.6e-05 |
| 1.0e-06 | 16 | 1.0e+00 | 1.1e-06 | 4.7e-06 | 9.6e-07 | 4.8e-07 | 4.8e-07 | 2.2e-06 |

- Centroid Procrustes is preferred. It returns an isometry and its error grows like noise/separation.
- Unconstrained least squares is **not** an isometry. At noise 1e-6 it scales like Procrustes, a few times worse. At noise 1e-12 and small separation it degrades much faster (about 1/separation²), which is what solving the normal equations in floating point would do.
- Held-out error far from the landmarks grows with distance: a transition fitted on a tight cluster is only as good as the region it was observed in.

## A failed first repair

Applying the exact construction directly to noisy data (`reflections_fp64`) failed. A follow-up diagnostic shows when: every difference left after alignment is noise, and reflecting it is arbitrary but still flips the determinant.

| landmarks | share of trials failed (noise 1e-12, proper true transform) |
|---|---|
| 3 | 100.0% |
| 4 | 0.0% |
| 5 | 100.0% |
| 6 | 0.0% |
| 7 | 100.0% |
| 8 | 0.0% |
| 15 | 100.0% |
| 16 | 0.0% |
| 17 | 100.0% |

Odd counts always fail; even counts from four up recover. The repair reflects the worst remaining landmark first and stops at the noise floor (`reflections_pivoted`).
It works but stays behind Procrustes, badly so at the smallest separations.

## Cycle audits

Spanning-forest gauge, then the full matrix residual of every other transition.

| frames | injected defect | where | witnesses | determinant sees it | origin point sees it | full residual sees it | suspects | true edge among them |
|---|---|---|---|---|---|---|---|---|
| 8 | reflection | chord | 1 | True | True | True | 5 | True |
| 8 | reflection | tree_edge | 1 | True | True | True | 5 | True |
| 8 | rotation | chord | 1 | False | False | True | 2 | True |
| 8 | rotation | tree_edge | 1 | False | True | True | 5 | True |
| 8 | boost | chord | 1 | False | True | True | 5 | True |
| 8 | boost | tree_edge | 1 | False | True | True | 2 | True |
| 32 | reflection | chord | 1 | True | True | True | 4 | True |
| 32 | reflection | tree_edge | 1 | True | True | True | 2 | True |
| 32 | rotation | chord | 1 | False | True | True | 4 | True |
| 32 | rotation | tree_edge | 5 | False | True | True | 1 | True |
| 32 | boost | chord | 1 | False | True | True | 2 | True |
| 32 | boost | tree_edge | 2 | False | True | True | 2 | True |
| 128 | reflection | chord | 1 | True | True | True | 1 | True |
| 128 | reflection | tree_edge | 1 | True | True | True | 4 | True |
| 128 | rotation | chord | 1 | False | True | True | 2 | True |
| 128 | rotation | tree_edge | 1 | False | True | True | 2 | True |
| 128 | boost | chord | 1 | False | True | True | 4 | True |
| 128 | boost | tree_edge | 1 | False | True | True | 3 | True |

A determinant check sees only reflections. Checking one representative point depends on the gauge and can miss a rotation.
A consistent loop of 200 frames audited with no witness in 82 ms, gauge entries up to 38 bits.

## What a witness can and cannot name

745 single faults on 60 random networks: the suspect set differed from the faulty edge's series class 0 times
(373 were unique; 113 of 113 faults on bridges were silent; two cancelling faults gave 0 witnesses).
See derivations, result 2. **A witness never names a single culprit unless the network's cycles do.**

## Disagreement that is not a contradiction

With one shared landmark, many transitions meet each pairwise contract. An arbitrary choice produced 1 cycle witness; another admissible choice produced 0.
An underdetermined overlap must be reported as underdetermined. In curved space a loop of translations also rotates:

| triangle leg | loop rotation angle | triangle area | origin displacement |
|---|---|---|---|
| 0.1 | 0.004991668092 | 0.004991668092 | 3.1e-17 |
| 0.5 | 0.119826719131 | 0.119826719131 | 1.1e-16 |
| 1.0 | 0.420783961638 | 0.420783961638 | 3.2e-15 |
| 2.0 | 1.051205985936 | 1.051205985936 | 5.1e-13 |
