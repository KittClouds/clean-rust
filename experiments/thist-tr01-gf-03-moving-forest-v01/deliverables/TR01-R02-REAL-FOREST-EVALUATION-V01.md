# TR01-R02-REAL-FOREST-EVALUATION-V01 · Real GF02 heading trees: aggregate and pairwise

Campaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.

Status: aggregate distortion reproduced; pairwise parity not established. Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified.


## Trees (external data; custody in `manifests/EXTERNAL-DATA-CUSTODY.json`)
- H0-SCALE joined tree: 8,488 nodes including one synthetic root; exhaustive pairs 36,018,828 (expected 36,018,828).
- H0 joined tree: 951 nodes; exhaustive pairs 451,725 (expected 451,725).

## Aggregate distortion (reproduction of the GF02 aggregate)
| tree | GF03 max/min ρ | GF02 recorded | difference |
|---|---|---|---|
| H0-SCALE | 1.7184079630029929 | 1.7184079630029918 | 1.11e-15 |
| H0 | 1.4615164302533956 | 1.4615164302533956 | 0.00e+00 |

ρ_min on H0-SCALE: 0.5819339886277394 (GF02 0.5819339886277396; difference -2.22e-16).

**This is an aggregate reproduction**, the GF02 distortion recomputed by the GF03 observer on the same tree. It is not pairwise parity.

## Pairwise parity: not established
No per-pair GF02 output was retained, so pairwise parity with GF02 on the real trees is **not** verified. The pairwise evidence available is: the exhaustive small-tree comparison from the checkpoint, and the edge-level comparison (worst relative action difference 1.63e-14 on sampled edges).

## Class structure (H0-SCALE)
Ancestor–descendant 30,164; same-document non-ancestor 118,539; cross-document 35,870,125. Collisions below 10⁻¹²: 0. Expanded pairs above 10⁻⁹: 0.

## Timing (wall-clock, not a benchmark)
Mean per pair 572.0 ns over 36,018,828 pairs (20.6 s).
