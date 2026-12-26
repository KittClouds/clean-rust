# PANTHEON-ALKAHEST-a008 · METABOLE — Mathematical Witness

## 1. Exterior Perturbation Laws (Verified on `n = 5, 6`)

For a cubic alternating 3-tensor mutation over GF(2), `T' = T ^ (a ∧ b ∧ c)`:

- **Contraction rank:** `|rank(T') - rank(T)| ≤ 3`, and for a batch of `b` blade mutations `|rank(T_b) - rank(T_0)| ≤ 3b`. Observed violations across `64` exact steps: **`0`**.
- **Minimum exterior strength:** `|s_min(T') - s_min(T)| ≤ 1` for exact `s_min` search on `n = 5` (and `≤ b` per batch). Observed violations: **`0`**.
- **Separator survival criterion:** A certified separator `L` survives `T' = T ^ (a ∧ b ∧ c)` iff the projected incoming blade vanishes in `∧³(V*/L)`, equivalently `rank_GF2(a mod L, b mod L, c mod L) ≤ 2`. Observed classification errors after fixing `gf2_reduce` (see below): **`0`**.
- **One-step accretion:** Whenever `L` fails (`proj_rank == 3`), adjoining any single incoming factor outside `L` yields `L'` with `dim(L') = dim(L) + 1` annihilating `T'`, without global separator search.

## 2. Crucible Defects Caught & Repaired During Verification

Two genuine mathematical/implementation bugs in the initial Python crucible draft were caught immediately by our own exact assertions before sealing:

1. **Cofactor minor pairing in `blade_to_alt_tensor`:** Initial line `(ak & m_ab) ^ (bk & m_ac) ^ (ck & m_bc)` paired row-`k` entries with the wrong 2×2 minors of rows `(i, j)`. Corrected to `(ak & m_bc) ^ (bk & m_ac) ^ (ck & m_ab)`.
2. **Early `break` in `gf2_reduce`:** Breaking on the first absent highest bit skipped lower pivot bits in non-RREF triangular echelon bases (e.g. `L = {0b11001, 0b00001}`, reducing `0b01111` stopped at bit 3 without eliminating bit 0). Corrected to iterate over `sorted(basis.keys(), reverse=True)`. Note: the native Odin `sep_reduce` loop already iterated over all pivots `0..sb.count-1` and was unaffected.

## 3. M04 Certified Debt Cancellation Witness

For `T = e0 ∧ e1 ∧ e2 + e0 ∧ e3 ∧ e4` in `n = 6` with redundant separator `L = [e0, e1, e2]`:
- Removing `e2` preserves `T ≡ 0 mod [e0, e1]` (accepted).
- Removing `e1` preserves `T ≡ 0 mod [e0]` (accepted).
- Removing `e0` violates `T ≡ 0 mod []` (refused).
- Final minimal certified separator: `[e0]`, `2` redundant directions pruned.

## 4. M05 Connectivity vs. Algebraic Indecomposability Witness

In `n = 4`, the single blade `(x0 + x1) ∧ (x1 + x2) ∧ (x2 + x3)` has a connected `K_4` coordinate support graph and contraction rank `3`, yet exact minimum exterior strength `s_min = 1` (decomposable).
