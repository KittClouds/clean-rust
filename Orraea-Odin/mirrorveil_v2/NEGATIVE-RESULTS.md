# `MIRRORVEIL-A002` — Negative Results, Limits & Honest Caveats

1. **`W2_DIFF4` non-self-inverse limit in `EPISTEMOGENESIS`:**
   - Because `mv2_fit_cap_under_basis` applied `mv2_block_fwd(.DIFF4)` rather than `mv2_block_inv(.DIFF4)` when testing decoding grammars, `EPI_DIAGNOSTIC` could not invert a `DIFF4`-encoded world (`exact_basis = 0/16`). Honestly, it refused (`noise_refuse = 14/16`, `grew = 2/16`) rather than hallucinating fake factors.
   - Adding explicit inverse candidates (`DEC_DIFF_INV = prefix_sum`) is the obvious next upgrade.

2. **`ANTIMORPHIA` trap signature lives in `1_Ω`, not `P_Ω(truth)`:**
   - Jester's truthful traps raised `mask_peak_pm` **`21.5×`** (`14.4‰ → 308.9‰`, `15/16` held-out test accuracy with `0` false positives), whereas the value spectrum `obs_peak_pm` barely shifted (`248 → 285`, `1.15×`). A detector inspecting only observed value energy would miss these traps.
   - Seed `10` (`FN = 1`, `mask_pk_pm = 99 < 163`) slipped below the linear midpoint threshold — block-corner sampling is subtler than row-stripe sampling.

3. **`SPECTROGENESIS` power-of-2 alignment boundary:**
   - The `PERIODIC_FAST` (flip every `16 = 2^4`) and `PERIODIC_SLOW` (flip every `64 = 2^6`) worlds align exactly with natural-order Walsh basis functions (`delta = 16, 64` → `1,000‰` single-channel spikes!). Real-world **non-power-of-2 periods, phase-shifted flips, and aperiodic step drifts** will spread energy across multiple Walsh channels (`peak_pm` < `1,000‰`) and should be tested directly in `mirrorveil-a003` alongside adaptive multi-channel clocks or FFT/autocorrelation detectors.
   - Also note `SG_SPECTROGENESIS` and `SG_SCALAR_GROW` used identical `base_sp` updates on `NOISY_CHAOS` keys (fair allocation comparison), so `fut_noisy_ok` matched `SG_HOMEO_ONLY` (`6,118`) while eliminating `32/64` wasted organs.

4. **`PARALLAX` `H2_SPLIT` surprise:**
   - On `H2_SPLIT`-encoded worlds, `O2_TDIFF` (12/16) outperformed the ground-truth `O6_H2_SPLIT` (2/16) on internal CV because first differences compress rank-2 block offsets effectively without needing the exact paired transform.

5. **Initial `0110(CP)` causal-audit nuance:**
   - In raw L1 magnitude, `0110(CP)`'s Walsh error (`11,638`) was slightly *higher* than its raw error (`10,338`) purely because `H_4` multiplies magnitudes up to `4×` (`zero_walsh_ae = 14,678` vs `zero_raw_ae = 8,532`). Normalizing against predicting zero resolves the paradox completely: `0110(CP)` beat zero by **`-20.7%`** in Walsh space while degrading raw space by **`+21.2%`**.

6. **Initial `SPECTROGENESIS` bug caught during inspection:**
   - Draft v1 used an arbitrary `scalar_err < 16` threshold for `STATIC`, which hid `PERIODIC_SLOW` (`scalar_err = 4`) despite `WALSHVEIL` already showing a perfect `1,000‰` spike at `delta = 64`. Replacing `scalar_err < 16` with pure spectral `non_dc == 0` raised classification `92/128 → 128/128` and periodic organ placement `28/64 → 64/64`.
   - Novelty status: **`unassessed`** (no literature-wide novelty claim).
