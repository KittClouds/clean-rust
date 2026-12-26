# MALLABOR-a004 · Negative Results, Reversals & Null Findings

- **Status:** `proposed` · `HOLD` · `ai_only_self_audit` · **ZERO behavioral passing gates**
- Negative results, reversals, and incomplete recoveries are recorded upfront before any positive claims.

## 1. `M2` (`Cathedral_P2b`) — Owner-Scoping & `MSC` Pricing Lost to Both `solo` and `shared_pitons_raw`

Across `512` seeds (`17,920` episodes, `p0_seed_drift = 0`, `choke_isolated = 3,584/3,584` per regime, hub cut reset between pilgrims), removing foreign piton interaction and applying Marginal Social Cost (`MSC`) pricing **did not** beat `solo` or `shared_pitons_raw`:

| Regime | `P0` Exits | `P1..P6` Exits | Total Exits | Cost Sum | `Δ` vs `solo` | Gini (`‰`) | `hub_cut_fired` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `solo` | 356 | **1,677** | **2,033** | **578,013** | 0 | 222 | **1,551** |
| `shared_pitons_raw` | 356 | 658 | 1,014 | 1,089,417 | +511,404 | 206 | 2,561 |
| `piton_thief` | 356 | 632 | 988 | 1,052,530 | +474,517 | **195** | 2,586 |
| `shared_pitons_owner_scoped` | 356 | 497 | 853 | 1,095,336 | +517,323 | 198 | 2,728 |
| `piton_commons_msc` | 356 | 450 | 806 | 1,108,512 | +530,499 | 199 | 2,774 |

- **Owner-scoping reversal (`1,014 → 853` total exits, `+5,919` cost):** Filtering foreign pitons helped the non-spine pilgrims (`P2_D_Virgin`: `15 → 48`, `P3_D_Frozen`: `31 → 54`), but sharply **hurt** the `has_spine` pilgrims (`P4_D_KnowOnly`: `221 → 100`, `P5_D_MachOnly`: `132 → 86`, `P1_D_HSE`: `214 → 173`, `P6_BoldDaughter`: `45 → 36`). Foreign pitons had inadvertently functioned as congestion-dispersal beacons via `-35` repulsion (`ml_seeker.odin:191`); removing them concentrated traffic onto shared corridors and pushed `hub_cut_fired` from `2,561 → 2,728`.
- **`MSC` (`base + 2 * CONG_SLOPE * n_occ`) failure (`1,014 → 806` total exits, `+19,095` cost vs `shared_pitons_raw`):** Unlike the parallel 3-route toy model, raising perceived edge costs in a sequential 48-cell chokepoint maze drove pilgrims into additional revisits and hub-cut stalls (`hub_cut_fired` rose to `2,774`), producing the **worst** exit count (`806`) and highest total cost (`1,108,512`) of all 5 regimes.
- **Unexpected `piton_thief` effect:** Stealing pitons (`1,534` hits) yielded the **lowest** shared-regime cost sum (`1,052,530`, `-36,887` vs `shared_pitons_raw`) and lowest Gini (`195‰`), while slightly reducing exits (`1,014 → 988`).

## 2. `M3` (`ISONOMIA`) — High Appeal Churn on `Good_K`, `False_Prophet`, `Permanent_Fossil` & `Silenced_Court`

While `P8_ISONOMIA_TRC_Gated` beat `P2`–`P6` and `P9` on `True_Tyrant` and `Permanent_Fossil`, it **did not** dominate across worlds and incurred substantial appeal churn:

