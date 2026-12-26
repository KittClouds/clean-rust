# `glasswing-tempest-a001` — Baseline Fairness & Information-Wall Audit

*Tag: `Tempest` · Authority: `proposed` · Qualification: `HOLD` · Passing Gate: `NONE` · Review: `ai_only_self_audit`*

- **Static Hygiene (`src/*.odin`):** `float_hits = 0`, `bright_eye_hits = 0` (no imports of `horizon_ocellus`, `folded_ocellus`, `wavefront_ocellus`, `bionic_chronos`, `bionic_penumbra`, `bionic_metasurface`), `do_hits = 0`.
- **Zero-Leakage Checks:** `5,000` current-label complement flips on `GW_ShortlistSimLearner` (`v3`) and `5,000` on `GW_TinyWing` (`v4`), plus `5,000` in `odin test` — every single prediction `(word, agreed, missing_hyp)` matched bit-for-bit before observing the current label.
- **No Oracle Leakage in Learners:** `MetaWingV4` receives zero episode boundaries, zero task IDs, and zero raw example buffers. `3-layer recursive` trains L3 strictly on L2's predicted outputs `h2` (`enable_fallback=false` during Stage 3), never teacher `y2`.
- **No Authority Self-Promotion:** `Ocellus_Receipt` rejects `source_epoch > available_epoch`, rejects `.Confirmed_Distinct` with `split_witness_hash == 0`, rejects inverted bounds and `i64` overflow, emits `.Contested` on missing hypotheses or refuted balance priors, and keeps dormant shelter entries (`A_i=0, R_i>0`) provisional `.Neither`.
- **Honest Resource & Footprint Accounting:** `GW_ShortlistSimLearner = 81,048` B (Odin, vs `81,040` B C++), `GW_TinyWing = 40,220` B (exact match), `GW_MetaWingV4 = 34,016` B, `GW_BoolTensor3 = 4,144` B, `GW_BoolTensor4 = 22,360` B, `GW_SupportLut6 = 202` B. All Ocellus `probe_cost` values charge real operator/check costs (never zeroed).
- **Custody Isolation:** Frozen roots (`fang-of-victory`, `mallabor`, `mallabor-a002`, `ocellus_abi`, `ocellus_abi_v2`, `mnemosyne-bc01`, `cbwa-v2`, `baseline_sim_r01`) remain completely unmodified.
