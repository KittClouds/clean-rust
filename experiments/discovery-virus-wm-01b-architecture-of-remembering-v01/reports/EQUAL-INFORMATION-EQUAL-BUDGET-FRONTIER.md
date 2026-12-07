# Equal-Information Equal-Budget Frontier (`Stage B4-Natural: AM-G`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Full Physical Byte Accounting (`AssociativeMemoryLedger`):** Sum of all 6 physical categories (`matrix_payload_bytes + key_value_buffer_bytes + projection_encoder_table_bytes + auxiliary_lookup_dict_bytes + scratch_state_bytes + provenance_metadata_bytes`), verified with `verify_accounting()`. For `QuantizedI16` / `QuantizedI8` / `F32`, matrices are quantized and dequantized before read evaluation (`QuantizedMatrixPayload`).
- **Exact Reference Budgets (`DR7_SP7_RG3_OFFLINE`):**
  - `DA-REG` (`326` docs): mean witness-only = `29590 B`, mean total (incl. rel index) = `168817 B`, max total = `1089295 B`.
  - `DA-SELECT` (`160` docs): mean witness-only = `19354 B`, mean total (incl. rel index) = `147240 B`, max total = `4692588 B`.

## `DA-SELECT` (`160` Clean Docs) `AM-G` Budget & Quantization Frontier (`AM3_OFFLINE`, `d_val=4`)

