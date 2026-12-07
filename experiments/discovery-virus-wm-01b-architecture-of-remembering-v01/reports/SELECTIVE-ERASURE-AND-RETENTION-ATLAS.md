# Selective Erasure and Retention Atlas (`AM4`, `AM5`, `AM-D`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Stage:** `B4-Math` (Controlled Synthetic Retention & Erasure Verification)
- **WB-G9 Natural-Language Gate Status:** `NOT_EXECUTED_IN_B4_MATH`.

## 1. `AM-D`: Long-Gap Retention (`d_key = 64, d_val = 8`, `G in {1, 8, 32, 128, 512}`)

| Gap Regime | Gap `G` | Comparator | Target Error (L2) | Target Cosine | Matrix Frobenius Norm |
| --- | ---: | --- | ---: | ---: | ---: |
| `IDLE_NO_WRITES` | `1` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `1` | `AM1_DECAY_0_02` | `2.000000e-2` | `1.000000` | `0.980000` |
| `IDLE_NO_WRITES` | `1` | `AM2_DELTA_1_0` | `1.494683e-16` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `1` | `AM4_ERASE_WRITE` | `1.494683e-16` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `8` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `8` | `AM1_DECAY_0_02` | `1.492370e-1` | `1.000000` | `0.850763` |
| `IDLE_NO_WRITES` | `8` | `AM2_DELTA_1_0` | `1.494683e-16` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `8` | `AM4_ERASE_WRITE` | `1.494683e-16` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `32` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `32` | `AM1_DECAY_0_02` | `4.761169e-1` | `1.000000` | `0.523883` |
| `IDLE_NO_WRITES` | `32` | `AM2_DELTA_1_0` | `1.494683e-16` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `32` | `AM4_ERASE_WRITE` | `1.494683e-16` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `128` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `128` | `AM1_DECAY_0_02` | `9.246753e-1` | `1.000000` | `0.075325` |
| `IDLE_NO_WRITES` | `128` | `AM2_DELTA_1_0` | `1.494683e-16` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `128` | `AM4_ERASE_WRITE` | `1.494683e-16` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `512` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `512` | `AM1_DECAY_0_02` | `9.999678e-1` | `1.000000` | `0.000032` |
| `IDLE_NO_WRITES` | `512` | `AM2_DELTA_1_0` | `1.494683e-16` | `1.000000` | `1.000000` |
| `IDLE_NO_WRITES` | `512` | `AM4_ERASE_WRITE` | `1.494683e-16` | `1.000000` | `1.000000` |
| `ORTHOGONAL_WRITES` | `1` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `ORTHOGONAL_WRITES` | `1` | `AM1_DECAY_0_02` | `2.000000e-2` | `1.000000` | `1.400143` |
| `ORTHOGONAL_WRITES` | `1` | `AM2_DELTA_1_0` | `1.942890e-16` | `1.000000` | `1.414214` |
| `ORTHOGONAL_WRITES` | `1` | `AM4_ERASE_WRITE` | `1.942890e-16` | `1.000000` | `1.414214` |
| `ORTHOGONAL_WRITES` | `8` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `ORTHOGONAL_WRITES` | `8` | `AM1_DECAY_0_02` | `1.492370e-1` | `1.000000` | `2.774636` |
| `ORTHOGONAL_WRITES` | `8` | `AM2_DELTA_1_0` | `2.025396e-16` | `1.000000` | `3.000000` |
| `ORTHOGONAL_WRITES` | `8` | `AM4_ERASE_WRITE` | `2.857611e-16` | `1.000000` | `3.000000` |
| `ORTHOGONAL_WRITES` | `32` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `ORTHOGONAL_WRITES` | `32` | `AM1_DECAY_0_02` | `4.761169e-1` | `1.000000` | `4.312347` |
| `ORTHOGONAL_WRITES` | `32` | `AM2_DELTA_1_0` | `6.449813e-16` | `1.000000` | `5.744563` |
| `ORTHOGONAL_WRITES` | `32` | `AM4_ERASE_WRITE` | `6.552021e-16` | `1.000000` | `5.744563` |
| `ORTHOGONAL_WRITES` | `128` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `ORTHOGONAL_WRITES` | `128` | `AM1_DECAY_0_02` | `9.246753e-1` | `1.000000` | `6.208332` |
| `ORTHOGONAL_WRITES` | `128` | `AM2_DELTA_1_0` | `1.119551e-15` | `1.000000` | `8.000000` |
| `ORTHOGONAL_WRITES` | `128` | `AM4_ERASE_WRITE` | `1.317732e-15` | `1.000000` | `8.000000` |
| `ORTHOGONAL_WRITES` | `512` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `ORTHOGONAL_WRITES` | `512` | `AM1_DECAY_0_02` | `9.999678e-1` | `1.000000` | `6.700451` |
| `ORTHOGONAL_WRITES` | `512` | `AM2_DELTA_1_0` | `1.502715e-15` | `1.000000` | `8.000000` |
| `ORTHOGONAL_WRITES` | `512` | `AM4_ERASE_WRITE` | `2.820846e-15` | `1.000000` | `8.000000` |
| `WEAK_NONORTHOGONAL_WRITES` | `1` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `WEAK_NONORTHOGONAL_WRITES` | `1` | `AM1_DECAY_0_02` | `5.385165e-2` | `0.998701` | `1.400143` |
| `WEAK_NONORTHOGONAL_WRITES` | `1` | `AM2_DELTA_1_0` | `5.006246e-2` | `0.998746` | `1.413329` |
| `WEAK_NONORTHOGONAL_WRITES` | `1` | `AM4_ERASE_WRITE` | `5.006246e-2` | `0.998746` | `1.413329` |
| `WEAK_NONORTHOGONAL_WRITES` | `8` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `WEAK_NONORTHOGONAL_WRITES` | `8` | `AM1_DECAY_0_02` | `1.880640e-1` | `0.991074` | `2.766730` |
| `WEAK_NONORTHOGONAL_WRITES` | `8` | `AM2_DELTA_1_0` | `1.222334e-1` | `0.992513` | `2.993605` |
| `WEAK_NONORTHOGONAL_WRITES` | `8` | `AM4_ERASE_WRITE` | `1.222334e-1` | `0.992513` | `2.993605` |
| `WEAK_NONORTHOGONAL_WRITES` | `32` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `WEAK_NONORTHOGONAL_WRITES` | `32` | `AM1_DECAY_0_02` | `4.827354e-1` | `0.988635` | `4.325556` |
| `WEAK_NONORTHOGONAL_WRITES` | `32` | `AM2_DELTA_1_0` | `1.220299e-1` | `0.994817` | `5.711696` |
| `WEAK_NONORTHOGONAL_WRITES` | `32` | `AM4_ERASE_WRITE` | `1.220299e-1` | `0.994817` | `5.711696` |
| `WEAK_NONORTHOGONAL_WRITES` | `128` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `WEAK_NONORTHOGONAL_WRITES` | `128` | `AM1_DECAY_0_02` | `9.269405e-1` | `0.758264` | `6.151656` |
| `WEAK_NONORTHOGONAL_WRITES` | `128` | `AM2_DELTA_1_0` | `4.186790e-1` | `0.985560` | `8.067123` |
| `WEAK_NONORTHOGONAL_WRITES` | `128` | `AM4_ERASE_WRITE` | `4.186790e-1` | `0.985560` | `8.067123` |
| `WEAK_NONORTHOGONAL_WRITES` | `512` | `EXACT_RETENTION` | `0.000000e0` | `1.000000` | `1.000000` |
| `WEAK_NONORTHOGONAL_WRITES` | `512` | `AM1_DECAY_0_02` | `1.002194e0` | `0.000482` | `6.712782` |
| `WEAK_NONORTHOGONAL_WRITES` | `512` | `AM2_DELTA_1_0` | `9.516330e-1` | `0.360200` | `7.935419` |
| `WEAK_NONORTHOGONAL_WRITES` | `512` | `AM4_ERASE_WRITE` | `9.516330e-1` | `0.360200` | `7.935419` |

## 2. Algebraic Contract Notes (`AM4` vs `AM2` & `AM5` Scope Isolation)

- `AM4` direction-selective erasure `S_tilde = S_t (I - eta_t k_hat k_hat^T)` contracts only along `k_hat` (`||S_tilde k_hat||_2 = (1 - eta_t) ||S_t k_hat||_2`) and preserves all `u perp k_hat` to machine precision (`<= 1e-14`).
- When `eta_t = beta_t` and `gamma_t = beta_t` (authorized), `AM4` equals `AM2` identically (`||S_am4 - S_am2||_F <= 1e-14`). When write is `Unauthorized`, `AM4` performs pure erasure without value hallucination.
- `AM5` `Am5ScopedBank` isolates document/section/regime scopes in disjoint sub-registers with verified zero cross-scope leakage (`WB-NC38`).
