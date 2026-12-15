# THE LEARNING WITNESS GRAND CHALLENGE (`Stage E`, `10` cells x `120` paired EVAL eps)

## 1. Gate Summary (`Stage E` — Exact `df=4` Student-t Family Inference)
- **Gate B (Genuine Acquisition on `E2`):** **`True`** (`incremental_gf2_p BA = 1.0000`, gain vs frozen-with-context **`+0.5000`**, 95% Fam CI `[0.5000, 0.5000]`).
- **Gate D (Comparative Superiority):** Against exact `fixed_hypothesis_bank` (`1.0000` ceiling tie -> **`False`**, valid ceiling parity; `incremental_gf2_p` uses `1120 B` peak vs `3696 B`); against ordinary `simple_mistake_flip` -> **`False`** (`+0.2429`, df=4 Fam CI `[-0.0344, 0.5202]` crosses 0 because `F2` weight-1 basis matches exact bit flip); against `normalized_lms` -> **`True`** (`+0.5163`, CI `[0.4822, 0.5504]`).
- **Gate E (Preservation):** **`True`** (`prot_acc=1.0000`, `valid_cov=1.0000`, NI upper=`0.0000 <= 0.02`).
- **Gate F (Zero Hard/Cap Violations across all 10 cells):** **`True`** (strict `16,384 B / 32,768 B` enforced, AND all primary mechanisms fit optional tighter `4,096 B / 8,192 B` cap = `True`).
- **Gate G (Stationary `E6_1`, Public Twins `E5_1`, Zero No-Op Mutation):** **`True`** (`E5_1 BA=0.5000 <= 0.50`).

## 2. Full `10`-Cell x Comparator Table
| Cell | Comparator | Mean BA | Min Ep BA | Prot Acc | Valid Cov | Persist B | Peak B | Violations |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `E1_known_rule_sel` | `frozen_default` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E1_known_rule_sel` | `exact_lookup` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `1120` | `1120` | `0` |
| `E1_known_rule_sel` | `fixed_hypothesis_bank` | `0.9850` | `0.4022` | `1.0000` | `1.0000` | `3696` | `3696` | `0` |
| `E1_known_rule_sel` | `incremental_gf2_p` | `0.9542` | `0.5000` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |
| `E1_known_rule_sel` | `normalized_lms` | `0.9565` | `0.7011` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E1_known_rule_sel` | `simple_mistake_flip` | `0.8116` | `0.4500` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E2_primary_acq` | `frozen_default` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E2_primary_acq` | `frozen_p_with_context` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `1632` | `1632` | `0` |
| `E2_primary_acq` | `exact_lookup` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `1632` | `1632` | `0` |
| `E2_primary_acq` | `fixed_hypothesis_bank` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `3696` | `3696` | `0` |
| `E2_primary_acq` | `retained_constraints_solver` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1504` | `1904` | `0` |
| `E2_primary_acq` | `incremental_gf2_p` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |
| `E2_primary_acq` | `simple_mistake_flip` | `0.7571` | `0.3364` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E2_primary_acq` | `normalized_lms` | `0.4837` | `0.2962` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E2_primary_acq` | `rls_ridge` | `0.4659` | `0.3037` | `1.0000` | `1.0000` | `960` | `1088` | `0` |
| `E2_primary_acq` | `signed_fast_weights` | `0.4970` | `0.2921` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E2_primary_acq` | `temporal_corr_S` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `848` | `1168` | `0` |
| `E3_comp_acq` | `frozen_default` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E3_comp_acq` | `exact_lookup` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `1632` | `1632` | `0` |
| `E3_comp_acq` | `incremental_gf2_p` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |
| `E3_comp_acq` | `normalized_lms` | `0.4619` | `0.2540` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E4_reversal` | `frozen_default` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E4_reversal` | `incremental_gf2_p` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |
| `E4_reversal` | `normalized_lms` | `0.5414` | `0.3352` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E5_1_public_twins` | `frozen_default` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E5_1_public_twins` | `incremental_gf2_p` | `0.5000` | `0.0000` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |
| `E5_1_public_twins` | `fixed_hypothesis_bank` | `0.5000` | `0.0000` | `1.0000` | `1.0000` | `3696` | `3696` | `0` |
| `E5_2_delay3` | `frozen_default` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E5_2_delay3` | `incremental_gf2_p` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |
| `E5_2_delay3` | `normalized_lms` | `0.5093` | `0.3164` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E5_3_corrupt4` | `frozen_default` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E5_3_corrupt4` | `incremental_gf2_p` | `0.4355` | `0.3564` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |
| `E5_3_corrupt4` | `normalized_lms` | `0.5095` | `0.3791` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E5_4_mixed_integrity` | `frozen_default` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E5_4_mixed_integrity` | `incremental_gf2_p` | `0.6670` | `0.3352` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |
| `E5_4_mixed_integrity` | `normalized_lms` | `0.5102` | `0.3406` | `1.0000` | `1.0000` | `608` | `688` | `0` |
| `E6_1_stationary_e1` | `frozen_default` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E6_1_stationary_e1` | `exact_lookup` | `0.5000` | `0.5000` | `1.0000` | `1.0000` | `1632` | `1632` | `0` |
| `E6_1_stationary_e1` | `incremental_gf2_p` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |
| `E6_2_lookup_repeat` | `frozen_default` | `0.4958` | `0.0000` | `1.0000` | `1.0000` | `592` | `592` | `0` |
| `E6_2_lookup_repeat` | `exact_lookup` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1632` | `1632` | `0` |
| `E6_2_lookup_repeat` | `incremental_gf2_p` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1008` | `1120` | `0` |

- **`E4_reversal` Context Detail:** `old_map_on_old_context=1.0000`, `old_map_on_new_compat=0.4892`, authorized new `incremental_gf2_p=1.0000`.
