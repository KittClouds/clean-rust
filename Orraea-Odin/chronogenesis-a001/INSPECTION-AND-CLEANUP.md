# `CHRONOGENESIS-a001` · Inspection & Cleanup Receipt

Status: `proposed` / `HOLD` · Review: `ai_only_self_audit`.

## 1. Preflight Inspection (Actual Source Read)
- **HARPER Resolution:** Full codebase (`Orraea-Odin/`, `docs/`, `experiments/`) and ORRÆNIX Workbench R02 archive search (`orraenix_archive_search`) confirmed there is **no** tile named `harper`; the canonical tile is **`HEPAR`** (`Orraea-Odin/hepar/`, Tile `#024`, registered in R02 as `lacey-hepar-p02-20261222` and `hepar-a001`). Inspected `hepar/src/hpr_kernels.odin` & `hpr_types.odin` (structural necessity, Pin/Shelf/Recycle economic residency, zero-div `hepar_pow2_neg_q16`) and imported `hepar/src.hepar_pow2_neg_q16` directly — zero invented substitute.
- **Donor Contracts Inspected:**
  - `vitalis/src/vt_treasury.odin`, `vt_economy.odin`, `vt_invest.odin`, `vt_types.odin`: exact 3-currency conservation (`avail >= 0`, `issued == avail + reserved + consumed`) and surprise/utility tracking.
  - `homeostasis/src/hm_core.odin`: dual-axis per-lane intrinsic excitability and deadband-slew corridor controller.
  - `holotsugi/src/sheet.odin`, `mend.odin` (`8 B`, `d = 24`) and `holotsugi-qst/src/sheet.odin`, `body.odin` (`4 B`, `d = 12`): verified bit-exact `256/256` codeword parity in `src/cg_test.odin`.
  - `credit/src/crd_kernels.odin`, `hephaestus/src`, `tilewires/src`, `tilewires-a002/src`, `heph-fano-mind-a001/src`.
- **M3-a001 Negative Lessons Avoided:** Zero privileged target access in physiology, zero predetermined transition ticks (`t_switch`, `t_fam_s`, `hb_period`, `ecl_cd`, `d_fb`, `env_sig_amp`, `env_bg_noise` all randomized in `rng_env`), zero simulated operation discounts (every active tick pays `4`, TX/RX packet pays `1`, dormant maintenance pays `0/1/2`), and 4 strictly separated random streams (`rng_env`, `rng_lrn`, `rng_cor`, `rng_int`).

## 2. Defects Discovered & Repaired During Iterative Inspection
1. **`S7`/`S8` Bitmask Swap (Run 0):** `sched - 4` mapped `S7` to `V+H` and `S8` to `HOMEO` instead of the commission's `S7=HOMEO, S8=V+H` table → repaired with explicit `CG_SCHED_MASK_LUT`.
2. **4-Tick Event Horizon Starving 6-Hop Graphs (Run 0):** `G_CHAIN_7` and `G_SERPENT_7` (5–6 hops) could not reach readout node `6` in 4 ticks → widened event window to 8 ticks.
3. **`T2_HOLOTSUGI_4B` Pre-Mending & Unpaid-Maintenance Masking (Run 0):** `ht4_mend` degraded `k >= 4` flips before `ht4_read` → replaced with direct `holotsugi-qst` exact `d = 12` nearest-sheet `ht4_read`, achieving `99.84%` at `k = 4` vs `30.63%` for equal-byte `T1_TMR`.
4. **LCG Low-Bit Lattice Artifact in `mat_corrupt_distinct` (Rev 1):** `lcg(rng_cor) & 31` cycled consecutive mod-8 residues without collisions (`T1_TMR` falsely read `99.89%` at `k = 8`) → repaired by extracting high bits `(lcg(...) >> 16) & mask`.
5. **Single-Tick Reward Starving Multi-Hop Relays & Miss-vs-Waste Sign Bug (Rev 1–2):** Crediting only the final tick's `act_mask` and penalizing missed events with `-20` drove `VITALIS`/`HEPAR` into a self-reinforcing sleep spiral → repaired with causal participation mask `ev_part_mask` and separating under-activation miss vigilance (`surprise += 16`) from over-activation silence/fever waste (`-10 / -28`).
6. **Stale Wire Echo Loops on `G_SERPENT_7` (Rev 2):** Adding demand on every packet caused feedback loops (`n2->n1`, `n6->n0`) to self-excite → repaired via pure local hop-freshness acceptance (`ha < in_ha[dst]`).
7. **Hidden Fixed-Threshold Pre-Tuning on `S4_PHYS_FIXED` (Rev 3):** Fixed `theta = 16` sat squarely between constant signal `20` and noise `10` → removed by drawing unknown per-episode `env_sig_amp`, `env_wire_amp`, and `env_bg_noise` from `rng_env`.

## 3. Final Adversarial Self-Review, Cleanup & Reruns
- **Zero-leakage check:** Inspected `decide_organ_active` / `cg_decide_organ_active` signatures — `hab`, `eff_hab`, `cur_target`, `t_switch`, `t_fam_s`, `env_sig_amp`, `env_bg_noise` do NOT exist in scope.
- **Abandoned code removed:** Removed unused `ht4_look` / `ht4_kin_tally` / `ht4_mend` dead helpers from active shader and CPU ref after switching `T2` to exact `d = 12` `ht4_read` (history preserved in `NEGATIVE-RESULTS.md`).
- **Post-cleanup verification:**
  - `STATIC_SCAN float_hits=0 do_hits=0 div_hits=0 mod_hits=0` across `src/*.odin` AND `shaders/chronogenesis.comp`.
  - `spirv-val --target-env vulkan1.3` clean (`81,740 B`).
  - `odin test` `2/2` passed (`8.29 ms`, bounds ON, `0` leaks, `0` bad frees).
  - GPU↔CPU bit-exact parity: **`0 / 4,096` mismatches**, **`0` Vulkan validation errors**, **`0` energy conservation violations** across all `32,440,320` nominal + extended episodes.
  - Dual-pass RTX 3080 determinism verified (`run1 == run2` across all 4 stage roots, `ext_root`, `developmental_trace.json`, and `FINAL_RECEIPT_ROOT = 0x5d6263d716fd4f3f`).
  - Independent oracle `verify_cg.py`: **`CG_ORACLE_OK = True` (`10 / 10`)**.

## 4. Unresolved Boundaries (Open Honestly)
- `S2_PRIORITY_STATIC` (`81.52%`) still leads short-horizon 256-tick mean accuracy because `D >= 10` coincides with the minimum `env_sig_amp = 10` and `rx_req != 0` bypasses `D`; testing lower sub-threshold signals (`env_sig_amp = 4..8`) with higher noise floors (`env_bg_noise = 12..20`) is left for `CHRONOGENESIS-a002`.
- `V × M` (`-10.49 pp`) homeostatic clamping antagonism remains an open physiological coupling problem: replacing fixed `target_ema` with utility-modulated homeostatic setpoints is the clearest next hillclimb.
- No frozen predecessor files were modified.
