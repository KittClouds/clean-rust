# CONSTELLATION · DUAL WITNESSES OF REPRESENTATIONAL INSUFFICIENCY (`C08`)

Implemented in Python (`exact_lp.py`) and pure Rust (`DualCompetitorWitness` inside `constellation-kernels/src/feasibility.rs`): whenever $\gamma^* \le 0$, finite minimax duality returns at most $m+1$ competing items whose convex combination componentwise dominates the designated target across all available factors.

## Analytical Witness & Synthetic Verification (`CP-04`)
- Target `(0.6, 0.6)` vs `a = (0.9, 0.4)`, `b = (0.4, 0.9)`: dual recovers exact `p* = [0.5, 0.5]`, mixture `(0.65, 0.65) >= (0.60, 0.60)`, `gamma_dual = -0.050000` (gap `< 1e-15`).
- Across `128` random cases (`CP-03/04`): `87` infeasible cases all satisfied exact componentwise dominance with `0` Carathéodory `m+1` excess violations and max primal-dual gap `9.30e-16`.

## Real Empirical Infeasibility Witnesses (`H0-SCALE` 5,040-span corpus)
### `QS01` (`gamma* = -0.12589`, `gap = 0.00e+00`, Carathéodory support `k = 1`)
- **Target scores:** `[0.69005, 0.83605, 0.87411, 0.0]`
- **Witness mixture weights:** `[1.0]`
- **Convex mixture scores (beats/matches every coordinate):** `[0.83789, 0.96814, 1.0, 1.0]`

### `QS11` (`gamma* = -0.03543`, `gap = 0.00e+00`, Carathéodory support `k = 1`)
- **Target scores:** `[0.96457, 0.90657, 0.76222, 0.63333]`
- **Witness mixture weights:** `[1.0]`
- **Convex mixture scores (beats/matches every coordinate):** `[1.0, 1.0, 0.88366, 1.0]`

### `QS15` (`gamma* = -0.10004`, `gap = 2.22e-16`, Carathéodory support `k = 3`)
- **Target scores:** `[0.82545, 0.88481, 0.2078, 0.0]`
- **Witness mixture weights:** `[0.84204, 0.14023, 0.01773]`
- **Convex mixture scores (beats/matches every coordinate):** `[0.98334, 0.98485, 0.30784, 0.10004]`

Note especially **`QS15`**: no single competitor dominates all 4 factors at once, yet a **3-competitor convex mixture** (`[0.842, 0.140, 0.018]`) strictly exceeds the target on every coordinate (`[0.983, 0.985, 0.308, 0.100]` > `[0.825, 0.885, 0.208, 0.000]`), proving mathematically why no additive reweighting can rank `QS15`'s designated target first under those 4 representations.
