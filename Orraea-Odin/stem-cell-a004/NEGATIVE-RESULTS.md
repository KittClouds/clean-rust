# STEM-CELL-A004 · Negative Results, Failure Modes & Limitations

Recorded first-class per `AGENTS.md` and `STEM-CELL-A004` scientific rules. None of these findings were hidden, patched away, or masked by relaxing assertions.

1. **NR-01 · Retained-`K` (`M6`) Partial Back-Leakage on `H2` Graded Cooperation (`3/4` vs `M7 = 4/4`)**
   - In `G3` (`H2`), `M6_RETAIN_K` dissolved the `row 3 <-> row 4` seam (`h2_seam_mem = 0`), yet ended at `3/4` (`h2_z = [0, 1, 10, 1]`), failing input `01` (`z2 = 1 < tau_coop = 2`), whereas `M4_REV_SYM`, `M5_REV_ASYM`, and **`M7_BOUNDED_REL`** achieved **`4/4`**.
   - Mechanism confirmed identically in both Odin and the Python 3 oracle (`py_M6 = (3, 0)`, `py_M7 = (4, 0)`): retaining high asymmetric `K` values from Phase 1 competition along newly dissolved vertical seam edges (`kv[26]`) leaks upstream/downstream currents between `C1 (AND)` and `C2 (AND_NB)` during Stage 1 wave propagation, shifting `inp = 01` into an unintended `C1` asymmetry (`y1 = 1`). Bounded relaxation on idle open edges (`M7`) resolves this conflict cleanly (`4/4`).

2. **NR-02 · Destructive Overwrite (`M4`, `M5`) Fails Completely in the Developmental Crucible (`256/256` Censored)**
   - Both `M4_REV_SYM` and `M5_REV_ASYM` allow membrane dissolution (`H2 = 4/4`, `G1 M4 verified = true`), yet **failed `256/256` seeds** in `G5` (`M4_C1_SYM_DESTR` and `M5_C1_DESTR_K`: `n_censored = 256/256`) and failed `H4 A2` (`1/4`, censored) and `H5` (`1/4`).
   - Reversibility of boundary status (`M`) alone is insufficient for developmental plasticity reuse: setting `K := K_MIN (2)` on membrane closure permanently erases the substrate's prior permeability organization, leaving the dissolved seam trapped near `K_MIN`.

3. **NR-03 · `M5_REV_ASYM` Did Not Complete `G1` Reformation Cycle (`verified = false`)**
   - In `G1`, `M5_REV_ASYM` formed `26` membranes in Phase A, dissolved `1` (`26 -> 25`) in Phase B, and remained at `25` (`phase_c_mem = 25`, `verified = false`) on Phase C return, because `K := 2` locked edges remained quiescent and unable to rebuild `S` after return to competition.

4. **NR-04 · `G8` (`H6`) 25% Open-Edge Knockout (`K := 2, M := 0`) Causes an Unrecoverable Integer Truncation Lesion (`10/16 -> 10/16`)**
   - Severing columns `2` and `4` (`kh = 2, kv = 2, mem = false`) across `M2, M3, M5, M6, M8` caused immediate accuracy collapse from `4/4` (`M8 = 3/4`) down to `10/16` hits (`0/4` exact), with **zero recovery across `160` samples (`regen_hits = 10/16`, `regen_exact = 0/4`)** in all five arms.
   - Root cause in `pool4_train_sample`: when an open edge (`mem == false`) is damaged to `K_MIN = 2` while `ad < 256`, integer flux quantization `(2 * ad) >> 9 == 0` yields `act == 0`. Because open edges gate local sensing on `act > 0` (only closed membranes use `vdep > 0`), severely damaged open pathways receive zero teaching credit and remain silent.

5. **NR-05 · Hysteresis Stability-Plasticity Trade-Off Under Noise (`G7`)**
   - Across `4,096` seeds, asymmetric Schmitt hysteresis (`11 / 3`) completely eliminated unwanted oscillations (`0.0 vs 2.0` at `20%`, `0.0 vs 4.4` at `30%`) and false transitions (`0.0 vs 1.0` at `20%`, `0.0 vs 2.3` at `30%`), but incurred a **`-54‰` (`20%`) and `-68‰` (`30%`) regime-lag drop** in tick-level edge-state tracking accuracy compared to symmetric thresholding (`818‰ vs 872‰` at `20%`, `741‰ vs 809‰` at `30%`).

6. **NR-06 · Short-Regime Latency Limit & Bounded-Relaxation Gradual-Shift Sensitivity**
   - In `G6`, fast-`M` lagged behind `slow-M / fast-K` (`k_rate = 8`) for short regime durations `tau_E in {4..64}` (`520..930‰` vs `541..937‰`), showing that moving structural boundaries too rapidly wastes stability when regimes shift faster than boundary consolidation.
   - In `G4 H7` (stochastic gradual shift `A -> C`), `M7_BOUNDED_REL` regressed to `1/4` (vs `M6 = 4/4`), indicating that passive relaxation toward `K_INIT` on idle open edges interferes under mixed noisy regime transitions.

7. **NR-07 · Crucible `C6` Shared-Substrate Structural Transfer (`+0.252`)**
   - Pre-training on unrelated task `tU` (`C6`) still yielded faster `A` acquisition than virgin `C0` (`36.6 vs 48.9` samples, `D = +0.252`), showing partial non-specific structural priming in the `8x8` shared grid — though strictly weaker than true `A->B->A` developmental memory (`C1 = 31.2`, `D = +0.362`) and opposite to `K`-ablation (`C3 = 52.4`, `D = -0.071`) and `K`-scrambling (`C5 = 91.4`, `92/256` censored).

8. **Scope & Qualification Boundaries**
   - Qualification remains strictly **`HOLD`**. All experiments use `0`-bit cells on `8x8`–`8x32` cloned-GMN grids with external per-sample teaching errors and explicit morphological task assignments; no full organism integration, no biological autonomy claim, and no TwinTsugi integration.
