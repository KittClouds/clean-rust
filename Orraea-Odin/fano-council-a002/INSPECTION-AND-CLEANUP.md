# `fano-council-a002` · INSPECTION AND CLEANUP (FINAL)

- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Package:** `Orraea-Odin/fano-council-a002/`
- **Run Command:** `build.ps1` (`STATIC_SCAN float_hits=0 do_hits=0`)
- **Scale:** Track A `16` seeds × `2,048` ticks × `9` worlds × `8` ablations = **`1,152` lives (`2,359,296` ticks)** + Track B `4` live `act_law-a004 → homeo_law` integer law worlds (`256` obs each)
- **Dual-Run Determinism:** `DUAL_RUN_IDENTICAL=True` · SHA-256 `37B2EFA05B958A1257BCA224D977205C57E10A0E90A326FA7F9DD784CD471BD5`
- **Output Artifact:** `C:\orraea-odin-target\fano-council-a002\run1.txt`

## 1. Real Donor Bindings (Zero Edits to Frozen Packages)
- `glasswing-phoenix-a001/src`: `PHX_Poly_Escalator_V3`
- `phantomwing-a003/src`: `pw4_build_rm2_basis`, `pw4_solve_rm2`, `pw4_solve_rm2_noisy1` (**zero LUT fallback**)
- `forage_law/src`: `compute_hyp_weights_q16`, `Monitor`, `step`
- `credit_law/src`: `shapley_credit_exact_int`
- `holonomia-a001/src`: `Gauge_Z256`, `z256_plant_flux`, `z256_wipe_crater_interior`, `z256_camouflage_tick`, `z256_perimeter_wilson_loop`
- `palindromia-a002/src` + `palindromia/src`: `pack_vault_8x8`, `evolve_lin2x2`, `reverse_lin2x2`, `unpack_vault_8x8`
- `homeo_law/src`: `Schmitt`, `start`, `schmitt_step`, `wake_gate_certified`, `can_deactivate_sentinel`, `Bank`, `Ledger`, `initialize`, `dual_tier_admit`, `consolidate_and_govern_bank`, `verify_conservation_watchdog`
- `act_law-a004/src`: `Ecology`, `observe`, `discover`, `refine_pairs`, `resid_l1`, `eval_law`
- `perfect-cell-a001/src`: `pc_xorshift64`, `pc_popcnt16`, `pc_permille`

## 2. All Defects Discovered & Repaired
1. **Stationary-world wake leak & crater bypass (repaired):** Gated periodic `Palindromia` wake probes on `had_shift` and routed `W6_CRATER` fossil lookups through `act_win`.
2. **`I1_RARE50_NOISE` sample sparsity (repaired):** Raised observation count `128 → 256` (within `act_law.CAP = 512`), lifting recovery from `1/2` → **`2/2` laws**.
3. **`W5B_ABAGL` glitch sensitivity (repaired):** Added per-cell majority vote (`votes[64]`) + live `pw.pw4_solve_rm2_noisy1` fallback on `res.inconsistent > 0`, lifting `W5B_ABAGL` from `650` → **`960 pm` (`+310 pm`)** while keeping `W7_NULL` clean at `483 pm` (`0/627` wake passes).
4. **`I2_POISON_SHELT` sentinel & twin contract (repaired):** Used `homeo_law`'s real additive zero-sum twin fold (`+1*x0+1` + `-1*x0-1`) and admitted the locked sentinel via `STATE_ACTIVE` verified by `can_deactivate_sentinel(s).status_u8 == ST_REFUSED_SENTINEL_LOCK`, lifting `TRACK_B_ALL_OK` to **`true` (`4/4` PASS)**.

## 3. Verified Zero-Dead-Weight Summary
- **Track A (`A0_FULL7`):** **`mean_acc = 966`**, **`mean_late = 979`**, `W7_NULL = 483` (`0/627` wake passes). Every single ablation drops both overall `mean_late` and its specific target world by `-114` to `-498 pm`:
  - `-GW`: `-277` (`W0_MAJ5@4`) · `-PW`: `-498` (`W3_3XOR@8`) · `-FORAGE`: `-498` (`W3_3XOR@8`)
  - `-CREDIT`: `-251` (`W3_3XOR@8`, `-96` overall) · `-HOLON`: `-209` (`W6_CRATER`)
  - `-HOMEO`: **`-218`** (`W5B_ABAGL`, `-151` on first-128t A-return) · `-PALIN`: **`-114`** (`W5B_ABAGL`, `-268` on first-128t A-return, `-199` on `W5_ABA` A-return)
- **Track B (`act_law-a004 → homeo_law`):** **`TRACK_B_ALL_OK = true`** (`4/4` worlds pass exact `g + e = y` watchdog; `0` fake laws on pure noise).

## 4. Remaining Boundaries
- Forage searches `3` candidate 6-bit offsets `{0, 4, 8}` on the 24-bit bus rather than all `19` contiguous offsets.
- Library registration is pending (not yet registered).
