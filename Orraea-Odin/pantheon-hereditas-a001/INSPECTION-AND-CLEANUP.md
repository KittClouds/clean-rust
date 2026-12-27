# PANTHEON · HEREDITAS (`pantheon-hereditas-a001`) · INSPECTION AND CLEANUP

**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Owner Charter:** Lacey · *PANTHEON · HEREDITAS (Research planning pass I)*

---

## 1. Preflight & Post-Implementation Inspection

- **Inspected Donors Directly from Source Before Coding (`642` files across `25` frozen directories):**
  - Four-Mind Diamond & GOO V3: `goov3-four-minds-a001`, `tilewires-a003` (`tw3_types_drc.odin`, `tw3_goo_bus.odin`, `tw3_endpoints_ablations.odin`), `gmn-a001` (`gmn_types.odin`, `gmn_pool.odin`), `glasswing-phoenix-a001` (`PHX_WingV3`), `phantomwing-a003`, `mimesis`, `tilewires`, `tilewires-a002`.
  - Plasticity & Blastema: `blastema`, `blastema-a002` (`stem.odin`, `world.odin`, plus `ten-tile-drive-a001` rhythm-jitter findings), `synaptogenesis-next`, `stem-cell-a004`.
  - NOMOS Law Tiles: `synapse_law/a002` (`bitplane.odin`, `learner.odin`, `interval_compact.odin`, `moe.odin`, `feistel.odin`), `attn-law-a001`, `act_law-a004`, `holo_law` (`firewall.odin`, `analogy.odin`, `types.odin`), `homeo_law` (`ecology.odin`, `lifecycle.odin`, `stability.odin`, `types.odin`), `credit_law` (`shapley.odin`, `graph_blame.odin`, `types.odin`), `forage_law/v02` (`session.odin`, `math_domain.odin`, `types.odin`), plus `seven-law-minds-a001`.
- **Static Hygiene & Allocator Verification:**
  - `WAVE1_STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` · `odin test` `1/1 PASS` (`0` leaks)
  - `WAVE2_STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` · `odin test` `1/1 PASS` (`0` leaks)
  - `WAVE3_STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` · `odin test` `2/2 PASS` (`wave3_blastema` + `wave3_nomos`, `0` leaks)
  - `WAVE4_STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` · `odin test` `1/1 PASS` (`0` leaks)
- **Post-Run Custody Re-Verification:** `HEREDITAS_DONOR_CUSTODY groups=25 checked=642 missing=0 mismatches=0`.

---

## 2. Defects Discovered & Repaired During Implementation

1. **Wave I `w1_make_sl_xor_dataset` Fit/Holdout Row Indexing:**
   - Initial `x := i & 15` split all odd `x` into `sl.admit`'s holdout half (`i & 1`) and all even `x` into fit rows (`(i & 1) == 0`), starving `fit_2layer_xor_data_driven` of full truth-table coverage (`acq_pm = 500`). Fixed to `x := (i >> 1) & 15` and added negative axes `-e0, -e1` so both splits observe all 16 truth patterns and XNOR laws (`1,000 pm`).
2. **Wave II `h4_pool_step_energy_safe` Injection Node & `kh` Stride:**
   - Initial prototype injected energy at `p.u[0]` (clad border `K=2`) rather than the lane entrance `(5, 2) = p.u[5*nx+2]` and mixed stride-12 with stride-11 `(W-1)` on `kh`. Aligned cleanly with `tw3_goo_bus.odin`'s exact `kh[5*11+c]` layout and `rx = (5, 8)` with `lerr = 0`.
3. **Wave III Donor Package-Name Collision (`credit` vs `credit_law`):**
   - Identified that `gmn-a001 -> cap-hildi-ex-nihilo-a001` imports `credit/src` (`package credit`), which collides with `credit_law/src` (`package credit`) if linked in one Odin executable. Split cleanly into isolated `wave3_blastema` (`H05`) and `wave3_nomos` (`H06`) binaries without altering any frozen donor.
4. **Wave III NOMOS `L2_ACT_LAW` & `L4_HOMEO_LAW` Boundary Fixes:**
   - Increased `L2` observation count `32 -> 64` so held-out points satisfy `al.coherence_gate_holdout` (`n_act >= 8`). Corrected `L4` sentinel probe `expected_y` (`2*2 + 2 = 6`) so `hm.locked` enforces `ST_REFUSED_SENTINEL_LOCK (8)`.
5. **Wave IV `H07` Axis Vector for Contradicted `XNOR` Re-Crystallization:**
   - Added `ax2, ax3` (`w2, w3`) alongside `{ax0, -ax0, ax1, -ax1}` in `S2_AUTOGENESIS_REGULATED` so post-shift contradicting XOR/XNOR targets over `(wa, wb)` with `wb in {2, 3}` crystallize to `1,000 pm`.

---

## 3. Cleanup & Remaining Open Items

- Consolidated shared zero-div integer helpers (`her_div_u64`, `her_permille`, `her_splitmix64`, `her_fnv_u64`) inside [her_types.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/pantheon-hereditas-a001/shared/her_types.odin).
- Removed disposable `wave3_regeneration_nomos/` scratch directory, `*debug*.json` files in `C:\orraea-odin-target\pantheon-hereditas-a001\`, and Python `__pycache__` folders before hashing `ARTIFACT-MANIFEST.json`.
- Remaining open boundaries (`HOLD`): frozen `tilewires-a003` defects `W5`/`W6` left intact in donor tree; Wave I–IV targets cover `6`-bit Boolean / `12`-edge GOO testbeds rather than unconstrained continuous environments.
