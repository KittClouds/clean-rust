# `PHANTOMWING-A003` (V3.1 · Hillclimbed Algebraic-Spectral Phantomwing)

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `phantomwing-a003` (Standalone hillclimb over `phantomwing-a002`; frozen `phantomwing/` V1+V2 and baseline `phantomwing-a002/` untouched)
- **Disposition:** **`PHANTOMWING_A003_COMPLETE__24OF24_ORACLE_PASS`**
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Hygiene:** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `4/4` Odin tests PASS (`0` warm allocs, `2,000/2,000` label-isolation fuzz); `10/10` frozen `phantomwing/` donor SHA-256 + `phantomwing-a002` baseline SHA-256 verified unchanged.
- **Determinism:** `origin_root = 0x757137fc058acd50` (`RUN-01 == RUN-02` byte-identical across JSON & CSVs, `1,057.95 ms` wall).

## What Changed From `a002` (`14/19`) → `a003` (`24/24`)
1. **Exact-First Guard Hierarchy (`src/pw4_compiler.odin`):** Exact `0`-exception 1-pin & 2-pin compound guards run strictly before noisy `1`-exception soft guards, with gated-off coverage checks and skew-aware nested 2nd-guard support.
2. **Cofactor 2-Pin Compound Guards + Early-Abort `RM(2)` Screening (`src/pw4_algebra.odin`, `src/pw4_compiler.odin`):** Added 2-pin guards inside 5-wire Shannon cofactors, 2-pin negated guards (`~(p&q)`, `~(p^q)`), and `pw4_solve_rm2_screen` (`max_inc = 2`, skipping back-sub on defect).
3. **1-Bit Poison-Tolerant `RM(2,6)` Recovery (`pw4_solve_rm2_noisy1`):** Triggered cleanly at zero random cost via the `zero_half_pins >= 2` algebraic signature using 4 disjoint scrambled non-hyperplane quarter-masks.
4. **Phase-Invariant Spatial Energy Mask + 1-Tick Polarity Lock (`src/pw4_stream.odin`):** Accumulates `W_block(j)^2` over 4-tick micro-blocks so global phase flips never cancel the spatial mask, paired with 1-tick polarity sync (`55.6% → 92.29%`).
5. **Two-Stage Residual Support Retina (`D=32` & `D=64`):** Stage 1 (`M1+M2`) locks hub anchor wires; Stage 2 peels the top anchor (`y ^ x[a0]`) and recomputes `M2`, exposing 3rd-order `MUX` selectors (`78.0% → 100.00%`).

See [`RESULTS.md`](RESULTS.md), [`NEGATIVE-RESULTS.md`](NEGATIVE-RESULTS.md), and [`INSPECTION-AND-CLEANUP.md`](INSPECTION-AND-CLEANUP.md).
