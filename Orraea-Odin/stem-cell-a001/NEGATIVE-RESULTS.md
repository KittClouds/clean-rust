# STEM-CELL-A001 · Negative Results & Honest Boundaries

Every failure mode, negative control, and capacity limit discovered during `STEM-CELL-A001` is preserved here first-class:

1. **No Free Capacity from External Material (`SC-G1`, `SC-G8`):**
   - A `0`-bit cell expresses `16/16` two-input and `3/3` three-input functions (`256/256` in `Ref_Sub`) ONLY because the material substrate stores persistent permeability bits (`56` packed bits in `Ref_Sub`; `112` active lane bits inside `3,360` packed / `15,360` raw persistent bits in a `16×16` `Gmn_Pool`).
   - Blank fixed substrates (`REF_FIXED_BLANK` and `GMN_FROZEN_BLANK`) add **zero** attainable diversity (`[1, 2, 4, 8, 16, 16, 16, 16, 16]`), matching the strict `2^b` isolated ceiling.
   - Expressing `PARITY` via `b = 0` in live GMN costs **`117,760` train ops (`160` ticks, `16,971` comm energy)** and **`141,312` eval ops (`192` ticks, `7,414` comm energy)** compared to `8` train ops / `8` eval ops for an isolated `8`-bit cell.

2. **Isolated Linear-Threshold Wall (`SC-G5`):**
   - `LOCAL_PERCEPTRON` solves `MAJORITY` (`8/8`) in just `4` individual bits (`w ∈ {-1,+1}^4`), but fails nonlinear `PARITY` (`5/8` at 4b, `4/8` at 8b) and `MUX` (`5/8` at 4b, `4/8` at 8b) at every bit budget tested.

3. **Algebraic Orbit Limit of 1-Bit Polarity Regulation (`SC-G3` Orthogonal Negative Control):**
   - `REG_1B_POL` (`y = s ^ m`) recovers `8/8` on a frozen complement substrate (`~PARITY → PARITY`), but on an orthogonal frozen substrate (`MUX 0xCA → PARITY 0x96`, Hamming distance 4) it honestly gets **`4/8`** — global 1-bit inversion spans strictly the 2-element coset `{f, ¬f}`.

4. **Physical Amnesia in Living `.PHYSIS` & Unused `.HYBRID` (`SC-G6`):**
   - Without a teacher, `GMN_PHYSIS` relaxes from `8/8` (through `T = 768`) to `7/8` (`T = 1,024`) and total amnesia **`4/8` (`rx = 0` on all 8 lanes) by `T = 1,280`** — EVEN under continuous teacher-free stealth probing (`gmn_physis_act2048 = 4/8`).
   - `GMN_HYBRID` ALSO decays to **`4/8`** when completely unused (`gmn_hybrid_sil2048 = 4/8`); only active teacher-free inference (`gmn_hybrid_act2048 = 8/8`) sustains `.TERO` hold.

5. **Premature-Lock Failure Mode of `REG_1B_LOCK` (`SC-G6`):**
   - Because `REG_1B_LOCK` seals `m = 1` the first time it sees an already-carved lane match `r == 1` (`s == 1 && r == 1`), repeating input `x = 1` twice before presenting `x = 2, 4, 7` locks the cell prematurely, dropping `PARITY` accuracy to **`5/8`** (`g6_noise_premature_b1 = 5`).

6. **Single-Bit Order Sensitivity on Living Adaptive Substrates (`SC-G7A`, `SC-G7B`):**
   - On a *living adaptive* GMN pool (no external freeze signal), `1` individual bit can regulate polarity (`REG_1B_POL`) OR bank (`REG_1B_BANK`), not lock simultaneously.
   - When the new task's first input hits an uncarved `s = 0` lane with `r = 1` *before* any physical conflict `s = 1, r = 0` (`Z0` order in `PARITY → ~PARITY`; `x=3`-first order in `XOR → AND`), the `1`-bit regulator carves that lane into the old bank before flipping, leaving honest 1-lane contamination (`7/8` in `SC-G7A`, `3/4` Bank 0 preservation in `SC-G7B`).
   - Adding a **second individual bit (`b = 2`: `lock + polarity` or `lock + bank`)** eliminates this contamination completely (`8/8`, `4/4`), subject to the same consolidation-before-repetition caveat as #5.

7. **Catastrophic Merge vs 100% Wipe Forgetting for `b = 0` (`SC-G7A`, `SC-G7B`):**
   - Without a `1,280`-tick thermal wipe, `b = 0` carving `~PARITY` onto `PARITY` merges all 8 channels (`4/8` failure) and carving `AND` onto `OR` fails (`2/4`). With a `1,280`-tick wipe, `b = 0` acquires `~PARITY` (`8/8`) but suffers **100% catastrophic forgetting (`0/8` on `PARITY`)**.
