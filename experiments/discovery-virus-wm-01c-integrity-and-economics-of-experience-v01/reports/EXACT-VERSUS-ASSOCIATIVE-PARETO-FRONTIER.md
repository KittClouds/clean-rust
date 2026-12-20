# Preserved Exact vs Associative Pareto Frontier (`DV-WM-01C` · Stage C5)

- **Preserved Associative Comparators:** `AM3_REL_GATED_COMPACT_D128_F32`, `AM3_REL_GATED_WIDE_D1024_F32`, and `AM4_SYM_ERASURE_WRITE_D512_F32` (frozen WM-01B `theta_read = 0.0`, `alpha_type = 2.5`, `max_residual_l2 = 2.5`, `RG3`).
- **`AM6` Status:** **PARKED** — explicitly NOT reopened in WM-01C.
- **Full Physical Byte Accounting:** Every comparator explicitly reports `Serialized Matrix`, `Live Update Repr (f64)`, `KV + Dequant Buffers`, `Key Encoder Table`, `Exact Index & Witness`, `Scratch State`, `Provenance Metadata`, `Total Serialized Ledger`, and `Total Live Peak Bytes` — zero hidden structures.

## DA-REG (326) — Offline Symmetric
### Accuracy, Damage & Pareto Dominance
| Arm | Family | Exposure | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | `D / D_DR7` | Live Peak (B) | B / NetTP | Pareto Non-Dom |
|---|---|---|---:|---:|---|---|---:|---:|---:|---:|---|
| `PHASE_B_DR7_SP7_RG3_OFFLINE` | `EXACT_EAGER` | `DA_REG_SCREENING` | 29.74 | +0.85 | [+0.65, +1.07] | 133/14/49/144 | 63 | 1.00x | 167752 | 1409.7 | **YES** |
| `C1_DD3_CAP3_AT1_AT2_OFFLINE` | `EXACT_DEMAND_PARITY` | `DA_REG_SCREENING` | 29.74 | +0.85 | [+0.65, +1.07] | 133/14/49/144 | 63 | 1.00x | 302648 | 2543.3 | dominated |
| `C1_DD4_AT1_AT2_OFFLINE` | `EXACT_DEMAND_NARROW` | `DA_REG_SCREENING` | 29.76 | +0.87 | [+0.66, +1.09] | 136/14/45/140 | 59 | 0.94x | 301165 | 2468.6 | **YES** |
| `C3_AT7_COMPOSITE_OFFLINE` | `EXACT_ATTENTION_CTRL` | `DA_REG_SCREENING` | 29.85 | +0.96 | [+0.74, +1.19] | 152/17/50/152 | 67 | 1.06x | 301165 | 2230.8 | **YES** |
| `AM3_REL_GATED_COMPACT_OFFLINE_D128_F32` | `ASSOCIATIVE_PRESERVED` | `DA_REG_SCREENING` | 29.98 | +1.09 | [+0.75, +1.43] | 298/126/338/349 | 464 | 7.37x | 16672 | 96.9 | **YES** |
| `AM3_REL_GATED_WIDE_OFFLINE_D1024_F32` | `ASSOCIATIVE_PRESERVED` | `DA_REG_SCREENING` | 30.23 | +1.34 | [+1.02, +1.65] | 293/81/291/303 | 372 | 5.90x | 131360 | 619.6 | **YES** |
| `AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32` | `ASSOCIATIVE_PRESERVED` | `DA_REG_SCREENING` | 30.14 | +1.24 | [+0.90, +1.59] | 288/92/287/306 | 379 | 6.02x | 65824 | 335.8 | **YES** |

### Reconciled Physical Byte Breakdown (Mean Bytes / Doc)
| Arm | Ser Matrix | Live Update | KV+Dequant | Key Encoder | Exact Index+Wit | Scratch | Provenance | Serialized Total | Live Peak Mean | Live Peak Max |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `PHASE_B_DR7_SP7_RG3_OFFLINE` | 0 | 0 | 0 | 0 | 29590 | 138098 | 64 | 29654 | 167752 | 973787 |
| `C1_DD3_CAP3_AT1_AT2_OFFLINE` | 0 | 0 | 0 | 54465 | 163396 | 84724 | 64 | 217925 | 302648 | 319304 |
| `C1_DD4_AT1_AT2_OFFLINE` | 0 | 0 | 0 | 52693 | 158077 | 90330 | 64 | 210834 | 301165 | 311308 |
| `C3_AT7_COMPOSITE_OFFLINE` | 0 | 0 | 0 | 52693 | 158077 | 90330 | 64 | 210834 | 301165 | 311308 |
| `AM3_REL_GATED_COMPACT_OFFLINE_D128_F32` | 2048 | 4096 | 5152 | 128 | 0 | 5184 | 64 | 4384 | 16672 | 16672 |
| `AM3_REL_GATED_WIDE_OFFLINE_D1024_F32` | 16384 | 32768 | 40992 | 128 | 0 | 41024 | 64 | 33056 | 131360 | 131360 |
| `AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32` | 8192 | 16384 | 20512 | 128 | 0 | 20544 | 64 | 16672 | 65824 | 65824 |

