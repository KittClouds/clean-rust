# Negative Data Ledger (`FPI-00-0B2BIII-DYNBRIDGE-V01`)

All negative, mixed, failed, and scope-limiting empirical findings are preserved without suppression or reinterpretation:

1. **Failure of All Single-Matrix Dual-Interface Bridges to Deliver Cross-Seed Adaptive Continuity (`0/4` Panels):**
   Across all 4 `(direction x population)` panels (`04->05`, `05->04`; `Pop_K_Canon_216`, `Pop_G_Coord_85`), neither unweighted action matching (`D04_Dual_Raw_Action`: `0.226–0.261` acc, `1.232–1.310` CLL), core-projected `W_{R,P}` matching (`D05_Dual_Core_Proj`: `0.235–0.291` acc, `1.218–1.322` CLL), nor core-coupled Hybrid anchoring (`D06_Core_Coupled_Hybrid`: `0.235–0.291` acc, `1.217–1.321` CLL) met the predeclared improvement bar (`>= +5pp` acc and `>= +0.02` nat CLL over Frozen, Withheld, and Empty). In every panel, updating an installed dual bridge degraded `Resolving` queries relative to `D05_Frozen` (`-4.5pp to -11.8pp` acc, `+0.086 to +0.171` nat CLL) and `D00_Empty_Recip` (`-7.0pp to -10.9pp` acc).
2. **Failure of Ordinary `TRAIN`-Fitted Direct Ridge Baseline (`D08_Direct_TRAIN_Ridge`):**
   Direct linear regression from donor `P_D` to recipient `TRAIN` nullspace coordinates `n_R` failed pre-evaluation Gate 07 on `W_{R,P}` core action (`-5.2%` and `-4.1%` vs `D02`) and failed at evaluation (`0.241–0.275` acc, `1.294–1.320` CLL).
3. **Direction Asymmetry & Inconclusive `04 -> 05` Results vs `D02` & `D07`:**
   While `D05_Dual_Core_Proj` improved significantly over `D02_G10` and `D07_Rnd_Null` in `05 -> 04` (`Pop_K` CLL `-0.0613` & `-0.1074`; `Pop_G` CLL `-0.0526` & `-0.1205`), it was **worse than `D02_G10`** in `04 -> 05` (`Pop_K` acc `-0.0440 [-0.0781, -0.0150]`; `Pop_G` CLL `+0.0508 [+0.0038, +0.1042]`).
4. **Trust-Region Norm Saturation & Step-0 Clipping Shock:**
   Constrained least-squares core alignment exhausted the entire `||P|| = 4.0` sphere at H0 (`100%` of `Pop_G`, `99.5%–100%` of admitted `Pop_K`), triggering `69.4%–76.5%` immediate Frobenius clipping at `t = 0` (`150/216, 64/85, 155/215, 65/85`), degrading `H0` preservation slightly above the `0.05` nat cap in `Pop_K` (`+0.062 to +0.069` nat).
5. **Cross-Seed Adaptive Continuity vs Native Baseline (`D11`) Remains Unbridged:**
   Native `D11_Recip_Clean_P` hits `0.563–0.644` acc (`0.721–0.839` CLL) with `0` step-0 clips (`p_norm ~ 3.03–3.13`). No cross-seed H0-preserving single-matrix compilation on frozen `PlasticCTMFastPW64` approaches this frontier.
6. **Predecessor Defect Disclosure (`III-H1` Initial & Gates 01-04 Runs):**
   Confirmed OpenBLAS pre-import initialization bug caused ~6-core OpenBLAS execution in `III-H1` Gates 01-04 (`134.19 CPU-s / 20.77 wall-s`); fully fixed and verified `<= 2` threads in every Stage `III-DYN` run.
