# ADAPTIVE-DIAGNOSIS-AND-EVIDENCE-ATLAS · FIREFLY XII (`SBP-10 Stage E`)

## 1. Eight-Category Public Diagnostic Accuracy (`E1`)

- Overall public diagnostic accuracy: **`0.9781`** (`unknown` deferral `0.0219`, ZERO evaluator true-cause labels exposed).

## 2. FIREFLY XI Conflict-Cliff Causal Decomposition (`E2`, `120` Paired Conflicting Episodes)

| Ablation Arm | Deployable | Mean Step Loss | Valid Coverage | Wrong Commit |
| --- | --- | ---: | ---: | ---: |
| `1_xi_baseline_guarded_exact` | True | 0.0509 | 0.6471 | 0.0000 |
| `2_reorg_mode_switch_same_info` | True | 0.0509 | 0.6471 | 0.0000 |
| `3_expanded_16KiB_budget_same_info` | True | 0.0509 | 0.6471 | 0.0000 |
| `4_aggressive_policy_no_probe` | True | 0.6850 | 1.0000 | 0.2283 |
| `5_charged_public_probe_fixed_org` | True | 0.0673 | 0.9640 | 0.0142 |
| `6_privileged_latent_oracle_diag` | False | 0.0000 | 1.0000 | 0.0000 |

## 3. Organization x Public Evidence `2x2` Factorial (`E3`–`E6`)

- `E4` Balanced Public Twins: `E00` forced err=`0.5025` == `E10` reorg-no-info=`0.5025` (`0.50` ceiling); `90%` public probe=`0.1200`; uninformative sham=`0.5225`.
- Mean step losses (`E00..E11`): `E00=0.1141`, `E10=0.0799`, `E01=0.1208`, `E11=0.0749`, `sham_probe=0.2228`.
- Organization gain (`E00 - E10`): **`+0.0342`** (Ep CI [+0.0315, +0.0368], Fam [+0.0323, +0.0358]).
- Information gain (`E00 - E01`): **`-0.0067`** (Ep CI [-0.0151, +0.0008]).
- Joint gain (`E00 - E11`): **`+0.0392`** (superadditive interaction `+0.0117`).
- Uninformative sham probe net effect vs `E00`: `-0.1087` (hurts net utility!).
