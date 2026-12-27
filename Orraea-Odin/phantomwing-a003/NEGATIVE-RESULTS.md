# `PHANTOMWING-A003` · Negative Results & Honest Boundaries

Preserved verbatim without concealment:

1. **C3 Witness Abstention vs Raw Hits Trade-off:** Strict SPRT margin gating eliminated `noisy_10` false promotions (`13 → 0`) and reduced `independent` FP (`21 → 12`), but increased abstentions (`219` clean, `401` noisy), lowering raw held-out hits (`1,837 → 1,455` clean; `1,810 → 1,298` noisy) compared to `a001`'s `targetfit` fallback.
2. **5-Wire `unseen_xor_or_and` (`391` vs `a001 422`) & Noisy Gate Bills (`poison 2,532`, `flip 2,626`, `random 3,300`):** Allowing `Step 3` (`XOR-peel`, `max_b >= 4`) to run after a 1-error soft guard lifted `sealed_neg_parity` to `496/512`, at the cost of higher gate bills on `poison`/`flip`/`random` and `31` fewer exact hits on `unseen_xor_or_and` vs `a001` (`391` vs `422`, still `+148` over `matched_beam12`).
3. **Dense Degree-3/4 Non-MUX Blind Spot in 6-Wire Ghost Gate:** Because the `v4` ghost-noise early abort fires when `exact_half_pins == 0 && rm6.inconsistent >= 6 && max_w <= 30 && max_ac <= 36`, a structured dense degree-3/4 function with no 1-pin/2-pin guard and no `RM(2,5)` cofactor half would be aborted early as ghost noise.
4. **Wide-64 Finite-Sample Floor (`u6_wide64_bent`: `60/64` exact support, `4,031/4,096`):** With `256` samples across $\binom{64}{2} = 2,016$ pairs, 4/64 worlds missed 1 of the 4 hidden bent wires due to finite-sample `M2` fluctuation.
5. **C5 Short-Horizon Warmup Gap (`d3_abrupt`: `11,915` vs pure LRU `12,682`):** Adaptive horizon closed `74.0%` of `a001_ut`'s gap (`+2,189` hits) while beating `recency` on `d5`/`d8`, leaving a `767`-hit warmup gap vs pure LRU on `d3`.
6. **Standing:** All results are exploratory (`proposed` / `HOLD` / `ai_only_self_audit`).
