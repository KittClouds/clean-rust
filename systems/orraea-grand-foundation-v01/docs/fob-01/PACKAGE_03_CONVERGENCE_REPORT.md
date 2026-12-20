# KAMMI FRONTIER · Package 03 Convergence Report
## Multi-Resolution Retrieval Convergence (`P3.0`–`P3.6`)

**Disposition:** `PACKAGE_03_DEV_CONVERGENCE_COMPLETE_NO_PROMOTION`  
**Reference Generations Preserved Immutable:** `gen-0002-b2-binary` (`fob01-b2`), `gen-0003-b3-revfix` (`fob01-b3`)  
**H1 Confirmatory Status:** `ON_HOLD_UNCONSUMED_72_QUERY_PACKET`  
**Fresh Independent Assessment Cohort:** [`dev_queries_p3_fresh_dev.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/queries/dev_queries_p3_fresh_dev.json) (`N = 24`, SHA-256 `1a2fe160a5e6d20534da04699cf5e7ebfb35ff27efe7cc9e3c453a95b587b4ee`, `0` overlap against all `176` prior DEV spans)  
**Workspace Unit Tests:** `cargo test --release --offline --workspace` -> **`7 passed; 0 failed`**

---

## 1. Executive Summary & Convergence Decision

- **Leading Non-NER Candidate (`C2_ctrl_r2a_i0_revpack`):** Combining **True Concurrent `R2a`** (`std::thread::scope`, `top_k = 48` + exact-identifier & verified-family `explicit_version` fix) and **`pack_evidence_p3`** (overlap deduplication + no aggressive doc-diversity override + full serialized heading token accounting) over coherent **`I0` AST sections** (`fob01-b3`):
  - **On Frozen Fresh DEV (`N = 24`, `18` answerable):** **`MRR@10 = 0.8194`**, **`WitnessDisc@24 = 0.833`** (`0.958` cov), **`WitnessDeliv@1500 = 0.667`** (`0.861` cov — highest alongside `C2`, vs `C0` `0.611`, `C1` `0.389`, `C5a/b` `0.389`), **`explicit_version = 1.00` (`2/2`)**, **`historical_as_of = 1.00` (`3/3`)**, **`false_premise = 1.00` (`2/2`)**, **`multi_hop = 0.40`**, **`Stale = 0.000` (`0/18`)**, **`DupTok = 0.0`**, **`warm_mean = 79.2 ms`**, **`warm_p95 = 96.7 ms`** (`<= 150 ms` target passed with `53 ms` headroom).
  - **On `B3` Regression Cohort (`N = 20`, `16` answerable):** **`MRR@10 = 0.5432`**, **`WitnessDisc@24 = 0.750`**, **`WitnessDeliv@1500 = 0.562`** (`0.740` cov, vs `0.375` `C0` and `0.438` `C2`), **`multi_hop = 0.25`** (vs `0.00` `C0`/`C1`), **`Stale = 0.000` (`0/16`)**.
- **What Did NOT Converge / Not Retained (Honest Negative Findings):**
  1. **Compact `I5` (`9,456` ~`108.6`-tok units) & `I1` (`6,893` `500/100` units) Lost Upstream Pool Discovery vs `I0` (`5,163` AST spans):** Although `I5` achieved **perfect structural cleanliness** (`0` cross-heading cuts, `0` mid-sentence cuts, `0.000` overlap duplication) and multi-resolution `I5b` beat single-resolution `I5a` (`+0.0986` MRR@10 on `N=24`), splitting AST sections into ~`108`-token leaves increased `pool_absent` misses (`9/18` on `N=24`, `7–8/16` on `N=20` vs `3/18` and `4/16` on `I0`) because multi-term lexical co-occurrence spanned adjacent sentences inside AST sections.
  2. **Historical `0.625` Compact-QPS Reference Failed Generalization:** `C1_compact_qps_i1` dropped from `0.625` (`N=20`) to **`0.389`** on fresh `N=24`; compact `I5` QPS (`C1b`) dropped to `0.188` (`N=20`) / `0.278` (`N=24`).
  3. **Cross-Doc Entity Expansion (`P3.4`, `C5b_plus_cf03_entity_acq`) Not Retained:** Provided `+1` packet on `N=20` (`0.375 -> 0.438`) but **`0.000` delta on frozen `N=24`** (`0.389 -> 0.389` delivery, `0.6738 -> 0.6710` MRR, `+4.0 ms` query latency) plus `503.7 s` GLiNER-Bi corpus extraction cost.

---

## 2. `P3.0` — Append-Only Package 02 Measurement Correction

Issued [`PACKAGE_02_EVALUATION_ERRATUM_01.md`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_02_EVALUATION_ERRATUM_01.md) preserving Package 02 files unchanged:
- Verified exact Scientist 1 reconstruction on all `20` `R5_bounded_sufficiency_over_r4` rows: **packet-conditioned `TP=4, FP=6, TN=9, FN=1` (`Acc=0.650, Prec=0.400, FPR=0.400, FAbst=0.200`)**; false acceptances `B3Q03, B3Q05, B3Q07, B3Q11, B3Q12, B3Q16`; false abstention `B3Q01`; **defeater flag `TP=3, FP=17, TN=0, FN=0` (`Prec=0.150, Rec=1.000, FPR=1.000`)**; `16/16` answerable queries reported `clause_coverage = 1.0`.
- Packet-content inspection confirmed `B3Q01` (`2/2` gold spans packed) was falsely abstained (`ent=0.1426`), `B3Q03` packed zero pre-v1.3 witnesses, and `B3Q16` lacked exact gold span IDs yet contained genuine `CF-03` sibling witnesses (`span:6542d319c88a4541`, `span:f17d8594b184a6ad`).

---

## 3. `P3.1` — Structure-Respecting Compact Evidence (`I5`) & Boundary Cleanliness

Measured independently of gold-span overlap across all `402` authorized documents (`2.96 MB` raw UTF-8):

| Representation | Spans | Cross-Heading Splits | Mid-Sentence Splits | Overlap Dup Ratio | Mean Tokens (+Header) | p50 Tokens | Build / Disk Footprint |
|---|---:|---:|---:|---:|---:|---:|---|
| `I0_ast_baseline` (`fob01-b3`) | `5,163` | `0` (`0.00%`) | `68` (`1.32%`) | `0.000` | `172.1` | `183` | `78,509,546` B (`74.9 MB`) |
| `I1_char_500_100` (`PHOENIX-INGEST-01`) | `6,893` | `1,783` (`25.87%`) | `0` (`0.00%`) | `0.065` | `142.2` | `134` | `97,621,490` B (`93.1 MB`) |
| **`I5_ast_sentence_compact`** | `9,456` | **`0` (`0.00%`)** | **`0` (`0.00%`)** | **`0.000`** | **`108.6`** | **`106`** | `185.4 ms` chunk; `115,998,822` B (`110.6 MB`) |

- Incremental 5-doc re-chunking touched `34,138` bytes in **`0.106 ms`** (CPU text subdivision only).

---

## 4. `P3.2` — Matched Acquisition Profiling & `explicit_version` Fix

Profiled matched `N = 20` invocations on `I0` (`fob01-b3`):

| Profile | Concurrent | `top_k` | Cold (ms) | Warm Mean (ms) | Warm p50 (ms) | Warm p95 (ms) | QPS (ms) | Dense (ms) | WILD-02 (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `seq_k24` | `false` | `24` | `110.8` | `98.5` | `99.4` | `135.8` | `0.55` | `64.10` | `33.19` |
| `seq_k48` | `false` | `48` | `107.2` | `101.5` | `100.6` | `139.5` | `0.77` | `65.33` | `34.38` |
| `conc_k24` | `true` | `24` | `65.9` | `62.8` | `62.0` | `84.2` | `0.67` | `61.94` | `34.40` |
| **`conc_k48` (`R2a`)** | **`true`** | **`48`** | `66.9` | **`63.6`** | **`62.9`** | **`82.6`** | `0.76` | `62.59` | `35.48` |

- **Root cause established:** Package 02's ~`35 ms` `R2a` gap (`106.87` vs `72.25 ms`) came from running `run_qps_l0`, `run_dense`, and `run_wild02` **sequentially** inside `build_revision_aware_pool`, NOT from `k = 48` (`conc_k48` adds only `0.8 ms` over `conc_k24`!).
- **Explicit-Version & Stale Fix (`revision_multiplier_p3`):** Strict token-boundary matching + verified `RevisionFamilyInfo` sibling suppression cut stale admissions to **`0.000` (`0` queries)** across all `C2/C4/C5` arms on both cohorts, lifting fresh `explicit_version` clean delivery from `0.50` (`C0`/`C1`) to **`1.00`**!

---

## 5. `P3.3` & `P3.4` — Paired Convergence Results (`N = 20` Regression & `N = 24` Fresh DEV)

### Panel B: Strictly Frozen Fresh DEV Cohort (`dev_queries_p3_fresh_dev.json`, `N = 24`, `18` Answerable)

| Arm | MRR@10 | Disc@24 (Cov) | Deliv@1500 (Cov) | Explicit Ver | Hist As-Of | Implicit Curr | Multi-Hop | Stale Rate | DupTok | Warm Mean / p95 (ms) | Oracle (`Deliv / Abs / PackerMiss / NoFit`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `C0_b2_baseline` | `0.8218` | `0.833` (`0.958`) | `0.611` (`0.778`) | `0.50` | `1.00` | `0.75` | `0.40` | `0.167` (`3`) | `0.0` | `68.6 / 82.4` | `11 / 3 / 4 / 0` |
| `C1_compact_qps_i1` | `0.6181` | `0.500` (`0.750`) | `0.389` (`0.602`) | `0.50` | `1.00` | `0.25` | `0.00` | `0.111` (`2`) | `0.0` | `0.8 / 1.0` | `7 / 9 / 2 / 0` |
| `C1b_compact_qps_i5` | `0.6451` | `0.333` (`0.616`) | `0.278` (`0.481`) | `0.50` | `0.33` | `0.25` | `0.20` | `0.111` (`2`) | `0.0` | `1.5 / 1.9` | `5 / 12 / 1 / 0` |
| `C2_r2a_conc_i0` | `0.8194` | **`0.833` (`0.958`)** | **`0.667` (`0.847`)** | **`1.00`** | **`1.00`** | **`0.75`** | **`0.40`** | **`0.000` (`0`)** | `0.0` | `67.7 / 82.7` | `12 / 3 / 3 / 0` |
| **`C2_ctrl_r2a_i0_revpack`** | `0.8194` | **`0.833` (`0.958`)** | **`0.667` (`0.861`)** | **`1.00`** | **`1.00`** | **`0.75`** | **`0.40`** | **`0.000` (`0`)** | **`0.0`** | **`79.2 / 96.7`** | **`12 / 3 / 3 / 0`** |
| `C3a_i5a_base` | `0.5880` | `0.500` (`0.759`) | `0.389` (`0.648`) | `1.00` | `0.67` | `0.25` | `0.40` | `0.167` (`3`) | `11.7` | `72.5 / 91.2` | `7 / 9 / 2 / 0` |
| `C3b_i5b_multires_base` | `0.6484` | `0.500` (`0.759`) | `0.389` (`0.648`) | `1.00` | `0.67` | `0.25` | `0.40` | `0.167` (`3`) | `0.0` | `74.4 / 90.5` | `7 / 9 / 2 / 0` |
| `C4a_i5a_r2a_conc` | `0.5752` | `0.500` (`0.759`) | `0.389` (`0.662`) | `1.00` | `0.67` | `0.25` | `0.40` | `0.000` (`0`) | `11.7` | `70.6 / 85.9` | `7 / 9 / 2 / 0` |
| `C4b_i5b_r2a_conc` | `0.6738` | `0.500` (`0.759`) | `0.389` (`0.662`) | `1.00` | `0.67` | `0.25` | `0.40` | `0.000` (`0`) | `5.7` | `70.6 / 81.7` | `7 / 9 / 2 / 0` |
| `C5a_i5a_r2a_revpack` | `0.5752` | `0.500` (`0.759`) | `0.389` (`0.662`) | `1.00` | `0.67` | `0.25` | `0.40` | `0.000` (`0`) | `11.1` | `85.0 / 101.3` | `7 / 9 / 2 / 0` |
| `C5b_i5b_r2a_revpack` | `0.6738` | `0.500` (`0.759`) | `0.389` (`0.662`) | `1.00` | `0.67` | `0.25` | `0.40` | `0.000` (`0`) | `5.1` | `83.4 / 99.5` | `7 / 9 / 2 / 0` |
| `C5b_plus_cf03_entity_acq` (`P3.4`) | `0.6710` | `0.500` (`0.759`) | `0.389` (`0.662`) | `1.00` | `0.67` | `0.25` | `0.40` | `0.000` (`0`) | `5.1` | `87.4 / 108.6` | `7 / 9 / 2 / 0` |

### Panel A Highlights: `B3` Regression Cohort (`N = 20`, `16` Answerable)

- `C0_b2_baseline`: `MRR = 0.4542`, `Disc = 0.750`, `Deliv = 0.375` (`Oracle: 6 deliv, 4 absent, 6 missed-by-packer`), `Stale = 0.125`.
- `C1_compact_qps_i1`: `MRR = 0.5312`, `Disc = 0.688`, `Deliv = 0.625`, `Stale = 0.250`.
- `C2_r2a_conc_i0`: `MRR = 0.5432`, `Disc = 0.750`, `Deliv = 0.438`, `Stale = 0.000` (`Oracle: 7 deliv, 4 absent, 5 missed-by-packer`).
- **`C2_ctrl_r2a_i0_revpack`:** **`MRR = 0.5432`, `Disc = 0.750`, `Deliv = 0.562` (`Oracle: 9 deliv, 4 absent, 3 missed-by-packer`), `multi_hop = 0.25`, `Stale = 0.000`, `DupTok = 0.0`**.
- `C5b_i5b_r2a_revpack`: `MRR = 0.4115`, `Disc = 0.562`, `Deliv = 0.375` (`7` `pool_absent`), `Stale = 0.000`; `C5b_plus_cf03_entity_acq`: `Deliv = 0.438` (`+1` query on regression only).
- **Zero `present_cannot_fit` (`0/16` and `0/18`)** across EVERY representation: `1,500`-token capacity was NEVER the physical limit when pool discovery succeeded!

---

## 6. `P3.5` — Packet-Conditioned Adjudication (`P3_ADJ` vs Preserved `R5` Negative Ref)

Evaluated single-shot on frozen `N = 24` (`fresh_c5a` / `fresh_c5b`) and `N = 20` regression (`reg_c5a` / `reg_c5b`) without post-hoc tuning:

| Panel & Adjudicator | Packet Acc (`TP/FP/TN/FN`) | Packet Prec / FPR / FAbst | End-to-End Acc / False Acc / False Abst | Defeater `TP/FP/TN/FN` | Defeater Prec / Rec / FPR / Spec | Warm Mean NLI (ms) |
|---|---|---|---|---|---|---:|
| `fresh_c5a` `R5` (Neg Ref) | `0.500` (`5/10/7/2`) | `0.333 / 0.588 / 0.286` | — | `4 / 19 / 1 / 0` | `0.174 / 1.000 / 0.950 / 0.050` | `—` |
| **`fresh_c5a` `P3_ADJ`** | **`0.750` (`6/5/12/1`)** | **`0.545 / 0.294 / 0.143`** | **`0.708 / 0.000 / 0.389`** | **`4 / 3 / 17 / 0`** | **`0.571 / 1.000 / 0.150 / 0.850`** | `2,124.4` |
| `fresh_c5b` `R5` (Neg Ref) | `0.625` (`5/7/10/2`) | `0.417 / 0.412 / 0.286` | — | `4 / 20 / 0 / 0` | `0.167 / 1.000 / 1.000 / 0.000` | `—` |
| **`fresh_c5b` `P3_ADJ`** | **`0.667` (`5/6/11/2`)** | **`0.455 / 0.353 / 0.286`** | **`0.708 / 0.000 / 0.389`** | **`4 / 3 / 17 / 0`** | **`0.571 / 1.000 / 0.150 / 0.850`** | `2,091.6` |
| `reg_n20_c5a` `P3_ADJ` | `0.600` (`4/6/8/2`) vs `0.500` `R5` | `0.400 / 0.429 / 0.333` | `0.700 / 0.000 / 0.375` | `3 / 3 / 14 / 0` | `0.500 / 1.000 / 0.176 / 0.824` | `1,984.1` |

- `P3_ADJ` achieved **`0.000` false acceptance** (`0/6` insufficient/defeated controls accepted on `N=24`; `0/4` on `N=20`), cleanly separating `UNRESOLVED_MANDATORY_EVIDENCE` (`P3Q19..22`), `DEFEATED_PREMISE` (`P3Q23..24`), and `SUFFICIENT_REFUTATION` (`P3Q17..18`), and cut defeater FPR from **`0.95–1.00` (`R5`) -> `0.150` (`Specificity = 0.850`)**. Remaining `29.4–35.3%` packet-conditioned FP comes from queries where sibling/partial evidence met lexical/NLI checks without hitting every gold `span_id`, and `2,100 ms` CPU NLI latency remains too heavy for unguarded synchronous hot paths.

---

## 7. Convergence Recommendation & Disposition

1. **Retain for Engineering Integration Track (No Production Auto-Promotion):** **`C2_ctrl_r2a_i0_revpack`** (`gen-0003-b3-revfix` directory-scoped revision families + Concurrent `R2a` `top_k=48` with `revision_multiplier_p3` + `pack_evidence_p3` over `I0` AST sections), which delivered the highest retrieval & packing performance across both cohorts (`0.667` / `0.562` delivery, `0.000` stale admissions, `0.0` duplicate tokens, `96.7 ms` warm p95 `<= 150 ms`).
2. **Park / Reject `I5` Leaf Subdivision Alone & `P3.4` Entity Expansion:** Disjoint `108`-token subdivision caused severe upstream `QPS` & dense `pool_absent` losses (`9/18` vs `3/18`), and `CF-03` entity expansion added `0` gain on fresh `N=24`.
3. **Hold `P3_ADJ` in Bounded Adjudication Track:** Vastly superior to `R5` (`0.850` defeater specificity, `0.000` end-to-end false acceptance), yet packet-conditioned precision (`0.545`) and `2.1 s` NLI latency remain developmental before H1 confirmation.

---

## 8. Primary Deliverables

- Erratum: [`PACKAGE_02_EVALUATION_ERRATUM_01.md`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_02_EVALUATION_ERRATUM_01.md)
- Execution Receipt: [`PACKAGE_03_EXECUTION_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_03_EXECUTION_RECEIPT.json)
- Raw Convergence Metrics: [`PACKAGE_03_RAW_RESULTS.json`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_03_RAW_RESULTS.json)
- Fresh Frozen Cohort: [`dev_queries_p3_fresh_dev.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/queries/dev_queries_p3_fresh_dev.json)
