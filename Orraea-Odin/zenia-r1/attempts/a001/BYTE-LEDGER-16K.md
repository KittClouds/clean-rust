# ZENIA-R1 Exact 16,384 B Anatomy (`#align(64)`, 256 Cache Lines, 0 Dead Bytes)

| Page | Exact Bytes | Sub-Regions |
| --- | ---: | --- |
| `Zenia_Page0_4096` | `4,096 B` | `mother_anchor_64` (64) + `mother_sha_pre` (32) + `mother_sha_post` (32) + `axon_3vc_rings` (1,536) + `axon_lineage` (256) + `syzygy_unitary_ctx` (512) + `clifford_orbit` (512) + `syzygy_rollback` (448) + `golden_ledger` (128) + `cross_page_ctl` (576) |
| `Zenia_Page1_4096` | `4,096 B` | `zeno_gaze_ctrl` (512) + `qm_triage_ctx` (512) + `stabilizer_tab` (256) + `qutrit_weyl3` (256) + `metasurface_ap` (512) + `jester_v2_aculeus` (512) + `jester_echo_v2` (512) + `noesis_fiber_obs` (512) + `metanoia_qseeds` (256) + `obstruction_beta1` (256) |
| `Zenia_Page2_4096` | `4,096 B` | `spectre_zsqrt2` (1,536) + `spectre_dephase` (256) + `phase_kickback_ws` (768) + `gf257_inv_lut` (512) + `bm_syndrome_state` (512) + `residual_watchdog` (512) |
| `Zenia_Page3_4096` | `4,096 B` | `quantum_opt_spine` (512) + `spec_state_backup` (1,024) + `hepar_coherence` (1,024) + `capsule_bank` (512) + `cold_h_stage` (512) + `dev_credit_ledger` (512) |
| **`Zenia_R1_Core_16384`** | **`16,384 B`** | Compile-time `#assert` exact (`align_of == 64`, 0 dead bytes) |
