# DV-00A.3b-L · Informative Experience, Out-of-Ontology Separation & Calibration Atlas (Stages L7–L9)

**Campaign:** `discovery-virus-dv-00a-03b-linguistic-acquisition-v01`  
**Primary Receipts:** `artifacts/receipts/STAGE-L5-L7-RESULTS.json`, `artifacts/receipts/STAGE-L8-L9-RESULTS.json`

## 1. Stage L7 · Informative Experience Selection (`64` Docs, Cap `320` Negs) & Full Cost Vector $K = (L, D, T, B)$

| Selection Policy | $L$ (Pos Labels) | $D$ (Docs) | $T$ (Train ms) | $B$ (State Bytes) | Precision | Recall | Exact F1 | Joint F1 | Novel R | AP |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `SG-R_RANDOM` | 284 | 64 | 39.5 | 334,436 | 0.2210 | 0.3494 | 0.2707 | 0.1544 | 0.3434 | 0.1948 |
| `SG-P_POP_PROPORTIONAL` | 339 | 64 | 44.2 | 333,448 | 0.2092 | 0.4134 | 0.2779 | 0.1218 | 0.4257 | 0.1947 |
| `SG-S_SOURCE_BALANCED` | 264 | 64 | 39.1 | 336,620 | 0.2487 | 0.4351 | 0.3165 | 0.1386 | 0.4366 | 0.2370 |
| `SG-D_FEATURE_DIVERSITY` | 588 | 64 | 70.6 | 363,504 | 0.2321 | 0.3893 | 0.2908 | 0.1669 | 0.3846 | 0.2201 |
| `SG-E_UNCERTAINTY` | 426 | 64 | 49.5 | 347,072 | 0.2126 | 0.3233 | 0.2565 | 0.1429 | 0.3279 | 0.1914 |
| `SG-G_RESIDUAL_DIRECTED` | 355 | 64 | 42.9 | 329,600 | 0.2724 | 0.3577 | 0.3093 | 0.1839 | 0.3663 | 0.2200 |
| `SG-X_REDUNDANT` | 64 | 64 | 13.8 | 301,364 | 0.3655 | 0.4856 | 0.4171 | 0.1774 | 0.4656 | 0.3409 |

### Paid Acquisition Ladder (`160` Strict-Seed Base + `{0, 8, 16, 32}` Incremental Labels)
| Ladder Arm | Precision | Recall | Exact F1 | Joint F1 | AP |
|---|---:|---:|---:|---:|---:|
| `PAID_160+0_SG-R_RANDOM` | 0.2900 | 0.4129 | 0.3407 | 0.1728 | 0.2552 |
| `PAID_160+8_SG-G_RESIDUAL_DIRECTED` | 0.2794 | 0.4547 | 0.3461 | 0.1753 | 0.2545 |
| `PAID_160+8_SG-R_RANDOM` | 0.2683 | 0.4762 | 0.3432 | 0.1767 | 0.2439 |
| `PAID_160+8_SG-X_REDUNDANT` | 0.2827 | 0.4789 | 0.3555 | 0.1782 | 0.2593 |
| `PAID_160+16_SG-G_RESIDUAL_DIRECTED` | 0.2924 | 0.4489 | 0.3541 | 0.1722 | 0.2659 |
| `PAID_160+16_SG-R_RANDOM` | 0.2995 | 0.4084 | 0.3456 | 0.1734 | 0.2578 |
| `PAID_160+16_SG-X_REDUNDANT` | 0.3078 | 0.4157 | 0.3538 | 0.1703 | 0.2676 |
| `PAID_160+32_SG-G_RESIDUAL_DIRECTED` | 0.2853 | 0.4569 | 0.3512 | 0.1790 | 0.2652 |
| `PAID_160+32_SG-R_RANDOM` | 0.2615 | 0.4791 | 0.3383 | 0.1724 | 0.2486 |
| `PAID_160+32_SG-X_REDUNDANT` | 0.2818 | 0.4972 | 0.3598 | 0.1870 | 0.2667 |

**Honest Diagnosis (`RV-H09 REFUTED`):** Among balanced multi-source policies, `SG-S_SOURCE_BALANCED` (`eF1=0.3165, AP=0.2370`) and `SG-G_RESIDUAL_DIRECTED` (`eF1=0.3093`, **highest `jF1=0.1839`**) outperformed `SG-R_RANDOM` (`0.2707`), `SG-P` (`0.2779`), and `SG-E_UNCERTAINTY` (`0.2565`). However, `SG-X_REDUNDANT` (shortest `Few-NERD` docs) scored highest `eF1=0.4171` (`AP=0.3409`) because selecting 64 1-entity docs produced `L=64` positives against `320` negatives (`pos:neg = 1:5`), closely matching natural prevalence $\pi \approx 0.08$, whereas `SG-D`/`SG-E` selected dense documents (`L=426–588` vs `320` negatives, inverted `pos:neg > 1.3:1`). Future selection studies must **match `L` AND `pos:neg` ratio** rather than capping documents and negatives independently.

