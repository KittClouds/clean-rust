# `auto-council-a001` · INSPECTION AND CLEANUP

- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Package:** `Orraea-Odin/auto-council-a001/`
- **Run Command:** `build.ps1` (`STATIC_SCAN float_hits=0 do_hits=0`)
- **Scale:** `16` seeds × `2,048` ticks × `6` worlds × `4` architectures = **`384` lives (`786,432` ticks)** + `S3` Relative Shapley verification (`16` seeds × `1,024` ticks)
- **Dual-Run Determinism:** `DUAL_RUN_IDENTICAL=True` · SHA-256 `F09D226092B7F7D6AB24ACA1EFC7EAF970BEAFCFB3F2BBA9AC4113A01064DEBF`
- **Output Artifact:** `C:\orraea-odin-target\auto-council-a001\run1.txt`

## 1. Real Donor Bindings (Zero Edits to Frozen Packages)
- `glasswing-phoenix-a001/src`: `PHX_Poly_Escalator_V3`
- `phantomwing-a003/src`: `pw4_build_rm2_basis`, `pw4_solve_rm2`, `pw4_solve_rm2_noisy1` (zero LUT fallback)
- `forage_law/src`: `compute_hyp_weights_q16`
- `credit_law/src`: `shapley_credit_exact_int`
- `homeo_law/src`: `start`, `schmitt_step`
- `perfect-cell-a001/src`: `pc_xorshift64`, `pc_popcnt16`, `pc_permille`

## 2. Verified Self-Wiring Results (`C3_AUTO_WIRED` vs `C2_HAND_FANO` vs Controls)
- **Overall (`W0..W4`):** `C0_FROZEN = 517` · `C1_RAND = 588` · `C2_FANO = 931` · **`C3_AUTO = 950`** (`W5_NULL = 500`).
- **Autonomous Topology Carving (from uniform cold `K = 8`, zero Fano blueprint):**
  - `W0_MAJ5@4`: **`16/16` `SPECIALIST_GW`** (`K = 112`, `1000` late)
  - `W1_3XOR@8`, `W3_FROG`, `W4_PAIRSH`: **`16/16` `SPECIALIST_PW`** (`K = 112`, `1000` late; `Homeo.Schmitt` escaped Boiling Frog)
  - `W2_SPLIT` (`MAJ5 ⊕ (b8 & b9)`): **`9/16` `PEEL_GW→PW`**, **`0/16` `PEEL_PW→GW`** (`750` late vs `658` Hand-Fano, **`+92 pm`**)
  - `W5_NULL`: **`16/16` `CLAD_K2`** (**`K = 2`**, `0/16` false crystallized edges, `500` late)
- **`S3` Relative Shapley Fix:** `FLAT_MAJORITY = 752` · `OLD_PHI_POS = 521` · **`FIXED_REL_SHAPLEY = 1000`**!

## 3. Honest Boundaries
- `C3_AUTO_WIRED` evaluates a bounded 5-pathway candidate pool (`GW`, `PW`, `FP`, `GW→PW`, `PW→GW`) rather than arbitrary depth-$k$ graphs.
- On `W2_SPLIT`, `4/16` seeds regressed to `CLAD_K2` and `3/16` stayed on `SPECIALIST_GW` when `PHX_Poly_Escalator_V3` overfit the 25% `b8 & b9` noise during warmup; only the `9/16` seeds where `GW` locked onto `MAJ5` gave `PW` a clean residual.
- Library registration is pending (not yet registered).
