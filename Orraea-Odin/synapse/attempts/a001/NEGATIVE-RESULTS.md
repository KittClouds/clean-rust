# SYNAPSE-a001 · Negative Results & Boundaries

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`.

1. **Certified `row_active_top8` LOSES slightly (`+2.9%`) on cold DRAM-bound `128 MiB` (> 96 MiB L3 V-Cache) matrices:**
   - `full_bp_exact = 20.26 ms` vs `row_active_top8 = 20.85 ms` (`32,768×16,384` dual-bitplane). Once a row crosses DRAM, pulling its cache line pays memory traffic regardless of early bitplane exit, so certificate/mask math adds `+2.9%` overhead unless paired with DRAM-layout splitting by bitplane or batch reuse.
2. **Scalar T-MAC LUT (`g=2`, `g=4`) loses heavily to native Zen 3 `POPCNT`:**
   - At `K=1,024`, `tmac_g4` (`176.63 us`) is **`9.68×` slower** than `row_active_top8` (`18.24 us`) and `7.18×` slower than `full_bp_exact` (`24.62 us`). On x86-64 with native hardware `POPCNT`, scalar table indexing cannot compete with 64-wide bitwise AND+POPCNT (SIMD `PSHUFB` vectorized T-MAC remains an untested future optimization).
3. **Naive XNOR fails catastrophically (`126/128`) on ternary weights + signed INT4 inputs.**
4. **Uniform random weights yield lower plane-skipping than R2's heavy-tailed synthetic population:**
   - Our `512×256` uniform ternary matrix (`33%` zeros) saved `23.72%` (`Top-8` active) and `17.62%` (`FIRE` 75%-sparse active) vs R2's `42.31%` / `37.68%` — both with `0` flips and `0` soundness errors.
5. **FWHT remains strictly optional / `HOLD`:** Exact identity error is `0`, but rotation is never forced into any default SYNAPSE path.
6. **Predecessor `.py` availability:** No standalone R1/R2 `.py` files were present on disk; the R2 results and script excerpt embedded in the Owner GO served as the inherited exploratory baseline.
