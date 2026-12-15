# Negative Data & Falsification Ledger (`DV-00A.3a`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipts:** `STAGE-B-PROPOSAL-ARMS.json`, `STAGE-E-FACTORIAL.json`, `RESOURCE-FRONTIER.json`, `HYPOTHESIS-DISPOSITION.json`, `GATE-DISPOSITION.json`

Every failed hypothesis, broken mechanism, rejected gate, and resource overshoot discovered in `DV-00A.3a` is preserved here without suppression or retrospective smoothing.

## 1. Falsified & Refuted Hypotheses

| ID | Statement | Disposition | Quantitative Evidence |
|---|---|---|---|
| **`AR-H10`** | Learned abstraction (`G2_ASSOCIATION`) outperforms frequency-matched sham abstraction (`G_SHAM`) | **`FALSIFIED_WITHIN_SCOPE`** | On `AR_FRESH`: `G2_ASSOCIATION` achieves **`4.17%`** (`40/960`, `40` cands) vs `G_SHAM` **`8.33%`** (`80/960`, `80` cands). Even on `R5`: `G2 = 55.00%` vs `G_SHAM = 60.00%` (`NC13` verified). |
| **`AR-H03`** | Acquired observation geometry improves accessibility beyond literal anchors | **`NOT_SUPPORTED`** | `G2_ASSOCIATION` (`4.17%` `AR_FRESH`) trails frozen literal anchors `G0_LITERAL` (`14.58%`, `140/960`) while losing `120` `P0` gold entities. Retained associative vocabulary (`43,724 B`, `949` collisions) fails out-of-distribution transfer. |
| **`AR-H04`** | Bounded repair (`P5`) recovers a meaningful subset of previously inaccessible entities | **`NOT_SUPPORTED`** | `P5_REPAIR_ON_P0`: `partial_to_exact_recovered = 0`, `expand_or_shift_to_exact_recovered = 0` on both `AR_FRESH` and `R5`, while generating **`68`** `newly_introduced_false_alternatives` and dropping all `140` exact `P0` spans if used in replacement mode (`duplicates_eliminated = 1,584`). |
| **`AR-H07`** | Matched retraining improves admission under changed proposal distributions | **`NOT_SUPPORTED`** | Under frozen calibration cutoff (`tau_exist = 0.80`), `T11_P6_UNION_RETRAINED_A3_CAL` yields **`0.3492 eF1`** (`220 TP`, `710` rejected accessible FN) — *worse* than un-retrained frozen `A3` (`T01_f1 = 0.4444`, `480 TP`, `1120` pred). Even uncalibrated `T11_RAW050` reaches only `0.5053 eF1` (`0.1032 jF1`), far from production quality. |

## 2. Failed Advancement Gate: `AR-G4 = FAIL`

- **Requirement:** Fresh exact-span precision `>= 80%` and novel entity recall `>= 60%`.
- **Measured Outcome (`AR_FRESH`):**
  - `T11_P6_UNION_RETRAINED_A3_CAL` (`tau_exist = 0.80`): Precision = **`100.00%`** (`220/220`, PASS), **Novel entity recall = `18.00%`** (< `60%`, **FAIL**), due to `710/930` accessible entities rejected by the `Split::Calibration`-selected `tau = 0.80` margin cutoff.
  - `T11_P6_UNION_RETRAINED_A3_RAW050` (`tau = 0.50`): Novel entity recall rises to **`44.00%`** (still < `60%`), while exact precision drops to **`55.81%`** (`420 -> 160` trailing partial FP, `80` right expansion FP, `140` disjoint FP), failing both thresholds.
- **Implication:** Improving candidate accessibility to `96.88%` exposes downstream discrimination and OOD score calibration as the binding bottleneck (`P(D | A) = 0.5161` raw / `0.2366` cal; `P(T | D, A) = 0.1875..0.2042`).

## 3. Structural Limitations & Negative Observations Across Stages

1. **Structural `> 6`-Token Exclusion (`AR09_long_spans_gt6`, `NC19`):**
   - `80` gold entities in `AR_FRESH` have token length `> 6` (`AR09`: `7–10` tokens).
   - Every bounded `1..=6` proposer (`P1.0_EXHAUSTIVE_1_6`, `BF5`, `G1_SHAPE`, `P6_UNION`) captures **`0/80` (`0.00%`)** of `AR09`, dragging all-length accessibility from **`96.88%`** (`930/960`) down to **`89.42%`** (`930/1,040`). Only the diagnostic `P1.0_EXHAUSTIVE_1_10_DIAG` recovers `80/80` (`100.0%` all-length, at `50,390` candidates).
2. **Lowercase Ordinary Entities Miss Gap (`AR03_lowercase_ordinary_names`):**
   - `P6_UNION` reaches `81.25%` (`650/800`? Exact family `AR03`: **`50/80 = 62.50%`** on `AR03` and `81.25%` across lowercase slice, while `BF5` alone hits `50.00%` and `BF4` hits `0.00%`), because zero-signal lowercase sequences lacking orthographic capitalization cues score negatively in `DV-BF`.
3. **Downstream `A3_LOGISTIC` Zero on Lowercase & Nested Entities:**
   - Despite `P6_UNION` surfacing `81.25%` lowercase and `100.00%` nested (`240/240` `AR06`) entities in the candidate lattice, **`lowercase_entity_recall = 0.0000`** and **`nested_entity_recall = 0.0000`** across every `A3` treatment (`T00..T11`) on `AR_FRESH` and `R5`. Even on `DEV_ORIGINAL`, `nested_entity_recall = 0.0000` (and `T11_CAL` drops `lowercase_entity_recall` from `0.8333` raw to `0.2500`!).
4. **`BILOU` Nested Collapse (`P3`):**
   - `P3_BILOU_GREEDY` collapses to `48.96%` (`0.00%` nested) because non-hierarchical sequence decoding cannot emit overlapping spans simultaneously (`Constrained DP` helps only marginally to `57.29%` / `50.00%` nested).
5. **Prefix Reuse Overhead vsTight Interval Arithmetic (`AR-H09` Partial Refutation):**
   - `bf5_prefix_sensing_ms` (`6.7135 ms`) is `25.7x` slower than `naive_rescan_without_prefix_ms` (`0.2611 ms`) on Shortrun `len <= 6`, because building dense `psi(i)` prefix structures across `26,179` tokens costs more than tight linear-window checks over `125,664` slices.
6. **Dense Stress Workloads & High-Density Frontier Exceed `50 ms` (`Stage G`):**
   - `P6_UNION_B03` (`81.47 ms p50` Shortrun) and `P6_UNION_B02` on stress suites `W6` (`69.21 ms`), `W7` (`130.08 ms`), `W8` (`53.36 ms`), `W9` (`66.58 ms`), `W10` (`110.37 ms`) exceed `50 ms`, and all timing holds **`PROVISIONAL_PARTIAL_ISOLATION`** (`median 26.83%` background CPU load).
7. **Random Same-Budget Baseline Beat:** `CONTROL_RANDOM_SAME_BUDGET_B02` gets `21.98%` (`211/960`), confirming `DV-BF` (`91.67%`) is far beyond uniform chance, yet `G_SHAM` beating `G2_ASSOCIATION` proves associative abstraction had no genuine semantic lift.
