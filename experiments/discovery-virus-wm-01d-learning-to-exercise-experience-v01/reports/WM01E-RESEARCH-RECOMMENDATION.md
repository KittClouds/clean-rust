# `WM-01E` Next-Phase Research & Engineering Recommendation

Based strictly on `WM-01D` empirical outcomes (`DA-ACQ 475`, `DA-CAL 163`, `DA-SELECT 160`), we recommend three targeted engineering-and-scientific priorities before any sealed confirmatory (`DA-FRESH` / `Atlas-Q`) ceremony:

1. **Zero-Copy `DemandScratchArena` Integration of `L3 + L4 Scalar Gate`:**
   `WM01D_FROZEN_L3_SCALAR_L4` delivered `35.292% Joint F1` on `DA-SELECT` with **`4x` lower collateral damage (`d=4` vs `15` on `DD4`; `d=32` on `AM3`)**, **`3.2x` higher net utility (`U(lam=2)=+16` vs `+5`)**, **`0` CRAFT added FPs**, and **`48%` fewer read postings (`2,360` vs `4,556`)** — while its Causal sibling reached `U=+1` (`-38%` postings, `d=6`) vs `DD4_CAU` (`U=-1, d=10`). However, running outside `DemandScratchArena` cost `2.44M` heap allocs and `894.6 ms` across 24 workloads (`vs 494.9 ms` for zero-copy `DD4_OFF`). Porting `L3` + `ScalarL4` directly into `DemandScratchArena` without per-doc `BTreeMap<String, usize>` allocations should capture the `-48%..92%` posting savings in actual wall time.
2. **Rich Mention-Level Disambiguation for `L2` Same-Surface Homonyms:**
   `P_learned <= 24` recovered `97.8%–98.6%` of same-cluster witnesses and `CMP3` abstained at `97.54%` on empty groups, yet failed on `44.46%` of same-surface distinct entities. Lightweight sentence/predicate-argument signatures (rather than surface/distance pairs) are required before learned `L2` can safely expand beyond deterministic `AQ0/AQ2/AQ7`.
3. **Pass-1 Running Causal IDF & Addressing `LO01/LO02` Sensing Ceiling:**
   Even with `0` memory-layer causal leaks (`LC13_mem_fixed = 0`), parent `DVRVGEN2` Pass-1 `doc_cache` IDF caused `82` Pass-1 boundary diffs across cropped texts (`raw_idf=82`), while `LO01 + LO02` remained the largest untouched recall bottleneck (`~14k` misses in `DA-ACQ`). Both belong to Pass-1 rather than `L1..L4`.
