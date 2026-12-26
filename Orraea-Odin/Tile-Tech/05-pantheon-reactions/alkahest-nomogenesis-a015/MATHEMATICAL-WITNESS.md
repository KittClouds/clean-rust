# PANTHEON-ALKAHEST-a015 · NOMOGENESIS — Mathematical Witness

1. **Semidirect-product structure (`SEMANTIC-GRAMMAR-CONTRACTS.json`):**
   For fixed word width `w`, define `E(r, m)(x) = ROT(r)(x) ⊕ m`:
   - Closure & composition: `E(r, m) ∘ E(s, n) = E((r + s) mod w, m ⊕ ROT(r)(n))`
   - Identity: `E(0, 0)`
   - Inverse: `E((-r) mod w, ROT(-r)(m))`
   - Verified associativity, identity, inverse, and closure: **`0` errors**.
2. **Exact canonical affine certification:**
   For any affine map `f: GF(2)^w → GF(2)^w`, evaluating `b = f(0)` and `cols[i] = f(e_i) ⊕ b` for `i = 0..w-1` (`w + 1` points total) uniquely determines `f` on all `2^w` inputs.
   Used in native Odin (`65` points) to certify `120,000/120,000` compositions over `GF(2)^64`.
3. **Blind equivalence discovery (`SEMANTIC-STATE-ATLAS.csv`):**
   Over `w = 4`, alphabet `{ROT1, ROT2, XOR1, XOR3}`, depth `1..3`: `84` syntactic sequences collapsed to **`35`** distinct semantic maps with **`21`** nontrivial equivalence classes.
