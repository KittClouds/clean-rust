# `HEPH-MAHORAGA-A001` · Negative Results, Tradeoffs & Open Seams

1. **Nemesis Synthesis Overfits 20% Stuck-Zero Noise Without Viscosity Shielding:**
   - On clean streams, `A3_CW+NEM | B1_JANUS | C3_QMIND | D2_MORPH` leads overall at **`88.20%`**, but under `E1_NOISY_20PCT` its accuracy drops to `72.20%` (behind `A1_CW15`'s `79.48%`) and `H5_PURE_NOISE_TRAP` thrash climbs to `97.40` switches/ep.
   - Cause: searching 12 additional nonlinear integer programs over a 4-tick noisy window yields accidental 3-of-4/4-of-4 matches against stuck-zero glitches. Pairing `A3_CW+NEM` with `C2_LIQ_VISC` cuts `H5` thrash `3.74×` (`97.40 -> 26.01`).
2. **Passive 4-Timeline Superposition (`B3_MT4X`) Loses to Explicit Rewind/Splice (`B1_JANUS` / `B2_SPLICE`):**
   - `B3_MT4X` cost `2,100.9` ops/ep (`3.1×` more than `B1_JANUS`) yet scored only `67.62%` marginal (`23.1%` in `A3|B3|C3|D2`) on `H2_COUNTERFACTUAL_RETRO` vs `91.66%` for `B1_JANUS` and `90.72%` for `B2_SPLICE`, because passive parallel voting without an explicit lag-mode switch allows stale lag-0 hits to dilute lag-4 scores.
3. **Mutually Exclusive Single Shields Expose Need for a Stacked Tri-Shield (`C1 + C2 + C3`):**
   - `C1_JESTER2` owns ambushes (`97.4%`), `C2_LIQ_VISC` owns anti-thrash (`9.23` switches), and `C3_QMIND` owns contextual paradoxes (`97.5%`), so no single `C` level dominates all 6 habitats simultaneously.
4. **`A0_STATIC` vs `A1_CW15` Tie When `D1/D2` Bank Is Active:**
   - When `d_mem >= 1`, both `A0` and `A1` enable the 4-slot sheltered bank (`task.d_mem >= 1 || task.a_core == 1`), making `(A0, D1/D2)` and `(A1, D1/D2)` functionally identical.
5. **Stylized Integer Models (Not Full Donor Binaries Inside GLSL):**
   - To run 1.21B ticks inside a single Vulkan 1.3 GLSL 460 kernel with `0 / 4,096` CPU parity, each donor's core mechanism (`CW-15`, `Nemesis`, `JANUS`, `Chrono-Splice`, `Jester Echo V2`, `Liquitsugi`, `Quantum Mind`, `Morphogen`) is realized as an exact pure-integer algorithmic kernel rather than invoking full multi-kilobyte host structs. Qualification remains `HOLD` (`ai_only_self_audit`).
