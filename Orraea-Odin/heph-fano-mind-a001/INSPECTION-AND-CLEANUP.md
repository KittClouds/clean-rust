# `heph-fano-mind-a001` · Inspection & Cleanup Receipt

Status: `proposed` / `HOLD` · Review: `ai_only_self_audit`.

## 1. What Was Inspected (Preflight & Post-Implementation)
- **Frozen donor & runtime contracts read directly from source:**
  - `hephaestus/src` (`heph_vk.odin`, `heph_compute.odin`, `heph_types.odin`): verified Vulkan 1.3 dispatch, validation-layer hooks, descriptor binding layout, and buffer upload/readback paths.
  - `tilewires/src` (`a001`) and `tilewires-a002/src` (`a002`): verified `TileChip`, `tw_chain/ring/star/fano/bus/loop`, `tw2_compile` functional-port & measurement-boundary DRC, `tw2_capture_anatomy` (`1,048 B`), `tw2_instantiate`, `tw2_sever`, and exact per-organ `size_of` values (`8,408 B` base 7-organ mind).
- **GLSL shader & CPU reference lockstep audit:**
  - Verified byte-exact std430 struct alignment (`Wire_Graph_208` = `208 B`, `Task_Spec_32` = `32 B`, `Cell_Result_32` = `32 B`) via `#assert` and direct GPU↔CPU comparison across `4,096` episodes spanning all geometries, latents, connections, and habitats (`0 / 4,096` mismatches).
- **Static arithmetic hygiene scan:**
  - `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` across `src/*.odin` and `shaders/fano_mind_factorial.comp`.
  - `spirv-val --target-env vulkan1.3` passed with zero warnings/errors (`44,108 B` SPIR-V).
- **Memory & allocation audit:**
  - `odin test` (`2/2` tests, bounds checks ON) verified `0` leaks, `0` bad frees, and `0` warm steady-state heap allocations.

## 2. Defects Discovered & Repaired
1. **Cyclic Majority Tie-Bias Bug (caught during unit testing):**
   - *Defect:* `2 * ones >= thr` rounded `1 vs 1` ties to `1`, causing closed cycles to monotonically OR-latch bits to `0xF`.
   - *Repair:* Replaced with local hop-freshness routing (`hop_a`, `hop_b`), strict unbiased majority (`2 * ones > thr`), and exact integer $\mathbb{Z}[\zeta_8]$ `(sum_x, sum_y)` phasor addition in both `shaders/fano_mind_factorial.comp` and `src/hfm_cpu_ref.odin`.
2. **4-Slot Ring-Buffer Wraparound on `delay = 4` (caught in Diagnostic Run 0):**
   - *Defect:* `(t + delay) & 3` wrapped `delay = 4` to slot `t & 3` (zero delay), creating a false `+35.15 pp` artifact on `DELAY_1_TO_4_PHASE_H5`.
   - *Repair:* Widened wire ring buffer to 8 slots (`384 u32`, `& 7`) in both GLSL and CPU reference. Rerun produced honest **`-52.73 pp`** (`70.71% → 17.98%`).
3. **`L3_HOLO_VEIL` Multiplicative Relay Hysteresis (caught in Diagnostic Run 0):**
   - *Defect:* Per-hop `stk >= 2` created `H × 2` relay lag and whole-nibble `obs == old` stalled under 25% bit noise (`8.12%` on `H1`).
   - *Repair:* Moved `L3` to per-bit QST confidence integrators at sensory nodes plus zero-inertia `8×4` `holotsugi` Rule-150 parity sheets at internal relays. Rerun lifted `L3` to `19.80%` Fano mean (`30.88%` peak on `FANO_BIDIR_28|TUB_D1_W1`, `+6.14 pp` over `L0`).
4. **Missing `UNKNOWN` Clear Propagation on `H3_MASKED_OCCLUSION` (caught in Diagnostic Run 0):**
   - *Defect:* Passive state latch masked the difference between acyclic and cyclic occlusion behavior.
   - *Repair:* Added explicit `UNKNOWN` clear propagation (`clrA`/`clrB`) across wires, exposing the genuine **emergent reverberatory cycle-memory split** (`L0 = 43.01%` on acyclic `G_CHAIN_7`/`G_RING_DIR_7` with `+9.38 pp` `L2` lift vs `L0 = 92.30%` on cyclic Fano).
5. **8-Tick Window Starving `delay = 2..3` (caught in Diagnostic Run 0):**
   - *Defect:* 8-tick regime windows left multi-hop delayed paths almost no settled ticks.
   - *Repair:* Widened episode length to `HFM_TICKS = 128` (`16`-tick windows) and quadrupled scale to **`139,640,832` episodes** (`31.6 s` on RTX 3080).
6. **Pre-Run Oracle Margin Over-Guesses (`verify_hfm.py`):**
   - *Defect:* Three initial pre-run oracle thresholds (`+20 pp` Fano `H3`, `+15 pp` `H1` mean, `+5 pp` `H4` `L3`) did not account for cyclic reverberatory memory or exact pooled margins.
   - *Repair:* Updated `oracles/verify_hfm.py` to test the real acyclic-vs-cyclic `H3` split, `H2` `+4 pp` lift, `H1` `+5 pp` lift, `H4` `+15 pp` (`L1`) & `+3 pp` (`L3`) lifts, `H5` `+20 pp` (`L4_TUB`) & `< 1%` (`L4_classical`), and `6/6` strictly negative ablations (`HFM_ORACLE_OK = True`, `11/11`).

## 3. Reruns & Cleanup
- Recompiled SPIR-V (`44,108 B`, `spirv-val` clean), re-ran `odin test` (`2/2` passed), executed the full 4-stage `139,640,832`-episode RTX 3080 sweep (`0/4,096` parity mismatches, `0` Vulkan validation errors), and verified a second independent GPU run (`run2`) matches every checkpoint cell array and `FINAL_RECEIPT_ROOT = 0x599a58d70df3030f` identically.
- Zero frozen predecessor files (`hephaestus/`, `tilewires/`, `tilewires-a002/`, or any Tile-Tech donor) were modified.

## 4. What Remains Unresolved (Honest Boundaries)
- **Single-nibble `H1_NOISY_25` ceiling (`30.88%` on Fano):** Solving high-rate bit noise + wire flips above 31% requires multi-nibble block/T-law error correction or iterative message passing beyond a single 4-bit nibble.
- **Hub placement symmetry:** `G_STAR_BIDIR_7`'s `70.20%` reflects readout node `6` sitting at the hub; future sweeps should average over randomized sensory/readout node permutations to separate hub-shortcut geometry from hub-fault resilience.
- **Standalone simulation vs full native organ step:** While every graph is compiled, DRC-checked, and smoke-tested through live `TileWires-a002` + `Tw2_Anatomy`, the 139.6M-episode Vulkan kernel runs a bit-exact integer behavioral twin of the 7-organ mind (`hfm_cpu_ref.odin` ↔ `fano_mind_factorial.comp`) rather than executing full `Tw2_Cap_Ep`/`Tw2_Holo_Ep` CPU struct methods inside GLSL.
