# CONTINUITY CAPSULE ATLAS (`Cells E1–E8 Cross-Arm Comparison`)

Separates E2 (where packed exact fp32 sufficiency already satisfies 4 KiB), E3 (8 sequential retain-only contexts where ContinuityCapsule compacts cold retain-only contexts while ordinary packed ridge overflows 4 KiB), E5 (selective receipts enabling 4/32 retraction within 4 KiB while uniform stats+receipts overflows), and E7 (2 KiB / 4 KiB inevitable capacity ceiling).

| Cell | Arm | Pass Rate | Coverage | Key Byte/Error Metric |
|---|---|---:|---:|---:|
| E1_stable_noop | continuity_capsule | 1.0000 | 1.0000 | 0 |
| E1_stable_noop | ctx_packed_ridge_fp32 | 1.0000 | 1.0000 | 0 |
| E1_stable_noop | ctx_map_nlms_bank | 0.4000 | 1.0000 | 0 |
| E1_stable_noop | replay_bank | 0.9417 | 1.0000 | 0 |
| E1_stable_noop | stats_plus_receipts | 0.0000 | 0.0000 | 0 |
| E3_expand_8ctx | continuity_capsule | 1.0000 | 1.0000 | 3700.0 |
| E3_expand_8ctx | ctx_packed_ridge_fp32 | 0.0000 | 0.6250 | 3700.0 |
| E3_expand_8ctx | ctx_map_nlms_bank | 0.0000 | 1.0000 | 928.0 |
| E3_expand_8ctx | replay_bank | 0.0000 | 0.6250 | 3680.0 |
| E3_expand_8ctx | stats_plus_receipts | 0.0000 | 0.1250 | 4008.0 |
| E4_gen_switch | continuity_capsule | 1.0000 | 1.0000 | 0 |
| E4_gen_switch | ctx_packed_ridge_fp32 | 1.0000 | 1.0000 | 0 |
| E4_gen_switch | ctx_map_nlms_bank | 0.3083 | 1.0000 | 0 |
| E4_gen_switch | replay_bank | 0.8917 | 1.0000 | 0 |
| E4_gen_switch | stats_plus_receipts | 1.0000 | 1.0000 | 0 |
| E5_retract_4of32 | continuity_capsule | 0.9833 | 1.0000 | 4008.0 |
| E5_retract_4of32 | ctx_packed_ridge_fp32 | 0.0000 | 0.0000 | 1576.0 |
| E5_retract_4of32 | ctx_map_nlms_bank | 0.0000 | 0.0000 | 352.0 |
| E5_retract_4of32 | replay_bank | 0.0000 | 0.0000 | 1568.0 |
| E5_retract_4of32 | stats_plus_receipts | 0.0000 | 1.0000 | 4008.0 |
| E6_hidden_twin | continuity_capsule | 1.0000 | 0.0000 | 0 |
| E6_hidden_twin | ctx_packed_ridge_fp32 | 1.0000 | 0.0000 | 0 |
| E6_hidden_twin | ctx_map_nlms_bank | 1.0000 | 0.0000 | 0 |
| E6_hidden_twin | replay_bank | 1.0000 | 0.0000 | 0 |
| E6_hidden_twin | stats_plus_receipts | 1.0000 | 0.0000 | 0 |
| E7_stress_2K_4K | continuity_capsule | 0.0000 | 0.4000 | 1576 |
| E7_stress_2K_4K | ctx_packed_ridge_fp32 | 0.0000 | 0.4000 | 1576 |
| E7_stress_2K_4K | ctx_map_nlms_bank | 0.0250 | 1.0000 | 640 |
| E7_stress_2K_4K | replay_bank | 0.0000 | 0.4000 | 1568 |
| E7_stress_2K_4K | stats_plus_receipts | 0.0000 | 0.0000 | 1576 |
| E8_distract_plus_F | continuity_capsule | 1.0000 | 0.0000 | 396.0 |
| E8_distract_plus_F | ctx_packed_ridge_fp32 | 1.0000 | 0.0000 | 396.0 |
| E8_distract_plus_F | ctx_map_nlms_bank | 0.0250 | 1.0000 | 3456.0 |
| E8_distract_plus_F | replay_bank | 0.7000 | 0.0000 | 416.0 |
| E8_distract_plus_F | stats_plus_receipts | 0.0000 | 0.0000 | 88.0 |
