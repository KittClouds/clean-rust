# Stage A: Exact Geometric & Combinatorial References (`A1..A4`)

## `A1`: Transported `GL(3,2)` Audit Pool (`28` Records, `3,276` Triples)
- Random blind expectation: `3.7011764705882353` (target `3.7011764705882353`, exact match `True`).
- Rank-selection & ordinary pooled known-rank expectation: `3.0` (`18.94%` reduction vs blind).
- Full-rank CDF (`t = 3..8`): `{'3': 0.5470085470085471, '4': 0.8314529914529916, '5': 0.9435897435897437, '6': 0.9828316610925307, '7': 0.9953177257525084, '8': 0.9988851727982163}` (enumerated `3/3276` full rank fraction `0.547008547`).

## `A2`: Cost-Weighted Basis (`1 + ((stage + dir) mod 3)` across `3,276` Triples)
- Brute-force minimum cost `3` vs Matroid greedy cost `3` (exact match `True`).

## `A3`: Exact 8-World Nonmyopic Scout-Plus-Probe Witness
- Scout direct target EIG: `0.0` bits; conditional probe EIG jump: `0.25 -> 1.0` bit (adaptive submodularity violated).
- Myopic target-EIG: `0.50` ident / `0.75` accuracy vs Scout+Probe `1.00` ident / `1.00` accuracy (exact Bayes DP ties).

## `A4`: `d=4` Rank-3 Singular Rescue
- Redundant direction rescue `0/120` vs Independent direction rescue `120/120`; M1 partial valid inside `S` `120/120` & distinct from full M0 singular (`True`).
