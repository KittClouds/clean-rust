# STEM-CELL-A002 · Negative Results, Failures & Honest Boundaries

Every failure mode, capacity wall, and failed population is preserved here first-class:

1. **Exact Linear Ceiling (`SC2-G1`, `SC2-G2`):**
   - `M0_LINEAR` produces `Gamma_rat == 0` identically (`0/2,048` `XOR`, `0/2,048` `XNOR`, `0/2,048` `PARITY`, `0/2,048` `MUX`, `6/8` max expressivity on `f(00)=0`).

2. **Living `PHYSIS` & `HYBRID` Expressivity Collapse at Small Amplitude (`SC2-G1`):**
   - Under `A = 64`, `M4_PHYSIS` (`ad >= 16`) floods edges toward `K = 112` during the `32`-tick run, collapsing random vocabulary from `13/16` (`M3`) down to **`6/16`** (`0` `XOR`) and `20/256` (`0` `MAJ`/`MUX`). `M6_HYBRID` similarly drops to `9/16` and `32/256`. By sharp contrast, flux-gated `M5_TERO` (`fm >= 2`) jumps to `16/16` and `159/256`!

3. **3-Input Raw-Port Acquisition & Living-Query Drift (`SC2-G2`):**
   - On a 12-edge `3×3` raw-port grid (`M3`), local 3-factor eligibility acquires `8/8` two-input `f(00)=0` functions (including `XOR`) and 3-input `MAJORITY`, but fails to acquire 3-input `PARITY` and `MUX` within `6 × 2,500` local steps (`acq_3fac_k3_par = false`, `acq_3fac_k3_mux = false`).
   - Only `1/8` acquired `M3` functions survive 8 unlabelled living `.PHYSIS` or `.HYBRID` queries (`3/8` survive 16 quiet decay ticks).

4. **Shared-Tissue Crowding Wall & Co-Localized `b = 0` Impossibility (`SC2-G3`):**
   - `H2 (XOR, XNOR)` at `b = 0` with co-localized receptors fails completely (`[2/4, 2/4]`): two `0`-bit cells at identical tissue coordinates cannot diverge, and `z(00) = 0 < 1` forbids `f(00) = 1` without a polarity bit or tonic bias.
   - On a compact 40-edge continuous `5×5` sheet with purely local uncoordinated per-cell updates (no global loss, no minterm decoders, no isolated banks), 3-input concurrent pairs `H3 (PARITY, MAJORITY)` (`[4/8, 6/8]`) and `H4 (MUX, PARITY)` (`[7/8, 5/8]`) and crowded populations `H5 (4-cell)` (`[3, 3, 2, 2]`, `0/4` simultaneous exact) and `N = 8` (`0/8` simultaneous exact) hit a genuine **shared-edge co-adaptation crowding wall** where uncoordinated cell updates ping-pong on shared interior edges.

5. **Irreversible Finite-Streak Consolidation Ceiling (`SC2-G6`, `P3`):**
   - `FIRST_S1`, `SAT_S3`, and `SAT_S7` ALL fail `adv_rep` (`5/8`), `delayed_rare` (`7/8`), and `regime_flip` (`0/8`).
   - `REV_CONF` (`2` bits) breaks `P3` (`8/8` on `adv_rep`, `noise`, `flip`), but still pays an honest 1-tick hysteresis cost on a single-occurrence `delayed_rare` input (`7/8`). `COV_8B` (`8` bits) handles `delayed_rare` (`8/8`) but deadlocks on `regime_flip` (`0/8`) without an unlock mechanism.

6. **Fading-Memory Horizon of Volatile Material Waves (`SC2-G7`):**
   - Persistent volatile waves enable `b = 0` finite-horizon temporal faculties (`15/15` delay, `15/15` coincidence, `13/15` `seq10` with 2 false positives on double-zero tails), but fail infinite-horizon **running parity (`6/15`)**, where `b = 1` digital cell memory is strictly required (`15/15`).
