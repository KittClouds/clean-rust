# PANTHEON-GW-POLYMER-a001 · Negative Results & Honest Caveats

1. **`SERIES_2_STRICT` (`7/8` gate) False-Escalation Collapse at 10% Label Noise:**
   With `p = 0.10` flip noise, a true deterministic majority row has expected balance ratio `0.80 < 0.875 = 7/8`. Escalation jumps to `95.9%` (vs `23.3%` true tie rate on `OOV_7var`) and accuracy drops from `100.0%` (`SERIES_2_SAFE`, `1/2` gate) to `89.2%`.

2. **`OOV9` 3-Stage Tie with 2-Stage (`97.0% == 97.0%`):**
   Under current `m1`-only stage support selection, `SERIES_3_SAFE` did not strictly exceed `SERIES_2_SAFE` (`970` vs `970` permille) on `OOV_9var (4,3,2,2,1,1,1,1,1)`. Stage 0 captures the top 6 variables (`s0..s5`), and both stages 1 and 2 rely on marginal `m1` ranking over the filtered tie subset rather than residual/C2-orthogonalized variable selection.

3. **`STACK_BLIND_XOR4` No-Free-Lunch Wall (`49.6%`):**
   On pure i.i.d. `XOR_4`, every degree-1 (`M1`) and degree-2 (`C2`) Walsh coefficient is **identically zero** (verified exhaustively in `oracles/verify_gw_polymer.py`). Stacking raw `GW_BoolTensor12` tiles without auxiliary supervision (`AUX_BANK_SUPERVISED`) or higher-order tensors cannot escape chance.

4. **Unused Zero-Padding Bit Bias in Raw `gw_lut6_propose_support`:**
   On class-imbalanced targets (`E[y] != 0`, e.g., `AND(a^b, c^d)` with `E[y] = -0.5` and FSM flips with `E[y] = -0.5`), unused constant-0 padding bits in a 24-bit input bus exhibit `|m1[k]| = |m0|`, crowding out genuine active bits. The homopolymer wrapper fixed this locally without touching the donor via `gwp_propose_support_masked(bt, active_bits, ...)`.

5. **`RING_RAW_FB` (`FSM-1` vs `FSM-2`) Boundary:**
   Once active-bit masking (`active_bits = 9`) was applied fairly to the control, `RING_RAW_FB` actually solved `FSM-1` (`s_{t-1} ^ (u[1] & u[4])`, `100.0%`), while collapsing on degree-3 `FSM-2` (`s_{t-1} ^ ((u[1] ^ u[4]) & u[6])`, `62.4%`). `RING_DELTA_FB` solved both at `100.0%` (`65,536/65,536` ticks each).

6. **1-Bit Latch Perturbation Causes Permanent Parity Inversion:**
   Injecting a single bit-flip into `RING_DELTA_FB`'s parity latch at `t = 1,024` (of `4,096`) with no external resync permanently inverts the output for all remaining `3,072` ticks, driving accuracy to exactly `25.0%` (`1,024/4,096`) on both `FSM-1` and `FSM-2`.

7. **Timing & Review Caveats:**
   Microbenchmark p50/p95 timings (`9–32 ns`) were measured on a shared desktop host and are reported for orientation only. This run is `proposed` / `HOLD` / `ai_only_self_audit` (no independent human adjudication).
