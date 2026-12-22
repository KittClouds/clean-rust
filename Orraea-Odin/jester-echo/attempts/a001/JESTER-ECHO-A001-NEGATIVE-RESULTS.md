# JESTER-ECHO `a001` — Negative Results & Open Limits

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `jester-echo-a001` (`proposed` / `HOLD`)

## Honest Non-Wins & Metabolic Tradeoffs

1. **`JE-Bet-07` (`BOUNDED_MIXED`) — `cross` 9,216-Task Lifetime Metabolic Ledger (Training Bill = `1,197` q, `13,776` Steps):**
   - **`shift` (`3,072` tasks):** `echo = 73,044 q / 391,075 steps` vs. `reverse = 74,084 q / 303,862 steps` -> gross `+1,040 q`, **net after `1,197` training bill = `-157 q`**, extra steps incl. train = `+100,989`.
   - **`all_truth` (`3,072` tasks):** `echo = 77,366 q / 384,615 steps` vs. `reverse = 79,297 q / 313,354 steps` -> gross `+1,931 q`, **net = `+734 q`**, extra steps incl. train = `+85,037` -> exact `FL-08` break-even = **`115.85` steps/query** (`breakeven_alltruth_x100 = 11585`).
   - **`orientation` (`3,072` tasks, NOR `t=1`):** `echo = 70,659 q / 475,744 steps` vs. `reverse = 70,659 q / 360,055 steps` -> gross `0 q`, **net = `-1,197 q`**, extra steps incl. train = `+129,465`.
   - Note: `echo` wins on `Random_Truth_Tables` only when external queries are much more expensive than internal work steps (`> 115.85×`).
2. **`echo_hc` (`HC_WITNESS_FIRST` Combined with `mode=1`) Partially Regressed:**
   - During development, an initial draft of `HC_O1_BUCKET` under-billed its loop scan; that was caught immediately and corrected to bill every loop iteration honestly before sealing.
   - Under full honest billing, `HC_WITNESS_FIRST` helped `reverse` slightly (`rev_hc` saved `1,552` steps on `shift`, `388` on `all_truth`) and shaved `2,100` steps on `shift` for `echo_hc`, yet hurt `echo_hc` on `all_truth` (`77,366 -> 78,298` q, pushing net saved below `0` after the `1,197` training bill) because `mode=1`'s arbitrary history-table witness order does not guarantee `b` is on the minority side.
3. **`k = 5` Silent Escapes Increase Slightly When Compressing `CA(4)`:**
   - Tightening `CA(4)` from `98` rows to `92` rows cuts universal queries and `Q_max` (`262 -> 256`), while increasing out-of-model mixed-polarity 5-var point-function silent `f = 0` escapes from `94 / 5,000` (`1.88%`) to `120 / 5,000` (`2.40%`). `.Certified_Complete` must remain strictly gated on `k <= 4`.
4. **`JE-Bet-08` (`BOUNDED_MIXED`) — Precondition & Scope Limits:**
   - Active recovery assumes stationary, resettable, noise-free, bounded-support Boolean black boxes (`k <= 4`). Block-4's `40`-row (`160 B`) cover is valid strictly under declared 8-channel block locality; cross-block interactions require the `92`-row universal `CA(4)`. Continuous multi-knob physical intervention synthesis remains open.
5. **Minor Dev Fixes Resolved Before Final Build:**
   - Renamed `out.sup` -> `out.support` in `je_acquire.odin`, switched `fmt.sbprintf` JSON braces to `ws()`, freed `wsc` before `leaks_snap`, and replaced under-billed `HC_O1_BUCKET` step count with 100% honest per-iteration billing.
