# Functional Propagation Frontier (`SBP-07`)

1. **Interface Minimum Frontier (`Stage A`):**
   - Dynamic 2-bit FIFO requires `4` behavioral classes (`2` bits) vs `3` static classes (`2` bits); `C5` receiver-side confusability requires `chi=3` (`2` fixed bits vs `1`-bit `2`-color fail at `0.80`).
2. **Spatial Convergent Routing Frontier (`Stage B`, `T6_Diamond_L2_cut4_conv`):**
   - Strongest `DEV` simple comparator `P01_Direct_Shortest_4b`: `Deliv = 1.0000`, `Leak = 0.1396`.
   - `P03_Exact_RecvRel_Typed_3b` (`3 b/hop`, `40 B` pers): `Deliv = 1.0000`, **`Leak = 0.0000`** (`100.0%` reduction).
   - Simple Chain `T1_Chain_L1_cut4` (`IX-P5` falsifier): direct shortest matches typed selective at `0.0000` leakage.
3. **Repeated Trajectory Drift Frontier (`Stage C`, `R3_Bias T=500`):**
   - `P_Orthogonal_Chan` cuts drift by `88.9%` vs `P_Sparse_Mask_Fixed` (`0.3750` vs `3.3750`), reversing under unseen target switch `R6` (`3.1930`).
4. **Temporal Lifecycle Frontier (`Stage D`):**
   - `T2_Version_Plus_Dedup_12B` (`12 B`, `+95.3%` vs `256 B` log) and `T5_Bounded_Auth_Fence_16B` (`16 B`, `+93.8%`) both preserve `0.0000` known-stale, `0.0000` duplicate effects, `0` epoch-ceiling leaks, and `1.0000` valid coverage (`T3_Lease` drops global stale `0.0000` at coverage `0.4543`).
