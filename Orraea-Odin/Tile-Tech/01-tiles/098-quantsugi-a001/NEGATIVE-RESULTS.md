# `QUANTSUGI-A001` — Negative Results, Failure Cliffs & Honest Boundaries

1. **`COLOURS_ONLY` vs. Full-Cell Doubt Tradeoff (`14 × 14` .. `20 × 20`):**
   - On `COLOURS_ONLY` patches (where only the 3 colour bytes `v[0..2]` are overwritten and the 4 distant notes `v[3..6]` stay intact), `Q-KINTSUGI`'s doubt-first loop drops from `8/8` (`12×12`) to `5/8` (`14×14`), `2/8` (`16×16`), and `0/8` (`17×17..19×19`), underperforming classic `kintsugi-fano` (`4..7/8`).
   - **Root cause:** A `COLOURS_ONLY`-corrupted cell sits in `4` clean note families (`-4`) and `3` denied colour families (`+3`), yielding net `against = -1 < bar(1)` so whole-cell erasure never fires on `3`-error families. In an earlier developmental run that ran `mend` before `doubt`, `COLOURS_ONLY` reached `8/8 (100%)` through `18×18`, but premature partial mending weakened the `+7` full-cell doubt signature on `12×12+` `SCRIBBLE/BLANK/STAMP/FOREIGN/SHIFTED` patches (`0/8`). Solving both simultaneously in a future `a002` requires **member-level** (per-slot `gone` bit) doubt rather than whole-cell `FANO_LOST` erasure.

2. **`21 × 21` Wrong-Patch Cliff (`0 / 48` vs. Classic `16 / 48`):**
   - While `Q-KINTSUGI` achieves `40/40` across all 5 full-cell harms through `18×18` and `37/40` at `19×19` and `20×20`, at `21×21` (`43.1%` corrupted) it drops to `0/48` (classic `kintsugi-fano` still heals `8/8` `SCRIBBLE` and `8/8` `STAMP`). At `21×21`, `bar = 1` over-erases a few boundary cells, pushing affected families past 4 erasures.

3. **`SEAT[0..6]` Geometry Caps Square Holes at `21 × 21`:**
   - Although Cauchy `GF(16)` `[7, 3, 5]` MDS eliminates every collinear-triple failure (`35/35` triads invertible, cutting lost families from `22 -> 8` on `22×22` and `16 -> 4` on `22×21`), the inherited `kintsugi-fano` `SEAT[0..6]` layout itself loses `5` members (`< 3` survivors) for `8` families on `22×22` and `4` families on `22×21`. Breaking `21×21` square holes requires optimizing a new MDS-specific `SEAT` table rather than reusing `kintsugi-fano`'s `SEAT`.

4. **CPU Economics Tradeoff (`14.7×` Slower Than Raw XOR on Heavy `10×10` Damage):**
   - On `50 × 10×10 SCRIBBLE`, classic `kintsugi-fano` takes `25.2 ms` vs. `370.3 ms` for `Q-KINTSUGI` (`35`-triad `GF(16)` decoding + `Z[i]` Grover verification). Cryostasis recovers **`37.9×`** speedup on sparse faults (`566 µs` vs. `21,469 µs` eager) and **`2.48×`** on `12×12` damage, but raw XOR remains faster when identical-delta immunity is not required.

5. **Fundamental `[7, 3, 5]` Algebraic Limit & Stack Footprint:**
   - Replacing 5+ members of a single family with another valid MDS codeword (`d = 5`) returns `WHOLE` with `matches_original = false` (expected Singleton bound for any unauthenticated `[7, 3, 5]` code).
   - `Q_Morph_Atlas` (`~130 KiB`) and `Q_Morph_Sheet` (`~136 KiB`) are L2-friendly but should be heap/static allocated when holding multiple instances on Windows' default `1 MiB` thread stack.

6. **Classical Framing & Novelty:**
   - `Q-KINTSUGI` is 100% deterministic classical integer arithmetic (`quant-inspired`, zero quantum hardware/speedup claims). Novelty is **`unassessed`**.
