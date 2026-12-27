# STEM-CELL-A002 · Mandatory Inspection & Cleanup Receipt

- **Campaign / Attempt:** `stem-cell-v01` / `stem-cell-a002`
- **Standing:** `proposed` · `HOLD` · `ai_only_self_audit`

## 1. What Was Inspected
- **Donor Source Code Preflight Audit:** Read `granularia-a001/src/gr1_granularia.odin`, `granularia-a001/RESULTS.md`, `gmn-a001/src/gmn_types.odin`, `gmn-a001/src/gmn_pool.odin`, `gmn-a001/src/gmn_mesh.odin`, and `stem-cell-a001/src/*.odin`.
  - Audited exact integer flux truncation `(K * ad) >> 9`, nonlinear floor damping `dm = (v >> s_u) + (1 if (v >> s_u == 0 && v > 0) else 0)`, and `.PHYSIS` / `.TERO` / `.HYBRID` permeability updates.
  - Audited `granularia-a001`'s `ftau` 1-bit bias rail for `f(00) = 1` and explicitly separated `f(00) = 0` (`b = 0`, fixed `tau = 1`) from `f(00) = 1` (`b = 1` polarity regulator) in `STEM-CELL-A002` so zero hidden bias bits leak into `b = 0` claims.
- **Anti-Leakage & Hidden-State Audit:**
  - Verified zero hidden minterm decoding in `M0..M6` and `sc2_morpho.odin` (`M7` is strictly isolated as the labeled A001 comparator).
  - Verified identical `m = 0` initialization, identical inherited rules across all cells in every population, zero task IDs, zero global loss coordination in `train_shared_habitat`, and zero TwinTsugi (`twintsugi_hits = 0`).
  - Verified `pool_wave_sum == 0` before every frozen `M7` eval probe (`total_wave_leaks = 0`), `total_eval_scars = 0`, `max_lerr = 0`, `total_neg_clamps = 0`.
- **Donor Custody Verification:** Confirmed `gmn-a001` (`16/16` manifest files) and `stem-cell-a001` (`14/14` manifest files) SHA-256 unchanged after execution.

## 2. Defects Discovered & Repaired During Implementation
1. **Shared-Tissue Attenuation & Receptor Symmetry (`sc2_morpho.odin`):** Initial `7×7` `s_u = 4` sheet attenuated `x1` to zero before reaching distant cells, and horizontal receptors `(2,0)-(2,1)` vs `(2,3)-(2,4)` had asymmetric left-right orientation relative to `x0, x1`. Repaired by using a compact `5×5` continuous sheet (`25` nodes, `40` edges) with 100% left-right symmetric vertical receptors `(r,c)-(r+1,c)`, enabling exact sign-preserving mirror reflection `mirror_K` (`4/4, 4/4`) and adopting the `SC2-G1`-discovered `M5_TERO` flux dynamics uniformly across all shared-tissue habitats.
2. **`REV_CONF` Blank-Default Premature Lock (`sc2_reg_cons_temp.odin`):** Initial `REV_CONF` incremented confidence on blank `s == 0 && r == 0` defaults, prematurely locking before positive inputs were seen (`7/8` normal, `5/8` `adv_rep`). Repaired to increment strictly on confirmed positive matches `s == 1 && r == 1` (matching `S1/S3/S7`!) and decrement `-1` on any error `s != r`, achieving `8/8` on normal, `adv_rep`, `noise`, and `regime_flip`.
3. **Co-Localized vs Spatially Separated `SC2-G4` Attribution:** Co-locating `H2 (XOR, XNOR)` at `(1, 2)` cleanly separated pure material differentiation (`H1`, `b = 0`: `swap_pos = 4,4`, `mirror_K = 4,4`, `swap_state = unchanged`) from pure individual × material differentiation (`H2`, `b = 1`: `swap_state_c0_f1 = 4/4`, `reset_K = 3,3`).
4. **Removed Temporary `ecm_stiff` Scaffold:** Tested membrane stiffening during debugging, observed it slowed `H6` niche reversal from `4/4, 4/4` to `3/4, 4/4`, and removed it cleanly so `train_shared_habitat` stays minimal and un-tuned.

## 3. Final Verification After All Repairs
- `STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0 twintsugi_hits=0`
- `odin test`: **1/1 PASS** (`8.80 s`, `0` memory leaks)
- Dual-pass release runs (`run1`, `run2`): byte-identical `origin_root = 0x1ff12120733956d0`, `908,091,576` ops, `1,856 ms` / `2,133 ms`
- Independent Python 3 oracle (`oracles/verify_sc2.py`, including exact `fractions.Fraction` rational `M0` check): **`STEM_CELL_A002_ORACLE_OK = true` (6/6)**

## 4. What Remains Unresolved / Open
- Scientific qualification remains **`HOLD`** (`ai_only_self_audit`).
- Shared-tissue crowding on 3-input concurrent pairs (`H3`, `H4`) and `4`/`8`-cell continuous populations (`H5`, `N = 8`) remains open on a 40-edge sheet under purely uncoordinated local updates; investigating larger low-attenuation `TERO` meshes or inhibitory lateral competition is deferred to `a003`.
- Exhaustive `256`-function autonomous acquisition on 3-input raw ports (`PARITY`/`MUX` remain `false` on `3×3` `M3` under `2,500`-step local 3-factor) remains open.
