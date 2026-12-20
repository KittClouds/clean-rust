# TR01-R02-TRANSFORMATION-COMPILER-V01 · Word compiler and collinear composition

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: measured; two compilation spaces compared. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Rules
Adjacent-only rewriting: identity removal; adjacent exact inverse cancellation; adjacent collinear boost merging; adjacent rotation multiplication. No reordering and no cancellation across intervening generators.

Two spaces for collinear merging:
- **p-chart** (`compile.rs`): p ⊕ q = (p+q)/(1+pq); refused (boosts kept separate) when the merged radius reaches 1 − 10⁻¹².
- **rapidity** (`rapidity.rs`): rapidities add with the sign of the axis dot product; refused when cosh τ is not finite.

## Collinear cancellation family, relative error against the exact rational reference
Largest word per fixture group, from `results/rapidity-atlas-v2.jsonl`.

### q = 0.5 (n = fixture parameter)
| n | O2 | O3 | O3R (rapidity) | O4 (light-cone) |
|---|---|---|---|---|
| 8 (word 17) | 5.32e-04 | 1.21e-07 | 6.98e-10 | 9.09e-13 |
| 16 (word 33) | 7.65e+04 | 8.84e-04 | 6.98e-10 | 2.34e-10 |
| 32 (word 65) | 1.77e+07 | 1.19e+01 | 6.98e-10 | 6.99e-10 |
| 40 (word 81) | 2.65e+07 | 1.90e+01 | 6.98e-10 | 1.17e-09 |
| 64 (word 129) | 5.47e+07 | 2.83e+01 | 6.98e-10 | 1.17e-09 |
| 128 (word 257) | 1.28e+08 | 4.48e+01 | 6.98e-10 | 3.73e-09 |
| 256 (word 513) | nonfinite | 4.48e+01 | 1.42e-08 | 7.68e-09 |
| 512 (word 1025) | nonfinite | 4.48e+01 | 4.40e-08 | 1.40e-08 |

### q = 0.9
| n | O2 | O3 | O3R (rapidity) | O4 (light-cone) |
|---|---|---|---|---|
| 8 (word 17) | 2.52e+05 | 1.37e-01 | 1.40e-09 | 9.09e-13 |
| 32 (word 65) | 2.52e+05 | 9.98e-01 | 2.33e-09 | 2.32e-10 |
| 128 (word 257) | 2.52e+05 | 6.89e+00 | 2.33e-09 | 1.17e-10 |
| 256 (word 513) | nonfinite | 6.89e+00 | 2.75e-08 | nonfinite |

**Measured thresholds (pass criterion 10⁻⁶).** Uncompiled O2 first fails at n = 8 (q = 0.5) and n = 8 (q = 0.9). The p-chart O3 first fails at n = 16 (q = 0.5) and n = 8 (q = 0.9). The rapidity compile O3R passes every collinear case (8 ok / 8 pass / 0 non-finite / 0 refused; max rel. err. over ok 4.40e-08; q = 0.9: 4 ok / 4 pass / 0 non-finite / 0 refused; max rel. err. over ok 2.75e-08).

## Mechanism for the p-chart failure (derived; consistent with the table)
The merged displacement stays inside the ball, so the residual rapidity is recovered as a difference of large quantities; with |p| = tanh(nτ/2), 1/(1−|p|²) grows roughly like e^(nτ). The rapidity compile never forms that quotient. Its only error is the summed rounding of the rapidities (unit test: absolute residual 1.3·10⁻¹⁵ for n = 200).

## Non-cancelling family
The rapidity compile refuses the overflow at total τ above about 709.8: 3 ok / 3 pass / 0 non-finite / 2 refused; max rel. err. over ok 3.86e-15. Refused rows carry the τ value, e.g. `refused:overflow(tau=753.776)` at n = 256 (q = 0.9).

## Tests
52 Rust tests passed (11 library unit, 30 controls, 11 adversarial). The rapidity cancellation unit test tolerance was set to 10⁻¹³ after the measured residual 1.3·10⁻¹⁵ exceeded the first 10⁻¹⁵ assertion. The atlas pass criterion was not changed.

## Not done
No rigorous rounding analysis of the point compiler is claimed; rigorous enclosures are reported in the certificate deliverable.
