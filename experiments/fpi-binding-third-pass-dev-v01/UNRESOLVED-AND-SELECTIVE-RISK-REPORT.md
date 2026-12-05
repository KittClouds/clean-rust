# Unresolved and Selective-Risk Report

The CONFIRM denominator is 188 unresolved rows per seed: 140 NO_OBSERVATION, 24 REPEATED_ID, and 24 ROLE_DELETION_CTRL. The first two types appeared in TRAIN; role deletion was intentionally absent from the fitted training population.

| Seed | Reader | No observation abstained | Repeated-ID false resolutions | Role-deletion false resolutions | Total false resolutions / 188 |
|---|---|---:|---:|---:|---:|
| 20261202 | E0 | 140/140 | 24/24 | 24/24 | 48/188 (25.53%) |
| 20261202 | E1 | 140/140 | 9/24 | 24/24 | 33/188 (17.55%) |
| 20261202 | E2 | 140/140 | 10/24 | 24/24 | 34/188 (18.09%) |
| 20261202 | E3 | 140/140 | 10/24 | 24/24 | 34/188 (18.09%) |
| 20261203 | E0 | 140/140 | 24/24 | 24/24 | 48/188 (25.53%) |
| 20261203 | E1 | 140/140 | 10/24 | 24/24 | 34/188 (18.09%) |
| 20261203 | E2 | 140/140 | 12/24 | 24/24 | 36/188 (19.15%) |
| 20261203 | E3 | 140/140 | 12/24 | 24/24 | 36/188 (19.15%) |

Every reader correctly abstained on all 140 no-observation rows. E0 falsely resolved all repeated-identity and role-deletion rows (48/188). E1 had 33/188 false resolutions; E2/E3 had 34/188 and 36/188 by seed. This creates a real accuracy/selectivity trade-off. No threshold was tuned after evaluation; the reported decisions use the fixed argmax rule.

Sixteen role-scorable rows had no gold class in the fixed menu. They count as exact-binding errors. Proper multiclass log loss/Brier omit only these undefined-target rows (728/744 denominator) and report the exclusion; top-label ECE treats their predictions as incorrect.

No reader is promoted. Unresolved-risk curves and calibration values remain in the full result JSON.
