# `auto-council-a002` · INSPECTION AND CLEANUP

- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Package:** `Orraea-Odin/auto-council-a002/`
- **Run Command:** `build.ps1` (`STATIC_SCAN float_hits=0 do_hits=0`)
- **Scale:** `16` seeds × `2,048` ticks × `7` worlds × `3` placements = **`336` lives (`688,128` ticks)**
- **Dual-Run Determinism:** `DUAL_RUN_IDENTICAL=True` · SHA-256 `A4A8C4A533489878B5697EE8506BC7718E300921FE2CCFBB2842CBBA3521F72A`
- **Output Artifact:** `C:\orraea-odin-target\auto-council-a002\run1.txt`

## 1. Real Donor Bindings (Zero Edits to Frozen Packages)
- `synapse_law/src`: `encode_dyadic2_checked`, `pursue_residuals`, `eval_layer_certified_checked`, `moe_route_topk_certified`, `Bank`, `Samples`, `Targets`, `Vec`, `Dyadic2_BP`
- `forage_law/src`: `compute_hyp_weights_q16`
- `glasswing-phoenix-a001/src`: `PHX_Poly_Escalator_V3`
- `phantomwing-a003/src`: `pw4_build_rm2_basis`, `pw4_solve_rm2`, `pw4_solve_rm2_noisy1`
- `credit_law/src`: `shapley_credit_exact_int`
- `homeo_law/src`: `start`, `schmitt_step`
- `perfect-cell-a001/src`: `pc_xorshift64`, `pc_popcnt16`, `pc_permille`

## 2. Defect Caught & Repaired During Run
- Run 1 used bipolar `±16` targets for `syn.pursue_residuals`, which yielded `syn_fits = 0` everywhere because `synapse_law`'s gated SwiGLU neuron outputs `0` when off and `bias` when on. Updating to native `{0, 32}` targets immediately unlocked `16/16` holdout-certified fits on `W4_BAND@8` while maintaining `0/16` false fits on `W6_NULL`.

## 3. Verified Headline Results (Placement Matters!)
- `P0_NO_SYN`: `mean_acc = 901`, `mean_late = 926`, `W6_NULL = 498`
- `P1_SYN_FAR` *(Synapse isolated from Forage)*: `mean_acc = 901`, `mean_late = 926`, `W6_NULL = 498` (**+0 pm** — useless when isolated from Forage!)
- **`P2_SYN_FRG` *(Synapse right next to Forage)*:** **`mean_acc = 917` (`+16 pm`)**, **`mean_late = 934` (`+8 pm`)**, `W6_NULL = 498` (`0` false fits, `16/16` `CLAD_K2` `K = 2`)
- **Emergent 3-Organ Chain on `W5_BNDX@8`:** `P2_SYN_FRG` jumped **`818 → 864` (`+46 pm`)** by auto-carving **`4` `SYN → PW` residual peel edges** (`Forage → Synapse → Phantomwing`, `0` `GW → PW` edges) from a blank cold `K = 8` soup!
- **`W4_BAND@8`:** `16/16` holdout-certified `syn_fits`, `999` late, and fast 128-tick convergence driving the `+16 pm` overall `mean_acc` jump.

## 4. Honest Audit Caveat
- The printed bitplane-savings summary line in `cli/main.odin` undercounted the denominator (`len(bank) * 8` instead of `len(bank) * 16`, since `eval_layer_certified_checked` reads both gate and value planes), causing unsigned `u64` wraparound on `saved_pm`. Core accuracy, carved-graph, and `syn_fits` metrics are unaffected.
- Library registration is pending (not yet registered).
