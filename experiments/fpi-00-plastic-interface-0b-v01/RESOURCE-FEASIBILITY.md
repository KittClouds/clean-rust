# RESOURCE-FEASIBILITY · `fpi-00-plastic-interface-0b-v01`

**Posture:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)  
**Empirical Baseline Anchor:** Stage `0A.3-T` executed across all 5 phases using **`1,294.13 s` cumulative CPU** (`2,018.17 s` wall) and peak **`201.77 MiB`** incremental RSS (`< 300 MiB` peak child worker RSS), well below `7,200 s` CPU and `2,048 MiB` RSS limits.

---

## 1. Resource Budget Constraints (`Stage 0B.1`)
- **Hardware / Scheduling:** CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), max `2` aggregate threads, Windows `BelowNormal` (`0x4000`), serialized single-worker subprocess execution.
- **Memory Limits:** `<= 2,048 MiB` incremental process-tree RSS, `>= 2,048 MiB` host RAM free before spawning each phase.
- **Parameter & State Limits:** `<= 50,000` `(fixed_trainable + mutable_P + retained_M)` elements per arm; two prospectively fixed seeds (`20261204`, `20261205`), `<= 12` epochs, `<= 1,000` optimizer steps.

---

## 2. Per-Arm Compute, Latency & Memory Feasibility Estimate

Based on Stage `0A.3-T` measured `B7_GRU_W32` (`~165s` train CPU / `2` seeds -> `~92s/seed` CPU) and `B7_GRU_W64` (`~94s/seed` CPU, `~161s/seed` wall, `~40s` `DEV_CONFIRM` eval), scaling cleanly for `T_within = 4` sequential inner ticks + explicit `(M_t, P_t)` operations (~`2.6x`–`3.2x` BPTT compute over `T=1` `B7_GRU`):

| Tier / Arm Roster | Width / Ticks | Params (`Fixed + M + P`) | Est. Train CPU (2 seeds, `12ep`) | Est. Confirm + CI CPU | Est. Peak Child RSS |
|---|---|---:|---:|---:|---:|
| Tier 0 Frozen Stage `0A.3-T` Refs (6 arms + `Exact_B6_Frozen`) | N/A | `<= 6,491` | ~15 s (`Static` x 2) | ~120 s | `< 220 MiB` |
| `R0_Plain_GRU_W32` / `W64` | `32,64` / `T=1` | `11,715` / `35,619` | ~370 s (4 runs) | ~150 s | `< 300 MiB` |
| `R1_Addressable_Fixed_GRU_W32` / `W64` | `32,64` / `T=1` | `~13,200` / `~38,900` | ~440 s (4 runs) | ~170 s | `< 300 MiB` |
| `CTM_Base_W32_T4` / `W64_T4` | `32,64` / `T=4` | `12,227` / `36,643` | ~960 s (4 runs) | ~320 s | `< 350 MiB` |
| `CMM_Ctrl_W32_T4` / `W64_T4` | `32,64` / `T=4` | `14,289` / `43,548` | ~1,120 s (4 runs) | ~380 s | `< 380 MiB` |
| `CMM_MatchedFixedP_W64_T4` (`CI-06`) | `64` / `T=4` | `47,037` (`0` mutable $P$) | ~600 s (2 runs) | ~200 s | `< 380 MiB` |
| `PlasticCTM_FastP_W32_T4` / `W64_T4` | `32,64` / `T=4` | `16,285` / `47,037` | ~1,320 s (4 runs) | ~440 s | `< 420 MiB` |
| Causal Intervention Suite (`CI-01..CI-10`, `W64` `2` seeds) | `64` / `T=4` | N/A (eval only) | 0 s | ~1,100 s | `< 350 MiB` |
| **Stage `0B.1` Estimated Total** | Full Ladder | `<= 47,037 <= 50,000` | **~4,825 s CPU** | **~2,880 s CPU** | **Peak `< 420 MiB`** |

---

## 3. Explicit Feasibility Flag & Revision Request Trigger

- **Cumulative CPU Feasibility Warning:** Full execution across **both widths (`32` & `64`), both seeds (`20261204, 20261205`), `T_within = 4` unrolls, `R1` + `CTM` + `CMM` + `CMM_MatchedFixedP` + `PlasticCTM`**, AND all 10 Causal Interventions (`CI-01..CI-10`) totals **~`7,705 s` estimated CPU (~`2.1–2.5 hours` wall)** — right at or **~7% above the `7,200 s` initial cumulative CPU allocation!**
- **Pre-Authorization Options for Owner Review (Before Any `OWNER:GO`):**
  1. **Option A (Recommended — Modular Two-Wave Budget):** Authorize Wave 1 Pilot + Width `64` full ladder (`W=32` deferred to targeted check, OR expand cumulative CPU budget prospectively from **`7,200 s` -> `10,800 s`** so the entire matched `W32`/`W64` x `T1`/`T4` ladder + all `CI-01..CI-10` causal forks complete without a mid-run CPU cap interruption).
  2. **Per-Phase Wall Cap (`1,800 s`):** Because every training seed & intervention batch executes in its own serialized subprocess (`~180–450 s`/subprocess), single-phase wall times remain safely **`<= 500 s` (`< 28%` of `1,800 s`)**, and incremental RSS stays **`< 450 MiB` (`< 22%` of `2,048 MiB`)**.
