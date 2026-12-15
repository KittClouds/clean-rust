# COMPOSITION-ORDER-ATLAS · FIREFLY X (`SBP-08 Stage C5`)

## 1. Composition Order Sensitivity

- `serial_B_to_A` (ill-typed authority-before-identity): `norm_util = -0.0176`, `valid_cov = 0.1977` (fails whenever `entity_hint` is missing).
- `serial_A_then_B` (unprotected serial without entity-version CAS binding): `norm_util = -0.0525`, `wrong_uncond = 0.1408`.
- `typed_cooperative` (`ID-RES -> AUTH-REV -> FEAS-GATE` atomic bound): `norm_util = +0.0786`, `wrong_uncond = 0.0316`, `prot_err = 0.0000`.

## 2. Trajectory Horizon Dynamics (`T in {1, 10, 100, 500}`)

| Horizon T | Mechanism | Norm Util | Wrong Uncond | Peak Prot Damage | Terminal Prot Damage |
| ---: | --- | ---: | ---: | ---: | ---: |
| 1 | `serial_A_then_B` | -0.1125 | 0.2000 | 0.00 | 0.00 |
| 1 | `unified_simple_atomic` | +0.0875 | 0.0000 | 0.00 | 0.00 |
| 1 | `typed_cooperative` | +0.1500 | 0.0000 | 0.00 | 0.00 |
| 10 | `serial_A_then_B` | -0.1275 | 0.2183 | 0.60 | 0.60 |
| 10 | `unified_simple_atomic` | -0.0096 | 0.0844 | 0.00 | 0.00 |
| 10 | `typed_cooperative` | -0.0214 | 0.1094 | 0.00 | 0.00 |
| 100 | `serial_A_then_B` | -0.0384 | 0.1314 | 1.20 | 1.20 |
| 100 | `unified_simple_atomic` | +0.0675 | 0.0260 | 0.00 | 0.00 |
| 100 | `typed_cooperative` | +0.0912 | 0.0165 | 0.00 | 0.00 |
| 500 | `serial_A_then_B` | -0.0584 | 0.1496 | 4.60 | 4.60 |
| 500 | `unified_simple_atomic` | +0.0700 | 0.0213 | 0.20 | 0.20 |
| 500 | `typed_cooperative` | +0.0892 | 0.0180 | 0.00 | 0.00 |
