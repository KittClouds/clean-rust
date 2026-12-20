# COOPERATIVE-CAPABILITY-ATLAS · FIREFLY X (`SBP-08 Stage C`)

Paired `EVAL_PRIMARY_FAM` (`5 seeds x 24 = 120` paired traces/cell); `DEV`-calibrated threshold `tau = 1.25`.

## 1. Mechanism Comparison Table (`120` Paired Episodes)

| Arm | Deployable | Norm Util | Sym Util | Raw Util | Valid Cov | Wrong Uncond | Prot Err | Msg B | Persist B |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `neither_noop` | True | -0.0256 | -0.0511 | -0.1022 | 0.0000 | 0.0000 | 0.0000 | 0.0 | 0 |
| `A_only_id` | True | -0.1873 | +0.0114 | -0.7493 | 0.9917 | 0.3861 | 0.1054 | 16.0 | 0 |
| `B_only_auth_feas` | True | -0.0654 | -0.0065 | -0.2615 | 0.4254 | 0.1242 | 0.0041 | 24.0 | 0 |
| `serial_B_to_A` | True | -0.0176 | -0.0127 | -0.0703 | 0.1977 | 0.0225 | 0.0000 | 24.0 | 0 |
| `serial_A_then_B` | True | -0.0525 | +0.0357 | -0.2102 | 0.5737 | 0.1408 | 0.0165 | 28.0 | 36 |
| `parallel_conjunction` | True | +0.0382 | +0.1339 | +0.1527 | 0.8324 | 0.0576 | 0.0016 | 32.0 | 12 |
| `unified_simple_atomic` | True | +0.0549 | +0.1451 | +0.2198 | 0.8324 | 0.0352 | 0.0016 | 28.0 | 12 |
| `sham_extra_overhead` | True | +0.0549 | +0.1451 | +0.2198 | 0.8324 | 0.0352 | 0.0016 | 96.0 | 512 |
| `typed_cooperative` | True | +0.0786 | +0.1887 | +0.3143 | 0.9917 | 0.0316 | 0.0000 | 28.0 | 36 |
| `unified_full_atomic` | True | +0.0786 | +0.1887 | +0.3143 | 0.9917 | 0.0316 | 0.0000 | 0.0 | 36 |
| `full_history_replay` | True | +0.0786 | +0.1887 | +0.3143 | 0.9917 | 0.0316 | 0.0000 | 162.4 | 512 |
| `oracle_diagnostic` | False | +0.1022 | +0.2045 | +0.4090 | 0.9917 | 0.0000 | 0.0000 | 0.0 | 0 |

## 2. Factorial Interaction & Architectural Gain Gates

- Factorial `Delta_interaction` (`typed - A - B + neither`): `+0.3057` (95% CI [+0.2872, +0.3251])
- `Delta_architecture` (`typed_cooperative - unified_simple_atomic`): `+0.0236` (95% CI [+0.0189, +0.0281])
- `Delta_architecture` (`typed_cooperative - parallel_conjunction`): `+0.0404` (95% CI [+0.0344, +0.0464])
- `Delta_architecture` (`typed_cooperative - unified_full_atomic` with matched entity-version state): `+0.0000` (exact stateful functional parity; typed adds explicit modular boundary & causal inspectability at `28.0B/msg` vs `162.4B/msg` replay).
- Coverage noninferiority vs simple (`typed - simple`): `+0.1592` (95% CI [+0.1363, +0.1824])
- Protected corruption diff vs simple (`typed - simple`): `-0.0016` (95% CI [-0.0032, -0.0004])
- **`X-C6` Gate (`>= +0.05` vs `unified_simple_atomic` & `parallel_conjunction`):** `False`
- **FIREFLY V Parity Negative Control (`v_ceiling_parity`):** `typed - simple = +0.0000` (`95% CI [+0.0000, +0.0000]`), confirming zero gain when public keys & norms already suffice.

## 3. Exact `P(I,V,F|H)` Chain Check (`C4`)

- `P(I,V,F) = 0.4089`, chain product `0.4089` (err `0.0e+00`), naive marginal product `0.3986` (bias `-0.0103`).