## DA-REG (326) — Causal Prefix-Only
### Accuracy, Damage & Pareto Dominance
| Arm | Family | Exposure | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | `D / D_DR7` | Live Peak (B) | B / NetTP | Pareto Non-Dom |
|---|---|---|---:|---:|---|---|---:|---:|---:|---:|---|
| `PHASE_B_DR7_SP7_RG3_CAUSAL` | `EXACT_EAGER` | `DA_REG_SCREENING` | 29.49 | +0.60 | [+0.43, +0.79] | 103/19/36/106 | 55 | 1.00x | 167752 | 1997.0 | **YES** |
| `C1_DD3_CAP3_AT1_AT2_CAUSAL` | `EXACT_DEMAND_PARITY` | `DA_REG_SCREENING` | 29.49 | +0.60 | [+0.43, +0.79] | 103/19/36/106 | 55 | 1.00x | 301544 | 3589.8 | dominated |
| `C1_DD4_AT1_AT2_CAUSAL` | `EXACT_DEMAND_NARROW` | `DA_REG_SCREENING` | 29.50 | +0.61 | [+0.43, +0.79] | 103/19/33/106 | 52 | 0.95x | 300353 | 3575.6 | **YES** |
| `C3_AT7_COMPOSITE_CAUSAL` | `EXACT_ATTENTION_CTRL` | `DA_REG_SCREENING` | 29.54 | +0.65 | [+0.47, +0.84] | 110/20/35/110 | 55 | 1.00x | 300353 | 3337.3 | **YES** |
| `AM3_REL_GATED_COMPACT_CAUSAL_D128_F32` | `ASSOCIATIVE_PRESERVED` | `DA_REG_SCREENING` | 29.74 | +0.84 | [+0.52, +1.17] | 233/103/252/280 | 355 | 6.45x | 16672 | 128.2 | **YES** |
| `AM3_REL_GATED_WIDE_CAUSAL_D1024_F32` | `ASSOCIATIVE_PRESERVED` | `DA_REG_SCREENING` | 29.88 | +0.99 | [+0.68, +1.30] | 228/75/206/239 | 281 | 5.11x | 131360 | 858.6 | **YES** |
| `AM4_SYM_ERASURE_WRITE_CAUSAL_D512_F32` | `ASSOCIATIVE_PRESERVED` | `DA_REG_SCREENING` | 29.85 | +0.96 | [+0.64, +1.29] | 224/75/207/235 | 282 | 5.13x | 65824 | 441.8 | **YES** |

### Reconciled Physical Byte Breakdown (Mean Bytes / Doc)
| Arm | Ser Matrix | Live Update | KV+Dequant | Key Encoder | Exact Index+Wit | Scratch | Provenance | Serialized Total | Live Peak Mean | Live Peak Max |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `PHASE_B_DR7_SP7_RG3_CAUSAL` | 0 | 0 | 0 | 0 | 29590 | 138098 | 64 | 29654 | 167752 | 973787 |
| `C1_DD3_CAP3_AT1_AT2_CAUSAL` | 0 | 0 | 0 | 54266 | 162800 | 84414 | 64 | 217130 | 301544 | 314008 |
| `C1_DD4_AT1_AT2_CAUSAL` | 0 | 0 | 0 | 52551 | 157651 | 90087 | 64 | 210266 | 300353 | 307864 |
| `C3_AT7_COMPOSITE_CAUSAL` | 0 | 0 | 0 | 52551 | 157651 | 90087 | 64 | 210266 | 300353 | 307864 |
| `AM3_REL_GATED_COMPACT_CAUSAL_D128_F32` | 2048 | 4096 | 5152 | 128 | 0 | 5184 | 64 | 4384 | 16672 | 16672 |
| `AM3_REL_GATED_WIDE_CAUSAL_D1024_F32` | 16384 | 32768 | 40992 | 128 | 0 | 41024 | 64 | 33056 | 131360 | 131360 |
| `AM4_SYM_ERASURE_WRITE_CAUSAL_D512_F32` | 8192 | 16384 | 20512 | 128 | 0 | 20544 | 64 | 16672 | 65824 | 65824 |

