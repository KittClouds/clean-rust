# FROZEN EXPERIMENTAL DESIGN (`FIREFLY XV-R · SBP-13R`)

- **Status:** `UNEXPOSED_PRE_EVAL` (All `6` scripts hashed prior to EVAL exposure)
- **Primary Bounds:** Radial `2*sqrt(8)=5.656854`, Stability `MSE & L2 <= 1e4`, `persist<=16,384 B`, `peak<=32,768 B`

## DEV-Selected Configurations (Min Mean Age 0+100 Terminal MSE, tiebreak smaller lr)

| Cell | Blocked | Selected lr | DEV Age 0+100 MSE | DEV Age 500 MSE (ref) |
|---|:---:|---:|---:|---:|
| relu_sgd | False | 0.03 | 0.641893 | 0.635897 |
| relu_adam | False | 0.003 | 1.039037 | 0.782522 |
| tanh_sgd | False | 0.03 | 0.429685 | 0.437478 |
| tanh_adam | False | 0.003 | 0.830878 | 0.627261 |

## Frozen Source SHA-256 Registry

| Script | SHA-256 |
|---|---|
| `build_sbp13r_deliverables.py` | `dfe39225e7301e8de483b4d283c817511dd43db76e02aef9e7f48343b681c957` |
| `r_neural_learner.py` | `e4d9340d4c2411a3aa93a01fc18bb242cbe9518f9a97a15011f61c7e41c9a736` |
| `sbp13r_common.py` | `2c9124e7d4d0db640c3a9b13d2a2d0053945eeefc6ffcb5b8c765398850e1877` |
| `stage_r0_reconcile.py` | `7e011b93823195e5463abaa47b2f03f8f817882f2f3cba477d3bededcfb9947c` |
| `stage_r1_r2_verify_and_freeze.py` | `51eed0b1a5e93f4298f4eb0be4cc90140750df94bcdd8fd14adbea7a7f5ce465` |
| `stage_r3_r4_r5_eval.py` | `25c42589037c5ea4a01e62fd28fc18ca1962715efaa9f557b33371de03626972` |
