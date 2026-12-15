# GEN-04 Developmental V02 — Run Summary

- Disposition: `DEVELOPMENTAL_SYNTHETIC_KNOWN_EXPOSURE_NOT_INDEPENDENT_QUALIFICATION`
- Run: `gen04-dev-v02-mechanism-discrimination-20261129`
- Worlds / families / queries: 120 / 600 / 1200
- Case rows: 43,200; expected 43,200 (120 × 10 × 6 × 6).
- Input SHA-256: `e53146a789f92e100309e38860b57861860fa661956d35f7340fecc68b7319aa`
- Manifest SHA-256: `2757e73bc9c5f2c2895bca9423579c4fd2ca688ff0bc3b117885168f6f0e3b40`
- Execution report SHA-256: `664a1e9af69639392d1977fa68e33aec973afc8810624a5e5d2d39d020c48d15`
- Allocator controls: positive=True, free=True
- Inferential classifications emitted: `False`

## NominalPrimary arm summary

| Arm | Complete delivery | Pool complete | Menu complete | Feasible | p95 latency (ns) | Status counts |
|---|---:|---:|---:|---:|---:|---|
| OPT-DEV-ORD | 0.750 | 0.800 | 0.750 | 0.800 | 21600 | {'Complete': 900, 'A3IncompleteGoldTruth': 240, 'P4RankingFailure': 60} |
| OPT-DEV-ORD+META | 0.750 | 0.760 | 0.750 | 0.800 | 21800 | {'Complete': 900, 'A3IncompleteGoldTruth': 240, 'P3AcquisitionOrCandidateRecallFailure': 48, 'P4RankingFailure': 12} |
| OPT-DEV-POOLED | 0.750 | 0.800 | 0.750 | 0.800 | 54000 | {'Complete': 900, 'A3IncompleteGoldTruth': 240, 'P4RankingFailure': 60} |
| OPT-DEV-POOLED+META | 0.750 | 0.760 | 0.750 | 0.800 | 51000 | {'Complete': 900, 'A3IncompleteGoldTruth': 240, 'P3AcquisitionOrCandidateRecallFailure': 48, 'P4RankingFailure': 12} |
| OPT-GEN | 0.753 | 0.800 | 0.753 | 0.800 | 53300 | {'Complete': 904, 'A3IncompleteGoldTruth': 240, 'P4RankingFailure': 56} |
| OPT-GEN+META | 0.753 | 0.760 | 0.753 | 0.800 | 52500 | {'Complete': 904, 'A3IncompleteGoldTruth': 240, 'P3AcquisitionOrCandidateRecallFailure': 48, 'P4RankingFailure': 8} |

## Main interpretation limits

Frozen arms are bundled, not factorial. OPT-GEN versus OPT-DEV-POOLED adds M05.2 while sharing M01/M04.1/M06.2. OPT-DEV-ORD+META versus OPT-DEV-ORD isolates M06.1 from the naked incumbent. Pooled-vs-ORD contrasts jointly change M01/M04.1/M06.2; they do not separately identify those three effects.

The coordinator reviewed V01 aggregate and case-level diagnostics. V02 is developmental, not an independent qualification set; V02 case construction used no V02 contender outputs or measured advantage.

Detailed mechanism-condition, family, resource and guard rows are in the companion JSON.
