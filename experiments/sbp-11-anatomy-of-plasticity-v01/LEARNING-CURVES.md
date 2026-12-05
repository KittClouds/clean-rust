# LEARNING CURVES (`Support = 1, 2, 4, 8, 16`, `Stage E`)

| Cell | Comparator | K=1 | K=2 | K=4 | K=8 | K=16 |
|---|---|---:|---:|---:|---:|---:|
| `E1_known_rule_sel` | `frozen_default` | `0.5` | `0.5` | `0.5` | `0.5` | `-` |
| `E1_known_rule_sel` | `exact_lookup` | `0.5` | `0.5` | `0.5` | `0.5` | `-` |
| `E1_known_rule_sel` | `fixed_hypothesis_bank` | `0.6398` | `0.72976` | `0.88555` | `0.98505` | `-` |
| `E1_known_rule_sel` | `incremental_gf2_p` | `0.55859` | `0.66429` | `0.82414` | `0.95417` | `-` |
| `E1_known_rule_sel` | `normalized_lms` | `0.63899` | `0.70434` | `0.82721` | `0.95649` | `-` |
| `E1_known_rule_sel` | `simple_mistake_flip` | `0.55859` | `0.60798` | `0.71785` | `0.81156` | `-` |
| `E2_primary_acq` | `frozen_default` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E2_primary_acq` | `frozen_p_with_context` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E2_primary_acq` | `exact_lookup` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E2_primary_acq` | `fixed_hypothesis_bank` | `0.4895` | `0.49633` | `0.58586` | `1.0` | `1.0` |
| `E2_primary_acq` | `retained_constraints_solver` | `0.49321` | `0.49438` | `0.58769` | `1.0` | `1.0` |
| `E2_primary_acq` | `incremental_gf2_p` | `0.49321` | `0.49438` | `0.58769` | `1.0` | `1.0` |
| `E2_primary_acq` | `simple_mistake_flip` | `0.49321` | `0.49438` | `0.54167` | `0.72131` | `0.75706` |
| `E2_primary_acq` | `normalized_lms` | `0.50585` | `0.49816` | `0.50499` | `0.48601` | `0.48368` |
| `E2_primary_acq` | `rls_ridge` | `0.50904` | `0.50265` | `0.50652` | `0.48793` | `0.46587` |
| `E2_primary_acq` | `signed_fast_weights` | `0.50585` | `0.50256` | `0.50387` | `0.49571` | `0.49698` |
| `E2_primary_acq` | `temporal_corr_S` | `0.49416` | `0.4877` | `0.4959` | `0.50046` | `0.5` |
| `E3_comp_acq` | `frozen_default` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E3_comp_acq` | `exact_lookup` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E3_comp_acq` | `incremental_gf2_p` | `0.49305` | `0.46506` | `0.49652` | `1.0` | `1.0` |
| `E3_comp_acq` | `normalized_lms` | `0.48709` | `0.48712` | `0.4659` | `0.46257` | `0.46193` |
| `E4_reversal` | `frozen_default` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E4_reversal` | `incremental_gf2_p` | `0.50112` | `0.50791` | `0.60198` | `1.0` | `1.0` |
| `E4_reversal` | `normalized_lms` | `0.50991` | `0.50813` | `0.5328` | `0.53647` | `0.54141` |
| `E5_1_public_twins` | `frozen_default` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E5_1_public_twins` | `incremental_gf2_p` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E5_1_public_twins` | `fixed_hypothesis_bank` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E5_3_corrupt4` | `frozen_default` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E5_3_corrupt4` | `incremental_gf2_p` | `0.49775` | `0.50422` | `0.47147` | `0.43545` | `0.43545` |
| `E5_3_corrupt4` | `normalized_lms` | `0.49899` | `0.49692` | `0.50187` | `0.49937` | `0.5095` |
| `E5_4_mixed_integrity` | `frozen_default` | `0.5` | `0.5` | `0.5` | `0.5` | `0.5` |
| `E5_4_mixed_integrity` | `incremental_gf2_p` | `0.5` | `0.50635` | `0.53902` | `0.55353` | `0.667` |
| `E5_4_mixed_integrity` | `normalized_lms` | `0.5` | `0.51145` | `0.5068` | `0.50849` | `0.51016` |
