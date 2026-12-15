# TR01-R02-PRECISION-FRONTIER-V01 · Where each evaluation fails

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: measured; boundaries stated. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Boundaries found (from the rapidity atlas)
1. **Uncompiled FP64 (O2)**: fails the 10⁻⁶ criterion from n = 8 (q = 0.5) and n = 8 (q = 0.9) on collinear words; non-finite from n = 256 (q = 0.5) and at the larger NC cases.
2. **p-chart compile (O3)**: fails from n = 16 (q = 0.5) and n = 8 (q = 0.9).
3. **Naive norm (O3Rn)**: non-finite on the non-cancelling cases from the point the coordinates overflow (a squared coordinate exceeds the double range once the distance is above about 355); on NC-q0.9 it is 1 ok / 1 pass / 2 non-finite / 2 refused.
4. **Scaled norm + rapidity (O3R)**: passes every collinear case; refuses the rapidity overflow (total τ above about 709.8) with an explicit status, never a number. On NC-q0.9 it is 3 ok / 3 pass / 0 non-finite / 2 refused; max rel. err. over ok 3.86e-15.
5. **Silent zero (found and fixed)**: the first scaled norm used `f64::max`, which ignores NaN, so a NaN vector returned a zero norm. The uncompiled rapidity observer then reported relative error 1.0 on overflowing cases. Fixed: NaN is rejected explicitly and pinned by test a09.

## Adaptive precision (interval study, 42 fixtures)
Conditioning-aware rule: largest precision used 1014 digits; worst relative error against the exact reference 1.00e-16; silent wrong results 0.

## Naive two-precision rule (unsound, kept as a control)
Naive rule (stop when two successive precisions agree): 3 silent wrong results among 42 fixtures. Agreement of two precisions is not a certificate.

## Not reached
Distances beyond the rapidity overflow are refused, not evaluated. No extended exponent range was implemented.
