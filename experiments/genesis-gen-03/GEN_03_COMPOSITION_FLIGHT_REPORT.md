# GENESIS-GEN · GEN-03 Dual-Scientist Computational Composition Flight Report

**Disposition:** `GEN_03_COMPOSITION_FLIGHT_COMPLETE_READY_FOR_DUAL_SCIENTIST_REVIEW`  
**Ratified Scope:** `GEN_03_FIVE_EXPERIMENT_SCOPE_RATIFIED` (`EXP-3A` through `EXP-3E`)  
**Canonical QPS Substrate (Unmodified):** `4daf48d04c9930255f2df05139f97343cc0c0f04`  
**Preservation Guarantee:** All `GEN-02` Phase 2 and `GEN-02b` artifacts preserved bit-for-bit unmodified; `PROSPECTIVE_QUAL_FROZEN` and Tier-2 `G-F` untouched (`prospective_consumed: false`); no production promotion.

---

## 1. Pre-Execution Registration (`EXP-3E` Phase 0)
- Frozen **before** any `GEN-03` code compiled or executed:
  - Forecasts: [EXP_3E_PRE_EXECUTION_FORECASTS_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/EXP_3E_PRE_EXECUTION_FORECASTS_V01.json)
  - 26-Config Factorial Inventory: [EXP_3C_FACTORIAL_LOCK_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/EXP_3C_FACTORIAL_LOCK_V01.json)
  - Provenance disclosure: `blinded_independence_claimed: false` (explicitly cites shared prior exposure to `GEN-00 v02`, `GEN-01`, `GEN-02`, and `GEN-02b`).

---

## 2. `EXP-3A` — Execution Equivalence (`DirectDenseScratch` & `DeadExtractionElim`)
- **488/488 Exposed Query Parity:** **`24/24` `(target, mode)` slots matched `Gen02Index` + `pack_eval` outputs bit-for-bit** across all `488` exposed queries (`128` `ORD` + `144` `TX` + `144` `G-E` + `32` `sentinels` + `40` `unobservable`), with `0` `DenseScratch` buffer capacity growth and `0` packing heap allocations (`test_direct_dense_scratch_parity_and_pack_zero_alloc`).
- **Complete-Operation `GlobalAlloc` & Dual 11-Sweep Matched Metrology (`272` `ORD U TX` queries, `88.8 us` ceiling):**

| Target Config (`EXP-3A` Matched `24`-Slot Run) | Baseline `PerQ` `p95` (us) | Dead-Elim `PerQ` `p95` (us) | `Direct` `PerQ` `p95` (us) | `Direct` `Sweep` `p95` (us) | Total Repr Speedup (us) | `Alloc/Q` (`Base -> Dead -> Direct`) | `<= 88.8 us` (`Direct`) |
|---|---:|---:|---:|---:|---:|---|---|
| `A0_ANCHOR` (`pack_greedy`) | `53.70` | `43.60` (`+10.10`) | **`42.00`** (`+1.60`) | `38.10` | `+11.70` | `45.92 -> 12.24 -> 7.58` | **`PASS`** |
| `POOLED_PRIMARY_PARENT` | `103.20` | `97.50` (`+5.70`) | **`84.60`** (`+12.90`) | `80.30` | `+18.60` | `80.89 -> 61.48 -> 39.50` | **`PASS`** |
| `POOLED_PRIMARY_M05.2_w6_b0p85` | `101.50` | `95.10` (`+6.40`) | **`84.00`** (`+11.10`) | `81.10` | `+17.50` | `80.89 -> 61.48 -> 39.50` | **`PASS`** |
| `GEN_PRIMARY_PARENT` | `100.60` | `94.80` (`+5.80`) | **`84.40`** (`+10.40`) | `80.60` | `+16.20` | `80.89 -> 61.48 -> 39.50` | **`PASS`** |
| `GEN_PRIMARY_M05.2_w6_b0p85` | `99.20` | `96.40` (`+2.80`) | **`81.90`** (`+14.50`) | `83.20` | `+17.30` | `80.89 -> 61.48 -> 39.50` | **`PASS`** |
| `POOLED_META_PARENT` | `100.60` | `84.60` (`+16.00`) | **`81.60`** (`+3.00`) | `79.10` | `+19.00` | `74.15 -> 60.84 -> 39.50` | **`PASS`** |
| `GEN_META_PARENT` | `97.90` | `96.10` (`+1.80`) | **`81.50`** (`+14.60`) | `83.30` | `+16.40` | `74.15 -> 60.84 -> 39.50` | **`PASS`** |
| `GEN_META_M05.2_w6_b0p85` | `102.80` | `94.80` (`+8.00`) | **`80.00`** (`+14.80`) | `80.00` | `+22.80` | `74.15 -> 60.84 -> 39.50` | **`PASS`** |

