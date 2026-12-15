# TR01-R02-NEGATIVE-RESULTS-LEDGER-V01 · Negative and unresolved results

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: complete for this campaign. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


Negative results are retained. None is removed to improve a figure.

## Mechanisms that failed (measured)
1. Uncompiled FP64 on collinear words (O2): fails from n = 8 (q = 0.5); non-finite at the largest n.
2. p-chart compile of collinear words (O3): fails from n = 16 (q = 0.5) and n = 8 (q = 0.9).
3. Naive norm in the rapidity observer (O3Rn): non-finite on the non-cancelling cases where a coordinate overflows.
4. Naive two-precision adaptive rule: 3 silent wrong results.
5. Ordinary FP64 interval product (I-P): useful on 20 of 42 fixtures; wide or refused on the rest.
6. Silent zero from `f64::max` on NaN (found and fixed; pinned by test a09).

## Mechanisms not reproduced (scientist's reference values)
- Global-FP64 shared-prefix failure, 213.489 at depth 64: not reproduced; our shared-prefix family is milder.
- Orientation fixture grandchild separation 1.131273: not reproduced (ours 1.6806997724280035).
- Invalidator counts (17,982,636 / 18,036,192 / 6,485,511 / 29,533,317): not reproduced; our census is defined in the dependency deliverable.
- Reversal (about 25.09 at n = 16) and transverse conjugation 470.4271109357633 at n = 128: not replayed; the archive was not admitted.

## Deviations from the GO (declared)
- "Rigid isometry preserves internal and external pair distances": internal pairs only (subtree transport deliverable).
- IntrinsicErrorEnvelope: not implemented; interval enclosures are given instead (certificate deliverable).
- RationalScoreObserver as a Rust type: implemented as exact Fraction comparison in the Python harness.
- Root-fixed rotation boundary study as a bin: formula checked in a control; bin not written.
- Pairwise parity with GF02 on the real trees: not established.

## Blockers (custody)
- `thist_r02_reference.zip` (SHA-256 ae8620e34368d01293f57c7a597abcd230841d07e7693348bea4af17c256156f): not on this machine; not admitted; digest not verified.
- The D: data root is external to git.

## Test-count reconciliation
Final crate: 52 tests (11 library unit, 30 controls, 11 adversarial), all passing on the reproduction run. The checkpoint's earlier count was lower because the adversarial file and the contract and rapidity modules were added after it.

## Tolerance changes (declared)
Rapidity cancellation unit test: 10⁻¹⁵ → 10⁻¹³ after a measured absolute residual of 1.3·10⁻¹⁵. The atlas pass criterion (relative 10⁻⁶) was not changed.
