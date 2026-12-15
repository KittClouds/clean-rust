# CONSTELLATION · MEMORY CONSUMER EVALUATION (`C18`)

## 1. Matched `H0-SCALE` Evaluation (`5,040` spans, `24` answerable queries, 3-fold doc-disjoint CV)
| Arm | `Hit@1` | `R@5` | `R@10` | `MRR@10` | `nDCG@10` |
|---|---:|---:|---:|---:|---:|
| `B0_lexical_gemma_jina_rrf60` | 0.5833 | 0.5486 | 0.6944 | 0.6958 | 0.5990 |
| `B1_gemma_cosine` | 0.4167 | 0.4722 | 0.5833 | 0.5747 | 0.4776 |
| `B1_jina_cosine` | 0.4583 | 0.4514 | 0.5556 | 0.5594 | 0.4648 |
| `B2_gemma_plus_symbolic_ast` | 0.5417 | 0.5694 | 0.6597 | 0.7049 | 0.5892 |
| `B3_independent_product_metric` | 0.5000 | 0.5694 | 0.6389 | 0.6771 | 0.5712 |
| `B4_calibrated_additive_S0` | 0.5833 | 0.6042 | 0.7569 | 0.7222 | 0.6416 |
| `B5_selective_activation` | 0.6250 | 0.6319 | 0.7500 | 0.7500 | 0.6544 |
| `B6_quadratic_interaction_S1` | 0.5417 | 0.6111 | 0.7292 | 0.7028 | 0.6189 |
| `B7_constellation_default` | 0.6250 | 0.6111 | 0.7708 | 0.7448 | 0.6529 |

`B7_constellation_default` improves over `B1_gemma_cosine` by **+17.53 nDCG@10 points** (`+18.75 R@10`), and over `B0_lexical_gemma_jina_rrf60` by **+5.38 nDCG@10 points** (`+7.64 R@10`).

## 2. Frozen Modern ORRÆA Reference (`ORRAEA-III-LONGMEMEVAL-S`, `470` answerable / `23,867` sessions)
Preserved strictly untouched as reference baseline (`LongMemEval-S` Plug CUDA service not running in this standalone lab; never directly equated with `H0-SCALE` nDCG):
| Frozen ORRÆA Arm | `Hit@1` | `Hit@10` | `MRR` | `Delivered@Budget` | Query p50 |
|---|---:|---:|---:|---:|---:|
| `Arm A` | 0.8213 | 0.9660 | 0.8751 | 0.9660 | 35694 us |
| `Arm B` | 0.8553 | 0.9830 | 0.9062 | 0.9830 | 38030 us |
| `Arm C` | 0.8191 | 0.9894 | 0.8771 | 0.9894 | 63310 us |
| `Arm D` | 0.8170 | 0.9894 | 0.8764 | 0.9894 | 65408 us |
| `Arm E` | 0.8170 | 0.9894 | 0.8764 | 0.9532 | 64807 us |
