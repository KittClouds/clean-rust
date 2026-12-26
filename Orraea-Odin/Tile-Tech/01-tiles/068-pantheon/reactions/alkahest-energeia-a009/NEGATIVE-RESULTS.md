# PANTHEON-ALKAHEST-a009 · ENERGEIA — Negative Results & Boundaries

1. **Sub-crossover active blade banks (`bank ≤ 64`) still favor `C00` direct packed evaluation.**
   From `ACTIVATION-ENERGY-ATLAS.csv`, branch-gated shared-separator evaluation (`if gate != 0`) suffers 50/50 branch-prediction overhead that dominates when groups are small: `bank=4` (`0.46×`), `bank=16` (`0.79×`), `bank=64` (`0.93×`). Crossover occurs between `bank=64` and `bank=256` (`1.06×`, rising to `2.31×` at `bank=4096`).

2. **Two of six `METABOLE` regression ecologies still lose to `C00` at `bank=64`.**
   - `stable_low_strength`: `E07 = 19.38 ms` vs `C00 = 14.13 ms`
   - `growth_and_collapse`: `E07 = 14.27 ms` vs `C00 = 12.04 ms`

3. **Discrete post-step ski-rental breaks strict `2-competitiveness`.**
   Paying `d` on step `k` and buying *after* step `k` (`ceil(A/s)`) reached **`2.500×`** (`7` violations of `≤ 2.0`). Strict `≤ 2.0` (`1.883×`, `0` violations) holds only when activating **before** step `k* + 1` (`k* = floor(A/s)`) under stationary assumptions.

4. **Adversarial violations break online competitiveness (`ADVERSARIAL-SCHEDULES.json`).**
   Immediate post-activation invalidation, `10×` variable activation-cost spikes, post-activation savings collapse (`s → 0`), and near-threshold oscillation (`E = k* + 1`) all invalidate the stationary `2-competitive` bound.
