# `fano-council-a001` · INSPECTION AND CLEANUP

- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Package:** `Orraea-Odin/fano-council-a001/`
- **Run Command:** `build.ps1` (`STATIC_SCAN float_hits=0 do_hits=0`)
- **Scale:** `16` seeds × `2,048` ticks × `8` worlds × `7` ablations = **`896` lives (`1,835,008` ticks)**
- **Dual-Run Determinism:** `DUAL_RUN_IDENTICAL=True` · SHA-256 `F6BF2DF529F318A7483710C7B1A6DC96CEA4BB4177E327F0E81FE14AD6B7367B`
- **Output Artifact:** `C:\orraea-odin-target\fano-council-a001\run1.txt`

## 1. Real Donor Bindings (Zero Edits to Frozen Packages)
| Seat | Donor Package | Exact Symbols Imported |
|---:|---|---|
| 0 | `glasswing-phoenix-a001/src` | `PHX_Poly_Escalator_V3`, `phx_pe3_reset`, `phx_pe3_predict_pm1`, `phx_pe3_step` |
| 1 | `phantomwing-a003/src` | `PW4_RM2_MAX_BAS`, `pw4_build_rm2_basis`, `pw4_solve_rm2` (**ZERO `obs_y` lookup fallback!**) |
| 2 | `forage_law/src` | `compute_hyp_weights_q16`, `Monitor`, `step` |
| 3 | `credit_law/src` | `shapley_credit_exact_int`, `Receipt` |
| 4 | `holonomia-a001/src` | `Gauge_Z256`, `z256_plant_flux`, `z256_wipe_crater_interior`, `z256_camouflage_tick`, `z256_perimeter_wilson_loop` |
| 5 | `palindromia-a002/src` + `palindromia/src` | `Planes`, `pack_vault_8x8`, `evolve_lin2x2`, `reverse_lin2x2`, `unpack_vault_8x8` |
| 6 | `perfect-cell-a001/src` | `pc_xorshift64`, `pc_popcnt16`, `pc_permille` (+ inline 2-bit Fast-Pair reflex) |

*(Engineering note: `twintsugi-beam-a001` was initially planned for Seat 4, but transitively imports `credit/src` (`package credit`), which collides in Odin with `credit_law/src` (`package credit`). Swapped cleanly to `holonomia-a001` with zero edits to any frozen donor.)*

## 2. Verified Ablation Summary (`16` seeds × `2,048` ticks)
- **`A0_FULL7`:** `mean_acc = 980`, **`mean_late = 991`**, **`W7_NULL = 500`** (exact 50.0% chance!).
- **Every single organ proved a distinct, measurable role:**
  - `-GW`: `W0_MAJ5@4` `999 → 584` (**`-415 pm`**), `W1_SKEW@8` `974 → 828` (`-146 pm`).
  - `-PW`: `W3_3XOR@8` `1000 → 499` (**`-501 pm`**), `W2_BENT@4` `999 → 665` (`-334 pm`).
  - `-FORAGE`: `W3_3XOR@8` `1000 → 499` (**`-501 pm`**), `W2_BENT@4` `999 → 665` (`-334 pm`) — strict multiplicative partner with Phantomwing!
  - `-CREDIT`: hurts **every** nontrivial world (`W0 -208`, `W2 -144`, `W3 -254`, `W6 -180`; `mean_late` `991 → 860`, **`-131 pm`**) — exact integer Shapley cures the Fano crowd-outvoting bug.
  - `-HOLON`: `W6_CRATER` `1000 → 801` (**`-199 pm`**); `FULL7` executes `32,768` live Stokes perimeter reads through `6×6` crater wipes + 99.6% RAM camo.
  - `-PALIN`: `W5_ABA` first-128t A-return drops **`797 → 708` (`-89 pm`)**; `FULL7` executes `13` verified zero-shadow `reverse_lin2x2` recalls.

## 3. Honest Boundaries & Unresolved Items
1. **Palindromia late-tick edge (`970` vs `990` on `W5_ABA`):** `Palindromia` speeds up the first 128 ticks of A-return by **`+89 pm`** (`797` vs `708`), but a 1-tick match check on fossil rewind occasionally activated a stale fossil briefly before its 4-tick error streak deactivated it, costing `-20 pm` late vs `-PALIN`. Requiring 4–8 confirmation ticks before activating a rewound fossil would close that cleanly.
2. **Candidate window set:** Forage searches `N_WINDOWS = 3` candidate 6-bit offsets `{0, 4, 8}` on the 24-bit bus rather than all `19` contiguous offsets.
3. **Library registration:** Pending (not yet registered).
