# TR01-R00-REPRODUCTION-RECEIPT-V01

**Reproduction of the historical rankings and coordinate parity**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

**Reproduction by a transcribed harness:** the method bodies of the found adapter were transcribed into `native/src/bin/r00_historical.rs` and run on the stored historical vectors with the inherited kernels; per-query metrics were compared with the recorded evaluation matrices. The original binary was not executed (it rewrites its own `reports/`). Ranked lists were never persisted historically, so equality is established on metrics, not on ranked IDs.

## Per-query metric equality

| corpus | method | queries | metric cells | mismatched | R@10 | nDCG@10 |
|---|---|---|---|---|---|---|
| H0 | geom_hybrid_interior | 20 | 100 | 0 | 0.76667 | 0.72976 |
| H0 | geom_poincare_c100 | 20 | 100 | 0 | 0.25083 | 0.25788 |
| H0 | geom_poincare_c200 | 20 | 100 | 0 | 0.25083 | 0.25221 |
| H0 | geom_poincare_c25 | 20 | 100 | 0 | 0.25083 | 0.25961 |
| H0 | geom_sphere_cosine | 20 | 100 | 0 | 0.77083 | 0.71760 |
| H0-SCALE | geom_cos_plus_depth_ctrl | 24 | 120 | 0 | 0.62500 | 0.55366 |
| H0-SCALE | geom_hybrid_interior | 24 | 120 | 0 | 0.61111 | 0.52557 |
| H0-SCALE | geom_poincare_c100 | 24 | 120 | 0 | 0.14583 | 0.16498 |
| H0-SCALE | geom_poincare_c200 | 24 | 120 | 0 | 0.14583 | 0.15555 |
| H0-SCALE | geom_poincare_c25 | 24 | 120 | 0 | 0.14583 | 0.16498 |
| H0-SCALE | geom_sphere_cosine | 24 | 120 | 0 | 0.58333 | 0.47760 |

Total: **1220 cells, 0 mismatched.** Packed-budget metrics were not compared (the token estimator was not re-implemented). H0 has no recorded cosine+depth row, so none is claimed.

## Coordinate and distance parity (hybrid arm)

| corpus | comparison | max |Δd| | identical ordered top-24 |
|---|---|---|---|
| H0 | original f32 kernel vs stable fp64 | 2.97e-07 | 20/20 |
| H0 | stable radial angular fp64 vs coordinates fp64 | 6.4e-08 | 20/20 |
| H0-SCALE | original f32 kernel vs stable fp64 | 3.28e-07 | 28/28 |
| H0-SCALE | stable radial angular fp64 vs coordinates fp64 | 1.01e-07 | 28/28 |

- 50-digit spot check of the FP64 reference (200 pairs per corpus): max error 2.22e-16.
- Stored coordinate norm against `tanh(h/2)`: max 1.92e-07.
- Radius clipping never occurred: largest document radius 0.3451, query radius 0.2.
- `1/(1+d)` and `exp(−d)` are monotone, so score normalisation cannot change a ranking.
