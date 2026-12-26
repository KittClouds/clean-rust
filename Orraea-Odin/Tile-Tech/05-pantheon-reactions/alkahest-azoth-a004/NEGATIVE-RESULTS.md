# AZOTH-a004 · First-Class Negative & Boundary Results

1. **Rank-Greedy Slice Blowup on Unstructured `dense_cubic` (`n >= 32`):** Minimizing *local* derivative rank peels off 1 cubic term per slice! At `n=256, dense_cubic` (`32` terms), `A01_GREEDY` emits **`32` slices / `64` AND gates (`40.49 ms`)** vs `C03_FIXED` (`29` slices, `34.76 ms`) vs `C00` scalar (`11.47 ms` — **`3.53x` faster than `A01_GREEDY`**!).
2. **Build-1 Slice Affine Residual Defect (Caught & Fixed):** Omitting `lin_res` inside factored derivative slices caused Python truth-table verification (`azoth_verify.py`) to fail immediately. Fixed in both Python and Odin before finalizing.
3. **Black-Box vs Known-ANF Gap:** Exact black-box degree-3 acquisition requires `1 + n + C(n,2) + C(n,3)` queries (recorded in `DERIVATIVE-RANK-LEDGER.csv`), which grows as `O(n^3)` (`2,777,777` queries at `n=256`).
4. **No Global Optimality Claim:** Restricted-optimum pivot regret (`n=6`, `0` regret) applies only within coordinate-decomposition slice orderings, NOT general Boolean circuit complexity.
