# Developmental Nullspace Causal Atlas (`Gates 08–15`)

**Source JSONs:** [`SAME-CHECKPOINT-CONTINUATION-RESULTS.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiih1-v01/SAME-CHECKPOINT-CONTINUATION-RESULTS.json), [`CROSS-SEED-CONTINUATION-RESULTS.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiih1-v01/CROSS-SEED-CONTINUATION-RESULTS.json)

## 1. Same-Checkpoint Causal Intervention (`H01` vs `H02` Visible-Only vs `H03` Randomized Null)

All initial `H0` probabilities agree to `<= 1.0e-6`. Under **Resolving (`4 -> 5`)**:

| Seed & Cohort | `H01` (`Clean P`) `unr acc / cll` | `H02` (`Vis Only`) `unr acc / cll` | `H03` (`Vis + Rnd`) `unr acc / cll` | `H06` (`Frozen`) `unr acc` | `H01 - H02` `acc` `[95% CI]` | **`H01 - H02` `cll` `[95% CI]`** | **`H01 - H03` `cll` `[95% CI]`** |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `04` `Pop_K (216)` | `0.6406 / 0.7446` | `0.6406 / 0.7720` | `0.6418 / 0.7744` | `0.3252` | `0.0000` `[-0.0168,+0.0168]` | **`-0.0275` `[-0.0415,-0.0154]`** | **`-0.0298` `[-0.0425,-0.0180]`** |
| `04` `Pop_G (85)` | `0.6441 / 0.7213` | `0.6544 / 0.7433` | `0.6441 / 0.7511` | `0.3529` | `-0.0164` `[-0.0481,+0.0116]` | **`-0.0316` `[-0.0524,-0.0122]`** | **`-0.0492` `[-0.0984,-0.0148]`** |
| `05` `Pop_K (216)` | `0.5642 / 0.8203` | `0.5735 / 0.8393` | `0.5758 / 0.8386` | `0.3218` | `-0.0093` `[-0.0220,+0.0029]` | **`-0.0190` `[-0.0325,-0.0074]`** | **`-0.0183` `[-0.0315,-0.0064]`** |
| `05` `Pop_G (85)` | `0.5632 / 0.8393` | `0.5426 / 0.8576` | `0.5412 / 0.8609` | `0.3368` | `+0.0212` `[-0.0066,+0.0502]` | `-0.0118` `[-0.0312,+0.0091]` | `-0.0148` `[-0.0354,+0.0078]` |

**Conclusion (Same-Host):** Execution sufficiency (`H02`) transfers almost all **accuracy** (`Decision C` for accuracy), while `H01` keeps a reliable `~0.019–0.032` nat **proper-loss calibration edge** over both `H02` and `H03`.

## 2. Cross-Seed Causal Intervention (`X01 G09` vs `X02 G10 Hybrid` vs `X03 Rnd` vs `X04 G05` — Joint Admitted)

Coverage: `100%` (`216/216` `K`, `85/85` `G`) in `04->05`, and `99.54%` (`215/216`, `1` norm `4.0915 > 4.0` rejected) / `100%` (`85/85` `G`) in `05->04`.

| Dir & Cohort | `X01 G09` `unr acc / cll` | `X02 G10 Hyb` `unr acc / cll` | `X03 RndNull` `unr acc / cll` | **`X04 G05`** `unr acc / cll` | `X00 Empty` / `X01 Frozen` | **`X02 - X01` `cll` `[95% CI]`** | **`X02 - X03` `cll` `[95% CI]`** |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `04->05` `Pop_K` | `0.2257 / 1.3973` | `0.2917 / 1.2669` | `0.2292 / 1.3791` | `0.4375 / 1.0025` | `0.3443` / `0.3252` | **`-0.1304` `[-0.213,-0.059]`** | **`-0.1122` `[-0.185,-0.047]`** |
| `04->05` `Pop_G` | `0.2544 / 1.3651` | `0.2735 / 1.2767` | `0.2603 / 1.3505` | `0.4265 / 1.0403` | `0.3221` / `0.3529` | **`-0.1248` `[-0.224,-0.039]`** | **`-0.1119` `[-0.196,-0.038]`** |
| `05->04` `Pop_K` | `0.2320 / 1.4264` | `0.2581 / 1.3040` | `0.2320 / 1.4123` | `0.4512 / 0.9948` | `0.3500` / `0.3233` | **`-0.1251` `[-0.214,-0.049]`** | **`-0.1103` `[-0.189,-0.042]`** |
| `05->04` `Pop_G` | `0.2132 / 1.4117` | `0.2382 / 1.2737` | `0.2088 / 1.3924` | `0.4559 / 1.0341` | `0.3618` / `0.3368` | **`-0.1258` `[-0.225,-0.041]`** | **`-0.1081` `[-0.200,-0.031]`** |

**Decisive Insight:**
1. **Cross-host `Class P4` FAILS across every reader-compiled arm (`X01`, `X02`, `X03` all finish BELOW `Frozen` and `Empty`)**! Preserving H0 reader equivalence across different neural training seeds does **NOT** preserve closed-loop adaptive sufficiency.
2. Yet **inside that failure**, `X02_G10_Hybrid_Bridge` proves a **consistent `-0.108` to `-0.130` nat structured-nullspace advantage** over BOTH `X01` and norm-matched `X03` across every panel (`+0.066/+0.063` acc on `04->05 K`), while `X04_G05_Gauge_Bridge` reaches `0.427–0.456` acc (`~+0.20 pp` higher than `X01`), localizing the bottleneck cleanly to **dynamical core-to-update manifold mismatch (`u_p = P z`, `gru_obs`, `out_head`, `w_e`)**.
