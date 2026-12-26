# `LIQUITSUGI-A001` — Negative Results, Limits & Honest Boundaries

1. **Slow-CUSUM `quiet` Guard Freezes `mu_q16` Adaptation Above `~10%` Noise (`LK-3`):**
   - Because `lk_watch_cusum` (inherited directly from `lst-a003`'s `lst_watch`) updates `mu_q16` ONLY when `c.slow == 0 && trusted`, a stream that jumps abruptly from cold-loaded `mu_q8 = 16` (`6.25%`) to `15%–25%` noise drives `c.slow` positive and clamps it at `LK_SLOW_ALARM - 1` (`2,399`), keeping `quiet == false` so `mu_q8` stays frozen at `16` and `melt_bar` stays at `4` instead of adapting upward to `5–6`.
   - Under **inconsistent random-RGB noise**, `cand_rgb` consistency still gave `0` false melts all the way through `25%` (`LK-3`); however, under **consistent fixed-colour stuck-pixel flicker** (e.g., repeatedly flashing `0x000000` black at `15%–25%`), a frozen `melt_bar = 4` will be more sensitive than an actively thickened `melt_bar = 6`. Allowing `mu_q16` to adapt slowly during sustained non-broad noise (when `broad_consistent < LK_BROAD`) is a clean `a002` upgrade.

2. **Bounded 8-Slot Shelter Exhaustion (`LK-5`):**
   - By design (matching `lst-a003`), the Shelter Bank holds `8` full `32 × 32` canvases and **never silently overwrites** Slots `0..7` when a 9th distinct world crystallizes/melts (`LK_FLAG_SHELTER_FULL = true`).

3. **Quarantine on `VERNALIS_WAKE` Covers Only Probed/Pre-Doubt Cells (`LK-2`):**
   - When returning from `B → A'` (`A` with a `4 × 4` handle), `VERNALIS_WAKE` quarantines cells that disagreed during the `32`-tick probe window (`2` cells in `LK-2`) or were under pre-melt local doubt. Unprobed handle cells initially wake to `A` and then smoothly transition via `LOCAL_MELT → GOLD_SEAM` once observed consistently (`16/16` gold seams in `224` total ticks vs. `2,138` from scratch).

4. **Static Struct Footprint (`Lk_Canvas = 470,016 B`):**
   - Embedding the 8-slot Shelter Bank (`~26 KiB`) plus a 128-entry full-snapshot journal (`~410 KiB`) inside `Lk_Canvas` makes it `~459 KiB` (heap/static allocation recommended rather than Windows `1 MiB` thread stack; separating the cold journal buffer from hot runtime state would shrink hot `Lk_Canvas` to `~55 KiB`).

5. **Build Flag Scope on Frozen Transitive Donor:**
   - Importing frozen `liquid_transducer-a003` pulls in frozen `mnemosyne-bc01/src/wal_frontier.odin`, which uses Odin's `do` keyword and requires `-collection:kitsune=...`; therefore `-disallow-do` cannot be passed globally to `odin`, while `verify_liquitsugi.py` strictly enforces `0` `do`, `0` floats, and `0` `/` or `%` across all `liquitsugi-a001/src/*.odin`.

6. **Novelty:** `unassessed`. Pure classical integer arithmetic (`proposed / HOLD / ai_only_self_audit`).
