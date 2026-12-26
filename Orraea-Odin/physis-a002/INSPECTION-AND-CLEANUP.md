# PHYSIS-A002 · Inspection and Cleanup Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `physis-a002`  
**Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

---

## 1. What Was Inspected

- **Preflight Donor Custody:** Inspected `Orraea-Odin/Tile-Tech/01-tiles/071-physis/` (`src/types.odin`, `src/reservoir.odin`, `attempts/a001/RESULTS.md`). Confirmed `physis-a002` is **100% standalone** under `Orraea-Odin/physis-a002/` with zero modifications to `071-physis`, `proteus-a001`, `proteus-a002`, or any other directory.
- **Full Implementation Audit:** Inspected `src/ph2_types.odin`, `src/ph2_gel_physics.odin`, `src/ph2_proteus_gel_cpu.odin`, `shaders/physis_a002.comp`, `cli/main.odin`, `oracles/verify_ph2.py`, and `build_and_run.ps1`.

---

## 2. Defects Discovered & Repaired

| # | Defect Discovered | Where | Resolution | Re-Verified? |
|---|---|---|---|---|
| 1 | **Unsigned `u32` underflow risk in Oobleck stiffening:** `if ke > 16 { ke -= 6; if ke < 16 ... }` would underflow `u32` when `ke in 17..21`. | `src/ph2_proteus_gel_cpu.odin` | Replaced with `ke = ke - 6 if ke > 22 else 16` before first compile; matched identically in `shaders/physis_a002.comp`. | Yes (`0 / 2,560` parity) |
| 2 | **Explicit diffusion CFL instability (`k_max = 224`, `s_k = 8`):** Exceeded $\Delta \cdot K_{\max} / 2^{s_K} < 1$, causing wave overshoot to `4,096` and `wave_sum = 31,639` after rest. | `src/ph2_gel_physics.odin`, `src/ph2_proteus_gel_cpu.odin`, `shaders/physis_a002.comp` | Enforced CFL-safe `k_max = 112` (`s_k = 8` on 1D/Ring, `s_k = 9` on 2D/Fano) and tuned wave damping `s_u = 4`, `s_relax = 6`, `delta_open = 6`. Eliminated all runaway melts (`0/36`), confirmed `wave_sum == 0` after `47` quiet ticks. | Yes (`PHYSIS_A002_ORACLE_OK=True`) |
| 3 | **Direct-drop confound in `G3` probe cell:** Uniform random noise could drop directly onto the distance-3 probe cell `(2,1)` instead of propagating through seams. | `src/ph2_gel_physics.odin` | Excluded direct drop on the single probe cell (`pos == 17 -> 18` on 2D, `pos == 7 -> 6` on Fano) while preserving exact matched total energy `8,192`. | Yes (`d3_peak = 30 vs 23` on 2D; honest Fano small-diameter boundary preserved) |

---

## 3. Adversarial Verification Summary

- **Truth-Blindness Audit:** Confirmed the gel update executes strictly *before* `y_obs` is computed and reads only `live_pred[i]`, `live_pred[(i+1)&7]`, and `sprev_out[i]`. Zero `y_true`, `y_obs`, or error access.
- **Zero Oracle Leakage:** All 8 Crucible 2 arms scored `12.4%–12.5%` on `H5` pure white noise across both `T = 128` and `T = 1,024`.
- **Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`. Strict Odin `-vet -warnings-as-errors` + `spirv-val --target-env vulkan1.3` passed.
- **Exact GPU ↔ CPU Parity:** **`0 / 2,560`** mismatches across all 8 arms at both `T = 128` and `T = 1,024`.
- **Dual-Pass Determinism:** **`true`** (`short_root = 0x20befb6bc55450c6`, `long_root = 0x9b91433c8e358884`).
- **Oracle:** `PHYSIS_A002_ORACLE_OK=True`.
- **Qualification:** `proposed` / `HOLD` / `ai_only_self_audit`.
