# DV-00A.2 Scientist Handoff (`SCIENTIST-HANDOFF`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Disposition:** `DV00A2_CONTEXTUAL_FIELD_ESTABLISHED__PROVISIONAL_PARTIAL_ISOLATION__STOP_BEFORE_A5_A6`  
**Parent:** DV-00A V02 (`research:run:discovery-virus-dv-00a:dv-00a-v02-closeout:a001`, untouched)  
**Authority:** Proposed developmental research only — no canonical entity promotion, no production changes (`Alex`, `Phoenix`, `GENESIS`, `Firefly`, `FPI`, `Kestrel`, `Foundry` untouched), zero pretrained parameters or external inference, `A5`/`A6` not started.

---

## 1. Headline Scientific Findings

1. **Minimal sufficient contextual representation established (`C1`+`C2` > raw surface):**
   - On `S32`, `C0_SHAPE` alone collapses (`0.3808` empirical Bayes collision ceiling, `0.2034` Joint F1) and `C0_SURFACE` achieves `0.0000` novel-surface recall.
   - Pure context (`CONTEXT_ONLY = C1..C4`, hiding both candidate surface tokens and orthography) achieves **`0.9270` Exact & Joint Typed F1** (`0.9260` novel recall, `0` non-entity false admissions), with **`C2_FRAME` bounded relational templates** carrying the largest leave-one-out margin (`-0.120` Joint F1 when removed; `0.9602` standalone F1).
2. **`A3` sparse discriminative comparators solve shifted-boundary precision where additive `A4` fails:**
   - Under identical `S32` native `A1` candidates (`97.69%` accessibility vs. `100%` exhaustive `1..=6` ceiling) and `0` eval leakage (`NC1..NC5` `5/5 PASS`), **`A3_LOGISTIC`** achieves **`P = 0.8757`, `R = 0.9885`, `Exact F1 = 0.9287`, `Joint Typed F1 = 0.9287`, `novR = 0.9872`, `novP = 0.7787`, `neFAR = 0.0000`** (`+0.7459` Δ Exact F1 over `A1`, 95% CI `[+0.7344, +0.7580]`), reaching **`0.9905` Exact/Joint F1** at `S128`.
   - **`A3_PERCEPTRON`** reaches `0.8873 / 0.8850` (`+0.7046` vs `A1`); **`A2_GLOBAL_COSINE`** reaches `0.7620 / 0.7620` (`novP = 0.9853`, `neFAR = 0.0000`).
   - Generative/reliability **`A4`** achieves `96.56%–100.00%` conditional typing accuracy and `>0.90` F1 on `GoldOracle` spans, **yet loses native exact-span precision** (`0.1322–0.3611`) due to overlapping wrong-boundary spans firing identical `C3`/`C4` and `L1` clues.
3. **Algebraic equivalence vs. zero-allocation streamed execution verified:**
   - `A2_GLOBAL_LINEAR` (`1.33e-15`), `A3_PERCEPTRON` (`1.42e-14`), `A3_LOGISTIC` (`3.55e-15`), and additive `A4_CONTEXTUAL` (`1.42e-14`) reduce identically to sparse `LinearScorer::score_streamed`, cutting feature extraction/scoring overhead to **`0` allocations / `0` bytes / `12.40 ms`** vs. `8,689` allocs / `13.35 MB` / `19.31 ms` for materialized feature arenas.
4. **Full-path timing vs. `50 ms` design target (`PROVISIONAL_PARTIAL_ISOLATION`):**
   - `A3_LOGISTIC` runs end-to-end (raw UTF-8 in → provisional output out) at **`11.52 ms` `p50` / `13.01 ms` `p95`** on `shortrun` (`159,398 B`), **`21.09 ms` `p50` / `24.22 ms` `p95`** on `panel_diverse_1x` (`8,689` cands), **`28.68 ms` `p50`** on trigger flood (`15,939` cands), and **`45.54 ms` `p50`** on repeated bucket flood (`26,376` cands), under `20.49%` median host CPU contention. Independent replay passed **`6/6` (`all_match: true`)**.
5. **Two explicit seams for next-phase leadership review (`DV-00A.3+`):**
   - **Abstention margin decomposition:** Pooled 5-class margin drops entity predictions before trivial `NONENTITY` rejections; use conditional `1 - P(NONENTITY)` margin for `A5` selective escalation.
   - **High-density flood budgeting:** At `26,376` candidates/`159 KB` (`panel_repeated_bucket_1x`), full-path `p50` (`45.54 ms`) approaches the `50 ms` ceiling, indicating candidate deduplication/pattern specificity refinement is warranted before dense trigger expansion.

---

## 2. Deliverable Checklist (`17/17` Files at Root)

- Charters, Contracts & ABI: `CONTEXTUAL-FIELD-RESEARCH-CHARTER.md`, `DV00A2-EXECUTION-CONTRACT-V01.md`, `FEATURE-ABI.md`
- Population, Integrity & Freeze JSONs: `POPULATION-MANIFEST.json`, `SUPERVISION-LEDGER.json`, `SOURCE-FREEZE.json`, `RESOURCE-FRONTIER.json`, `INDEPENDENT-REPLAY-RECEIPT.json`
- Scientific Atlases & Reports: `CANDIDATE-ACCESSIBILITY-ATLAS.md`, `CONTEXTUAL-COLLISION-ATLAS.md`, `MARGINAL-FEATURE-UTILITY-ATLAS.md`, `CONTEXT-GEOMETRY-ATLAS.md`, `A2-A3-A4-COMPARISON-REPORT.md`, `CALIBRATION-AND-ABSTENTION-REPORT.md`, `FIRST-CONTACT-ECONOMICS.md`, `NEGATIVE-DATA-LEDGER.md`, `SCIENTIST-HANDOFF.md`
- Supporting detailed receipts under `artifacts/receipts/` (`STAGE-C-COMPARISON.json`, `bench-summary.json`, `CALIBRATION-REPORT.json`, `NEGATIVE-CONTROL-RECEIPT.json`, `CANDIDATE-ACCESSIBILITY.json`, `CONTEXTUAL-COLLISION-ATLAS.json`, `CONTEXT-GEOMETRY-ATLAS.json`, `MARGINAL-FEATURE-UTILITY.json`, `raw/bench-raw.json`).

**Terminal Boundary Observed:** Execution stopped strictly after `DV-00A.2` (no `A5`, `A6`, generational promotion, or production changes).
