# `QUANTSUGI-A002` — Negative Results, Failure Cliffs & Honest Boundaries

1. **`COLOURS_ONLY` Ceiling at `24 × 24` .. `32 × 32` (`1/8` → `0/8`):**
   - While `quantsugi-a002` lifted `COLOURS_ONLY` from `0/8` (`a001`) and `1/8` (classic) at `20 × 20` to **`8/8 (100%)` through `22 × 22`**, it drops to `1/8` at `24 × 24` and `0/8` at `28 × 28` and `32 × 32`.
   - **Root cause (exact information-theoretic `d = 5` limit):** For a `[7, 3, 5]` MDS code, the strict unique decoding radius is `t = floor((5 - 1)/2) = 2`. When a family suffers `3` corrupted bytes (`4` clean + `3` wrong), `~14%` of families exhibit a genuine `4`-vs-`4` codeword tie (`18/128`). On `<= 22 × 22` patches, cross-family cell-scar tie-breaking resolves those ties (`8/8`); on `28 × 28`–`32 × 32` patches, nearly every cell carries `3` colour scars AND touches `7` broken families, triggering `bar = 7` whole-cell erasures (`4,810` / `7,754`) or unbreakable scar ties.

2. **`21 × 21` Full-Cell Wrong-Patch Cliff (`0 / 40` Full-Cell vs. Classic `16 / 40`):**
   - `quantsugi-a002` scores **`432 / 432 (100.0%)`** from `8 × 8` through `20 × 20` across all 6 harm types (strictly beating classic `413/432`), and beats classic at `22 × 22` (`8/48` vs. `0/48` via `COLOURS_ONLY`), but at `21 × 21` full-cell `SCRIBBLE` and `STAMP` remain `0/8` (vs. classic `8/8` each) because `bar = 1` peeling still occasionally pushes a `4`-erased family to `5` lost members.

3. **Chromatic vs. Linear Round Count on `18 × 18 SCRIBBLE` (`1` vs. `1`):**
   - On `18 × 18 SCRIBBLE`, `bar = 7` vaporizes the entire corrupted square before `mend` runs, so both Chromatic Gauss–Seidel and Linear order finish in `1` round. The live `walshveil` `CHROMATIC` Fano schedule's primary measured value here is **provable `0` intra-class write collisions across `32` independent classes** (ready for lock-free multi-core / Hephaestus GPU execution) plus `.CERTIFIED_EXACT` Walsh scheduling, rather than reducing round count from `1` to `< 1`.

4. **CPU Economics vs. Raw XOR (`13.0×` Slower on Dense `10 × 10` Damage):**
   - Joint 8-bit byte triad decoding sped `a002` up by **`1.18×`** over `a001` (`304.8 ms` vs. `360.7 ms` on `50 × 10×10 SCRIBBLE`), and Cryostasis gives **`20.6×`** speedup on sparse identical-delta faults (`379 µs` vs. `7,822 µs`), but classic `kintsugi-fano` raw XOR remains `13.0×` faster on dense `10×10` scribbles (`23.5 ms`).

5. **Fundamental Algebraic & Scope Boundaries:**
   - Weight-5 legal codeword swap (`d = 5` Singleton bound) returns `WHOLE` with `matches_original = false`; `25 × 25` hole returns `OPEN_SUPERPOSED`.
   - `100%` classical exact integer arithmetic (`quant-inspired`, zero quantum hardware/speedup claims). Novelty: **`unassessed`**.
