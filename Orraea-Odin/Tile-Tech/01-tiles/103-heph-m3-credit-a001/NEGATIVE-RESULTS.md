# `heph-m3-credit-a001` · Negative Results & Inspection Notes

Status: `proposed` / `HOLD` · Review: `ai_only_self_audit`.

1. **Initial Draft 1-Tick Random-Symbol Defect (Caught & Repaired Before Sealed Run):**
   - Run 0 generated uncorrelated random 4-bit nibbles every single tick, pinning all credits & geometries to the `6.25%` (`1/16`) chance floor. Caught immediately by the oracle (`delayed_credit_beats_uniform` failed), upgraded to `16`-tick stable sensory windows with hop aging and error-spike epimask switching (zero oracle regime cue).
2. **`C3_CAUSAL_ANCESTRY` Over-Saturation on Dense `FANO_BIDIR_28` (`32.66%` vs `65.67%` on `FANO_CYCLIC_21`):**
   - Adding the 7 reverse edges from `FANO_CYCLIC_21` (21 wires) to `FANO_BIDIR_28` (28 wires) drops `C3_CAUSAL_ANCESTRY` by **`-33.01 pp`**, showing that dense bidirectional cycles pollute pure ancestry masks under immediate negative error.
3. **Sparse Serpent Still Trails Prescribed Dense `C0_HARNESS_RESIDUAL` (`29.54%` vs `78.56%`):**
   - `G_SERPENT_7 | C6` beats dense networks with *unguided* credit (`G_BUS_K7 | C1 = 19.38%`, `FANO_BIDIR_28 | C1 = 16.95%`), but its long multi-hop latency limits absolute accuracy relative to 1-hop `G_STAR`/`G_BUS` under strong prescribed credit.
4. **Classical Wire Decoherence of `L4_QUANT_PHASE_VEIL` (`0.00%` on `AXON_CRC`):**
   - Exact honest abstention when phase-bearing state crosses a classical wire; only `TUBULINA_REWIND` preserves phase (`32.96%`).
5. **Unresolved Boundaries:**
   - Single-nibble discrete trust weights `g_wt[0..15]`; future work should test continuous-like multi-lane integer synaptic weights and randomized readout node permutations across all 11 geometries.
