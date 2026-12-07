# DV-00A.3b-L · Natural Accessibility & Recognition Funnel Atlas (Stage L1)

**Campaign:** `discovery-virus-dv-00a-03b-linguistic-acquisition-v01` (Rendezvous Continuation over `LA-01R V01.1`)  
**Authority:** Proposed exploratory research (`Qualification: HOLD`)  
**Primary Source Receipt:** `artifacts/receipts/STAGE-L1-ACCESSIBILITY.json`

## 1. Headline Accessibility Census (`eval_only/dev_eval_strict_primary_1500.jsonl`)

Evaluated strictly on the evaluator-only developmental panel (`1,540` documents across all 5 strict primary sources; `5,181` supported typed entities, `6,825` all entity targets including `1,450` out-of-ontology entities). Frozen `P6_UNION_B02` and frozen `P0` were inherited unchanged from `DV-00A.3a` / `DV-00A.3b-M` with zero retraining on natural language.

| Cohort | Total | Representable (`1..=6` tok) | Frozen `P0` | Frozen `P6_UNION_B02` | `P6 \| Representable` | `P6 - P0` Gain |
|---|---:|---:|---:|---:|---:|---:|
| Supported Typed Entities | 5,181 | 4,917 (94.90%) | 364 (7.03%) | **4,337 (83.71%)** | 88.20% | **+76.68 pp** |
| All Entity Targets (incl. OOO) | 6,825 | 6,337 (92.85%) | 432 (6.33%) | **5,313 (77.85%)** | 83.84% | +71.52 pp |

- **Source whitespace vs DV native token length mismatches:** `87` mentions.

## 2. 12-Category Accessibility Residual Taxonomy (Supported Typed Entities)

| Residual Category | Count | Share of Gold (`5,181`) | Share of Missed (`844`) |
|---|---:|---:|---:|
| `ACCESSIBLE_EXACT` | 4,337 | 83.71% | — |
| `BOUNDARY_START_MISSING` | 231 | 4.46% | 27.37% |
| `REPRESENTABLE_NOT_PROPOSED` | 156 | 3.01% | 18.48% |
| `NATIVE_LENGTH_UNSUPPORTED` | 152 | 2.93% | 18.01% |
| `ENDPOINT_COMPATIBILITY_REJECTED` | 142 | 2.74% | 16.82% |
| `SENTENCE_GEOMETRY_BLOCKED` | 106 | 2.05% | 12.56% |
| `BOUNDARY_END_MISSING` | 51 | 0.98% | 6.04% |
| `NATIVE_TOKEN_BOUNDARY_MISMATCH` | 6 | 0.12% | 0.71% |

Zero observations fell into `PROPOSAL_BUDGET_EXCLUDED`, `SOURCE_COORDINATE_UNRESOLVED`, `ENCODING_OR_UTF8_INVALID`, or `OUT_OF_SCOPE_NON_ENTITY`.

## 3. Stratified Breakdown: Source, Orthography, Coordinate Origin, Nesting, Type, Novelty

### By Source & Natural Candidate Prevalence ($\pi$)
| Source | Docs | Bytes | Gold Typed | `P6` Cands | Cands/Doc | Prevalence $\pi$ | `P0` | `P6` | `P6 \| Rep` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `atlas:source:crossner:v1` | 450 | 97,388 | 1,685 | 18,517 | 41.1 | 0.0910 | 5.88% | **90.50%** | 93.79% |
| `atlas:source:few-nerd:v1` | 700 | 95,133 | 1,581 | 15,893 | 22.7 | 0.0995 | 8.35% | **94.75%** | 96.27% |
| `atlas:source:gum:v12.2.0` | 30 | 137,328 | 1,058 | 12,792 | 426.4 | 0.0827 | 7.28% | **61.81%** | 70.02% |
| `atlas:source:litbank:v1` | 10 | 102,178 | 560 | 9,011 | 901.1 | 0.0621 | 6.96% | **76.25%** | 84.06% |
| `atlas:source:wnut17:v1` | 350 | 24,584 | 297 | 2,902 | 8.3 | 0.1023 | 5.72% | **78.45%** | 79.52% |

### By Orthography (Explicit Lowercase-in-Mixed vs Global-Lowercase Separation)
| Orthography Regime | Gold | Representable | Frozen `P0` | Frozen `P6` |
|---|---:|---:|---:|---:|
| `ALL_UPPER` | 232 | 98.71% | 6.47% | **94.83%** |
| `LOWERCASE_GLOBAL_DOC` | 25 | 100.00% | 12.00% | **20.00%** |
| `LOWERCASE_IN_MIXED_CASE_DOC` | 196 | 97.45% | 5.10% | **19.39%** |
| `TITLE_OR_MIXED_CASE` | 4,728 | 94.59% | 7.11% | **86.17%** |

