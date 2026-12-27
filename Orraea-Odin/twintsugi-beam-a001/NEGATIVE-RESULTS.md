# TWINTSUGI-BEAM-A001 · Negative Results & Honest Mathematical Boundaries

1. **Discrete Maximum Principle Bound on Diffusive Superposition:**
   - Under explicit CFL-safe diffusive updates below `theta_write = 256`, no interior cell can exceed the maximum boundary voltage `u_cap = 240`. Phased-array beamforming therefore works via **linear superposition of sub-threshold converging wavefronts** (`pk = 23` vs `10` single-stealth and `17` brute-force), NOT by exceeding the boundary voltage itself.
2. **Standby Backup Lane Passive Relaxation in `T3` Phase 2 (caught on first test run!):**
   - After `~1,080` living `.PHYSIS` ticks (`relax_mask = 15`), idle standby row `9` passively relaxed below the `d = 4` quadratic floor (`failover_pk = 0` before CAP wake). Triggering embedded CAP `C=G+E` rehydration on failover weld immediately restored all `24` decayed/cut edges and recovered full **`failover_pk = 14`**.
3. **Coding-Theory Ceiling of a Standalone `1`-Byte Cell:**
   - `TwinTsugi_1B` (`[6, 3, 3] + 2b` melt) corrects `100%` of 1-bit flips (`48/48`) and catches syndrome `7` (`1` of `3` 2-bit cosets), but by the Hamming bound cannot guarantee `100%` 2-bit detection inside `6` bits—which is why `TwinTsugi_Array_Cell` (`[8, 4, 4]` SEC-DED, still `1` byte/cell) shifts the melt thermostat to sheet quorum and achieves **`448/448` (`100%`) 2-bit detection**.
   - Similarly, a standalone 1-byte cell has no space for a Boyer–Moore candidate value register; it filters glitches by requiring 3 consecutive mismatch ticks (crystal confirmation resets heat on any matching tick).
4. **Total Focal Energy Tradeoff (`single_stealth` `rx = 930` vs `IN_PHASE` `rx = 642`):**
   - At equal `E = 1,536`, `single_stealth` feeds `1` arm for a longer flat duration (`rx = 930` integrated, `pk = 10`), whereas splitting `1,536` into `3 × 512` across 3 arms pays `3×` per-arm floor tax (`rx = 642` integrated) in exchange for **`2.30×` higher focal peak (`23` vs `10`)**—ideal when triggering a thresholded focal organ/relay without scarring.
