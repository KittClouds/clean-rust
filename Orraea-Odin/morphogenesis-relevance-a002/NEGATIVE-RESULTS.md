# MORPHOGENESIS-RELEVANCE-A002 · Negative Results, Trade-offs & Honest Boundaries

1. **Frozen Holdout Coverage Tax vs. Prequential Evaluation (`Coupon Collector` Cost):**
   - Freezing candidate LUTs completely across Stage 2 (`FROZEN_SELECT`) and Stage 3 (`SEALED_QUAL`) eliminated selection optimism (`0/64` false positives vs `2/64`, unbiased `3.39/16` vs inflated `6.35/16`), **but required extending `DREAM_FIT` from `20` to `28` ticks** because a 16-entry LUT with zero writes during validation suffers `16*(15/16)^T` empty-bin misses. Truly unbiased qualification costs real time and gel energy (`56` ticks vs `36` ticks).
2. **Scoped Depth-2 Triple Search (`{0, 1, 2}`):**
   - While Dioscuri's exact `u128` partition compression pruned depth-2 candidates by `33.3%` (`48 → 32` per triple), running all `C(5,3) = 10` triples simultaneously would require `320` candidates (`6.4 KiB` dream court). `R2_DEPTH2_3WAY` tested Dioscuri-compressed depth-2 over one triple `{0,1,2}` (`32` classes), whereas `R1_DEPTH2_MODULAR` demonstrated unbounded hierarchical composition via `Slot 0 → Slot 1` virtual channeling (`ADD(2, S0)`) without exponential search.
3. **Fossil Recall Overhead on Novel Phases:**
   - If the organism enters a brand-new Phase 4 world `D` (not in its 16 B Fossil Archive), testing fossils first adds a `36`-tick probe overhead on 2 lanes before falling back to the full Dioscuri scan. Fossil inheritance pays off specifically in recurring/cyclical environments (`A → B → C → A`, saving `39.7%` gel energy and `+107 pm` Phase-4 accuracy).
4. **Parole Board Supervised Feedback Assumption:**
   - As established in `A001` Arena 3, Jester's Parole Board (`S0/S1/S2 = 989/1000 pm`) operates with **trusted causal target feedback**. Unsupervised cross-witness consensus remains strictly bounded by the `50%` coordinated-traitor impossibility wall.
5. **Honest Total Organism Footprint (`5,128 B`):**
   - Active `EXUVIA` pool is `64 B` and Fossil Archive is `16 B`, while total organism working memory including the `96`-candidate Dream Court (`1,920 B`) and live `16×16` Gel Lattice (`3,128 B`) is `5,128 B` (`5.01 KiB`).
6. **Honest Standing:**
   - All results remain `proposed` / `HOLD` / `ai_only_self_audit` / `novelty: unassessed`.
