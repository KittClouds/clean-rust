# Negative Data Ledger (`SBP-07`)

1. No routing strategy overcomes hard bandwidth bottlenecks (`T7_Barbell_cut1`, `min(1, 2^b/N)`).
2. Typed selective routing yields `0` advantage over direct shortest routing on simple interference-free chains (`T1_Chain_L1_cut4`, `IX-P5` boundary).
3. Static orthogonal shielding (`P_Orthogonal_Chan`) fails when protected direction switches (`R6_target_switch`: `3.1930` vs aligned `0.3750`).
4. Delivered-event protocols cannot guarantee `0.0` global freshness without extra lease-ACK round trips that cut valid commit coverage (`0.4543` vs `1.0000`).
