# CHRONOSPINDLE Baseline Fairness & Zero-Contamination Audit

- **No raw input/target bootstrap buffers:** `Chronospindle_Tile` retains only fixed-size shift registers (`prev_x[8]`), moment matrices, and streaming `SupportLut6` counters. Every world streams tick-by-tick through online accumulators.
- **No external oracle:** `0` oracle calls in learners. `oracles/verify_cs.py` runs strictly post-hoc against emitted CSVs to cross-check Q16 `Vernalis_Slot_32` (`Fraction`) and `F_2` 3-liar dual witnesses.
- **No label leakage:** `test_leakage_5000_label_flips` verifies `5,000/5,000` cloned pre-update state checks emit bitwise-identical predictions when `obs_y` is flipped.
- **Held-out seeds:** All reported `a001` gates run on deterministic SplitMix64 seeds `10000+` / `20000+` / `30000+`; all `v2/` frontiers run on disjoint seeds `50100+`–`54000+`.
- **Negative controls matched apples-to-apples:**
  - `W1B` uses identical `k_mat` for asymmetric reciprocal (`32/32`) and symmetric `K+K^T` power iteration (`1/32`).
  - `W2/W2B` compares Ray Scan (`32/32`) vs equal-scale `M1 +/- d` (`30/32`) on identical streams.
  - `W6` flips only `conflict_prio` (`16/16` exact vs `16/16` desync).
  - `V2-B` runs frozen `a001` `cs_chrysalis_extract_candidates` (`0/16`) and `v2_overlap_chrysalis_extract` (`16/16` `S=3`, `13/16` `S=4`) on identical streams.
  - `Trial 3` compares untouched `glasswing_tempest.GW_TinyWing` standalone vs coupled over `Twin_Tile_Bus_64` (`16/16` bit-for-bit identical, `0` Residual Censorship).
