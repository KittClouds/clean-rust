# COUNTEREXAMPLE-LEDGER · FIREFLY XI (`SBP-09`)

| ID | Counterexample | Verified Observation |
| --- | --- | --- |
| `CE-01` | Stage 0A Schema-Aware Unified Tie Refutes Modular-Only Reuse Win | Equal-registry `schema_aware_unified_dispatch` ties `typed_frozen_composition` (`0.0e+00` diff) on D5 held-out & unseen `MIGRATE_ENCRYPTED`. |
| `CE-02` | Stage 0B Similarity Merge Collision | Cosine `0.877` >= `0.72` collides slot `1 -> 0` even when exact public slot IDs are supplied (`direct_sparse_indexed` preserves exact IDs). |
| `CE-03` | Stage 0C Binary Flattening Rank vs err=1.5 | Binary `Delta_ABC(2)` flattenings all have rank `2` => `log2(rank) = 1.0` (NOT `1.5`), and `(2,1) (+) (1,2)` breaks geometric-mean additivity (`2.8284 != 3.0`). |
| `CE-04` | Stage A2 Fixed-Layout Illusion vs Compact Unified | Factorizing 1 common + 4 private bits saves `32` data bits over duplicated per-role layout (`64 -> 32 b`), yet `compact_unified_bitpacked` already achieves `28 b`. |
| `CE-05` | Stage A4 Unguarded Private Override Corrupts Shared Reader | `A4_broken_overwrite` produces `2` silent `R0` corruptions when `R1` overrides common `g`; `A4_divergence_COW` protects `R0` completely at `3x` overlay state expansion (`2 -> 6` classes). |
| `CE-06` | Stage B4 Read/Write Asymmetry at m/d = 2.0 | `overcomplete_m64_d32` reads `1.0000` at sparsity `0.1` via `sparse_exact_indexed`, yet independent linear write fails (`Residual = 0.5945`, `Prot Leak = 0.4780`, `Feasible = False`). |
| `CE-07` | Stage B4 Exact Feasibility vs Practical Conditioning Blowup | `low_energy_m8_d32_rare` is `exact_feasible=True` (`Residual=0.0`), yet needs `||dz|| = 20.0` (`Practical Feasible = False`); `duplicate_contradictory` has `Residual = 1.4142` (impossible). |
| `CE-08` | Stage B5 Low-Rank Truncation Destroys Rare Decisive Role & Rotated Queries | Top-7 task-aware SVD drops rare 8th decisive axis retention `1.0000 -> 0.0000` and orthogonal rotated novel query fidelity `1.0000 -> 0.0000`. |
| `CE-09` | Stage C3 Dense Superposition Cross-Talk Onto Protected Anchor | Writing along `R0` in `R5_dense_superposition` leaks onto protected roles (`max_unintended_leak = 0.4500`), unlike exact factorized/FSP (`0.0000`). |
| `CE-10` | Stage C4 Terminal vs Peak Intermediate Damage Divergence | `R5_superpos` at `T=100` (`8 KiB`) shows terminal protected damage `0.80` while peak/cumulative exposure hits `80.00` (`417.20` at `T=500`). |
| `CE-11` | Stage D1 Unscoped Shared Writes & Rollback Resurrection | `unrestricted_shared_write` commits `4` known-stale, `1` unauthorized, `1` rollback resurrection; `scoped_write_permissions` still commits `4` known-stale & `1` rollback resurrection without version monotonicity. |
| `CE-12` | Stage D4 Delivered Correctness != Global Freshness | All `4` valid local authority models (`versioned_atomic_direct`, `COW`, `dup_write_through`, `replay`) hold `known_stale=0` yet suffer `1` `global_stale` commit on unseen off-lane revocation. |
| `CE-13` | Stage E1 Shared Copy Tail Variance Explosion | At `K=8, p=0.30`, shared vs independent copies tie on mean `E[N] = 2.40`, yet shared variance is `12.996` vs independent `1.692` (`P(all)=0.2833` vs `0.0000`). |
| `CE-14` | Stage E4 Stale Replica Resurrection Hazard | `dup_stale_replica_bug` and `duplicated_no_checksum` suffer `11` and `10` stale authority resurrections (`2.3-2.5%` silent corruption) vs `0` for monotone checksum/reference restoration. |
| `CE-15` | Stage F Conflicting Unscoped Record Collapse | `S2_shared_record_unscoped` plunges to `-0.3032` utility, `682` known-stale commits, and `0.1283` protected error on conflicting workloads despite smallest `512 B` nominal footprint. |
