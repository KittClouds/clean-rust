# Family Error Anatomy

CONFIRM is opened V04 development material: 744 rows, 556 role-scorable rows, and 188 unresolved rows per seed. The two primary endpoints are reported separately.

## Row and complete-family outcomes

| Seed | Reader | Exact ordered rows | Complete four-variant families | 0/4 | 1/4 | 2/4 | 3/4 | 4/4 |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| 20261202 | R4 | 328/556 (58.99%) | 51/120 (42.50%) | 22 | 20 | 9 | 18 | 51 |
| 20261202 | Top1 | 237/556 (42.63%) | 36/120 (30.00%) | 54 | 10 | 3 | 17 | 36 |
| 20261202 | C | 294/556 (52.88%) | 49/120 (40.83%) | 37 | 13 | 12 | 9 | 49 |
| 20261202 | D | 285/556 (51.26%) | 60/120 (50.00%) | 51 | 7 | 2 | 0 | 60 |
| 20261202 | E0 | 394/556 (70.86%) | 64/120 (53.33%) | 20 | 11 | 6 | 19 | 64 |
| 20261202 | E1 | 319/556 (57.37%) | 48/120 (40.00%) | 33 | 18 | 1 | 20 | 48 |
| 20261202 | E2 | 336/556 (60.43%) | 58/120 (48.33%) | 26 | 17 | 9 | 10 | 58 |
| 20261202 | E3 | 336/556 (60.43%) | 58/120 (48.33%) | 26 | 17 | 9 | 10 | 58 |
| 20261203 | R4 | 337/556 (60.61%) | 51/120 (42.50%) | 21 | 18 | 11 | 19 | 51 |
| 20261203 | Top1 | 237/556 (42.63%) | 36/120 (30.00%) | 54 | 10 | 3 | 17 | 36 |
| 20261203 | C | 307/556 (55.22%) | 50/120 (41.67%) | 30 | 16 | 15 | 9 | 50 |
| 20261203 | D | 288/556 (51.80%) | 56/120 (46.67%) | 47 | 9 | 3 | 5 | 56 |
| 20261203 | E0 | 394/556 (70.86%) | 64/120 (53.33%) | 20 | 11 | 6 | 19 | 64 |
| 20261203 | E1 | 295/556 (53.06%) | 51/120 (42.50%) | 45 | 6 | 1 | 17 | 51 |
| 20261203 | E2 | 324/556 (58.27%) | 50/120 (41.67%) | 29 | 14 | 9 | 18 | 50 |
| 20261203 | E3 | 324/556 (58.27%) | 50/120 (41.67%) | 29 | 14 | 9 | 18 | 50 |

## Why C and D separate

| Seed | C pass / D pass | C fail / D pass | C pass / D fail | Both fail |
|---|---:|---:|---:|---:|
| 20261202 | 49 | 11 | 0 | 60 |
| 20261203 | 46 | 10 | 4 | 60 |

D's complete-family gain is concentrated: it has more families correct in all four variants, but also more families at 0/4 and fewer partially correct families. D is not uniformly better row by row. On the 556 role rows, C-only correct counts are 26 and 34; D-only correct counts are 17 and 15. The D gain on SWAP rows is offset by lower MATCH and mismatch-variant row accuracy.

## Population reconciliation

The 556 role-scorable rows comprise 480 rows in 120 complete four-variant families plus 76 rows across 15 incomplete families. These 76 rows do not enter the complete-square endpoint, but they remain in row accuracy and row-level paired analysis. The remaining 188 rows are unresolved and are reported separately.

Interpretation: these diagnostics explain the endpoint divergence descriptively; they do not establish a portable mechanism or independent generalization.
