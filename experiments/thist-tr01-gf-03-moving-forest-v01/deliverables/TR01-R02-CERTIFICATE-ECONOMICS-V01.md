# TR01-R02-CERTIFICATE-ECONOMICS-V01 · Outward-rounded intervals, adaptive precision and cost

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: measured; containment verified; usefulness stated. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Enclosure rules (Python harness, `scripts/interval_adaptive.py`)
- Outward rounding by one ulp per IEEE operation (+, −, ×, ÷, sqrt), `math.nextafter`.
- cosh, sinh, asinh, atanh are **not certified**: widened by 8 ulps as an assumption about the C library (declared in the output as `IEEE + - * / sqrt widened 1 ulp outward per operation; cosh/sinh/asinh/atanh widened 8 ulps (assumption, not certified libm)`).
- Interval rapidity compile merges only exactly parallel displacements (exact Fraction test on the binary64 inputs). Declared as `exact Fraction parallel test on the binary64 displacements`.

## Containment
Containment failures against the exact value: I-P 0; I-R 0. Any failure would be a bug; there were none.

## Usefulness (of 42 fixtures; useful = relative width ≤ 10⁻⁶ and contains the exact value)
| observer | useful | wide (contains, not useful) | refused |
|---|---|---|---|
| I-P (uncompiled product) | 20 | 13 | 9 |
| I-R (rapidity compiled) | 25 | 12 | 5 |

## Pairwise decisions (ScoreObservation use)
A disjoint pair of enclosures gives a resolved order; each resolved order was checked against the exact order.

| observer | pairs | resolved | unresolved (fallback to exact comparison) | wrong resolved |
|---|---|---|---|---|
| I-P | 473 | 304 | 169 | 0 |
| I-R | 561 | 540 | 21 | 0 |

The pair universes differ, so the rows are not compared pair for pair.

## Adaptive precision
| rule | silent wrong results | agreed (of 42) |
|---|---|---|
| naive (two successive precisions agree) | 3 | 41 |
| conditioning-aware (start at log10 growth + 30 digits) | 0 | 33 |

## Cost (wall-clock, one machine, not a benchmark claim)
Total seconds over all fixtures: I-P 0.421; I-R 0.385; naive adaptive 3.348; conditioned adaptive 3.869.

## Limits
- FP64 enclosures only; the transcendental widening is an assumption.
- The conditioning-aware rule is heuristic and was checked against the exact reference, not proven.
- Interval arithmetic is not implemented in the Rust crate; interval results come from the Python harness.
