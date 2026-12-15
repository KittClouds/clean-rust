# Relational Causal Interventions

Frozen-checkpoint interventions use the opened CONFIRM development population. Weights, menus and source features remain unchanged; these are diagnostic ablations, not new trained readers.

| Seed / arm | Intact rows / families | Independent removed | Joint removed | Orientation reversed | Magnitude-sham | Candidate order permuted |
|---|---:|---:|---:|---:|---:|---:|
| 20261202/E0 | 394/556 · 64/120 | 0/556 · 0/120 | 394/556 · 64/120 | 14/556 · 0/120 | 192/556 · 3/120 | 394/556 · 64/120 |
| 20261202/E1 | 319/556 · 48/120 | 272/556 · 22/120 | 318/556 · 57/120 | 58/556 · 2/120 | 183/556 · 2/120 | 319/556 · 48/120 |
| 20261202/E2 | 336/556 · 58/120 | 265/556 · 34/120 | 291/556 · 49/120 | 36/556 · 0/120 | 182/556 · 3/120 | 336/556 · 58/120 |
| 20261202/E3 | 336/556 · 58/120 | 265/556 · 34/120 | 291/556 · 49/120 | 36/556 · 0/120 | 182/556 · 3/120 | 336/556 · 58/120 |
| 20261203/E0 | 394/556 · 64/120 | 0/556 · 0/120 | 394/556 · 64/120 | 13/556 · 0/120 | 217/556 · 6/120 | 394/556 · 64/120 |
| 20261203/E1 | 295/556 · 51/120 | 304/556 · 39/120 | 319/556 · 60/120 | 96/556 · 2/120 | 210/556 · 3/120 | 295/556 · 51/120 |
| 20261203/E2 | 324/556 · 50/120 | 297/556 · 35/120 | 281/556 · 47/120 | 26/556 · 0/120 | 191/556 · 3/120 | 324/556 · 50/120 |
| 20261203/E3 | 324/556 · 50/120 | 297/556 · 35/120 | 280/556 · 47/120 | 26/556 · 0/120 | 191/556 · 3/120 | 324/556 · 50/120 |

Removing independent role scores collapses E0 to 0/556 ordered-address rows. Candidate-order permutation leaves aggregate endpoints unchanged. Reversing orientation and replacing its sign with a matched-magnitude random sign sharply reduces performance. Joint-score removal is reader-dependent: it improves E1 family completion in both seeds (48→57 and 51→60) while row accuracy is mixed; it reduces E2/E3 exact rows and complete families. This shows the joint term's value depends on its orientation interface, not a uniform benefit.

E3 and E2 have identical hard predictions on the opened evaluation rows despite slightly different learned parameters. The consistency loss was small; this comparison does not establish that family consistency is generally ineffective.

Interaction layer effective rank entropy, candidate-level score correlations, and target/non-target score distributions are recorded in RELATIONAL-INTERVENTIONS-V01.json. A true lexical-renaming intervention was not run because it would require prohibited new backbone feature extraction. No lexical invariance claim is made.
