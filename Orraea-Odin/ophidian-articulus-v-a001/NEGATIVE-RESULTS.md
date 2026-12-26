# Negative Results & Open Obligations (`ophidian-articulus-v-a001`)

Preserved candidly per Section 10 & `AGENTS.md`.

## NR-1 · `V5_FIXED_VISC` (`tau=192`) Beat `V6_ACQ_VISC` on `H7_SEASONS`, `H2_VOID`, & `H5_BLOOM`

A static cooldown `tau = 192` (`V5_FIXED_VISC` and `MATCHED_FIXED_CD`) beat `V6_ACQ_VISC` on `H7_SEASONS` (`378,599` vs `355,254`), `H2_VOID` (`627` vs `791` inv ticks), and `H5_BLOOM` latency (`162` vs `319`). Two concrete causes:
1. `V5`'s static `192` accidentally matched `H7`'s `period = 192` switch rate.
2. `V6`'s `tau_max = 512` thickened slowly during `H2_VOID` (still probing at `~2×` the minimal rate) and lagged when `H5` bloomed at `t = 1024`.

## NR-2 · Asymmetric Probe-Window Accounting (`V3/V4` vs `V5/V6/V7`)

`V3_CUM_UCB` and `V4_FRESH_UCB` executed 1-tick checks every 8 ticks (`t & 7 == 0`) rather than holding an 8-tick `OP_PROBE_LEN` window. That gave `V3/V4` lower reported `invest_ticks` on `H2_VOID` (`62 / 86` vs `791`) and boosted `V3_CUM_UCB` to `#1` on sealed `H8 · EXILE` (`293,753` vs `V6` `284,471`). A fair `a002` rerun must enforce **identical probe-window length** across all 8 arms (including `V3/V4`).

## NR-3 · `V7_REL_CREDIT` Worsened `H2_VOID` & `H7_SEASONS`

Adding signed `rel_cred` (`+64` / `-16`, shortening `tau` when positive) sped `H5` latency slightly (`319 → 307`), but increased `H2_VOID` waste (`791 → 1,334`, `+68.6%`!) and hurt `H7_SEASONS` (`355,254 → 337,972`).

## NR-4 · Liquitsugi-a003 `mu_q16` Audit & Remaining Open Items

- **Source finding:** `liquid_transducer-a003`'s `mu_q16` tracks *active crystal error rate*, not epistemic viscosity over *unexecuted alternatives*. `V_LST_MU` ranked last (`#7/7`, `J = 1,048,597`) in Stage D hillclimb.
- **Unresolved items (why disposition is `PARTIAL__SCIENTIFIC_OBLIGATIONS_OPEN`):**
  1. Matched-schedule replay ablation (§8) not yet implemented.
  2. Equalized probe-window accounting across `V3/V4` vs `V5/V6/V7`.
  3. Direct `TileChip` CRC32 execution used in Stage A (and pilot architecture), while Stage C `4.29B`-tick inner loop uses the equivalent lean `Soma_State` predictors for throughput.
  4. Native CPU-only execution (`Hephaestus` GPU Vulkan backend not exercised).
  5. `ai_only_self_audit`; qualification remains **`HOLD`**.
