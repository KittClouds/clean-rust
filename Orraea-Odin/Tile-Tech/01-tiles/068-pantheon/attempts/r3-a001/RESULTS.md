# PANTHEON-R3-a001 · Results Summary

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Receipt Chain:** `43` receipts · `2,752 B` · `chain_root = 0x7a7852df95b733af`  
**Determinism:** `run1 == run2` byte-identical (`SHA-256 9166F20501BE7482F623D0C3D811D72F7004065BD138FF1AFB5FC183979F8AFB`)  
**Donor Custody:** `0/20` files changed (`echomantia/src` `0/5`, `echomantia/world` `0/1`, `prismatic/src` `0/14`)

## R3-G1 · Exhaustive Probe-Code Immunity (`m ∈ 1..16`)

- **`243 / 243` single-fault cases passed (`0` failures)** via real `pr.cal_init` / `pr.cal_feed` / `pr.aegis_decide`.

## R3-G2 · Biased + 1-Fault/Port Scrambled `4×4` Torus & Grid (`20 + 20 = 40` Graphs)

| Isomer | Exact Graphs | Cal Probes / Graph | Exact Greedy Routing |
|---|---:|---:|---:|
| `ECHO_ONLY` | `0 / 40` | `256` | — |
| `ISO_A_SEQ_CAL` | **`40 / 40`** | `384` | — |
| `ISO_C_SYM_FEEDBK` | **`40 / 40`** | **`219`** (`1.75×` fewer) | — |
| **`ISO_D_FULL_AUDIT`** | **`40 / 40`** | **`219`** (`1.75×` fewer) + `1` echo | **`10,240 / 10,240` (`100.0%`)** |

## R3-G3 · Over-Budget (`k + 1 = 2` Faults) Bidirectional Audit (`100` Trials)

- `CAUGHT_OVERBUDGET_AEG` (Prismatic directly): **`44 / 100`**
- Prismatic silent miscalibrations: **`56 / 100`**
- **Caught by `ISO_D_FULL_AUDIT` 1-probe dual-prime echo audit:** **`56 / 56` (`100.0%`, `0` missed!)**

## R3-G4 · Mandatory Red-Marker Controls

- Non-affine threshold sensor `y = (popcnt(x_mask) >= 2) ^ b`: **`10 / 10` refused (`CAUGHT_OVERBUDGET_AEG`)**.
- Residual far-edge blind spot (edge `(17, 18)` on `20`-port Line, `> 7` hops from origin `0`): **`line20_far_edge_blind = true`** (logged honestly in `NEGATIVE-RESULTS.md`).

## R3-G6 · Struct Sizes & Native Timings (Shared Host Caveat)

| Struct | Size (B) |
|---|---:|
| `R3_Receipt_64` | `64` (`#align(64)`) |
| `pr.Observer` (donor) | `4,128` |
| `pr.Fault_Scratch` (donor) | `197,672` |
| `echo.Echo_Chart_1216` (donor) | `1,216` |

- `ISO_A`: `p50 = 41,200 ns`, `p95 = 50,200 ns`
- `ISO_C`: `p50 = 42,200 ns`, `p95 = 59,100 ns`
- `ISO_D`: `p50 = 52,100 ns`, `p95 = 66,700 ns`
