# Iter2 Causal Component Ablations (`Section 13`, 120 Fresh DEV Episodes)

| Ablation Arm | Wrong Slot Rate | Imm `E_target` | Collinear Key1 Leak | Post-Evict Key0 Err | No-Op Key2 Drift |
|---|---:|---:|---:|---:|---:|
| Iter2_full_2slot | 0.0000 | 0.0000 | 0.0000 | 1.6752 | 0.0000 |
| Abl_A_no_deadband | 0.0000 | 0.0000 | 0.0000 | 1.6752 | 0.0570 |
| Abl_B_no_residual_cache | 0.0000 | 0.6955 | 0.5726 | 0.6966 | 0.0507 |
| Abl_C_wrong_address_routing_stress | 0.0083 | 0.0110 | 0.0108 | 1.6752 | 0.0000 |
| Abl_D_evict_without_flush_resurrection | 0.0000 | 0.0000 | 0.0000 | 1.6752 | 0.0000 |
| Iter2_repaired_flush_and_uncert_gate | 0.0000 | 0.0000 | 0.0000 | 0.5602 | 0.0536 |