## DA-SELECT (160) — Offline Symmetric
### Accuracy, Damage & Pareto Dominance
| Arm | Family | Exposure | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | `D / D_DR7` | Live Peak (B) | B / NetTP | Pareto Non-Dom |
|---|---|---|---:|---:|---|---|---:|---:|---:|---:|---|
| `PHASE_B_DR7_SP7_RG3_OFFLINE` | `EXACT_EAGER` | `PHASE_B_INCUMBENT` | 35.39 | +0.79 | [+0.34, +1.30] | 31/6/18/34 | 24 | 1.00x | 127436 | 5097.5 | **YES** |
| `C1_DD3_CAP3_AT1_AT2_OFFLINE` | `EXACT_DEMAND_PARITY` | `EXACT_IMPLEMENTATION_PARITY` | 35.39 | +0.79 | [+0.34, +1.30] | 31/6/18/34 | 24 | 1.00x | 301291 | 12051.6 | dominated |
| `C1_DD4_AT1_AT2_OFFLINE` | `EXACT_DEMAND_NARROW` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.42 | +0.82 | [+0.39, +1.27] | 30/5/10/30 | 15 | 0.62x | 300290 | 12011.6 | **YES** |
| `C3_AT7_COMPOSITE_OFFLINE` | `EXACT_ATTENTION_CTRL` | `EXPOSED_DEVELOPMENTAL_SELECT` | 35.36 | +0.75 | [+0.30, +1.24] | 31/8/13/32 | 21 | 0.88x | 300290 | 13056.1 | dominated |
| `AM3_REL_GATED_COMPACT_OFFLINE_D128_F32` | `ASSOCIATIVE_PRESERVED` | `PRESERVED_ASSOC_COMPARATOR` | 35.36 | +0.75 | [-0.01, +1.59] | 67/36/108/94 | 144 | 6.00x | 16672 | 537.8 | **YES** |
| `AM3_REL_GATED_WIDE_OFFLINE_D1024_F32` | `ASSOCIATIVE_PRESERVED` | `PRESERVED_ASSOC_COMPARATOR` | 35.58 | +0.97 | [+0.27, +1.74] | 61/23/88/76 | 111 | 4.62x | 131360 | 3456.8 | **YES** |
| `AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32` | `ASSOCIATIVE_PRESERVED` | `PRESERVED_ASSOC_COMPARATOR` | 35.44 | +0.83 | [+0.11, +1.56] | 58/24/93/76 | 117 | 4.88x | 65824 | 1936.0 | **YES** |

### Reconciled Physical Byte Breakdown (Mean Bytes / Doc)
| Arm | Ser Matrix | Live Update | KV+Dequant | Key Encoder | Exact Index+Wit | Scratch | Provenance | Serialized Total | Live Peak Mean | Live Peak Max |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `PHASE_B_DR7_SP7_RG3_OFFLINE` | 0 | 0 | 0 | 0 | 19354 | 108019 | 64 | 19418 | 127436 | 3439540 |
| `C1_DD3_CAP3_AT1_AT2_OFFLINE` | 0 | 0 | 0 | 54221 | 162663 | 84344 | 64 | 216948 | 301291 | 336420 |
| `C1_DD4_AT1_AT2_OFFLINE` | 0 | 0 | 0 | 52540 | 157618 | 90068 | 64 | 210222 | 300290 | 326568 |
| `C3_AT7_COMPOSITE_OFFLINE` | 0 | 0 | 0 | 52540 | 157618 | 90068 | 64 | 210222 | 300290 | 326568 |
| `AM3_REL_GATED_COMPACT_OFFLINE_D128_F32` | 2048 | 4096 | 5152 | 128 | 0 | 5184 | 64 | 4384 | 16672 | 16672 |
| `AM3_REL_GATED_WIDE_OFFLINE_D1024_F32` | 16384 | 32768 | 40992 | 128 | 0 | 41024 | 64 | 33056 | 131360 | 131360 |
| `AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32` | 8192 | 16384 | 20512 | 128 | 0 | 20544 | 64 | 16672 | 65824 | 65824 |

