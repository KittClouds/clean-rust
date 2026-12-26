# `JANUS-A001` — Pre-Committed Predictions (Bidirectional Reversible Shadow Organs & Disagreement-Driven Learning)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `janus-a001` · Tag: `Tempest`
- **Origin prompt:** *"What happens if every organ in Ouroboros has a reversible shadow organ that evolves in the opposite temporal direction, and they learn by resolving disagreements where their timelines meet?"*
- **Live read-only donors (100% untouched):**
  - `palindromia/src` (`pal.Rule_Mode`, `pal.Planes`, `pal.evolve_planes`, `pal.reverse_planes`, `pal.distance`, `pal.popcount`)
  - `qst-v3/src` (`q3.Tracker`, `q3.Chain`, `q3.step`, `q3.Receipt_64`)
  - `credit/src` (`crd.crd_clamp`)
- **Explicit positioning:** Classical bidirectional search / meet-in-the-middle / forward-backward consistency learning implemented purely in zero-float integer Odin using plastic reversible `palindromia` organs. Exploratory hypothesis only; zero claims of literal time travel or backprop-equivalence without proof.

## Pre-Committed Predictions

1. **J-1 (Exact Bijection & Meet-in-the-Middle Collapse):** Every `J_Organ` (`5` `palindromia` rules × `16` keys = `80` organs, `80^4 = 40,960,000` pipelines) satisfies `rev(fwd(p)) == p` bit-exactly; meeting at `m = 2` solves `L = 4` hidden pipelines in `<= 2 × 6,400 = 12,800` organ-pair steps (**> 3,000× smaller** than brute-force `40.96M`), achieving `100%` unseen `(x, y)` generalization!
2. **J-2 (Disagreement-Driven Structural Growth):** Starting from a `2`-organ pipeline facing a `4`-organ hidden target, `JANUS_FIXED_2` fails to vanish `Δ_m`, whereas `JANUS_GROW` detects the persistent seam disagreement plateau and inserts plastic organs (`2 → 3 → 4`), **significantly outperforming `FIXED_2` on unseen pairs**!
3. **J-3 (Mid-Flight Single-Organ & Double-Organ Fault Repair):** On a healthy `4`-organ pipeline where `1` hidden organ mutates unannounced, `JANUS_SHADOW_REPAIR` (checking `f'_t(S_t) == R_{t+1}` at every seam!) localizes the **exact** mutated organ `t*` and repairs it using strictly **fewer evaluations** than full relearning (test `2`-organ simultaneous mutation honestly as the harder boundary!).
4. **J-4 (Honest Traps — Lossy Bottleneck, Gauge Ambiguity, Boundary Noise):**
   - **D1 (`LOSSY_BOTTLENECK`):** When an organ loses `128` bits (`non-bijective`), shadow disagreement `Δ_m` stays strictly `> 0` (`0%` exact seam agreement) — reversibility is load-bearing.
   - **D2 (`GAUGE_AMBIGUITY`):** Two *distinct* involution pipelines (`HPP^2 == BBM^2 == I`) hit **`100%` unseen `(x, y)`** while having **`0%` latent intermediate state match** — boundary agreement ≠ unique latent timeline!
   - **D3 (`NOISE_ROBUSTNESS`):** `10%` corrupted boundary pairs break naive `1`-pair seam matching, while majority voting across `8` boundary pairs preserves exact repair!
