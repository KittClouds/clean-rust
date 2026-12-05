# Joint Reachability & Norm Feasibility (`Gate 05` & `Gate 09`)

1. **Exact Admissibility Law Preserved (Zero Evaluation Clipping on Infeasible Payloads):**
   All H0-preserving arms (`D01, D02, D04, D05, D06, D07, D08`) share the identical admissibility predicate: `||v - A_R A_R^+ v|| <= 1e-7` and `||p_0||_2 <= 4.0`.
   - `20261204 -> 20261205`: **`216/216` (`100.0%`)** on `Pop_K_Canon_216`; **`85/85` (`100.0%`)** on `Pop_G_Coord_85`.
   - `20261205 -> 20261204`: **`215/216` (`99.537%`)** on `Pop_K_Canon_216` (1 rejection with `||p_0|| = 4.091512`); **`85/85` (`100.0%`)** on `Pop_G_Coord_85`.
   - **`50/50`** checked `ALIGN_FIT` audit episodes and **`115/115`** (`04->05`) / **`114/115`** (`05->04`) `ALIGN_CHECK` episodes were jointly admissible.
2. **Exact H0 Query Equivalence Verified Across All 8 H0 Arms:**
   Max `|p_H0(arm) - p_H0(D01)|` across all jointly admitted episodes was **`<= 3.58e-7`** (`3.576e-7` on `Pop_K`, `2.384e-7` / `2.980e-7` on `Pop_G`, strictly below `1e-6` tolerance) on all 4 panels (see [H0-PARITY-AND-PAYLOAD-INTEGRITY.json](file:///c:/code land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiidyn-v01/H0-PARITY-AND-PAYLOAD-INTEGRITY.json)).
3. **Trust-Region Boundary Saturation & Post-Installation Clipping Impact:**
   Because exact unconstrained least squares exceeds `rho` on almost every episode (`D04, D05, D06`), the secular solver hits the active sphere boundary `||p|| = 4.0` (`D05` boundary hits: `216/216` `04->05` `Pop_K`, `85/85` `Pop_G`; `215/215` `05->04` `Pop_K`, `85/85` `Pop_G`, vs `D02_G10` `11/216, 5/85, 8/215, 1/85`), leaving **`0.0` Frobenius norm headroom**. Consequently, `69.4%–76.5%` of episodes trigger immediate `P_MAX = 4.0` normalization clips at step `t=0` (`150/216`, `64/85`, `155/215`, `65/85` for `D05`, vs **`0/301` for `D11_Recip_Clean_P`**).
