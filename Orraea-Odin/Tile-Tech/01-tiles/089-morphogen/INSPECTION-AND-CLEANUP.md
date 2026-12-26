# `MORPHOGEN-A001` — Inspection & Cleanup Receipt

## What Was Inspected
- **Live read-only donors (100% untouched):** `cap-frozen/src` (`Cap_Model`, `Cap_Factor`, `cap_factor_eval`, `cap_omega_has`, `cap_omega_set`, `cap_e_get`, `cap_e_add_checked`), `walshveil/src` (`wv.fwht_column`), `yggdrasil/src` (`ygg.depth_bin`), `credit/src` (`crd.crd_clamp`).
- **Self-code (`morphogen/src/*.odin`, `cli/main.odin`, `oracles/verify_mg.py`):**
  - Zero world IDs, zero species hints, zero hardcoded ordering, zero peeking at `w.is_test` inside `mg_grow_step`, `mg_propose_species`, `mg_score_mdl`, or `mg_backfit_pass`.
  - Zero floats, zero `do`, zero `/` or `%` inside `src/*.odin` (`STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`).
  - Replaced `cap-frozen`'s 1-multiply `cap_split_half` with avalanche-clean `mg_split_half` across the unified cross-species `Ω_A/Ω_B` tournament.
  - Confirmed `0` warm heap allocs, `0` leaks, `0` bad frees (`mem.Tracking_Allocator`), and **`0` conservation drifts across all `896/896` runs**.

## Defects Discovered & Repaired
1. **Contextless wrapper (`src/mg_core.odin`, `src/mg_crucible.odin`):** `ygg.depth_bin` omits `"contextless"`; added `mg_ygg_depth` wrapper calling live `ygg.depth_bin` with `runtime.default_context()` (zero edits to `yggdrasil`).
2. **Compound-sum blindness (Iter 1 → 2):** Replaced `nz`-only MDL and `|e|<=7` clipping with exact Elias-gamma Bit-MDL + range-free `RANK1` regime 3 + coordinate backfitting (`W5_TRIPLE` `34.50% → 48.10%`).
3. **Bimodal L1/median hijacking (Iter 2 → 3):** Replaced trimmed median with `12.5%`-tail trimmed integer mean (pure subtraction helper `mg_div_round_i64`, zero `/`) + strict `+8`-bit backfit swap guard subtracting `old.spec_nz` (`W5_TRIPLE` `48.10% → 65.50%`, `NE_MAE 3.388 → 1.536`, beating all monocultures and `MORPH_RND`).

## Reruns Executed
- Full `build.ps1` rerun: `2/2` tests (`63.3091ms`), `run1 == run2` SHA-256 `608c69b1d5e05027356ba68fb7f6353c854db78022cd91613ed2b03af98cbf12` (`21,925 B`), `FINAL_RECEIPT_ROOT=0xe374c39e4f017e08`, `MG_ORACLE_OK=True` (`11/11`).

## Unresolved / Out-of-Scope
- Offering **both** trimmed-mean and median proposals per species and letting `Ω_B` pick the winner may combine Iter 2's `99%+` single-species precision with Iter 3's `65.50%` (or higher) compound recovery — deferred to `morphogen-a002`.
- Adding a 5th/6th species (e.g. `palindromia` reversible state, `syzygy` gauge, `ntt` polynomial, `phase-warper` involution) and growing organs online mid-stream remain future work.
- Frozen/donor trees untouched; zero git commits/pushes; build outputs strictly under `C:\orraea-odin-target\morphogen\`.
