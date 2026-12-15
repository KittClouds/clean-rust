# Candidate Selection and Orientation Atlas

The exact V03 candidate menus are unchanged. Both orientations are represented when the unordered pair is present; no pair was added from gold labels.

## Fixed menu

| Stage | Rows | Denominator |
|---|---:|---:|
| Both gold operands present | 554 | 556 |
| Gold unordered pair in top-five menu | 540 | 556 |
| Gold pair absent from menu | 16 | 556 |
| Gold pair has both orientations once admitted | 540 | 540 admitted pairs |

There are 2 rows where both gold operands are not available and 14 further rows where both operands exist but their pair is not retained in the fixed top-five menu. Exact binding scores count all 16 as errors because the correct class is unavailable.

## Factorized-reader decomposition

| Seed | Reader | Correct unordered pair | Conditional orientation correct | Exact ordered address |
|---|---|---:|---:|---:|
| 20261202 | E0 | 408/556 (73.38%) | 394/408 (96.57%) | 394/556 (70.86%) |
| 20261202 | E1 | 377/556 (67.81%) | 319/377 (84.62%) | 319/556 (57.37%) |
| 20261202 | E2 | 372/556 (66.91%) | 336/372 (90.32%) | 336/556 (60.43%) |
| 20261202 | E3 | 372/556 (66.91%) | 336/372 (90.32%) | 336/556 (60.43%) |
| 20261203 | E0 | 407/556 (73.20%) | 394/407 (96.81%) | 394/556 (70.86%) |
| 20261203 | E1 | 391/556 (70.32%) | 295/391 (75.45%) | 295/556 (53.06%) |
| 20261203 | E2 | 350/556 (62.95%) | 324/350 (92.57%) | 324/556 (58.27%) |
| 20261203 | E3 | 350/556 (62.95%) | 324/350 (92.57%) | 324/556 (58.27%) |

E0's errors are concentrated in unordered-pair selection: once its chosen pair is correct, orientation is correct on 394/408 and 394/407 rows. E1/E2/E3 change both pair selection and conditional orientation. The fixed menu itself caps the attainable exact score at 540/556 (97.1%) on this population; this is an analytical ceiling, not a model target.

Legacy pair/orientation breakdown is in V03-DIAGNOSTICS-V01.json. The top-one control is not a learned reader.
