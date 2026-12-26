# `HEPH-MAHORAGA-A002` · Negative Results, Honest Tradeoffs & Open Seams

1. **Naive Shield Stacking (`C4_WALSH_TRI = C1 + C2 + C3 + Walshveil`) Exhibits Double-Damping Interference:**
   - `C4_WALSH_TRI` achieved **`95.7%` on `H2_RETRO`** and cut `H5` thrash **`3.75×`** (`72.07 -> 19.21`, `10.40` on `A1|B1|C4|D2`), **but** lost `-10.0 pp` overall vs standalone `C3_QMIND` (`65.23%` vs `74.25%`), dropping `H1` to `74.8%` and `H3` to `79.2%` (vs `C3` `94.6%`).
   - Cause: chaining Jester's 1-tick echo delay *in front of* Liquitsugi's `melt_bar` viscosity counter double-damps genuine regime switches and throttles contextual specialization after a `QMIND` split; additionally, running a 64-op 16-pt FWHT every 4 ticks adds `~1,800` billed ops/ep.
   - Lesson: Walshveil spectral gating should gate **only expensive synthesis (`Nemesis`/`Morphogen`)**, not starve base law switching or post-split contextual specialization.
2. **True Billed Compute Cost of 64-Program Bytecode Synthesis (`Repair #6`):**
   - With every historical window evaluation billed honestly, `A3_CW+NEM | B1_JANUS | C3_QMIND | D2_MORPH` costs **`4,052.7` ops/ep** (`4.31×` more than `A1_CW15 | B1_JANUS | C3_QMIND | D2_MORPH` at `941.3` ops/ep) and still overfits `E1_NOISY_20PCT` (`67.63%` vs `80.21%`) without viscosity gating.
3. **Independent-Lag `B3_MT4X` Still Trails Explicit Rewind/Splice:**
   - Repairing `B3_MT4X` to maintain strictly independent `{0, 0, 4, 4}` timelines lifted it to `+36.45 pp` over `B0_FWD` on `H2_RETRO` (`64.50%` vs `28.05%`), but explicit lag-detection (`B1_JANUS 93.01%`, `B2_SPLICE 87.74%`) still dominates both accuracy and ops (`941.3` vs `1,422.1`).
4. **Still Stylized GPU Kernels + `HOLD` Qualification:**
   - `CBWA v2.5` runs live host-side on the sealed factorial root, while the 1.51B-tick GPU kernel remains a stylized pure-integer model rather than full multi-kilobyte host donor structs. Review is `ai_only_self_audit`, qualification `HOLD`.
