# SPAGYRIA-a006 · Evidence Clarification Receipt

- **Sealed record preserved (UNMODIFIED):** `pantheon/reactions/alkahest-spagyria-a006/`
- **Distinct measurement counts in `SPAGYRIA-a006`:**
  1. Native spectroscopy fixture count: **`102,400`**
  2. Full GF(2) RREF matrix verification count: **`3,200`**
  3. Blind centroid algebra solve count: **`8`** (`s = 1..4` + 4 overlap/coupled negative cases)
  4. Orthogonal primitive idempotent extraction count: **`4`** (`s = 1..4`)
  5. Complete direct-sum component recovery count: **`4`** (`s = 1..4`, all rank-3 verified)
- **Explicit non-semisimplicity witness for `cyclic_coupled_6` (`d = 6`, `centroid_dim = 7`):**
  - Found nonzero matrix `N` in the centroid algebra (`row_masks = [0, 0, 0, 0, 0, 1]`) satisfying **`N != 0`** and **`N^2 == 0`**.
  - This strictly proves the centroid algebra of `cyclic_coupled_6` is **genuinely non-semisimple** (contains a nonzero nilpotent radical element).
