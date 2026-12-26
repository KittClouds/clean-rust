# PANTHEON-ALKAHEST-a012 · MNEMOCHEMIA — Mathematical Witness

1. **Affine transpose transport rule (`AFFINE-TRANSPORT-LEDGER.csv`):**
   For `x = Ay ⊕ b` over GF(2) and affine linear form `p(x) = uᵀx ⊕ c`:
   $$p(Ay \oplus b) = (A^\top u)^\top y \oplus (u^\top b \oplus c)$$
   Products of affine forms transport term-by-term with exact preservation of all induced lower-degree terms. Verified exhaustively across `n = 5, 6, 7` for dense invertible affine maps, inverse round-trips, and composed maps: **`0` errors**.
2. **Level III hidden permutation discovery (`CORRESPONDENCE-DISCOVERY.csv`):**
   Without supplied `(A, b)`, exact search over `S_5` recovered and certified the permutation on `n = 5` after **`14`** candidates.
3. **Fingerprint collision witness (`FINGERPRINT-COLLISIONS.csv`):**
   `f_a = x0·x1·x2` and `f_b = x0·x1·(x0 ⊕ x2)` both have fingerprint `(n_terms=1, support_popcount=3)` yet differ on **`4/16`** truth-table entries.
4. **Partial inheritance (`PARTIAL-INHERITANCE.csv`):**
   Inherited blade + target-only residual blade matched the full target on **`16/16`** points (`0` errors).
