# `MORPHOGEN-A001` — Negative Results, Iteration Failures & Honest Boundaries

1. **Bimodal L1/Median Hijacking in Compound Organogenesis (Iter 1 & Iter 2 failures on `W5_TRIPLE`):**
   - On `W5_TRIPLE` (`RANK1(±4) + XOR(±2) + 2ADIC(±5) + 6 ±9 EXC`), Iter 1 (`34.50%`, `NE_MAE 3.992`) and Iter 2 (`48.10%`, `NE_MAE 3.388`) failed to beat `MONO_R1` (`3.251` `NE_MAE`).
   - Root cause: inside each `a ^ b = d` bucket, `RANK1(±4)` produces a `50/50` bimodal distribution `X(d) ± 4`. An L1 median snaps onto one mode (`X(d)+4` or `X(d)-4`), zeroing half the bucket — which tricks zero-count / Elias-gamma MDL into picking `XOR_DYADIC` first and destroying `RANK1`'s signal underneath.
   - Switching to a `12.5%`-tail trimmed integer mean lifted `W5_TRIPLE` to `65.50%` (`NE_MAE 1.536`, `258 B`), beating every monoculture and `MORPH_RND` decisively.

2. **Median-vs-Mean Outlier Tradeoff (`~2 pp` drop on `W2_XOR` / `W3_CIRC`):**
   - Iter 3's trimmed mean dipped slightly vs Iter 2's median on pure single-species worlds (`W2_XOR 99.28% → 97.21%`, `W3_CIRC 99.71% → 97.06%`, `W6_META 97.11% → 94.36%`), because tiny `Ω_A` buckets (`3–4` samples) have `trim == 0` so a single `±9` exception slightly pulls the mean. (Hybridizing: try BOTH trimmed-mean and median proposals and let disjoint `Ω_B` pick the winner is an obvious next experiment!)

3. **`W5_TRIPLE` still misses `RANK1` on `5/16` seeds (`65.50%`, not `100%`):**
   - With `Ω_A ≈ 96` entries and `XOR + 2ADIC` adding `±7` variance on top of `±4`, `5/16` seeds fell short of the `40`-bit `RANK1` birth cost on `Ω_B`. (Also `MORPH_FULL` absorbs `XOR + 2ADIC` into a single `16 B` `XOR_DYADIC` organ rather than separate `16 B + 5 B = 21 B` organs, since `depth_bin(a,b) = ctz(a ^ b)` is strictly a coarsening of `a ^ b`!)

4. **Known mathematical overlap between `2ADIC`, `XOR_DYADIC`, and `CIRCULANT`:**
   - For `a, b ∈ 0..15`, `ctz(a ^ b) == ctz((a - b) & 15) == depth_bin(a, b)`. So `MONO_XOR` also solves `W4_2ADIC` (`96.77%`, `75 B`); `MORPH_FULL` picks `ULTRA_2ADIC` (`16/16`, `100.00%`, `51 B`) purely via Occam Bit-MDL (`5 B < 16 B`).

5. **Pure-noise `DIRECT_SP` accuracy is `11.61%` (not `0%`):**
   - Uniform `{-4..+4}` has `9` symbols, so predicting `0` matches `~1/9 = 11.1%` of entries by chance.

6. **Cross-reference to existing Discovery Atlas:** Closely related to `laws-learned-one-at-a-time-come-apart-badly-when-added` (greedy peeling of additive rules); preserved separately because of the specific bimodal-median-hijacking mechanism and trimmed-mean fix.
