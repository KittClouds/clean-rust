# PANTHEON-ALKAHEST-a013 · ARCHETYPE — Mathematical Witness

1. **Exact storage break-even (`ANCESTRAL-MECHANISM-ATLAS.csv`):**
   $$B_{\text{shared}} = B_{\text{anc}} + m \cdot B_{\text{corr}} < m \cdot B_{\text{rec}} \iff m \cdot (B_{\text{rec}} - B_{\text{corr}}) > B_{\text{anc}}$$
   For `B_anc = 64, B_rec = 24, B_corr = 8`: `m = 4` ties (`96 == 96`), **`m* = 5`** is strict (`104 < 120`), and `m = 4,096` achieves `32,832 B` vs `98,304 B` (**`2.99×`**).
2. **Reclassified `a012` collision vs. provably affine-inequivalent witness (`AFFINE-COLLISION-WITNESSES.json`):**
   - `x0*x1*x2` vs `x0*x1*(x0+x2)`: `4/16` pointwise diffs, **`0`** diffs under `x2 ↦ x2 ⊕ 1` (affine-equivalent).
   - `g1 = x0*x1*x2 ⊕ x0*x1*x3` vs `g2 = x0*x1*x2 ⊕ x0*x1*x3 ⊕ x0*x2*x3`: shared `(degree=3, support=4)`, affine-invariant min weights **`[2, 4]`** (provably affine-inequivalent).
3. **Acquired reaction template (`REACTION-TEMPLATE-LEDGER.csv`):**
   - Learned cyclic rotation `rot = 1` from training pair, froze template, verified exact equality on unseen held-out member (`0` errors).
