# PROMETHEUS-a001 · Emergence & Component Attribution Report

1. **What DID emerge / hold up across `143.28M` trials:**
   - **Event-driven communication efficiency:** `AXON` event-triggered transmission suppressed **`52.2%`** of ticks (`17.53B` messages vs `36.68B` ticks) with **zero** loss in aggregate correctness (`169/256` matched `DIRECT_CALL` and `NO_AXON`).
   - **Structured reception vs unguided mutation:** `P01`–`P05` averaged **`166/256`**, decisively outperforming uncurated `P06_NEMESIS_SEARCH` random mutations (**`137/256`**).
2. **What did NOT show aggregate functional emergence (honest null result):**
   - All 5 topologies tied at `161/256` and all 5 ablations tied at `169/256` (integer-truncated mean).
   - **Root causes identified in self-review:** (a) synchronous push/pop in the same tick injected zero delivery delay or packet loss, (b) `noise_a == noise_b` on `6/8` habitats left little asymmetry for Belnap merging to exploit, and (c) `CONTESTED → 0` trades raw accuracy for abstention safety.
3. **Implication for Layer II (not yet authorized):**
   Future Layer I-R2 / Layer II runs must inject **asymmetric observer outages, delayed/reordered `AXON` delivery, and multi-habitat cross-validated scoring** to resolve functional emergence beyond aggregate ties.
