# ARCHETYPE (`alkahest-archetype-a013`) — Regression & Clarification

1. **Empty-population `2,048 B` abstraction deficit preserved.**
   In `alkahest-archetype-a013`, pre-promoting `32 × 64 B = 2,048 B` of shared ancestors produced a `-2,048 B` net deficit at `step = 20M` (and `-1,264 B` at `step = 80M–100M`) before paying off during winters (`+5,072 B` at `step = 200M`).
   In `ENZYMOPOEIA-a014`, **demand-driven promotion** avoids paying ancestor/composite storage rent when no eligible members exist (`0 B` empty-population deficit).
2. **`rot = 1` reclassified honestly.**
   Discovering `rot = 1` inside a fixed cyclic-rotation template is **restricted parameter learning**, not unrestricted procedure synthesis.
3. **Complete truth-table weight verification of affine collision witness.**
   Re-verified on `n = 4` (`16` points each):
   - `g1 = x0*x1*x2 ⊕ x0*x1*x3`: Hamming weight `2/16` (min weight `2`).
   - `g2 = x0*x1*x2 ⊕ x0*x1*x3 ⊕ x0*x2*x3`: Hamming weight `4/16` (min weight `4`).
   Both share `(degree=3, support=4)` yet are provably affine-inequivalent (`min_weight: 2 ≠ 4`).
4. **16 KiB winter comparison preserved.**
   - `MNEMOCHEMIA-a012` unconditional `24 B` recipes: `9` active, `585` recipes, `51` resurrections.
   - `ARCHETYPE-a013` shared `64 B` ancestors + `8 B` correspondences: `42` active (`4.67×`), `445` family members, `150` resurrections (`2.94×`).