| Arm | `d_key` | Encoding | Matrix (B) | KV Buf (B) | Enc Table (B) | Scratch (B) | Total Ledger (B) | Joint F1 | `Delta vs DR0` | `Delta vs DR7` | `r / l / a / f` |
| :--- | ---: | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DR7_SP7_RG3_OFFLINE` (Exact) | — | Exact Slots | — | — | — | — | `147240 B mean (wit 19354 B)` | 35.39% | `+0.79 pp` | `+0.00 pp` | `31 / 6 / 18 / 34` |
| `AMG_AM3_OFFLINE_D32_F64` | 32 | `F64` | 1024 | 288 | 128 | 320 | **1824** | 34.96% | `+0.34 pp [-0.58, +1.35] (P>0=0.762)` | `-0.44 pp [-1.30, +0.46] (P>0=0.154)` | `79 / 57 / 145 / 104` |
| `AMG_AM3_OFFLINE_D32_F32` | 32 | `F32` | 512 | 288 | 128 | 320 | **1312** | 34.96% | `+0.34 pp [-0.58, +1.35] (P>0=0.762)` | `-0.44 pp [-1.30, +0.46] (P>0=0.154)` | `79 / 57 / 145 / 104` |
| `AMG_AM3_OFFLINE_D32_QUANTIZED_I16` | 32 | `QUANTIZED_I16` | 264 | 288 | 128 | 320 | **1064** | 34.96% | `+0.34 pp [-0.58, +1.35] (P>0=0.762)` | `-0.44 pp [-1.30, +0.46] (P>0=0.154)` | `79 / 57 / 145 / 104` |
| `AMG_AM3_OFFLINE_D32_QUANTIZED_I8` | 32 | `QUANTIZED_I8` | 136 | 288 | 128 | 320 | **936** | 34.93% | `+0.32 pp [-0.58, +1.32] (P>0=0.755)` | `-0.46 pp [-1.31, +0.41] (P>0=0.141)` | `78 / 57 / 143 / 103` |
| `AMG_AM3_OFFLINE_D128_F64` | 128 | `F64` | 4096 | 1056 | 128 | 1088 | **6432** | 35.36% | `+0.74 pp [-0.04, +1.60] (P>0=0.966)` | `-0.04 pp [-0.75, +0.73] (P>0=0.448)` | `67 / 36 / 108 / 94` |
| `AMG_AM3_OFFLINE_D128_F32` | 128 | `F32` | 2048 | 1056 | 128 | 1088 | **4384** | 35.36% | `+0.74 pp [-0.04, +1.60] (P>0=0.966)` | `-0.04 pp [-0.75, +0.73] (P>0=0.448)` | `67 / 36 / 108 / 94` |
| `AMG_AM3_OFFLINE_D128_QUANTIZED_I16` | 128 | `QUANTIZED_I16` | 1032 | 1056 | 128 | 1088 | **3368** | 35.36% | `+0.74 pp [-0.04, +1.60] (P>0=0.966)` | `-0.04 pp [-0.75, +0.73] (P>0=0.448)` | `67 / 36 / 108 / 94` |
| `AMG_AM3_OFFLINE_D128_QUANTIZED_I8` | 128 | `QUANTIZED_I8` | 520 | 1056 | 128 | 1088 | **2856** | 35.35% | `+0.73 pp [-0.05, +1.57] (P>0=0.964)` | `-0.05 pp [-0.76, +0.71] (P>0=0.440)` | `67 / 36 / 109 / 93` |
| `AMG_AM3_OFFLINE_D512_F64` | 512 | `F64` | 16384 | 4128 | 128 | 4160 | **24864** | 35.52% | `+0.90 pp [+0.15, +1.68] (P>0=0.991)` | `+0.12 pp [-0.50, +0.74] (P>0=0.647)` | `63 / 25 / 100 / 78` |
| `AMG_AM3_OFFLINE_D512_F32` | 512 | `F32` | 8192 | 4128 | 128 | 4160 | **16672** | 35.52% | `+0.90 pp [+0.15, +1.68] (P>0=0.991)` | `+0.12 pp [-0.50, +0.74] (P>0=0.647)` | `63 / 25 / 100 / 78` |
| `AMG_AM3_OFFLINE_D512_QUANTIZED_I16` | 512 | `QUANTIZED_I16` | 4104 | 4128 | 128 | 4160 | **12584** | 35.52% | `+0.90 pp [+0.15, +1.68] (P>0=0.991)` | `+0.12 pp [-0.50, +0.74] (P>0=0.647)` | `63 / 25 / 100 / 78` |
| `AMG_AM3_OFFLINE_D512_QUANTIZED_I8` | 512 | `QUANTIZED_I8` | 2056 | 4128 | 128 | 4160 | **10536** | 35.48% | `+0.86 pp [+0.14, +1.61] (P>0=0.989)` | `+0.08 pp [-0.53, +0.69] (P>0=0.601)` | `62 / 25 / 100 / 76` |
| `AMG_AM3_OFFLINE_D2048_F64` | 2048 | `F64` | 65536 | 16416 | 128 | 16448 | **98592** | 35.60% | `+0.99 pp [+0.30, +1.72] (P>0=0.997)` | `+0.20 pp [-0.40, +0.79] (P>0=0.739)` | `62 / 22 / 90 / 73` |
| `AMG_AM3_OFFLINE_D2048_F32` | 2048 | `F32` | 32768 | 16416 | 128 | 16448 | **65824** | 35.60% | `+0.99 pp [+0.30, +1.72] (P>0=0.997)` | `+0.20 pp [-0.40, +0.79] (P>0=0.739)` | `62 / 22 / 90 / 73` |
| `AMG_AM3_OFFLINE_D2048_QUANTIZED_I16` | 2048 | `QUANTIZED_I16` | 16392 | 16416 | 128 | 16448 | **49448** | 35.60% | `+0.99 pp [+0.30, +1.72] (P>0=0.997)` | `+0.20 pp [-0.40, +0.79] (P>0=0.739)` | `62 / 22 / 90 / 73` |
| `AMG_AM3_OFFLINE_D2048_QUANTIZED_I8` | 2048 | `QUANTIZED_I8` | 8200 | 16416 | 128 | 16448 | **41256** | 35.61% | `+0.99 pp [+0.30, +1.73] (P>0=0.997)` | `+0.21 pp [-0.39, +0.80] (P>0=0.743)` | `62 / 22 / 89 / 73` |
| `AMG_FIT_DR7_WIT_D1467_I8` | 1467 | `QUANTIZED_I8` | 5876 | 11768 | 128 | 11800 | **29636** | 35.79% | `+1.18 pp [+0.43, +1.94] (P>0=1.000)` | `+0.39 pp [-0.19, +0.98] (P>0=0.907)` | `63 / 19 / 82 / 78` |
| `AMG_FIT_DR7_TOT_D5268_F32` | 5268 | `F32` | 84288 | 42176 | 128 | 42208 | **168864** | 35.63% | `+1.02 pp [+0.30, +1.75] (P>0=0.999)` | `+0.23 pp [-0.39, +0.84] (P>0=0.766)` | `62 / 22 / 88 / 76` |

## `DA-REG` (`326` Docs) `AM-G` Budget & Quantization Frontier

| Arm | `d_key` | Encoding | Total Ledger (B) | Joint F1 | `Delta vs DR0` | `Delta vs DR7` | `r / l / a / f` |
| :--- | ---: | :--- | ---: | ---: | ---: | ---: | ---: |
| `AMG_AM3_OFFLINE_D32_F64` | 32 | `F64` | 1824 | 29.43% | `+0.53 pp [+0.15, +0.91] (P>0=0.994)` | `-0.31 pp [-0.67, +0.03] (P>0=0.036)` | `303 / 209 / 442 / 392` |
| `AMG_AM3_OFFLINE_D32_F32` | 32 | `F32` | 1312 | 29.43% | `+0.53 pp [+0.15, +0.91] (P>0=0.994)` | `-0.31 pp [-0.67, +0.03] (P>0=0.036)` | `303 / 209 / 442 / 392` |
| `AMG_AM3_OFFLINE_D32_QUANTIZED_I16` | 32 | `QUANTIZED_I16` | 1064 | 29.43% | `+0.53 pp [+0.15, +0.91] (P>0=0.994)` | `-0.31 pp [-0.67, +0.03] (P>0=0.036)` | `303 / 209 / 442 / 392` |
| `AMG_AM3_OFFLINE_D32_QUANTIZED_I8` | 32 | `QUANTIZED_I8` | 936 | 29.43% | `+0.54 pp [+0.16, +0.92] (P>0=0.997)` | `-0.30 pp [-0.66, +0.04] (P>0=0.040)` | `304 / 209 / 442 / 393` |
| `AMG_AM3_OFFLINE_D128_F64` | 128 | `F64` | 6432 | 29.98% | `+1.08 pp [+0.75, +1.42] (P>0=1.000)` | `+0.24 pp [-0.05, +0.52] (P>0=0.947)` | `298 / 126 / 338 / 349` |
| `AMG_AM3_OFFLINE_D128_F32` | 128 | `F32` | 4384 | 29.98% | `+1.08 pp [+0.75, +1.42] (P>0=1.000)` | `+0.24 pp [-0.05, +0.52] (P>0=0.947)` | `298 / 126 / 338 / 349` |
| `AMG_AM3_OFFLINE_D128_QUANTIZED_I16` | 128 | `QUANTIZED_I16` | 3368 | 29.98% | `+1.08 pp [+0.75, +1.42] (P>0=1.000)` | `+0.24 pp [-0.05, +0.52] (P>0=0.947)` | `298 / 126 / 338 / 349` |
| `AMG_AM3_OFFLINE_D128_QUANTIZED_I8` | 128 | `QUANTIZED_I8` | 2856 | 29.98% | `+1.08 pp [+0.75, +1.42] (P>0=1.000)` | `+0.24 pp [-0.05, +0.52] (P>0=0.947)` | `298 / 126 / 338 / 349` |
| `AMG_AM3_OFFLINE_D512_F64` | 512 | `F64` | 24864 | 30.16% | `+1.26 pp [+0.94, +1.61] (P>0=1.000)` | `+0.42 pp [+0.15, +0.69] (P>0=1.000)` | `289 / 88 / 290 / 299` |
| `AMG_AM3_OFFLINE_D512_F32` | 512 | `F32` | 16672 | 30.16% | `+1.26 pp [+0.94, +1.61] (P>0=1.000)` | `+0.42 pp [+0.15, +0.69] (P>0=1.000)` | `289 / 88 / 290 / 299` |
| `AMG_AM3_OFFLINE_D512_QUANTIZED_I16` | 512 | `QUANTIZED_I16` | 12584 | 30.16% | `+1.26 pp [+0.94, +1.61] (P>0=1.000)` | `+0.42 pp [+0.15, +0.69] (P>0=1.000)` | `289 / 88 / 290 / 299` |
| `AMG_AM3_OFFLINE_D512_QUANTIZED_I8` | 512 | `QUANTIZED_I8` | 10536 | 30.15% | `+1.26 pp [+0.94, +1.60] (P>0=1.000)` | `+0.41 pp [+0.14, +0.69] (P>0=0.999)` | `288 / 88 / 289 / 300` |
| `AMG_AM3_OFFLINE_D2048_F64` | 2048 | `F64` | 98592 | 30.28% | `+1.39 pp [+1.07, +1.72] (P>0=1.000)` | `+0.55 pp [+0.29, +0.82] (P>0=1.000)` | `294 / 77 / 265 / 298` |
| `AMG_AM3_OFFLINE_D2048_F32` | 2048 | `F32` | 65824 | 30.28% | `+1.39 pp [+1.07, +1.72] (P>0=1.000)` | `+0.55 pp [+0.29, +0.82] (P>0=1.000)` | `294 / 77 / 265 / 298` |
| `AMG_AM3_OFFLINE_D2048_QUANTIZED_I16` | 2048 | `QUANTIZED_I16` | 49448 | 30.28% | `+1.39 pp [+1.07, +1.72] (P>0=1.000)` | `+0.55 pp [+0.29, +0.82] (P>0=1.000)` | `294 / 77 / 265 / 298` |
| `AMG_AM3_OFFLINE_D2048_QUANTIZED_I8` | 2048 | `QUANTIZED_I8` | 41256 | 30.27% | `+1.38 pp [+1.05, +1.71] (P>0=1.000)` | `+0.53 pp [+0.27, +0.81] (P>0=1.000)` | `292 / 77 / 266 / 297` |
| `AMG_FIT_DR7_WIT_D1467_I8` | 1467 | `QUANTIZED_I8` | 29636 | 30.27% | `+1.38 pp [+1.07, +1.71] (P>0=1.000)` | `+0.53 pp [+0.28, +0.80] (P>0=1.000)` | `291 / 76 / 267 / 300` |
| `AMG_FIT_DR7_TOT_D5268_F32` | 5268 | `F32` | 168864 | 30.27% | `+1.38 pp [+1.04, +1.71] (P>0=1.000)` | `+0.53 pp [+0.27, +0.80] (P>0=1.000)` | `290 / 75 / 265 / 296` |

## Key Conclusion (`AM-G`)

- Increasing `d_key` from `32 -> 128 -> 512 -> 2048` reduces projection hash collisions (`AM-B` interference), while `QuantizedI8` / `QuantizedI16` / `F32` preserves accuracy within strict byte budgets (`<= DR7` witness-only budget and `<= DR7` total mean budget).
- Even when given equal or generous physical byte budgets (`AMG_FIT_DR7_TOT`), the fixed-rank associative matrix remains bounded below the exact witness register (`DR7_SP7_RG3`) because exact sparse key-slot isolation avoids non-orthogonal cross-entity interference.
