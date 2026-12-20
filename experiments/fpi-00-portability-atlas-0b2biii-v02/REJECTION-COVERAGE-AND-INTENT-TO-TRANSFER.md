# Rejection, Coverage, and Intent-to-Transfer

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Per contract, **no norm-infeasible or ill-conditioned matrix is clipped or silently replaced**: rejected episodes receive `P_installed = 0` (`admissible = False`), and every primary result reports **both** the strict intent-to-transfer denominator (all episodes) and accepted-only execution accuracy.

| Arm | Cohort & Direction | Admissible / Total | Coverage | Intent-to-Transfer Acc | Accepted-Only Acc | Rejection Reason |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `G07 NonorthGL` | Both directions, all splits | `0 / all` | `0.000000` | Empty fallback | `—` | `cond_in = 3162.7 / 2209.2`, `cond_out = 3.47M / 6.42M > 100.0` |
| `G08 VecRidge` | `04->05` `Pop_C_Gn (89)` | `86 / 89` | `0.966292` | `0.421348` | `0.423692` | `||L p_D + d||_2 > 4.0` (`3` episodes) |
| `G08 VecRidge` | `05->04` `Pop_C_K (216)` | `215 / 216` | `0.995370` | `0.473958` | `0.475291` | `||L p_D + d||_2 > 4.0` (`1` episode) |
| `G09 / G10` | `04->05` `Pop_C_Gn (89)` | **`89 / 89`** | **`1.000000`** | **`0.606742`** | `0.606742` | `0` rejections (`max ||p_0|| = 3.9776`) |
| `G09 / G10` | `04->05` `Pop_C_K (216)` | `209 / 216` | `0.967593` | `0.601562` | `0.610646` | `7` `||p_0|| > 4.0` (`4.010..4.378`) |
| `G09 / G10` | `05->04` `Pop_C_K (216)` | `215 / 216` | `0.995370` | `0.554977` | `0.555523` | `1` `||p_0|| > 4.0` |
| `G09 / G10` | `05->04` `Pop_C_Gn (89)` | `87 / 89` | `0.977528` | `0.528792` | `0.532328` | `2` `||p_0|| = 4.389233, 4.061357` |
| `G09 / G10` | `Pop_B` (`PK/PG` across dirs) | `94.4%–98.1%` | `0.944444–0.981481` | `0.4833–0.6424` | Higher on accepted | `||p_0|| > 4.0` |
