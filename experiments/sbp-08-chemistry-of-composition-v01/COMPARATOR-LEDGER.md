# COMPARATOR-LEDGER · FIREFLY X (`SBP-08`)

| Seam / Stage | Reference Arm | Strong Comparator | Norm Diff / Delta | Result & Interpretation |
| --- | --- | --- | ---: | --- |
| Stage 0A (`2x2`) | `typed_sufficient` (`+0.2500`, `44.9B`) | `direct_sufficient` (`+0.0917`, `30.0B`) | `+0.1583` | Route binding fixes noisy address corruption after sufficient filtering removes nuisance burst |
| Stage 0B (`lifecycle`) | `T2 12B` / `T5 16B` (`cov=1.0, known_stale=0`) | `exact_replay` (`cov=1.0, known_stale=0`) | `0.0000` | Bounded version+dedup/fence matches exact replay on delivered lane; both suffer `1` unseen global stale |
| Stage 0C (`V control`) | `C8_indep_IVF_feasibility` | `C5_unified_calibrated` | `0.0000` | Exact parity (`0.2167` sym / `0.1833` asym in V, `0.00000000` in SBP-08 parity fixture) |
| Stage A6 (`XOR`) | `simple_XOR_combiner` (`1.00`) | `unified_exact` (`1.00`) | `0.0000` | Factorial interaction `+0.50` accuracy, `0.00` architectural win |
| Stage C (`vs DEV simple`) | `typed_cooperative` (`+0.0786`) | `unified_simple_atomic` (`tau=1.25`, `+0.0549`) | `+0.0236` | Statistically positive (`CI [+0.0189, +0.0281]`) yet **fails `>= 0.05` `X-C6` gate** |
| Stage C (`vs matched full`) | `typed_cooperative` (`+0.0786`) | `unified_full_atomic` (`+0.0786`) | `+0.0000` | Monolithic rule with equal `36B` per-entity version ledger reaches exact utility parity |
| Stage C (`V ceiling`) | `typed_cooperative` | `unified_simple_atomic` | `+0.0000` | Exact ceiling parity when public keys & norms suffice |
| Stage D5 (`held-out`) | `typed_frozen_composition` (`+0.2500`) | `memorized_combo_lookup` (`-0.0625`) | `+0.3125` | Zero-shot composition generalizes cleanly to unseen known-primitive combinations |
