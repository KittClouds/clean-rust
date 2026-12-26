# `JANUS-A001` — Negative Results, Limits & Honest Boundaries

1. **Reversibility is load-bearing (`LOSSY_BOTTLENECK`):** When a single organ drops `128` bits (non-bijective), the shadow organ can never vanish seam disagreement (`0/12` zero-seam, `AvgMinSeam = 89.17` bits, `0.00%` unseen).
2. **Boundary agreement ≠ unique latent timeline (`GAUGE_AMBIGUITY`):** Distinct 1-tick involutions (`HPP^2 == BBM^2 == I`) wrapped in identical outer organs achieve `100.00%` unseen `(x, y)` (`192/192`) and `12/12` zero-seam while having **`0/12` latent `S_2` match**.
3. **Single-pair seam repair is brittle to boundary noise (`NOISE_1PAIR`):** Corrupting just `1` of `8` boundary pairs (`12.5%`) drops naive `1`-pair seam repair to `0.00%` unseen (`0/12`). Majority voting over `8` pairs (`NOISE_8VOTE`) restores `100.00%` (`12/12`).
4. **Classical scaling & memory cost:** Meet-in-the-middle shrinks `O(K^L)` to `O(K^{L/2})` time **and** `O(K^{L/2})` memory (`262,144 B` for `L=4, K=80`). It is **not** a magic bullet for huge `L` or dense continuous high-dimensional state spaces.
5. **Known mathematical relatives:** Classical meet-in-the-middle search, forward-backward consistency propagation, bidirectional inference, and reversible computing. Exploratory prototype only — not qualified, not human-adjudicated.
6. **Comparison accounting footnotes:**
   - In Experiment B, `solve_pair` (`L=2`) bills `80+80=160` single-organ evals plus up to `6,400` cheap Hamming `distance` comparisons (kept explicit rather than hidden).
   - In Experiment C (`1`-fault), `FWD_SWEEP` matches `JANUS_SHADOW`'s `200.5` loop count, though each `FWD_SWEEP` iteration evaluates all `4` organs rather than `1`.
   - `RELEARN_ALL` kept `36/48` (`1`-fault) / `24/48` (`2`-fault) healthy organs intact only because random `80^4` pipelines are gauge-rigid, not because it localized the fault (`LocExact=0/12`).
7. **Notice on `L=2` `GAUGE` vs `j_fwd`:** `j_fwd` uses `2` Margolus ticks (`E->O`), so `D2` explicitly uses `pal.evolve_planes(..., 0, 1)` twice (single-step involutions), verified directly by unit test `test_janus_repair_and_traps`.
