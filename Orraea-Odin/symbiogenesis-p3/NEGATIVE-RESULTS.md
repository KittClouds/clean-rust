# `SYMBIOGENESIS-P3` — Negative Results, Limits & Honest Boundaries

1. **Scattered damage breaks exact recovery far earlier than compact holes (unexpected sharpness):**
   - A contiguous `20×20` hole (`400` cells, `39.1%` of sheet) heals **`8/8 EXACT`** (`0.0` B bad).
   - Scattered random erasure at only **`12.5%`** (`~128` cells — **3.1× smaller**) drops to **`0/8 EXACT`** (`2.4` B bad average), and at `56.2%` degrades to `855.0` B bad.
   - Cause: random scattered erasures form isolated collinear triples across the torus much earlier than a compact square patch.

2. **Coherent oversized attacks amplify damage worse than doing nothing:**
   - At `24×24` (`576` cells, `1,719–1,722` B unhealed), `BLANK` (`2,774.9` B), `SHIFTED` (`2,794.8` B), and `FOREIGN` (`2,785.0` B) all end with **~1,060 more bad bytes** than `NO_HEAL`.
   - At `26×26` and `28×28`, `FOREIGN` overwrites `~3,059` / `3,072` B (`99.6%` of the sheet) while remaining `OPEN` at the seam.
   - Contrast: incoherent `SCRIBBLE` (`842.4` B) and `STAMP` (`824.4` B) at `24×24` trigger `doubt()` cleanly and stay well below `NoHealB`.

3. **`COLOURS_ONLY` at `20×20` stalls `OPEN` (`1/8 WHOLE`, `3.2` B bad):**
   - Because the 4 parity notes remain untouched and mutually consistent while only `v[0..2]` are overwritten, `COLOURS_ONLY` leaves a small number of ambiguous cells (`3.2` B out of `3,072` B = `99.90%` recovered) rather than converging to `WHOLE`.

4. **Silent false-regeneration on valid-codeword replacement (`FOREIGN 32×32`):**
   - `kf.heal` returns **`WHOLE` on `8/8` trials in `0.00` rounds** with **`3,056.6` B bad** (`0/8 EXACT`). Fano self-healing alone cannot detect a coherent valid codeword swap.

5. **Compounding repeated shocks in Experiment C (`13/48` shocks healed):**
   - Because `12.5%` scattered erasure leaves `~2.4` unhealed bytes on average, subsequent shocks at `tk={15,30,45}` and `{75,90,105}` compound on residual damage (`PreExact = 34.38%`, `PostExact = 56.25%`).

6. **Double-edged `QST-V3` `16`-bank parity witness (`176 B`):**
   - `Q3_Pre = 480/480` and `Q3_Post = 480/480` show that `QST-V3`'s Walsh code tolerates small `1–3` cell residual errors without false alarms (`d <= 3`, `K - 4d >= 4`), **which also means** it intentionally does not alarm on tiny `1–3` byte residual errors — relying on `kf.heal` returning `.OPEN` for partial damage and `QST-V3` for coherent identity swaps.
   - In addition, a `16`-bit parity witness carries a theoretical `1 / 65,536` collision probability against arbitrary unkeyed tissue; here `FOREIGN` used `(key_id + 5) & 15`, guaranteeing `d = 8` Walsh separation.

7. **Overhead:** `kf.Sheet` is `8,192 B` for `3,072 B` of payload (`2.67×` expansion), plus `176 B` for `q3.Tracker` (`+2.15%`).

8. **Draft-to-implementation schedule note:** `PREDICTIONS.md` P3-4 cited tick `100` in prose; the executed stream uses `120` ticks with equal `60`-tick pre/post windows and the genuine shift at tick `60` (shocks at `{15,30,45,75,90,105}`).
