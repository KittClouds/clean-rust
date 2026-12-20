# REVISED-RESOURCE-FEASIBILITY · `fpi-00-plastic-interface-0b-v01`

**Governing Amendment:** `Lock 09` (`note_efcbc5173d9243a9`)  
**Posture:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)  
**Recommendation:** Request Owner approval of **`10,800` cumulative CPU-seconds** (up from `7,200 s`) paired with a staged **`DEV_TRAIN`-Only Pilot First (`PILOT-EXECUTION-CONTRACT.json`)**.

---

## 1. Hard Process & Memory Limits Retained
- **Compute:** CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), max `2` aggregate threads, serialized Windows `BelowNormal` (`0x4000`) execution.
- **Memory & Phase Wall:** `<= 2,048 MiB` incremental process-tree RSS, `>= 2,048 MiB` available host RAM, `<= 1,800 s` wall-clock review boundary per declared phase (`pause and preserve` on breach).
- **Cumulative Metering Rule:** Sum ALL parent supervisor + child subprocess CPU and wall durations (unlike Stage `0A.3-T`'s initial Stage `04`-only `461.971 s` summary; true `0A.3-T` cumulative total was `1,294.13 s` CPU / `2,018.17 s` wall).

---

## 2. Recalculated Full Stage `0B.1` CPU Cost Including Added Lock 05 Controls

| Component / Subprocess Phase | Width / Ticks | Parameter Budget (`Fixed+M+P`) | Est. Train CPU (2 seeds) | Est. Tune + Confirm + CI CPU | Phase Wall Est. |
|---|---|---:|---:|---:|---:|
| **`DEV_TRAIN`-Only 7-Check Pilot** (`W64`, 1 seed, 384w timing) | `64` / `T=1,4` | `<= 44,065` | ~190 s | ~40 s (unit checks) | `< 260 s` |
| Tier 0 Frozen Refs (`B2,B3,B8,Diag,Static,Exact_B6_Frozen,B6,B6b`) | N/A | `<= 6,491` | ~15 s | ~165 s | `< 220 s` |
| Tier 1 (`R0_Plain_GRU` & `R1_Addressable_Fixed_GRU`, `W32,W64`) | `32,64` / `T=1` | `11.7k–38.9k` | ~810 s | ~320 s | `< 250 s`/sub |
| Tier 2 Identical-Param `CTM_Base` (`T=1` & `T=4`, `W32,W64`) | `32,64` / `T=1,4` | `15,211` / `41,931` | ~1,330 s | ~490 s | `< 320 s`/sub |
| Tier 3 `CMM_Ctrl` (`W32,W64`) + `CMM_MatchedFixedP` (`W64`, `CI-06`) | `32,64` / `T=4` | `16,251`–`43,995` | ~1,720 s | ~580 s | `< 360 s`/sub |
| Tier 4 `PlasticCTM_FastP` (`W32,W64`, `T=4`) | `32,64` / `T=4` | `16,833` / `44,065` | ~1,380 s | ~460 s | `< 390 s`/sub |
| Interventions `CI-01..CI-10` + `CI-08` Schedule/Corr + `CI-07` Fork | `W64` (2 seeds) | Eval only | 0 s | ~1,355 s | `< 450 s`/batch |
| **RECALCULATED FULL STAGE `0B.1` TOTAL** | Full Matrix | **`<= 44,065 <= 50,000`** | **~5,445 s CPU** | **~3,410 s CPU** | **All `< 450 s`/phase** |

### Budget Comparison
- **Estimated Full Matrix Total:** **`8,855 s` CPU** (`5,445 s` train + `3,410 s` eval/interventions), **exceeding `7,200 s` by `+1,655 s` (+23.0%)** due to Lock 05's matched `CTM_T1`, `R1_Addressable_Fixed_GRU`, `B6b`, and the `DEV_TRAIN` Pilot.
- **Proposed `10,800 s` Cumulative CPU Option:** Grants **`1,945 s` (~22.0%) clean headroom** above the `8,855 s` estimate while maintaining peak process-tree RSS `< 450 MiB` (`< 22%` of `2,048 MiB` ceiling) and `< 450 s` per-phase wall (`< 25%` of `1,800 s` boundary).
- **Recommended Staged Authorization Path:**
  1. Authorize **Pilot-Only (`~230 CPU-s`, `DEV_TRAIN` only)** or **`10,800 CPU-s` full-matrix Option A** (locking Width `64` core controls first if Wave-1 scoping is preferred over full `W32`+`W64` replication).
  2. No `DEV_CONFIRM` execution occurs until Pilot Checks `PILOT-01..07` pass.
