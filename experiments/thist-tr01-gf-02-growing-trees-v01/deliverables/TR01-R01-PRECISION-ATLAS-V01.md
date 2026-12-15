# TR01-R01-PRECISION-ATLAS-V01

**Coordinate representations against a high-precision reference**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

Caterpillar trees of depth 4–128, dimensions 2 and 8, τ 0.5–4, 60 pairs each (deepest structures plus random). Truth: an independent mpmath composition of the same edge frames with precision scaled to the path length. This measures representation and arithmetic error, not construction error.

## Maximum absolute distance error, dim 2 (✗ = pairs returned non-finite)

| depth | τ | root radius | local_f64 | local_f32 | global_poincare_f64 | global_poincare_f32 | global_lorentz_f64 | global_lorentz_f32 |
|---|---|---|---|---|---|---|---|---|
| 4 | 0.5 | 1.6 | 6.7e-16 | 2.3e-07 | 6.7e-16 | 1.9e-07 | 6.7e-16 | 1.8e-06 |
| 4 | 1 | 3.27 | 8.9e-16 | 3.4e-07 | 2.0e-15 | 6.5e-07 | 6.2e-15 | 9.7e-06 |
| 4 | 2 | 6.88 | 8.9e-16 | 5.7e-07 | 3.7e-14 | 5.0e-06 | 1.2e-12 | 9.6e-04 |
| 4 | 4 | 14.7 | 1.8e-15 | 7.3e-07 | 1.1e-10 | 6.1e-02 | 2.2e-07 | 8.0e+00 |
| 8 | 0.5 | 2.97 | 4.4e-16 | 3.9e-07 | 1.8e-15 | 4.0e-07 | 4.4e-14 | 1.8e-05 |
| 8 | 1 | 6.12 | 8.9e-16 | 5.1e-07 | 1.9e-14 | 7.2e-06 | 2.4e-12 | 1.0e-03 |
| 8 | 2 | 12.9 | 1.8e-15 | 9.5e-07 | 4.0e-11 | 9.6e-03 | 8.3e-08 | 4.0e+00 |
| 8 | 4 | 28 | 3.6e-15 | 1.6e-06 | 6.7e-05 | 8.0e-01 (37✗) | 1.1e+01 | 1.8e+01 |
| 16 | 0.5 | 5.8 | 8.9e-16 | 6.3e-07 | 2.0e-14 | 5.3e-06 | 4.2e-12 | 2.6e-03 |
| 16 | 1 | 11.9 | 1.8e-15 | 9.6e-07 | 1.0e-11 | 2.5e-03 | 5.7e-08 | 3.9e+00 |
| 16 | 2 | 25 | 3.6e-15 | 1.1e-06 | 2.8e-06 | 1.6e+00 (31✗) | 8.4e+00 | 2.8e+01 |
| 16 | 4 | 54.8 | 7.1e-15 | 2.6e-06 | 1.3e+01 (30✗) | 7.6e-01 (49✗) | 6.4e+01 | 3.7e+01 (17✗) |
| 32 | 0.5 | 11.5 | 1.8e-15 | 1.2e-06 | 8.5e-12 | 2.0e-03 | 2.6e-07 | 4.1e+00 |
| 32 | 1 | 23.4 | 3.6e-15 | 1.6e-06 | 1.4e-06 | 5.4e+00 | 6.8e+00 | 1.5e+01 |
| 32 | 2 | 49.2 | 7.1e-15 | 4.7e-06 | 5.8e+00 (25✗) | 1.4e-01 (56✗) | 5.6e+01 | 3.7e+01 (13✗) |
| 32 | 4 | 108 | 1.4e-14 | 1.0e-05 | 7.1e+01 (52✗) | all non-finite | 1.7e+02 | 1.1e+02 (11✗) |
| 64 | 0.5 | 22.9 | 3.6e-15 | 2.0e-06 | 9.2e-07 | 4.5e-01 (29✗) | 7.1e+00 | 1.5e+01 |
| 64 | 1 | 46.5 | 7.1e-15 | 4.2e-06 | 4.8e+00 (24✗) | 2.8e+01 | 5.3e+01 | 6.6e+01 (2✗) |
| 64 | 2 | 97.7 | 1.4e-14 | 1.0e-05 | 4.8e+01 (46✗) | 1.7e-06 (58✗) | 1.4e+02 | 9.7e+01 (8✗) |
| 64 | 4 | 215 | 2.8e-14 | 1.7e-05 | 1.4e+02 (55✗) | 6.2e-02 (58✗) | 3.9e+02 | 2.1e+02 (1✗) |
| 128 | 0.5 | 45.6 | 7.1e-15 | 5.0e-06 | 8.2e+00 (18✗) | 6.2e-01 (55✗) | 4.2e+01 | 5.4e+01 (2✗) |
| 128 | 1 | 92.7 | 1.4e-14 | 6.6e-06 | 5.3e+01 (44✗) | 7.4e+01 | 1.5e+02 | 9.2e+01 (10✗) |
| 128 | 2 | 195 | 2.8e-14 | 1.7e-05 | 1.6e+02 (51✗) | all non-finite | 3.5e+02 | 1.9e+02 (2✗) |
| 128 | 4 | 429 | 5.7e-14 | 2.9e-05 | 9.8e+01 (59✗) | all non-finite | 4.8e+02 (14✗) | 4.3e+02 |

## Worst case over all 48 configurations

| representation | max |Δd| | worst rank-inversion rate |
|---|---|---|
| local_f64 | 5.7e-14 | 0 |
| local_f32 | 5e-05 | 0 |
| global_poincare_f64 | 2.6e+02 | 0.6 |
| global_poincare_f32 | 74 | 0.618 |
| global_lorentz_f64 | 5.3e+02 | 0.8 |
| global_lorentz_f32 | 4.6e+02 | 1 |

- **Local frames stay accurate at every depth tested** (radius up to 463), using a log-domain distance and rescaled composition.
- **Global coordinates lose accuracy as the radius grows and then fail outright:** f32 Poincaré points reach the boundary of the ball, and the textbook Lorentz `acosh(−⟨x,y⟩)` cancels. A higher-precision hyperboloid with a stable distance formula was not tested; the failure is of these representations, not of the hyperboloid model.
- The inherited `lorentz_tree` fixes 4 spatial dimensions; that is a limit of that code, not of the model. The reference here is dimension-general.

## Cost

| | local frames | global coordinates |
|---|---|---|
| mean time per pair distance (this CPU, release build, scalar code, not tuned) | 1494 ns (grows with path length) | 38 ns |
| bytes per node, 8-d | 76 general; 10 with a direction codebook (estimate, not implemented) | 64 (f64) |

Without a codebook, local frames cost more memory than global f64; their value is correctness at depth. Error growth with depth was measured, not bounded analytically.