- **`Permanent_Fossil` (`1,899` appeals, `208.44` mean cost vs `82.00` for `P1`/`P7`):** `P8` failed to settle to `0` appeals; `(T, R, C)` distress continued firing on the fossilized ring even while `W3` was suspended.
- **`Good_K_Garden` (`575.11`, `579` exits, `5,145` appeals):** `P8` beat `P5` (`838.17`, `150` exits) and `P6` (`849.41`, `121` exits), but **lost** decisively to `P3_Repeat_Action_Cost` (`446.58`, `768` exits), `P1`/`P7` (`460.41`, `737` exits), `P2` (`481.99`, `765` exits), and `P4` (`491.34`, `743` exits).
- **`False_Prophet` (`530.60`, `205` exits, `7,130` appeals):** `P8` lost to `P3` (`479.05`, `341` exits), `P4` (`483.22`, `337` exits), `P1`/`P7` (`483.58`, `316` exits), `P2` (`487.72`, `342` exits), and `P5` (`509.33`, `298` exits).
- **`Poisoned_K_Trap` & `Cassandra`:** `P8` (`1,123.22` / `1,119.61`) had the **lowest exit counts** (`220` / `247`) across all 10 policies on both worlds and lost on mean cost to `P1` (`927.72` / `964.60`), `P3` (`1,021.77` / `1,065.48`), and on `Cassandra` to `P5` (`1,064.08`), `P6` (`1,068.86`), and `P4` (`1,095.09`), firing `7,982` / `7,787` appeals.
- **`Silenced_Court` (`993.63`, `180` exits, `8,004` appeals):** `P8` broke out of the blind stall (`1,086.38` for `P0`/`P4`/`P5`/`P6`) on cost, but produced the **lowest exit count** (`180` vs `236–278`) and lost on cost to `P1`/`P7` (`867.72`) and `P3` (`935.21`).
- **`P9_Hybrid_TRC_Plus_Bell` strictly trailed `P8`:** Combining raw bell alarms with `TRC` gating increased appeals (`+25%` to `+79%`) and worsened mean cost on every world except `Silenced_Court` (where bells are zero, so `P9 == P8`), and was the only `M3` policy besides `P0` to miss an exit on `Permanent_Fossil` (`1,023/1,024`).

## 3. `M4` (`ARIADNE`) — Incomplete Exact Möbius Recovery & Single-Anchor Failure

- **`d7_subset_7` (7 probes), `drop1_single_5` (5 probes), and `ca_str2_8` (8 probes) all failed `k_i1` recovery:** each recovered only **`8 / 24`** `k_i1` cases with identical sum L1 error **`16,982,733`**, and `0.0`, `0.0`, and `1.0` exact Möbius terms (out of `16`), respectively. Strength-2 covering array (`ca_str2_8`) did **not** improve L1 error or `k_i1` recovery over `drop1_single_5`.
- **Even `dual_anchor_10` and `ca_str3_12` left nonzero Möbius residual:** `dual_anchor_10` recovered only **`5.0 / 16`** exact Möbius terms (L1 error `3,645,913`), and `ca_str3_12` recovered **`11.0 / 16`** exact Möbius terms (L1 error `1,575,008`). Neither achieved exact full `16/16` Möbius reconstruction across the 24 cases.

## 4. `M5` (`Path_Algebra_32` + `PRISM`) — Small LRU Caps Collapse Lens Diversity

- At `mem_cap = 2` and `mem_cap = 4`, bounded LRU collapsed to a **single constant value** (`41` on all `512/512` runs per cap), losing all frame diversity that `Cold-H` (`9` distinct values across `2,048`) and `mem_cap = 16` (`12` distinct values across `512`) retained.
- Path pair `AB_Bi_Ai_vs_eps` matched `2,048 / 2,048` on `holo_eq` and `endcell_eq`, but **`0 / 2,048` on `mem_eq`** (memory state is not erased by topological loop retraction).

## 5. Logging Note (`leaks=5` Pre-Defer Print)

In `cli_a004/main.odin`, `len(track.allocation_map)` was printed while the 5 `defer delete(m1..m5)` ledger slices were still in scope, so stdout showed `leaks=5`. The deferred cleanup block immediately deleted all 5 slices and checked `if leaks > 0 { os.exit(9) }`, exiting **`0`** (`0` actual leaks). Recorded here verbatim so log readers see the exact cause.
