# TR01-R02-FRAME-ANATOMY-V01 · Frame anatomy and frame contracts

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: measured; the frame contract is stated per edge. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Contracts
- **O+(1,m)**: time-orientation-preserving Lorentz transformations, reflections (det −1) included.
- **SO+(1,m)**: det +1 only. A det −1 edge is refused by this contract and is never labelled SO+.

## Census of the GF02 H0-SCALE edges (exhaustive)
Non-root edges: 8,487.

| class (GF02 edge, as constructed) | count |
|---|---|
| SO+ (det +1) | 1,850 |
| O+ reflection (det −1), refused by the SO+ contract | 6,637 |

The SO+ edges are exactly the direction e1 edges (1,850), where the Householder factor is the identity.

**Correction to the checkpoint.** The checkpoint reported that all sampled GF02 edges were reflections. That was a 1,600-edge sample containing no direction-e1 edge. The exhaustive census above replaces it.

## Oriented variant (H·F construction, orientation-preserving by design)
Under the oriented construction, 1,850 of 8,487 edges remain reflections. The oriented construction therefore does **not** make every edge SO+; the sign gauge below does.

## Sign gauge (SO+ on every edge)
H_v = diag(1,…,1,±1), chosen top-down so that G'_v = H_parent⁻¹ G_v H_v has det +1.
- Gauge sign flips: 4,218.
- Edges SO+ after the gauge: 8,487 of 8,487.
- Max Lorentz residual of the gauge matrices: 0.00e+00.

## Distance invariance under the gauge
With non-origin local points (a control with origin points would be trivially fixed by the gauge):
20,000 sampled pairs; max absolute difference 0.00e+00; largest distance seen 20.414.

## GF02 edge equivalence
Literal transcription of GF02's apply_edge against the GF03 edge on 1,600 sampled edges: worst relative action difference 1.63e-14.

## Orientation experiment: not reproduced
The scientist's reference grandchild separation is 1.131273. Our parameters are our own (the exact fixture was not recovered). Our child origins coincide (separation 0.0); our grandchild separation is 1.6806997724280035. The qualitative phenomenon (identical child origin, different descendant position) is reproduced; the numerical value is not.

## Mechanisms
- Supported: GF02's edge is an O+ reflection whenever the direction is not e1; the SO+ subset is exactly the e1 edges.
- Supported: the sign gauge makes every edge SO+ and preserves the pairwise distances tested.
- Not tested: holonomy of parallel transport (a different object from the passive gauge); non-diagonal gauges; dimensions other than 8.
