# DE-01 Decision-Cell Atlas

The native candidate constructs exact rational one-dimensional query atlases from pair crossings; the independent Python control recomputes boundary points and open-cell rankings. It preserves separate open intervals and exact crossing-point outputs.

| Control | Critical points incl. endpoints | Interior crossings | Boundary entries | Emitted cells |
|---|---:|---:|---:|---:|
| atlas-crossing-tie-v1 | 3 | 1 | 3 | 5 |
| atlas-duplicate-vector-v1 | 4 | 2 | 4 | 7 |
| atlas-order-only-v1 | 5 | 3 | 5 | 9 |

Cases cover a crossing with canonical tie ownership, duplicate vectors and an order-only change. The atlas is exact on the frozen bounded line domains. The campaign brief also requested bounded 2-D affine regions and conservative directional/box fields; those are **not implemented**. There is no arbitrary-dimensional region claim, and the 1-D atlas was not integrated into a prospective retention policy.

Independent decision-cell verification is included in `DE01-INDEPENDENT-REFERENCE-RESULTS-FINAL-V01.json`; the parity receipt records 3 checked atlas cases, zero mismatches.
