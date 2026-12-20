# Reader Complementarity Report

The legacy C/D row patterns are R4/C/D correctness bits. These tables make the disagreement direction explicit.

| Seed | C correct, D wrong | D correct, C wrong | Both correct | Both wrong |
|---|---:|---:|---:|---:|
| 20261202 | 26 | 17 | 268 | 245 |
| 20261203 | 34 | 15 | 273 | 234 |

The paired family table is in FAMILY-ERROR-ANATOMY.md. D gains 11 families in seed 20261202 and six net families in seed 20261203, while losing 9 and 19 exact rows. This is consistent with a more polarized error pattern: D moves additional families to 4/4 but does not preserve C's scattered correct rows in many incomplete families.

| Seed | Reader | MATCH | SWAP | MISMATCH_CTX | MISMATCH_ENT |
|---|---|---:|---:|---:|---:|
| 20261202 | C | 94/120 | 61/116 | 72/160 | 67/160 |
| 20261202 | D | 87/120 | 71/116 | 66/160 | 61/160 |
| 20261203 | C | 99/120 | 63/116 | 77/160 | 68/160 |
| 20261203 | D | 88/120 | 72/116 | 67/160 | 61/160 |

The variant denominators are 120 MATCH, 116 SWAP, 160 MISMATCH_CTX, and 160 MISMATCH_ENT (556 total). D is higher on SWAP in both seeds and lower on the other three variants. This supports a construction-specific trade-off, not a claim that D generally understands relations better.

Oracle unions are retained only as analytical headroom in V03-DIAGNOSTICS-V01.json; no gold-dependent routing was used.

## Three-reader overlap and candidate limits

Correctness is compared on the same 556 role-scorable rows in each seed.

| Seed | R4/C/D all correct | C and/or D correct, R4 wrong | All three wrong | C correct, D wrong | D correct, C wrong | Gold ordered pair absent |
|---|---:|---:|---:|---:|---:|---:|
| 20261202 | 243 | 42 | 186 | 26 | 17 | 16/556 |
| 20261203 | 245 | 49 | 170 | 34 | 15 | 16/556 |

The 16 absent-gold-pair rows are candidate-menu failures, not reader orientation errors. On the 540 rows where the gold unordered pair was present, any remaining exact misses are downstream pair selection or orientation. No gold-dependent routing was used.