### By Coordinate Origin, Nesting, Surface Novelty, Native Length, and Entity Type
| Axis / Cohort | Gold | Representable | `P0` | `P6` |
|---|---:|---:|---:|---:|
| Coord: `original` | 1,618 | 89.12% | 7.17% | 66.81% |
| Coord: `reconstructed` | 3,563 | 97.53% | 6.96% | 91.38% |
| Nesting: `FLAT_TOP_LEVEL` | 4,549 | 95.23% | 6.88% | 86.19% |
| Nesting: `GENERAL_NESTED_INNER` | 40 | 97.50% | 0.00% | 0.00% |
| Nesting: `NAMED_INSIDE_NAMED_INNER` | 592 | 92.23% | 8.61% | 70.27% |
| Novelty: `FAMILIAR_SURFACE` | 1,296 | 98.46% | 6.25% | 85.73% |
| Novelty: `NOVEL_SURFACE` | 3,885 | 93.72% | 7.28% | 83.04% |
| Length: `LEN_1_TO_6` | 5,016 | 98.03% | 7.26% | 86.46% |
| Length: `LEN_GT_6` | 159 | 0.00% | 0.00% | 0.00% |
| Length: `UNALIGNED_0` | 6 | 0.00% | 0.00% | 0.00% |
| Type: `NAMED_ARTIFACT` | 574 | 97.04% | 4.53% | 81.36% |
| Type: `ORG` | 1,174 | 95.32% | 8.09% | 84.07% |
| Type: `OUT_OF_ONTOLOGY` | 1,450 | 84.76% | 4.21% | 57.24% |
| Type: `PERSON` | 1,906 | 92.29% | 5.61% | 83.21% |
| Type: `PLACE` | 1,527 | 97.05% | 8.91% | 84.94% |

## 4. End-to-End Recognition Funnel Decomposition ($R_{\text{joint}} = P(A|G) \cdot P(D|A,G) \cdot P(T|D,A,G)$)

| Model Arm | $P(A\|G)$ | $P(D\|A,G)$ | $P(T\|D,A,G)$ | $R_{\text{joint}}$ | Gold-Oracle Type Acc | Exact F1 | Joint F1 |
|---|---:|---:|---:|---:|---:|---:|---:|
| `L00_M1_SYNTH_S32` | 0.8371 | 0.1665 | 0.3130 | 0.0436 | 0.3392 | 0.2073 | 0.0649 |
| `L01_M1_NAT_S32` | 0.8371 | 0.3943 | 0.5281 | 0.1743 | 0.4918 | 0.3156 | 0.1667 |
| `L10_M2_SYNTH_S32` | 0.8371 | 0.4390 | 0.3944 | 0.1450 | 0.3754 | 0.3582 | 0.1413 |
| `L11_M2_NAT_S32` | 0.8371 | 0.3982 | 0.4771 | 0.1590 | 0.4914 | 0.3498 | 0.1669 |
| `M4_BALANCED_NAT_S32` | 0.8371 | 0.5488 | 0.5092 | 0.2339 | 0.5017 | 0.3543 | 0.1804 |
| `S512_seed0` | 0.8371 | 0.6108 | 0.6433 | 0.3289 | 0.6170 | 0.4265 | 0.2743 |
| `M4_LARGE_4096_BC0` | 0.8371 | 0.4448 | 0.7455 | 0.2776 | 0.7099 | 0.3507 | 0.2615 |
| `M4_LARGE_4096_BC3` | 0.8371 | 0.3957 | 0.7500 | 0.2484 | 0.7099 | 0.3573 | 0.2680 |
| `M4_MIXED_DEV_PLUS_NAT` | 0.8371 | 0.4353 | 0.7188 | 0.2619 | 0.6873 | 0.3474 | 0.2497 |

**Diagnostic Takeaway:** Candidate accessibility (`83.71%` overall; `88.20%` of `1..=6` representable) is **not** the primary bottleneck on capitalized natural language — frozen `P6_UNION_B02` generalizes across 5 natural corpora with a `+76.68 pp` jump over `P0`. The sharp accessibility cliffs are strictly localized to lowercase mentions (`19.39%`–`20.00%`), long spans `>6` native tokens (`152` mentions), sentence-split boundaries (`106` mentions), and `GUM` original-coordinate multi-word/nominal spans (`61.81%`). Downstream end-to-end joint recall is primarily limited by admission discrimination $P(D|A,G)$ (`0.40`–`0.61`) and precision under natural prevalence $\pi \approx 0.06$–`0.10`.
