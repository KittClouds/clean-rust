# PANTHEON · REACTOGENESIS-a001 · Negative Results, Counterexamples & Honest Limits

**Campaign:** `pantheon-reactogenesis-a001`  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

---

## RG-NR-01 · 3-Step Budget Tax: 1D Native NEMESIS Beat 2D Reaction NEMESIS on `RX5` and `RX6`

- **Measurement:**
  - `RX5_Janus_x_Glasswing`: 1D Native NEMESIS (`x = sat(a - b)`) scored **`106,090`** vs 2D Reaction NEMESIS `99,835` (`-5.9%`).
  - `RX6_Axon_x_Dendrite`: 1D Native NEMESIS scored **`320,574`** (`s + ((x - s) >> 2)`) vs 2D Reaction NEMESIS `308,230` (`-3.8%`).
- **Mechanism:** When the optimal reaction depends purely on the symmetric difference $x = a - b$, 1D NEMESIS gets `x` for **0 steps** and spends all 3 steps on temporal filtering (`s + ((x - s) >> 2)`). In contrast, 2D Reaction NEMESIS must spend 1 of its 3 steps computing `b - a`, leaving only 2 steps for state dynamics. Extending 2D Reaction NEMESIS to 4 steps (or adding `a - b` as an optional 4th leaf) removes this depth tax cleanly.

## RG-NR-02 · Single-Organ Dominance & Negative Hand-Crafted Baselines on `RX2` and `RX5`

- **Measurement:**
  - On `RX2_KintsugiFano_x_Palindromia`, static `R0` scored `-93,363` because single-tick `20%` false temporal blips triggered heavy `-6`/`-9` rewind penalties on clean ticks, and 2D NEMESIS's champion `((s + a) ^ (s - 16))` (`114,687`) achieved its win via an oscillatory state machine driven by spatial signal `a` without explicitly reading `b` (whereas 1D NEMESIS `x + min(s, 24)` read `a - b` for `105,199`).
  - On `RX5_Janus_x_Glasswing`, static `R0` scored `-109,590` because unlocking on raw `a > 0 && b >= 0` still over-triggered `-7` false unlocks during `25%` noisy stationary periods, and 2D `R* = 2 + (s + b)` relied primarily on integrating Glasswing's CUSUM `b` rather than fusing Janus `a` (while 1D NEMESIS `32 + (32 ^ (s + x))` fused `a - b` to reach `106,090`).

## RG-NR-03 · First-Pass Memoryless Shortcut Defect Caught & Repaired Before Final Run

- **Audit Disclosure:** On our initial unhardened run, `RX4` (`1 - b`), `RX6` (`0 - b`), and `RX7` (`2 - b`) admitted 1-step memoryless shortcuts because the Organ B discrepancy signal separated regimes cleanly on a single tick. All 7 arenas were hardened to enforce realistic single-tick noise and identical single-tick distributions for stable laws vs brief transient decoys before executing the final dual-pass verified run.

## RG-NR-04 · Pre-Computed Open-Loop Trace Boundary

- In `rg_arenas.odin`, live frozen donor organs generate real multi-tick `(a_t, b_t)` trajectories and exact per-action integer payoffs, while `RX7` genuinely closes the loop around frozen $R_1^*$ inside composite organ $O_{WC}$. Full closed-loop per-candidate feedback where every one of `238,627` candidate programs mutates the internal state of heavy organs (`kintsugi-fano` 400-cell sheet, `cap-frozen`, `palindromia`) on every tick remains future work (requiring GPU/Vulkan or staged Top-64 closed-loop re-scoring).

## RG-NR-05 · Scope & Qualification

- Exhaustive 2D search covered 1–3 steps (`238,627` collapsed functions) over a 512-point `(s, a, b)` signature grid; 64-bit fingerprint collisions or 4-step improvements remain possible. Qualification remains **`HOLD`** (`proposed`, `ai_only_self_audit`).
