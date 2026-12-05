# COMPOSITIONAL-GENERALIZATION-REPORT · FIREFLY X (`SBP-08 Stage D5`)

All models use frozen Stage B / DEV parameters with zero EVAL retraining (`120` paired episodes/split).

| Split | Arm | Norm Util | Wrong Commit | Valid Cov |
| --- | --- | ---: | ---: | --- |
| `A_familiar_DEV_combos` | `typed_frozen_composition` | +0.2500 | 0.0000 | 1.0000 |
| `A_familiar_DEV_combos` | `memorized_combo_lookup` | +0.2500 | 0.0000 | 1.0000 |
| `A_familiar_DEV_combos` | `unified_simple_frozen` | +0.2500 | 0.0000 | 1.0000 |
| `B_heldout_known_combos` | `typed_frozen_composition` | +0.2500 | 0.0000 | 1.0000 |
| `B_heldout_known_combos` | `memorized_combo_lookup` | -0.0625 | 0.0000 | 0.0000 |
| `B_heldout_known_combos` | `unified_simple_frozen` | -0.0625 | 0.0000 | 0.0000 |
| `C_unseen_primitive_OOD` | `typed_frozen_composition` | +0.0000 | 0.0000 | n/a |
| `C_unseen_primitive_OOD` | `memorized_combo_lookup` | -0.7500 | 1.0000 | n/a |
| `C_unseen_primitive_OOD` | `unified_simple_frozen` | -0.7500 | 1.0000 | n/a |

- **Held-out combination gain (`typed - memorized_lookup`):** `+0.3125` (`95% CI [+0.3125, +0.3125]`).
- **Unseen primitive OOD (`MIGRATE_ENCRYPTED`):** `typed_frozen_composition` cleanly abstains (`0.0000` wrong commits), whereas schema-blind `unified_simple_frozen` commits blindly (`1.0000` wrong commits, `-0.7500` utility).
