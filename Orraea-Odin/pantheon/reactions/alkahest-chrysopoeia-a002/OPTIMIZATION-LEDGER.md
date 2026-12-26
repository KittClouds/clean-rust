# CHRYSOPOEIA-a002 · Optimization & Dispatch Ledger

- Symplectic factored won **`17/18`** native cells against both scalar direct ANF and packed row-mask direct ANF.
- Frozen rent-directed dispatch heuristic matched the oracle **`6/18`** times because it was over-conservative on `high_rank` (`2*r >= active_rows`) and `sparse_2p` (`n_pairs_u <= 2*r`), failing to anticipate the lower loop/ctz overhead of straight-line `popcnt` loops over `ctz`-driven bit-scan loops.
- `n=16, sparse_2p` was the lone cell where scalar direct ANF (`0.327 ms`) narrowly edged symplectic factored (`0.351 ms`).
