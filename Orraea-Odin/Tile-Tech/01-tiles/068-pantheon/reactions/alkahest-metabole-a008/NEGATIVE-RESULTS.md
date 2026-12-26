# PANTHEON-ALKAHEST-a008 · METABOLE — Negative Results & Failure Boundaries

1. **Dispatch regret: `M06` loses to `C00` direct packed evaluation across all 6 tested ecologies (`n = 64`, small active bank).**
   From `DISPATCH-REGRET.csv`:
   - `stable_low_strength`: `C00 = 1,663,600 ns` vs `M06 = 8,345,100 ns` (`5.02×` slower).
   - `separator_preserving`: `C00 = 1,655,400 ns` vs `M06 = 8,301,200 ns` (`5.01×` slower).
   - `separator_breaking`: `C00 = 926,300 ns` vs `M06 = 9,107,100 ns` (`9.83×` slower).
   - `growth_and_collapse`: `C00 = 1,505,700 ns` vs `M06 = 8,745,300 ns` (`5.81×` slower).
   - `high_mut_low_eval`: `C00 = 165,200 ns` vs `M06 = 26,520,200 ns` (`160.5×` slower).
   - `low_mut_high_eval`: `C00 = 3,715,500 ns` vs `M06 = 5,387,800 ns` (`1.45×` slower).

   **Interpretation:** Maintaining separator bases, scanning for exact cancellations, and updating bounded delta buffers adds per-mutation overhead that is **not** amortized when the active blade bank is small or mutation rate is high. Direct packed evaluation (`C00`) remains the economically optimal choice in that regime.

2. **Unbounded append-only delta debt (`C03`).**
   Without bounded compaction/recrystallization, `C03` debt grows strictly linearly to `1,000,000` over `1,000,000` mutations (`CATALYTIC-DEBT.csv`).

3. **Bounded `M07` triggers frequent exact fallbacks under sustained separator-breaking pressure.**
   Across the `1,000,000`-mutation stream (`n = 64`, `25%` unaligned mutations, `MAX_SEP = 12`, `MAX_DELTA = 32`), `M07` executed `10,416` recrystallizations and `249,989` exact fallbacks. Correctness is preserved, but amortized maintenance work stays bounded only via periodic reset.

4. **`M07` blind repair vs `C01` simulated 4-vector rebuild.**
   In `LOCAL-REPAIR-LEDGER.csv`, `15,000` `M07` mutations took `4–11 ms` (`n = 8..1024`) versus `2–4 ms` for a minimal 4-vector basis rebuild loop, because `M07` additionally runs exact-cancel scans and delta-buffer bookkeeping.

5. **Non-trivial `s_min = 3` search omitted at `n ≥ 7`.**
   Exact minimum exterior strength enumeration is exponentially expensive in `n`; `G04` exact verification is scoped to `n = 5` (with `n = 6` capped at `max_k = 3`, verifying `|Δs_min| ≤ 2` due to cap boundary).