## 2. Stage L8 · Out-of-Ontology Separation (`U0..U4`) & `GM10` Disambiguated Twins

Evaluated across `6,620` natural eval entities (`1,445` verified out-of-ontology entities = `21.83%` base rate):

| Arm | Mechanism | OOO AP | Brier | NLL | ECE | Extra Retained State |
|---|---|---:|---:|---:|---:|---:|
| `U0_TYPE_CONF` | Closed-set / support heuristic | **0.2607** | 0.1884 | 0.6603 | 0.1291 | 0 B |
| `U1_TYPE_MARGIN` | Closed-set / support heuristic | **0.2586** | 0.2522 | 0.8349 | 0.2174 | 0 B |
| `U2_FEATURE_SUPPORT` | Closed-set / support heuristic | **0.2432** | 0.2168 | 2.8606 | 0.2150 | 0 B |
| `U3_CLASS_PROTO_PROXY` | Closed-set / support heuristic | **0.2619** | 0.1920 | 0.7632 | 0.1524 | 0 B |
| `U4_BINARY_ONTOLOGY_HEAD` | Explicit 6th binary channel `u(x)` | **0.6076** | 0.1423 | 0.7105 | 0.1200 | 177,632 B |

- **Decisive Proof (`RV-H11 SUPPORTED`):** Closed-set softmax confidence/margin/support heuristics (`U0..U3`: `0.2432–0.2619 AP`) sit barely above the `0.2183` base rate, whereas the explicit sixth-channel binary ontology-support head **`U4` achieves `0.6076 AP` (`+0.3469 AP` over `U0`, lowest Brier `0.1423` and lowest ECE `0.1200`)** at only `177.6 KiB` extra state.
- **`GM10` Disambiguated Twins (Natural Model):** Ranking is perfect (**`AP = 1.0000`** across all `24` gold twins / `168` candidates), yet `predicted_entities = 0` under the Atlas-calibrated threshold (`CAL3_ATLAS_ONLY`), demonstrating pure threshold/logit-scale shift between natural and synthetic distributions without loss of underlying discrimination.

## 3. Stage L9 · Same-Model Calibration Transfer (`CAL0..CAL6`) & Mixed `DEV + Natural` Retention

| Policy / Model | Natural P | Natural R | Natural eF1 | Natural jF1 | Natural ECE | `DEV_ORIGINAL` P | `DEV_ORIGINAL` eF1 | `DEV_ORIGINAL` jF1 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `CAL0_RAW_050` (same `M4_4096`) | 0.1595 | 0.7960 | 0.2658 | 0.1903 | 0.4015 | 0.5156 | 0.5500 | 0.2821 |
| `CAL2_SOURCE_DEV_ONLY` (same `M4_4096`) | 0.2202 | 0.7041 | 0.3355 | 0.2392 | 0.3337 | 0.7586 | 0.4664 | 0.2279 |
| `CAL3_ATLAS_ONLY` (same `M4_4096`) | 0.3315 | 0.3723 | 0.3507 | 0.2615 | 0.0364 | 0.9167 | 0.0805 | 0.0341 |
| `CAL4_POOLED_DEV_ATLAS` (same `M4_4096`) | 0.3183 | 0.4132 | 0.3596 | 0.2679 | 0.0415 | 0.9216 | 0.1126 | 0.0527 |
| `CAL6_GROUP_COND_ATLAS` (same `M4_4096`) | 0.3097 | 0.4003 | 0.3492 | 0.2601 | 0.0364 | 0.8723 | 0.0987 | 0.0433 |
| **`M4_MIXED_DEV_PLUS_NAT`** (`CAL4_MIXED`) | 0.3319 | 0.3644 | 0.3474 | 0.2497 | 0.0401 | **0.9437** | **0.8350** | **0.8307** |

- **Additional Exposed Regression Panels (`M4_MIXED_DEV_PLUS_NAT`):** `R5_FRESH eF1 = 0.5430`, `AR_FRESH eF1 = 0.4446`.
- **Retention Verdict (`RV-G7 FAIL`):** Pure natural training collapses `DEV_ORIGINAL` recall (`0.0805` eF1 under `CAL3_ATLAS_ONLY`). Mixing `DEV_S32` (×4) with `4,096` natural docs restores `DEV_ORIGINAL` from `0.0805` to **`0.8350` eF1 (`P = 0.9437`, `jF1 = 0.8307`)** with minimal natural degradation (`0.3474` vs `0.3507`), but still misses the `>= 0.9605` `RV-G7` non-regression bar by `-0.1255`.
