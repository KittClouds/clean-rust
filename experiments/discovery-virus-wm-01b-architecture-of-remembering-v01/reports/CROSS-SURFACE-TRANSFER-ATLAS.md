# Cross-Surface Transfer Atlas (`AM-E`, `AM6`, Physical Byte Budgets)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Stage:** `B4-Math` (Controlled Synthetic Family Transfer — No Natural-Language Eval or Gold IDs)
- **WB-G9 Natural-Language Gate Status:** `NOT_EXECUTED_IN_B4_MATH`.

## 1. `AM-E`: Controlled Synthetic Cross-Surface Transfer (`18 families`, `4 classes`, `d_key = 24`, Matched Exact-Alias Cap = `2016 bytes`)

| Regime | Comparator | Seen Acc | Unseen Transfer Acc | Unrelated False Transfer | Matrix Bytes | Encoder Bytes | Dict Bytes | Scratch Bytes | Total Ledger Bytes |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `CLEAN_WITNESS` | `EXACT_ALIAS_ACQ_MATCHED` | `1.0000` | `0.0000` | `0.5000` | `0` | `384` | `864` | `128` | `2016` |
| `CLEAN_WITNESS` | `AM2_NORMALIZED_DELTA` | `1.0000` | `0.8056` | `0.1667` | `768` | `384` | `0` | `256` | `1472` |
| `CLEAN_WITNESS` | `AM3_RELIABILITY_GATED` | `1.0000` | `0.8056` | `0.1667` | `768` | `384` | `0` | `256` | `1472` |
| `CLEAN_WITNESS` | `AM4_SELECTIVE_ERASURE` | `1.0000` | `0.8056` | `0.1667` | `768` | `384` | `0` | `256` | `1472` |
| `NOISY_DISTRACTOR_WITNESS` | `EXACT_ALIAS_ACQ_MATCHED` | `1.0000` | `0.0000` | `0.5000` | `0` | `384` | `864` | `128` | `2016` |
| `NOISY_DISTRACTOR_WITNESS` | `AM2_NORMALIZED_DELTA` | `1.0000` | `0.3056` | `0.6667` | `768` | `384` | `0` | `256` | `1472` |
| `NOISY_DISTRACTOR_WITNESS` | `AM3_RELIABILITY_GATED` | `1.0000` | `0.8611` | `0.2778` | `768` | `384` | `0` | `256` | `1472` |
| `NOISY_DISTRACTOR_WITNESS` | `AM4_SELECTIVE_ERASURE` | `1.0000` | `0.3056` | `0.6667` | `768` | `384` | `0` | `256` | `1472` |

## 2. Quantized Payload & `AM-G` Physical Budget Reference (`24 x 6`)

| Encoding | Matrix Payload Bytes | Total Ledger Bytes | Max Abs Reconstruction Err | Frobenius Err |
| --- | ---: | ---: | ---: | ---: |
| `F64` | `1152` | `1888` | `0.000000e0` | `0.000000e0` |
| `F32` | `576` | `1312` | `4.159925e-8` | `7.608200e-8` |
| `QUANTIZED_I16` | `296` | `1032` | `1.744278e-5` | `5.515892e-5` |
| `QUANTIZED_I8` | `152` | `888` | `4.500375e-3` | `1.102362e-2` |
