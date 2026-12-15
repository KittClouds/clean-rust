# SEAM-01R Predecessor Reconciliation (`Gate 00`)

1. **Actual Geometry of `F-P` `sK_idx81` Training Schedule (`4,000` templates):**
   - **`4000 / 4000` (`100.0%`)** of `sK_idx81` support templates contain the full canonical basis `{0, e0, e1, e2, e3}` scattered inside 8 steps (`14 / 4000` in prefix-anchor positions `0..4`).
   - Conversely, **`0 / 108` (`0.0%`)** of `Fresh_Canon_Full_108` episodes contain `{0, e0..e3}`.
   - Consequently, `F-P` represents **shuffled-canonical support training**, whereas `F-KP` represents **anchor-first canonical prefix training** — neither arm trained on non-canonical arbitrary rank-5 support.
2. **Exact Recovery of Un-Normalized Original Coordinates for `Fresh_Coord_G1_108`:**
   - Applied inverse transform `x_orig = (B * u + t) mod 3` using each episode's stored `frame_disclosed_geom_ref`, verified `eval_affine(orig_rule, x_orig) == y` with **`0` parity mismatches** across all `108` episodes (`Fresh_Coord_G1_Orig_108`) to prevent silent double normalization.
3. **Preserved Scope Qualifications:** Gate 15 custody in `SEAM-01R` was tested on 4 seed-04 runtimes (`16` eps); Gate 17 reconstructed all `32` (`u300/u600`) primary checkpoints; `Gate 14` cross-rule `d` mismatch proves causal incompatibility, not uniquely decodable rule identity.