## DA-SELECT (160) — Causal Prefix-Only
### Accuracy, Damage & Pareto Dominance
| Arm | Family | Exposure | J_F1 (%) | dJ vs Frz (pp) | 95% CI vs Frz | `r / l / a / f` | `D` | `D / D_DR7` | Live Peak (B) | B / NetTP | Pareto Non-Dom |
|---|---|---|---:|---:|---|---|---:|---:|---:|---:|---|
| `PHASE_B_DR7_SP7_RG3_CAUSAL` | `EXACT_EAGER` | `PHASE_B_INCUMBENT` | 34.82 | +0.21 | [-0.09, +0.53] | 14/7/11/15 | 18 | 1.00x | 127436 | 18205.2 | **YES** |
| `C1_DD3_CAP3_AT1_AT2_CAUSAL` | `EXACT_DEMAND_PARITY` | `EXACT_IMPLEMENTATION_PARITY` | 34.82 | +0.21 | [-0.09, +0.53] | 14/7/11/15 | 18 | 1.00x | 300537 | 42933.8 | dominated |
| `C1_DD4_AT1_AT2_CAUSAL` | `EXACT_DEMAND_NARROW` | `EXPOSED_DEVELOPMENTAL_SELECT` | 34.78 | +0.18 | [-0.15, +0.51] | 13/8/8/14 | 16 | 0.89x | 299728 | 59945.6 | **YES** |
| `C3_AT7_COMPOSITE_CAUSAL` | `EXACT_ATTENTION_CTRL` | `EXPOSED_DEVELOPMENTAL_SELECT` | 34.75 | +0.14 | [-0.20, +0.48] | 13/9/9/14 | 18 | 1.00x | 299728 | 74932.0 | dominated |
| `AM3_REL_GATED_COMPACT_CAUSAL_D128_F32` | `ASSOCIATIVE_PRESERVED` | `PRESERVED_ASSOC_COMPARATOR` | 34.75 | +0.14 | [-0.47, +0.74] | 43/32/82/55 | 114 | 6.33x | 16672 | 1515.6 | **YES** |
| `AM3_REL_GATED_WIDE_CAUSAL_D1024_F32` | `ASSOCIATIVE_PRESERVED` | `PRESERVED_ASSOC_COMPARATOR` | 34.96 | +0.35 | [-0.21, +0.88] | 36/18/69/45 | 87 | 4.83x | 131360 | 7297.8 | dominated |
| `AM4_SYM_ERASURE_WRITE_CAUSAL_D512_F32` | `ASSOCIATIVE_PRESERVED` | `PRESERVED_ASSOC_COMPARATOR` | 35.09 | +0.49 | [-0.05, +1.02] | 39/18/65/49 | 83 | 4.61x | 65824 | 3134.5 | **YES** |

### Reconciled Physical Byte Breakdown (Mean Bytes / Doc)
| Arm | Ser Matrix | Live Update | KV+Dequant | Key Encoder | Exact Index+Wit | Scratch | Provenance | Serialized Total | Live Peak Mean | Live Peak Max |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `PHASE_B_DR7_SP7_RG3_CAUSAL` | 0 | 0 | 0 | 0 | 19354 | 108019 | 64 | 19418 | 127436 | 3439540 |
| `C1_DD3_CAP3_AT1_AT2_CAUSAL` | 0 | 0 | 0 | 54085 | 162255 | 84132 | 64 | 216404 | 300537 | 330296 |
| `C1_DD4_AT1_AT2_CAUSAL` | 0 | 0 | 0 | 52441 | 157324 | 89899 | 64 | 209829 | 299728 | 322104 |
| `C3_AT7_COMPOSITE_CAUSAL` | 0 | 0 | 0 | 52441 | 157324 | 89899 | 64 | 209829 | 299728 | 322104 |
| `AM3_REL_GATED_COMPACT_CAUSAL_D128_F32` | 2048 | 4096 | 5152 | 128 | 0 | 5184 | 64 | 4384 | 16672 | 16672 |
| `AM3_REL_GATED_WIDE_CAUSAL_D1024_F32` | 16384 | 32768 | 40992 | 128 | 0 | 41024 | 64 | 33056 | 131360 | 131360 |
| `AM4_SYM_ERASURE_WRITE_CAUSAL_D512_F32` | 8192 | 16384 | 20512 | 128 | 0 | 20544 | 64 | 16672 | 65824 | 65824 |

