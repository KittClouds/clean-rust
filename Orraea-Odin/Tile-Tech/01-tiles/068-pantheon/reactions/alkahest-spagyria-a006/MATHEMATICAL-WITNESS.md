# SPAGYRIA-a006 · Mathematical Witness

1. **Exact Binomial Contraction Law (`S01`):** For `s` disjoint 3-blades on `F_2^{3s}`, each component activates independently under uniform `v` with probability `7/8`. Exhaustive enumeration confirms `count(rank=2m) == C(s, m) * 7^m` for `s = 1, 2, 3`, and `P_1(s) = 7s / 8^s`.
2. **Centroid Algebra (`S03`):** Solving `T(Au,v,w) = T(u,Av,w) = T(u,v,Aw)` with **all** `(i, j, k)` including repeated indices (`i == j` / `i == k`) yields `dim(Centroid) == s` for disjoint 3-blades (`s = 1..4`) and extracts `s` pairwise orthogonal primitive idempotents summing to `I`.
3. **Non-Semisimple & Non-Separable Witnesses:** `shared_linear_x0_q2`, `shared_linear_x0_q3`, and `overlapping_pair` all collapse to `centroid_dim = 1` (`separable = False`), while `cyclic_coupled_6` yields `centroid_dim = 7` (non-semisimple endomorphisms — not `F_2^s`!).