*(Remaining `7.58..39.50` `GlobalAlloc` calls/query in `DirectDenseScratch` originate exclusively inside the unchanged `search_into` query tokenization & compound-alias parsing stage. Scheduling/cache separation `PerQ - Sweep` spans `-1.80..+4.30 us`, confirming `16.20..22.80 us` arises cleanly from execution representation.)*

---

## 3. `EXP-3B` — Execution-Conditioned Discovery Replay (R4 & Complete R5)

Under `DirectDenseScratch`, all four frozen parents qualify resource-wise (`52.20..62.10 us <= 88.80 us`) and replay Round 4 + full compatible Round 5 (`OPT-DEV-ORD` original R1 termination preserved):

| Trajectory (`EXP-3B` GEN-03 Replay) | Bracket | R4 Parent `p95` (us) | R4 Decision (`delta_J`) | Full R5 Decision | GEN-03 Descendant Identity | Post-Freeze `G-E` Outcome (if Diverged) |
|---|---|---:|---|---|---|---|
| **`OPT-DEV-POOLED`** | Primary | `55.80` | `RETAIN_PARENT` (`M05.2`: `-0.000331`) | — | Unchanged 3-op (`M01.3+M04.1+M06.2`) | Preserved (`comp=0.9375, CVaR=0.6566, passive=0.00`) |
| **`OPT-GEN`** | Primary | `62.10` | **`ACCEPT M05.2(w=6,b=0.85)`** (`+0.007805`, `74.20 us`) | `RETAIN_PARENT` (`0.0000`) | **`M01.3(0.25,0.10,0.25)+M04.1(0.85)+M05.2(w=6,b=0.85)+M06.2(0.10)`** | **`comp=0.9375, nDCG=0.9225, sens=1.00, passive=1.00, CVaR=0.7008, E=0.8967` (`GE=1.892x`)** |
| **`OPT-DEV-POOLED+META`** | `+META` | `52.40` | `RETAIN_PARENT` (`M05.2`: `-0.000331`) | — | Unchanged 3-op (`+M06.1`) | Preserved (`comp=0.9375, CVaR=0.6735, passive=0.00`) |
| **`OPT-GEN+META`** | `+META` | `52.20` | **`ACCEPT M05.2(w=6,b=0.85)`** (`+0.009812`, `65.70 us`) | `RETAIN_PARENT` (`0.0000`) | **`M01.3(0.25,0.25,0.25)+M04.1(0.85)+M05.2(w=6,b=0.85)+M06.1(HardFilter)`** | **`comp=0.9375, nDCG=0.9225, sens=1.00, passive=1.00, CVaR=0.7459, E=0.9163` (`GE=1.909x`)** |

---

## 4. `EXP-3C` — `2^4` Composition Factorial, Probes, Möbius & Shapley (`26` Configs)

- **Combinatorial Dissociation Between Mean Completeness (`Additive`) and Tail Robustness (`Super-Additive`):**
  - **`ord_tx_comp` (`0.7353 -> 0.9118`):** Strictly additive across `{M04.1, M06.2, M01.3, M05.2}` — Shapley = `M04.1(+0.0882), M06.2(+0.0294), M01.3(+0.0588), M05.2(0.0000)`; all multi-factor Möbius dividends = `0.0000`.
  - **`ord_tx_sens` (`0.8000 -> 1.0000`):** Pure `M05.2(+0.2000)` Shapley; zero interaction.
  - **`ord_tx_cvar_0p20` (`0.1083 -> 0.4984`) & `ge_cvar_0p20` (`0.0450 -> 0.7008`):** Strongly **super-additive**! On `ge_cvar_0p20`, Shapley = `M04.1(+0.3764), M06.2(+0.1381), M01.3(+0.1300), M05.2(+0.0114)` with large positive Möbius dividends: **`M04.1+M01.3 = +0.1671`** and **3-way `M04.1+M06.2+M01.3 = +0.1073`**!
  - **`direct_e2e_p95_us` (`40.30 -> 83.20 us`):** Dominated by `M01.3` (`Shapley = +35.63 us`), `M04.1` (`+5.23 us`), `M05.2` (`+1.49 us`), `M06.2` (`+0.56 us`).
