# PANTHEON-R5-a001 · Negative Results & Honest Boundaries

1. **Red-Marker Negative Control — `±1` Tick Arrival Jitter (`R5-G4`):**
   Exact-phase NTT autocorrelation plus sharp single-bin residue folding collapses under `±1` tick arrival jitter: only **`1/30`** recovered, **`28/30`** cleanly refused (`REFUSED_NO_RHYTHM`), and `1/30` picked a wrong period. Detecting jittered long-period rhythms requires an explicit multi-tap temporal blur kernel before folding.

2. **`>= 1,536`-Tick Blind Re-Acquisition Window After Regime Shift (`R5-G3`):**
   `ISO_D_EVENT_GATED` achieves **`23.3×` fewer NTT calls** (`2.1` vs `49.0`/stream) with `fp = 0`, at the cost of a blind re-acquisition window after a period/phase shift at `t = 4096`: up to `3` missed long beats (`conf` `10 → 0`) plus `1,536` ticks to flush pre-shift history from the `2,048`-tick ring buffer.

3. **Noisy `20%` Dropout & `1/16` Poisson False Positives (`R5-G1`):**
   - `single_long_noisy_20pct`: `24/30` exact with **`2` false positives** (meets `>= 24/30`, honest FP noted).
   - `pure_poisson_1_16`: `29/30` cleanly refused with **`1` false positive** (meets `<= 2/30` FP).

4. **`p = 380` Refusal Path (`test_r5_discover_and_p380_refusal`):**
   In a `2,048`-tick window, `p = 380` produces only `6` pulses (`hits = 6` across `11` slots at `p/2 = 190`, `6/11 = 54.5% < 62.5%`). So the occupancy gate (`hits * 16 < 10 * slots`) rejects `190` *before* the `ent_grid` half-beat flag fires. Both gates together yield **`30/30` refused, `0` false `190` aliases**.

5. **Host & Review Caveats:**
   Microbenchmark p50/p95 latencies were measured on a shared desktop host and are reported for orientation only. This run is `proposed` / `HOLD` / `ai_only_self_audit`.
