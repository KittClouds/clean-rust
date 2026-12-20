# Comparator Ledger (`SBP-07` — Including `Stage 0B` Repairs)

- **VIII Repair (`0B`):** Direct arithmetic parity (`1 B`) verified cleanly alongside LUT (`3 B`), and `H0` history replay equipped with quotient decoder achieves `1.0000` matching explicit `H1`.
- **Stage B Selected `DEV` Strong Simple Baseline:** `P01_Direct_Shortest_4b` (`32 B` pers, `48 B` peak, `4 b/hop`). Over-cap `P00_Full_Broadcast_6b_Diag` kept explicitly as over-budget diagnostic (`6 b > cut=4`).
- **Stage C Baselines:** `P_Sparse_Mask_Fixed` vs `P_Scalar_Gate_Strong` vs `P_Direct_Unfiltered` vs `P_Orthogonal_Chan` vs disqualified `P_Excessive_Suppress_Zero` vs `P_NoOp_Ctrl`.
- **Stage D Baselines:** `T0_Payload_Only_0B`, `T1_Versioned_NoDedup_4B`, `T2_Version_Plus_Dedup_12B`, `T3_Conservative_Lease_16B`, `T4_Exact_Delivered_Log_256B`, `T5_Bounded_Auth_Fence_16B`.
