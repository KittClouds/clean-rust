# DV-00A.3b-R · Matched Boundary Policies, End-to-End Ontology Support & Compact Representation Refinement (Stages R4-B, R4-C, R5)

**Primary Receipts:** `STAGE-R4B-BOUNDARY-POLICY.json`, `STAGE-R4C-ONTOLOGY-END-TO-END.json`, `STAGE-R5-REPRESENTATION.json`

## 1. Stage R4-B · Does `BC3` Earn Its Cost? (Matched Recall, Matched Precision & Nested Retention)

| Policy | Precision | Recall | Exact F1 | Joint F1 | Nested Retained (`794` Gold) | Partial FP | Expanded FP | Pair Evals |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `BC0_INDEPENDENT` | 0.4586 | 0.3949 | **0.4244** | 0.2526 | **204/794** (25.7%) | 998 | 662 | 0 |
| `BC0_MATCHED_RECALL` | 0.4781 | 0.3663 | **0.4148** | 0.2481 | **195/794** (24.6%) | 871 | 579 | 0 |
| `BC0_MATCHED_PRECISION` | 0.4936 | 0.3449 | **0.4061** | 0.2420 | **192/794** (24.2%) | 772 | 526 | 0 |
| `BC1_UNARY_BOUNDARY_QUALITY` | 0.4735 | 0.3936 | **0.4299** | 0.2561 | **204/794** (25.7%) | 977 | 549 | 158 |
| `BC2_FLAT_NMS_DIAGNOSTIC` | 0.5030 | 0.3673 | **0.4246** | 0.2548 | **198/794** (24.9%) | 781 | 423 | 35,406 |
| `BC3_PAIRWISE_COMPATIBILITY` | 0.4919 | 0.3688 | **0.4216** | 0.2515 | **199/794** (25.1%) | 798 | 489 | 868 |

- **Adjudication (`AG-H08 PARTIALLY_SUPPORTED`):** `BC3` beat `BC0_MATCHED_RECALL` (`+0.0068` eF1, `+0.0138` P, `+4` more nested gold retained: `199` vs `195`) at negligible runtime (`868` pairs, `0.04 ms` on Shortrun). **HOWEVER**, simpler zero-parameter **`BC1_UNARY_BOUNDARY_QUALITY`** (`158` checks) outperformed BOTH `BC0` and `BC3` (`eF1 = 0.4299`, `jF1 = 0.2561`) while retaining **`204/794` nested spans (ZERO nested spans lost!)** by pruning `113` long expanded spans (`662 -> 549`). Flat `BC2_FLAT_NMS` (`0.4246`) is retained strictly as a non-universal diagnostic.

## 2. Stage R4-C · End-to-End 6-Channel Ontology Support (`P(E=1,T=k|x) = q(x)u(x)r_k(x)`) & `GM10` Twins

- **Shared-Map `U4` Extra State:** `122,760 B` (`119.88 KiB`; `f32` execution weights = `61,380 B = 59.94 KiB`).
- **Oracle vs End-to-End OOO AP:** Gold-oracle OOO AP = **`0.5106`**; end-to-end admitted-entity OOO AP = `0.2506`.
- **End-to-End 5-Channel (No `U4`):** Typed Pred = `4,798`, Joint P = `0.2539`, Joint R = `0.2351`, Joint F1 = `0.2441`, OOO forced into supported types = `234`.
- **End-to-End 6-Channel (With `U4` + Ambiguity Deferral):** Typed Pred = `3,668`, Joint P = **`0.3034` (+4.70 pp)**, Joint R = `0.2148`, Joint F1 = **`0.2516` (+0.53 pp)**, OOO forced into supported types reduced to `179` (`-55`), `646` ambiguous spans deferred (`EntityTypeUnknown`), `51` supported spans misrouted to OOO, OOO precision among all admitted = `0.0640` (limited by non-entity FPs entering admission).
- **Controlled `GM10` Twins:** Ambiguous (`72/72` admitted, `AP = 1.0000`) and Disambiguated (`24/24` admitted, `AP = 1.0000`) — geometry correction completely resolved the parent `0/24` threshold-scale disconnect!

## 3. Stage R5 · Conditional Compact Representation Refinement (Strictly on `AG_DEV_SELECT`, `min_df >= 6`)

| Arm | Features | Est. Coeff+Inv Bytes | `AG_DEV_SELECT` AP | `AG_DEV_SELECT` eF1 | `AG_DEV_SELECT` jF1 | Gold-Oracle Type | Verdict |
|---|---:|---:|---:|---:|---:|---:|---|
| `RF0_PARENT_ABI` | 15,176 | 910,560 B (889.2 KiB) | **0.3614** | 0.4439 | 0.1851 | **0.4586** | Baseline |
| `RF1_CHAR_AFFIXES` | 23,722 | 1,423,320 B (1390.0 KiB) | **0.3579** | 0.4398 | 0.2613 | **0.6153** | **TYPING WINNER (+15.67 pp oracle)** |
| `RF2_CHAR_NGRAMS` | 48,370 | 2,902,200 B (2834.2 KiB) | **0.3613** | 0.4466 | 0.2489 | **0.5809** | No admission gain |
| `RF3_DIR_CTX_BACKOFF` | 24,796 | 1,487,760 B (1452.9 KiB) | **0.3919** | 0.4550 | 0.2100 | **0.4892** | **ADMISSION WINNER (+0.0305 AP)** |
| `RF4_CTX_CONJ_2TOK` | 29,081 | 1,744,860 B (1704.0 KiB) | **0.3601** | 0.4405 | 0.1889 | **0.4535** | No admission gain |
| `RF5_MINIMAL_USEFUL_COMBO` | 24,796 | 1,487,760 B (1452.9 KiB) | **0.3919** | 0.4550 | 0.2100 | **0.4892** | **ADMISSION WINNER (+0.0305 AP)** |

**Orthogonal Feature Discovery:** Admission (`w_e`) and Conditional Typing (`W_t`) respond to **orthogonal compact feature lanes**:
- **`RF3_DIR_CTX_BACKOFF`** (`+9,620` compact features, `+563.7 KiB`) lifts admission AP by **`+0.0305`** (`0.3614 -> 0.3919`) and eF1 to `0.4550` on `AG_DEV_SELECT`, with minimal typing lift (`+3.06 pp`).
- **`RF1_CHAR_AFFIXES`** (`+8,546` compact features, `+500.7 KiB`) leaves admission AP flat (`0.3579`) while skyrocketing conditional typing by **`+15.67 pp`** (`45.86% -> 61.53%`) and jF1 by **`+7.62 pp`** (`0.1851 -> 0.2613`)!
- **`RF2_CHAR_NGRAMS`** (`+33,194` features) and **`RF4_CTX_CONJ_2TOK`** (`+13,905` features) provide zero admission AP benefit over `RF0`.
- **Lowercase Accessibility Residual (Section 12.4):** Frozen `P6_UNION_B02` was kept strictly untouched (`19.39%` mixed-case lowercase accessibility, `20.00%` global lowercase); lowercase candidate sensing requires a separately scoped future proposer commission.
