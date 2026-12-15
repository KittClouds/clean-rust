# DV-00A.2R — R5 Supervision Inventory & Fresh Independent Evaluation Report

**Campaign:** `discovery-virus-dv-00a-02r-anatomy-of-admission-v01`  
**Receipt:** `artifacts/receipts/R5-FRESH-EVAL.json`  
**Fresh Panel Mode:** Pure-Rust independent synthetic generator (`FRESH-EVAL-R5`, `seed = 777`, zero natural-language download, zero protected eval contact)  
**Panel Digest (`panel_sha256`):** `7d8f1ceec24af501e0cc205ff21588e78683eb1a57cfc1510227ed89b6826c1b`

## 1. Complete Supervision Inventory Audit

All training, negative derivation, qualification, and calibration counts for frozen `V01` budgets are accounted for without omitted sources:

| Split / Budget | Grounded Positives/Mentions | Derived Negatives | Total Labeled Examples | Active Patterns |
|---|---:|---:|---:|---:|
| `S8` | `40` | `151` | `191` | `77` |
| `S32` | `160` | `592` | `752` | `109` |
| `S128` | `640` | `2,376` | `3,016` | `110` |
| `Qual` | `520` docs | — | — | — |
| `Cal` | `520` docs | — | — | — |

## 2. Fresh Out-of-Distribution Panel (`FRESH-EVAL-R5`, `seed = 777`)

- **Size & Composition:** `480` documents, `480` target mentions = `320` gold entities + `160` gold non-entities.
- **Disjointness Verification:** `zero_dev_surface_overlap: true`, `dev_surface_overlaps: 0` against all training/dev partitions.
- **Structural Accessibility Ceiling:**
  - Exhaustive `1..=6` span enumerator: **`480 / 480`** (`100.0%`)
  - **Native `A1` Candidate Accessibility:** **`144 / 480` (`30.0%`)**

The compiled `A1` pattern machinery captures only `30.0%` of out-of-distribution spans when anchor shapes/slots drift outside the developmental `A1` pattern family.

## 3. Evaluation Results (`S32` Frozen Models)

### A. Native `A1` Candidate Pipeline (`30.0%` accessibility ceiling)

| Model | Precision (`P`) | Recall (`R`) | Entity-Existence F1 (`eF1`) | Joint Exact+Type F1 (`jF1`) | Non-Entity False Admissions (`neFA`) |
|---|---:|---:|---:|---:|---:|
| `A2_COSINE_FULL` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | — |
| `A3_PERCEPTRON_FULL` | `0.8889` | `0.4000` | `0.5517` | `0.2069` | `0` |
| **`A3_LOGISTIC_FULL`** | **`1.0000`** | **`0.4000`** | **`0.5714`** | **`0.2857`** | **`0`** |
| `A4_BOUNDED_FULL` | `0.2370` | `0.4000` | `0.2977` | `0.1488` | `16` |
| `A3_LOGISTIC_C2_ONLY` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | — |

### B. `GoldOracle` Span Condition (`320` gold entities)

| Model | Precision (`P`) | Recall (`R`) | Entity-Existence F1 (`eF1`) | Joint Exact+Type F1 (`jF1`) | Non-Entity False Admissions (`neFA`) |
|---|---:|---:|---:|---:|---:|
| `A2_COSINE_FULL_ORACLE` | `1.00` | `0.05` | `0.0952` | `0.0952` | — |
| **`A3_LOGISTIC_FULL_ORACLE`** | **`1.0000`** | **`0.9500`** | **`0.9744`** | **`0.4103`** | **`0`** |
| `A4_BOUNDED_FULL_ORACLE` | `0.8333` | `1.00` | `0.9091` | `0.4091` | `64 / 160` |

## 4. Key Out-of-Distribution Findings

1. **`A1` Accessibility Is the Primary OOD Bottleneck (`30.0%`):** Given gold boundaries (`GoldOracle`), `A3_LOGISTIC_FULL` retains **`P = 1.0000, R = 0.9500, eF1 = 0.9744`** with `0` non-entity false admissions. Under native `A1` candidates, end-to-end recall collapses to `0.4000` (`eF1 = 0.5714`, `jF1 = 0.2857`) solely because `A1` misses unseen pattern structures while `Exhaustive 1..=6` reaches `480/480`.
2. **Sharp Divergence Between `C2_ONLY` and `FULL`:** Confirming `R2` (`UC1`/`UC2`), `A3_LOGISTIC_C2_ONLY` scores **`0.0000`** on `FRESH-EVAL-R5`, whereas `FULL` (`C0` shape + `C3` + `C4`) sustains entity-existence discrimination (`0.9744` `eF1` on oracle spans).
3. **Conditional Type Shift Gap:** While entity existence (`eF1 = 0.9744`) transfers under `GoldOracle`, joint typing drops (`jF1 = 0.4103`), showing that unseen out-of-distribution class markers still induce type misclassifications even when entity vs. non-entity separation succeeds.
