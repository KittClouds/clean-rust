# `glasswing-tempest-a002` — Baseline Fairness & Seed Hygiene

- **Tag:** `Tempest` · **Authority:** `proposed` · **Qualification:** `HOLD`

1. **Fresh held-out evaluation seeds:**
   - All `v5` headline suites (`V5-1` mild/abrupt/gradual, `V5-3` `TinyWingV5` vs `a001`, `V5-4` `SupportLut6` + non-majority gates, `V5-5` unified torture, and `MetaWingV5` fresh rerun) execute on **fresh seeds `701..732`** (never used in `a001` or `tempest_v2`).
   - Paired legacy suites are explicitly labeled: `tempest_v2_seeds_301_316` (`16` seeds, `a001`/`v2` comparability), `V5-2` `1001..1032` & `3701..3732` (exact `v3` `368`-problem parity benchmark), and `MetaWingV4` vs `MetaWingV5` `paired_1401_1432` (apples-to-apples comparison on `a001`'s `MetaWingV4` stream).
   - `V5-1` stationary control runs `300` independent seeds (`p0 in {1%, 3%, 5%}`, `100` each) × `5,000` ticks = `1,500,000` ticks per lane.

2. **Equal-stream head-to-head comparisons:**
   - `V5-1` gradual `512`-tick ramp feeds identical RNG streams (`seed * 775729`) to `a001_armed4`, `v5_oneshot_cusum`, and `v5_cusum_settle_gate`.
   - `V5-3` `TinyWing (a001, 40,220 B)` vs `TinyWingV5 (a002, 47,788 B)` receive identical streams across `joint`, `unbalanced`, `pairedEven`, `newSkills`, and `pure3xor_gates`.
   - `V5-4` evaluates `ltf_escalator` and baseline `ltf.maj` on the exact same `512` held-out test inputs per seed (`maj_acc` vs `acc`).
   - `V5-2` evaluates `off_diag_only`, `anti_collapse_T3`, and `dual_track_T3` on the exact same `GW_BoolTensor3` snapshot (`4,144 B`).

3. **Zero privileged information & zero leakage:**
   - Predict-before-update enforced everywhere; verified by **`5,000/5,000`** cloned complement label-flip checks (`y` vs `y ^ 0xFFFFF`) on `GW_TinyWingV5`.
   - No episode boundary notifications, no task IDs, no external oracle (`calls=0`), no raw-example bootstrap buffer, and no consecutive-wiring assumption inside `GW_T3Bank10_I8`.

4. **Honest single-binary freeze (no per-benchmark cherry-picking):**
   - `iter08` hit `99.33%` on `pure3xor_gates` and `iter10` hit `97.54%` `joint` / `94.44%` `pairedEven`, but we report the single unified frozen binary `iter13` (`6196f70cf7e03a2cf520623f41159af74cccba41fc824f99faef1aec6773e41e`) for every headline metric and disclose every regression honestly.