- **Surgical Probe Cure (`M03.1 + M01.2`):** Standalone `M01.2` (`PROBE_M01_2`) is **inadmissible** (`SEM_G5_LEN_FOIL_SPIKE: 0.8889 > 0.8000`). Adding `M03.1(tw=1.25, da=0.50)` (`PROBE_M03_1_PLUS_M01_2`) slashes `g5_len_slot_foil_rate` to **`0.3333 <= 0.8000`**, restoring admissibility cleanly (`44.90 us`).

---

## 5. `EXP-3D` — Residual Anatomy of the `9` Remaining `G-E` Delivery Misses
- **Zero `A2` (`0`), Zero `A4` (`0`), Zero Stale-Masking Recovery (`0/9` recovered by `M06.1(HardFilter)`):**
  All `9` misses (`1/8` in `fam_v2_ge_comp_1` (`q7`), `8/8` in `fam_v2_ge_comp_2` (`q0..q7`)) have oracle-feasible witness pairs (`pool=True` on `9/9`, witness #1 `3/4` groups at `pool=1, menu=1, score=12.4107`; witness #2 `2/4` groups at `pool=17..25, score=3.3202`):
  - **`8/9`** fail at **`PACKING_BUDGET_STARVATION`** (`menu=17..24`, budget exhausts before packing rank `17..24` complementary witness half).
  - **`1/9`** (`fam_v2_ge_comp_2_q7`) slips 1 slot past `k=24` (`pool=25`) -> **`MENU_SELECTION_EVICTION_K24`**.
- **Passive Pairs (`4/4`):** Fail solely due to `PASSIVE_AUX_CORRESPONDENCE_DISABLED_WITHOUT_M05.2` (resolved `4/4` in `EXP-3B` `OPT-GEN` descendants).

---

## 6. `EXP-3E` — Pre-Execution Forecast Adjudication (Unadjusted)
- **Additive vs Stage-Coupled Predictors (`16` Core Configs):**
  - `ord_tx_comp`: **Additive `MAE = 0.0000`** vs Stage-Coupled `MAE = 0.0083` (`RMSE = 0.0149`).
  - **Latency `Direct p95`:** **Stage-Coupled `MAE = 11.22 us` (`MaxAE = 26.02 us`, `direct_m052_inactive MAE = 3.77 us`)** vastly outperformed naive Additive `MAE = 39.21 us` (`Bias = +39.21 us`, `MaxAE = 64.10 us`).
  - **Scientist Claim Scorecards (`3/6` hit, `3/6` cleanly falsified/missed):**
    - Scientist 1 hit `EXP-3D` (`A2=0, A4=0`, confirmed), **missed** `[65, 84]` (`84.40 us` parent) and `[84, 102]` (`81.90 us` `M05.2` -> allowed `OPT-GEN` to accept `M05.2`!), and was **falsified** on `comp` Möbius `> +0.02` (`+0.000001`; non-additive synergy occurred in `CVaR_0.20`, not `comp`!).
    - Scientist 2 hit BOTH `M03.1+M01.2` `G5_LEN` cure (`0.3333 <= 0.8000`) and `+META` `0/9` recovery.

---

### Terminal Receipts (`<= 2 MiB` Each)
- Execution Receipt: [gen03_execution_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/gen03_execution_receipt_v01.json)
- `EXP-3A`: [exp3a_execution_equivalence_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/exp3a_execution_equivalence_receipt_v01.json) (`38,373` B)
- `EXP-3B`: [exp3b_execution_conditioned_discovery_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/exp3b_execution_conditioned_discovery_receipt_v01.json) (`38,247` B)
- `EXP-3C`: [exp3c_composition_factorial_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/exp3c_composition_factorial_receipt_v01.json) (`137,165` B)
- `EXP-3D`: [exp3d_residual_anatomy_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/exp3d_residual_anatomy_receipt_v01.json) (`22,044` B)
- `EXP-3E`: [exp3e_forecast_adjudication_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/exp3e_forecast_adjudication_receipt_v01.json) (`11,811` B)
