# Scientist Handoff — `FPI-00 · Stage 0B.2B-III-DYN` (`FPI-00-0B2BIII-DYNBRIDGE-V01`)

- **Disposition:** `NEGATIVE_CROSS_SEED_ADAPTIVE_CONTINUITY_UNDER_SINGLE_MATRIX_DUAL_BRIDGE`
- **Authorization / Qualification:** `BOUNDED_DUAL_INTERFACE_ADAPTIVE_TRANSPORT_ONLY` · `HOLD` · `0` new fits · `54 DEV_CONFIRM` sealed
- **Verified Spend:** **`130.2343 / 600.0` CPU-s** (`<= 2` aggregate threads enforced & verified across every phase)

## 1. Headline Scientific Finding

We directly tested the hypothesis that `III-H1`'s cross-seed failure was caused by leaving the recipient's `gru_obs` injection drive `W_{R,P} P z_R` unaligned inside `ker(A_R)`:
1. **Pre-evaluation core-action alignment SUCCEEDED (`Gate 07` PASS):** Using strictly disjoint `TRAIN` rank-4 calibration (`584` Fit / `115` Check episodes), constrained trust-region SVD compilation reduced `W_{R,P}` core-action residual on `ALIGN_CHECK` by **`+28.29%` (`04->05`) and `+25.73%` (`05->04`)** over `D02_G10` (`+22.99%` / `+21.86%` for unweighted `D04`).
2. **Evaluation step-0 hidden dynamics improved (`Gate 11–12`):** On `Pop_K_Canon_216`, `D05_Dual_Core_Proj` lowered closed-loop `||h_1 - h_1(D11)||` (`1.775 -> 1.337` in `04->05`; `1.981 -> 1.262` in `05->04`) and `e_post` error (`0.781 -> 0.489`; `0.911 -> 0.456`), and produced modest `05->04` CLL improvements over `D02` and random nullspace `D07`.
3. **Full `S=4` cross-seed adaptive continuity STILL FAILED (`0/4` panels):** Every H0-preserving bridge (`D01, D02, D04, D05, D06, D08`) degraded `Resolving B4` new-query predictions relative to its own Frozen baseline (`0.235–0.291` vs `0.323–0.353` acc; `1.218–1.322` vs `1.110–1.169` CLL) and vs `D00_Empty_Recip` (`0.322–0.362`), compared with `0.563–0.644` acc (`0.721–0.839` CLL) for native `D11_Recip_Clean_P`.
4. **Root Cause Localized:** Achieving linear core-action parity inside `ker(A_R)` pushed `||P||` against the `4.0` norm sphere (`100%` of `Pop_G`, `99.5%–100%` of admitted `Pop_K`), causing immediate Frobenius clipping in **`69.4%–76.5%` of episodes at `t = 0`** (vs `0.0%` in `D11`), while the forced rank-10 reader vector `p_0 = A_R^+ v` still left closed-loop `B1` displaced (`~0.355–0.369 TV`).

## 2. Deliverable Inventory (`21 / 21` Verified on Disk)

All 21 deliverables live under [fpi-00-adaptive-continuity-0b2biiidyn-v01](file:///c:/code land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiidyn-v01), verified by Gate 16 (`0.0` normal-equation vs SVD `FP32` diff, `0.0` `B4` probability diff, `10/10` defect injections caught).
