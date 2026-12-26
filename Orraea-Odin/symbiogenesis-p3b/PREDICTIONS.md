# `SYMBIOGENESIS-P3B` — Pre-Committed Predictions (Phase III-B: Rewinding Cell State with `PALINDROMIA` × `KINTSUGI-FANO` × `QST-V3`)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `symbiogenesis-p3b` · Tag: `Tempest`
- **Live read-only donors (100% untouched):**
  - `palindromia/src` (`Palindromia_Cell_128 = 128 B`, `Planes = 32 B`, `VAULT_4X4`, `ORIGIN_MASS = 8`, `evolve_planes`, `reverse_planes`, `pal_retrodict`, `journal_replay`, `Palindromia_Receipt_64`)
  - `kintsugi-fano/src` (`kf.Sheet = 8,192 B`, `kf.draw`, `kf.hurt`, `kf.heal`, `kf.sound`)
  - `qst-v3/src` (`q3.Tracker = 176 B`, `q3.Chain`, `q3.step`, `q3.walsh_code`, `q3.Receipt_64`)
  - `credit/src` (`crd.crd_clamp`)
- **Central question:** When a cell's `256`-bit state is evolved forward with a reversible Margolus automaton (`PALINDROMIA`) and then damaged inside a `KINTSUGI-FANO` sheet, what happens when you **rewind** the cell back to `tick = 0` — both for exact recovery (hybrid `FANO -> PAL_RETRODICT`!) and for catching silent false-heals / unhealed residuals?

## Pre-Committed Predictions

1. **P3B-1 (Zero-History Exact Rewind & Avalanche):** Across all 5 `palindromia` rules (`HPP`, `BBM`, `ROT90`, `CRITTERS`, `FEISTEL2X2`), `reverse_planes` recovers `tick=0` with `0` bit errors (`100%`) and `journal_replay=true` with zero saved history; flipping `1` bit at `tick=T` (`T=16`) causes a rule-dependent backward avalanche (`FEISTEL2X2`/`CRITTERS` >> `ROT90`) and breaks `VAULT_4X4` + `mass=8` conservation!
2. **P3B-2 (Direct Rewind Amplification of Residual Fano Errors):** If `kf.heal` leaves even `1` wrong bit in the embedded `32 B` `Planes` at `tick=T`, blindly rewinding `T` ticks via `reverse_planes` **amplifies** that tiny `tick=T` error into a much larger Hamming error at `tick=0` (quantify `OriginErr / SheetErr`!) — **making error-checking at `tick=0` dramatically sharper**.
3. **P3B-3 (`PALINDROMIA` as a Zero-Byte Time-Reversal Detector):** Because a valid evolved origin satisfies `origin & ~VAULT_4X4 == 0 && popcount(origin) == 8`, rewinding catches **silent `FOREIGN 32×32` valid-codeword swaps** (even without a Walsh key!) AND catches tiny `1–3` byte unhealed Fano residuals that `K=16` `QST-V3` skipped (`d <= 3`)!
4. **P3B-4 (Hybrid Rescue `FANO -> PAL_RETRODICT` vs Scattered `12.5%` / `25%` Wall):** In `symbiogenesis-p3`, scattered `12.5%` erasure broke `kintsugi-fano` alone (`0/8` exact, `2.4 B` bad) while exceeding `pal_retrodict`'s `MAX_ERASED=14` limit. Chaining **`kf.heal` → `pal.pal_retrodict`** (passing ONLY the actual `gone` bitmask left open by `kf.heal` — zero oracle!) should **break through the `12.5%` scattered erasure cliff** and uniquely recover the exact `tick=0` origin (`fiber_count == 1`)!
5. **P3B-5 (Repeated Shocks + Rewind-Before-Write Stream):** Report honest costs (`eval_cost`, `fiber_count`, `128 B` cell + `8,192 B` sheet + `176 B` QST-V3) and failure modes (`erased > MAX_ERASED=14`, `fiber_count > 1` ambiguous ties, `ROT90` localized 1-bit flip escaping `VAULT_4X4` rarely or `BBM`/`HPP` false-alarm rates).
