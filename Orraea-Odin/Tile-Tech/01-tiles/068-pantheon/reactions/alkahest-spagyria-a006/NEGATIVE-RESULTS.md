# SPAGYRIA-a006 · First-Class Negative & Boundary Results

1. **Exponential Collapse of Rank-2 Sampling (`S02`):** `P_1(s) = 7s / 8^s` vanishes exponentially (at `s=4`, only `28/4096 = 0.68%`), making random rank-2 extraction infeasible at large `s`; centroid separation (`S03`) solves it deterministically for disjoint mixtures.
2. **Repeated-Index Centroid Catch (Build-1):** Omitting `i == j` / `i == k` equations left `dim(Centroid(s=1)) = 7` instead of `1` because off-diagonals vanish on distinct indices! Caught and fixed immediately in `spagyria_verify.py`.
3. **Non-Semisimple Centroid (`cyclic_coupled_6`):** `centroid_dim = 7` for a `d=6` coupled cyclic form — proving `centroid_dim > 1` does NOT automatically imply a semisimple blade direct sum!
4. **Overlapping Forms Non-Separable (`centroid_dim = 1`):** `shared_linear_x0_q2`, `shared_linear_x0_q3`, and `overlapping_pair` cannot be split by direct-sum idempotents.
5. **Erratum Issued:** `QUINTESSENCE-ERRATUM.md` corrects `f_A`'s AND count (`3 -> 4`) without modifying sealed `a005`.
