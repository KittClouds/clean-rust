# PANTHEON-ALKAHEST-a013 · ARCHETYPE — Negative Results & Boundaries

1. **Fixed ancestor pool overhead during summer (`ABSTRACTION-PROMOTION.csv`).**
   Pre-promoting `32 × 64 B = 2,048 B` of shared ancestors runs at a net storage **deficit** when few members are dormant (`step = 20M: -2,048 B`; `step = 80M–100M: -1,264 B`), turning positive only once winters populate the family pool (`step = 40M: +1,136 B`; `step = 120M–180M: +1,904 B`; `step = 200M: +5,072 B`).
2. **Incompressible correspondence counterexample (`CORRESPONDENCE-COMPRESSION.csv`).**
   A dense `64 × 64` GF(2) matrix costs `512 B`, which is `21.3×` **larger** than a `24 B` independent recipe. Ancestral sharing only pays off when correspondence encodings are strictly smaller than independent recipes.
3. **Restricted blind discovery family.**
   `12,000/12,000` native blind discoveries covered the cyclic-rotation family only. General Boolean affine equivalence is NOT claimed.
4. **No cross-family promotion on unrelated collision controls.**
   Matching `(degree, support)` did not grant membership (`HELDOUT-TRANSFER.csv`: `exact_certified = 0`).
