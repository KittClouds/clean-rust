# PHOENIX-HYBRID-01 · Consolidated Scientific Qualification Protocol (`H1-QUAL-v03`)

**STATUS:** `PROPOSED_CONSOLIDATED_H1_QUAL_V03__ON_HOLD_AWAITING_H1_C3_DEV_CALIBRATION_BLINDED_PACKET_AND_OWNER_GO`  
**Supersedes (preserved unmodified on disk):**
- [`PROPOSED_H1_PROTOCOL.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/PROPOSED_H1_PROTOCOL.md) (`4,055` B, `sha256: 471282497b7634946abeb3677b9d10a90ed9de4599d380c2aa366a80f66e9972`)
- [`H1_PROTOCOL_V02_AND_H0_SCALE_PLAN.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_PROTOCOL_V02_AND_H0_SCALE_PLAN.md) (`18,240` B, `sha256: e2038a5e16f07486b637cb0fdd386d2b17398ce9488addf519cda04b4822ac19`)  
**Lineage & Erratum Bindings:** Bound to [`H0_SCALE_DEV_REPORT.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_DEV_REPORT.md) (`sha256: e57e8d0dd7f028fb86ff007fd5cb129a0ade3a0a0f064308ffc4387fbc7db52f`), [`H0_SCALE_RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_RECEIPT.json) (`sha256: ddfe799c18e06e65a8b0c917779508cb0b0d47ef4f0701ebb484dc9fb81b7386`), and append-only [`H0_SCALE_ERRATUM_01.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_ERRATUM_01.md) under `H0_SCALE_DEV_ACCEPTED_WITH_H1_V03_PATCHES` (`DUAL_SCIENTIST_CONCURRENCE`).

> **Hard Stop Boundary:** H1 confirmatory execution remains **strictly on HOLD**. Executing H1 requires: (1) completed independent DEV calibration of `H1-C3`, (2) frozen candidate checksums and manifest lock, (3) independently authored blinded 72-query packet (`0` overlap with H0/H0-SCALE/consumed panels), and (4) explicit Owner `GO`. Do not reopen H0 or RevC, modify Kammi V3 Custody V02, or expose sealed content.

---

## 1. Locked Candidate Hierarchy & Non-Self-Comparing Comparator Matrix (Reconciliation Item 1)

Every system below shares the deterministic `1,500`-token packed output context budget ([`budget_truncate_spans`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/src/eval.rs)) and forbids `k_lock = 8` truncation unless explicitly naming `qps_revc_frozen_k8`.

### 1.1 Primary Qualification Candidates (`H1-C1 .. H1-C3`)

| Candidate ID | Architecture & Frozen Parameters | H0-SCALE Reference Status | Pre-H1 Readiness Requirement |
|---|---|---|---|
| **`H1-C1`** | Existing **`hybrid_rrf_3way`** (`RRF k = 30.0`: `qps_l0` weight `1.0`, `exact_gemma300_q4` weight `1.25`, `wild02` weight `0.85`; top-24 fused candidate pool packed to `1,500` tokens) | `nDCG@10 = 0.646`, `pkN@1500 = 0.640`, `MRR@10 = 0.785`, `R@10 = 0.688` (`7.71` mean packed spans) | Binary + weights + QPS/Gemma/WILD-02 config hashes frozen prior to H1. |
| **`H1-C2`** | Identical `hybrid_rrf_3way` architecture substituting **`tq4_rerank64_gemma300_q4`** (`.phxq1` 4-bit shortlist-64 + exact `.phxe1` rescore) for `exact_gemma300_q4` acquisition | Underlying TQ4-64 achieved `exR10 = 1.000`, `miss10 = 0.000`, `nDCG@10 = 0.478` (`0.330 ms` warm p50 vs `0.405 ms` exact) | Same as `H1-C1` plus deterministic `.phxq1` + `.phxe1` `blake3` hashes. |
| **`H1-C3`** *(New)* | **`hybrid_rrf_3way` + `1,500`-token packing -> bounded post-packing `modernbert_nli_q4f16` evidence adjudication** strictly over packed context spans (`6–10` spans, median `8.0` in H0-SCALE; NOT top-20 over `hybrid_obligation_discovery`) | **Uncalibrated / Newly Configured** (distinct from H0-SCALE's `hybrid_nli_modernbert`) | **MANDATORY PRE-FREEZE DEV CALIBRATION GATE** (Section 1.3 below) before H1 freeze & Owner GO. |

### 1.2 Retained Comparator Families (**`hybrid_rrf_3way` Removed from Self-Comparison**)

Because `H1-C1` **is** `hybrid_rrf_3way`, `hybrid_rrf_3way` is removed cleanly from all comparator sets (`H1` contains zero self-comparison).

- **Tier 1 — Lexical & Standalone Dense Incumbents (`B0..B4` + `B5` diagnostic):**
  - `B0: qps_l0` (`0.569` H0-SCALE `nDCG@10`), `B1: qps_revc_frozen_k8` (`0.563`), `B2: revc_unlocked_k0` (`0.548`), `B3: exact_gemma300_q4` (`0.478`), `B4: exact_jina_v5_nano_q4f16` (`0.465`), plus diagnostic `B5: exact_bge_small_q` (`0.297`).
- **Tier 2 — Distinct Neural Reranker Comparator (`R0`):**
  - `R0: hybrid_nli_modernbert` — retained H0/H0-SCALE top-20 `modernbert_nli_q4f16` reranker over `hybrid_obligation_discovery` (`0.62 * rrf_norm + 0.38 * (entailment - 0.30 * contradiction)`, `H0-SCALE`: `0.647 nDCG@10`, `0.750 R@10`, `3,929 ms` NLI pass), kept distinct from `H1-C3`.
- **Tier 3 — Graph, Pairwise & Multi-Channel Hybrids (`S0..S5` + lineage diagnostics):**
  - `S0: wild01` (`0.589`), `S1: wild02` (`0.536`), `S2: pair_qps_l0_plus_gemma_exact` (`0.595`), `S3: pair_qps_l0_plus_jina_exact` (`0.555`), `S4: hybrid_reciprocal_expansion` (`0.608`), `S5: hybrid_obligation_discovery` (`0.605`), plus `hybrid_rrf_multi` (`0.625`) and `hybrid_rrf_v3graph` (`0.625`) retained as diagnostic lineage records.
- **Tier 4 — Diagnostic Quantization & ANNS Alternatives (`D0..D5`):**
  - `D0: tq2_rerank64_gemma300_q4` (`exR10 = 1.000`, `0.253 ms` p50), `D1: tq2_rerank32_gemma300_q4` (`1.000`), `D2: tq2_raw_gemma300_q4` (`exR10 = 0.836`), `D3: tq4_raw_gemma300_q4` (`exR10 = 0.950`), `D4: phxann2_sphere` (`ef = 64, 128`, explicitly non-Vamana HNSW, `1.854 / 3.059 ms`), `D5: lsh_cpu_f64` (`16x8`, `24x8`, diagnosing high-dimensional collapse).

### 1.3 Mandatory `H1-C3` Pre-Freeze DEV Calibration Gate

`H1-C3` cannot enter confirmatory H1 until an isolated DEV calibration flight (using only frozen DEV queries, never H1 queries) locks and publishes a `H1_C3_DEV_CALIBRATION_RECEIPT.json` fixing:
1. **Thresholds:** entailment admission floor $\tau_{\text{ent}}$, defeater/contradiction flag floor $\tau_{\text{con}}$, and packet-level abstention/insufficiency trigger $\tau_{\text{abstain}}$.
2. **Span-to-Packet Aggregation Rule:** deterministic aggregation across the `<= 10` packed spans (distinguishing primary support spans from defeater/caveat spans so valid contradictions are surfaced rather than discarded).
3. **Evidence Admission & Pruning Policy:** whether post-packing NLI only flags/annotates insufficiency & reorders within the packed packet, or prunes non-entailed noise while preserving mandatory defeaters.
4. **Measured Resource Footprint:** directly timed `T_e2e_seq_measured`, `T_e2e_conc_measured`, NLI batch span count (`<= 10`), and peak RSS/RAM delta vs `H1-C1`.

---

## 2. Revision & Temporal Retrieval Taxonomy (Reconciliation Item 2)

Every revision/temporal query in `S5_revision_temporal` (`12` queries total, `4 + 4 + 4` balanced sub-strata) MUST declare an immutable `temporal_mode` field in the blinded packet prior to inference:

| `temporal_mode` | `n` | Operational Semantics & Gold Witness Rule | Failure Mode Tracked (`supTrap` / Anachronism) |
|---|---:|---|---|
| **`explicit_version`** | 4 | Query explicitly cites a pinned version, flight, or commit (e.g., `H0`, `v01`, `4daf48d0`). The **cited version** is gold even if later versions exist. | Promoting newer superseding docs over the explicitly requested version. |
| **`historical_as_of`** | 4 | Query asks for state, disposition, or contract valid at a specified past date/milestone. The newest revision with `valid_from <= t_cutoff` is gold. | Leaking post-cutoff revisions (anachronism) or omitting valid historical caveats. |
| **`implicit_current_state`** | 4 | Query asks current policy/metric/disposition without naming a version. Active non-superseded revision is gold. | Retrieving superseded predecessor drafts ahead of active truth (`supTrap`). |

**Reporting Requirement:** Report `nDCG@10`, `WitnessSetComplete@1500tok`, `DefeaterRecall@1500tok`, and `supTrap` **both pooled (`n=12`) and disaggregated per `temporal_mode` (`4 / 4 / 4`)**, preventing `explicit_version` hits from masking `implicit_current_state` failures (remembering `hybrid_rrf_3way` trailed `qps_l0` by `-0.235 nDCG@10` on `revision_supersession` in `H0-SCALE`).

---

## 3. Decoupled Evaluation Planes: Ranking vs. Evidence Sufficiency & Abstention (Reconciliation Item 3)

Ranking metrics alone failed to catch incomplete multi-hop packets in `H0-SCALE`: despite `0.605–0.647` `nDCG@10`, complete curated witness sets inside the `1,500`-token budget occurred on only **`8/24 (33.3%)`** queries for `hybrid_obligation_discovery` and **`10/24 (41.7%)`** for `hybrid_nli_modernbert` (`6–10` admitted spans, median `8.0`). H1 strictly separates:

- **Evaluation Plane A — Ranking Relevance (`1,500`-token budget + top-10):**
  - `nDCG@10`, `Recall@10`, `MRR@10`, `packed_budget_1500_ndcg`, `packed_budget_1500_recall`.
- **Evaluation Plane B — Evidence Sufficiency, Defeater & Abstention:**
  - `WitnessSetComplete@1500tok` (`S1..S5`, `N = 60`): binary per-query exactness that **all** curator-required witness spans appear inside the admitted `1,500`-token packet.
  - `DefeaterRecall@1500tok` (queries with curator-registered caveats/superseding revisions, esp. `S5`): fraction of known defeaters/pain signals delivered inside the packed packet.
  - `FalseSufficiencyRate` (`S1..S6`): fraction of non-abstaining packets judged insufficient or misleadingly one-sided by blinded dual adjudicators because a mandatory witness or defeater was absent.
  - `AbstentionAccuracy` (`S6`, `N = 12`) paired with `FalseAbstentionRate` (`S1..S5`, `N = 60`): prevents trivial "abstain everywhere" inflation.
  - Provenance separation (`authoritative_corpus_or_v3_graph` vs `experimental_inferred_only`), `0` inferred edges promoted.

---

## 4. Direct Sequential & Concurrent Latency Contract (Reconciliation Item 4)

The `53.84 ms` figure reported in `H0-SCALE` for `hybrid_rrf_3way` is reclassified as **`T_e2e_critical_path_est`** (a reconstructed max-channel + fusion estimate, `max(0.32, 53.34+0.40, 30.41) + 0.02 + 0.024`), **not** a directly measured concurrent execution. Under `H1-QUAL-v03`:

1. **`T_e2e_seq_measured` (Direct Sequential Wall Clock):** Single timer wrapping raw UTF-8 query -> sequential channel execution -> fusion/NLI -> `1,500`-token provenance packet (report `cold`, `warm p50 / p95 / p99 / max`).
2. **`T_e2e_conc_measured` (Direct Concurrent Wall Clock):** Single timer wrapping raw UTF-8 query -> genuinely concurrent channel execution (`qps_l0 || gemma300+ANN || wild02`) -> fusion/NLI -> `1,500`-token provenance packet, capturing true ORT thread-pool contention, synchronization, and allocator overhead.
3. **`T_e2e_critical_path_est` (Analytical Estimate Only):** Retained strictly as an explanatory breakdown formula alongside component telemetry (`T_dec`, `T_em`, `T_lex`, `T_ann`, `T_graph`, `T_fuse`, `T_nli`, `T_pack`), **forbidden from gating any latency target**.
4. **Engineering Target Separation (`E1`):** Non-NLI `H1-C1` / `H1-C2` `T_e2e_conc_measured` warm `p95 <= 150 ms` on single host CPU (`H1-C3` / `R0` tracked separately). Exceeding `E1` logs an engineering optimization gap without invalidating scientific Planes A/B.

---

## 5. Preserved Geometric Controls, Negative Results & Parked `v15cones` (Reconciliation Items 5 & 7)

All H0-SCALE geometric diagnostics are preserved intact:

1. **Mandatory Euclidean Baseline (`geom_cos_plus_depth_ctrl`):**  
   $$s_{\text{ctrl}}(q, d) = 0.72 \cos(q, d) + 0.28 \exp\!\bigl(-|\ln(1 + d_q) - \ln(1 + d_d)|\bigr)$$
   In `H0-SCALE`, `geom_cos_plus_depth_ctrl` achieved **`0.554` `nDCG@10`** (`MRR@10 = 0.695`, `3.901 ms` p50), outperforming Poincaré `geom_hybrid_interior` (`c = 1.0`: `0.526` `nDCG@10`, `MRR@10 = 0.625`, `12.299 ms` p50) by **`+0.028` `nDCG@10`** at **`3.15×` lower latency**. Any future manifold claim must beat `geom_cos_plus_depth_ctrl` with paired CIs on validated AST trees.
2. **Preserved Negative Geometric Results:**
   - `geom_lorentz_h4` (4D fold): `0.007` `nDCG@10`, `R@10 = 0.014`.
   - `geom_lorentz_full_769d`: `0.244` `nDCG@10`, `R@10 = 0.319` (`35×` above 4D fold, confirming dimensionality reduction loss, yet still `-0.234` below `0.478` unit cosine).
   - `Busemann` category centroids (`5` prototypes): `0 / 5,040` promotion-ready (`mean_margin = 0.0169`, `mean_entropy = 0.9998`).
   - `SiegelFinsler` (`target_count = 4,096`, `directed_edge_count = 6,275`): `0` violations across `3,505` AST `parent` pairs; `1,739 / 1,739` intra-level `"backbone"` sibling edges violated strict depth monotonicity (`hierarchy_depth(to) > hierarchy_depth(from)`).
3. **Parked Zero-Hit `v15cones` Configuration (Item 7):**
   - `geom_hopf_v15cones` (`ConeExecutor` with `ConeProfileId::Synthesis`, `ConeApex::QueryVector`, `ConeAxis::Vector`, `ConeLane::Anchor`, `strict_lane_filter = false`, [`src/geometry.rs#L750-L764`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/src/geometry.rs#L750-L764)) recorded **`0` hits across `28 / 28` queries (`10,748` aperture rejections)** in `H0-SCALE`.
   - **Disposition:** Excluded/parked from H1 confirmatory evaluation. Re-admission requires an independent DEV aperture/axis diagnostic patch demonstrating non-zero recall prior to any future protocol revision.

---

## 6. Authoritative V3 Graph Reachability Ledger (Reconciliation Item 6)

Dividing retained V3 node count by span count (`25 / 5,040 = 0.50%`) conflates summary node count with graph reachability and hides linkage sparsity. Every H1 corpus snapshot MUST emit this exact **5-metric Reachability Ledger**, initialized from our verified `H0-SCALE` audit:

| Reachability Metric | H0-SCALE Measured Value | Interpretation |
|---|---|---|
| Retained non-self non-custody V3 nodes (`edge-connected`) | `25` (`15` edge-connected across `13` edges; `13/13` endpoints inside corpus) | Small summary overlay (`10` isolated V3 nodes). |
| Corpus docs carrying `kammi_graph_id` (`with >= 1 edge`) | `25 / 469 = 5.33%` (`15 / 469 = 3.20%` with active edges) | Exclusively the 25 synthetic `kammi_v3_graph` docs. |
| Prose corpus docs matched by normalized `source_uri` to a V3 node | `4 / 469 = 0.85%` (`17` prose spans; `18/25` V3 nodes had non-empty `source_uri`) | Path-resolution gap left `99.15%` of corpus docs unlinked in V3. |
| Total 1-hop V3-reachable spans (`direct V3 + URI-linked prose`) | `42 / 5,040 = 0.83%` (`25` direct + `17` linked prose; **`15 / 5,040 = 0.30%`** traversed via `hybrid.rs` `kammi_graph_id` edges) | Explains why `hybrid_rrf_v3graph == hybrid_rrf_multi = 0.625` in `H0-SCALE`. |
| Answerable query gold reachability (`>= 1 gold` / `complete witness`) | `2 / 24 = 8.3%` queries (`3 / 59` gold spans; `0 / 24` complete-witness reachable) | Graph traversal cannot materially move H1 metrics unless prose-to-V3 edge wiring increases cleanly without synthetic leakage. |

---

## 7. Reconciled 72-Query Design, Empirical Variance Audit & Decision Rules (Reconciliation Item 9)

### 7.1 Blinded Fresh Evaluation Packet (`N = 72`)

- **Contamination Firewall:** `0` overlap with H0 (`dev_queries_h0.json`, 20 queries), H0-SCALE (`dev_queries_h0_scale.json`, 28 queries), or consumed panels (`BEIR`, `WILD`, `Flight 01`, `E012`, `FF`, `FAS`, `JEV`, `WTNS-004..008`). Automated fail-closed custody/secret/blocked-token rejection runs before indexing and query scoring.
- **Balanced 6-Stratum Structure (`60` Answerable + `12` Abstention Controls):**
  - `S1_exact_id_symbol` (`12`): identifiers, constants, flags, SHA/domain invariants.
  - `S2_semantic_paraphrase` (`12`): semantic paraphrases lacking canonical lexical terms.
  - `S3_cross_campaign_synthesis` (`12`): evidence spanning `>= 2` distinct campaigns/documents.
  - `S4_multi_hop_obligation` (`12`): conditional/comparative questions requiring `>= 2` independent evidence clauses.
  - `S5_revision_temporal` (`12`): split strictly `4` `explicit_version` + `4` `historical_as_of` + `4` `implicit_current_state`, with explicit `superseded_span_ids` and `defeater_span_ids`.
  - `S6_abstention_negative_control` (`12`): `4` missing-witness + `4` excluded/out-of-scope + `4` false-premise contradiction probes (must abstain rather than assert sufficiency).

### 7.2 Empirical Sample-Size & Variance Validation (Retracting `v02`'s `SD <= 0.10` Assumption)

Computing exact per-query paired differences across `H0-SCALE`'s `N_ans = 24` answerable queries falsifies `H1-QUAL-v02`'s prior `SD <= 0.10` variance assumption (`0.26–0.33` observed unstratified SD for `hybrid_rrf_3way` vs incumbents, driven by opposite-sign family effects across `vocabulary_gap` vs `revision_supersession`):

| Pairwise Contrast (`H0-SCALE`, `n=24`) | Obs. `mean Δ nDCG@10` | Unstratified `SD` | Within-Family `SD` | `N=60` 80% Power MDE (Unstrat / Strat) | `N=60` Strat. Holm-5 MDE | Required `N_ans` (80% pwr, `Δ=0.05` Unstrat) |
|---|---:|---:|---:|---:|---:|---:|
| `H1-C1 (3-way RRF)` vs `qps_l0` | `+0.0768` | `0.2991` | `0.2578` | `0.1082 / 0.0932` | `0.1137` | `281` (`N=60` pwr at obs `+0.0768` = `51% / 64%`) |
| `H1-C1` vs `qps_revc_frozen_k8` | `+0.0827` | `0.3025` | `0.2602` | `0.1094 / 0.0941` | `0.1148` | `288` |
| `H1-C1` vs `exact_gemma300_q4` | `+0.1682` | `0.2643` | `0.2364` | `0.0956 / 0.0855` | `0.1043` | `220` (`N=60` pwr at obs `+0.1682` > `99%`) |
| `H1-C1` vs `exact_jina_v5_nano_q4f16` | `+0.1810` | `0.2948` | `0.2654` | `0.1066 / 0.0960` | `0.1171` | `273` (`N=60` pwr at obs `+0.1810` > `99%`) |
| `H1-C1` vs `pair_qps_l0_plus_gemma_exact` | `+0.0507` | `0.1175` | `0.1213` | `0.0425 / 0.0439` | `0.0535` | `44` |
| `H1-C1` vs `pair_qps_l0_plus_jina_exact` | `+0.0910` | `0.1882` | `0.1931` | `0.0681 / 0.0698` | `0.0852` | `112` |
| `H1-C1` vs `hybrid_reciprocal_expansion` | `+0.0382` | `0.1238` | `0.1246` | `0.0448 / 0.0451` | `0.0550` | `49` |
| `H1-C1` vs `hybrid_obligation_discovery` | `+0.0413` | `0.1500` | `0.1524` | `0.0543 / 0.0551` | `0.0672` | `71` |
| `H1-C1` vs `wild01` | `+0.0573` | `0.2980` | `0.1799` | `0.1078 / 0.0651` | `0.0794` | `279` (unstrat) / `102` (strat) |
| `H1-C1` vs `wild02` | `+0.1097` | `0.3266` | `0.2577` | `0.1182 / 0.0932` | `0.1137` | `336` |
| `R0 (hybrid_nli_modernbert)` vs `H1-C1` | `+0.0016` | `0.1317` | `0.1341` | `0.0476 / 0.0485` | `0.0591` | `55` |

- **Protocol Consequences of This Variance Audit:**
  1. **Retain `N = 72` (`60` answerable + `12` abstention) cleanly with Stratified Inference:** Using family-stratified paired BCa bootstrap (`10,000` resamples within `S1..S5`) and stratified sign-flip permutation cuts variance modestly (`SD_within = 0.258` vs `0.299` vs `qps_l0`), yielding `>= 99%` power against dense incumbents (`exact_gemma300_q4`) and `80%` power for `Δ >= 0.044–0.055` against correlated hybrids (`pair_qps_l0_plus_gemma_exact`, `hybrid_reciprocal_expansion`, `R0`), while yielding **`~51–64%` power** for `+0.077` against `qps_l0` if `S5` revision drag (`-0.235` in H0-SCALE) persists.
  2. **Explicit Two-Outcome Distinction:** An aggregate `nDCG@10` lift over `qps_l0` whose stratified 95% CI spans `0` MUST be classified **`INCONCLUSIVE_UNDERPOWERED`** (requiring expanded `N_ans = 120`, i.e., `24`/family, or verified temporal-revision engineering via Track B before re-qualification) — never rounded up to `PASS`.
  3. **`S6` Exact Binomial Precision (`N = 12`):** Report exact Clopper-Pearson 95% CIs (`12/12 = 100.0% [73.5%, 100.0%]`, `11/12 = 91.7% [61.5%, 99.8%]`, `10/12 = 83.3% [51.6%, 97.9%]`) plus paired McNemar exact tests comparing `H1-C3` against `H1-C1` and `R0`.

### 7.3 Pre-Declared Comparison Families & Terminal Decision Rules

All family-level (`S1..S5`, plus `S5` temporal sub-modes) raw denominators and paired 95% CIs MUST be reported alongside aggregates.

1. **Family `F1` — Primary Confirmatory Effectiveness (`k = 2`, Holm-Bonferroni `alpha_FW = 0.05`, family-stratified):**
   - Test 1: `H1-C1` vs `B0 (qps_l0)` on `nDCG@10` and `WitnessSetComplete@1500tok`.
   - Test 2: `H1-C1` vs `B3 (exact_gemma300_q4)` on `nDCG@10` and `WitnessSetComplete@1500tok`.
   - Non-inferiority check on `S1_exact_id_symbol` (`n = 12`): observed `delta nDCG@10(H1-C1 - qps_l0) >= -0.02` and `delta R@10 >= -0.03`.
2. **Family `F2` — Compression Equivalence (`H1-C2` vs `H1-C1`, Hard Fail-Closed):**
   - `100%` admitted-candidate exact score parity (`0` inversions beyond `1e-6`), `ShortlistRecall@10 vs Exact >= 0.980`, `nDCG@10 vs Exact >= 0.990`, and `|nDCG@10(H1-C2) - nDCG@10(H1-C1)| <= 0.005`.
3. **Family `F3` — Bounded Post-Pack NLI Adjudication & Comparative Hybrids (Holm-Bonferroni Adjusted):**
   - **F3a (`H1-C3` Sufficiency & Calibration Confirmatory Check):** Compare calibrated `H1-C3` vs `H1-C1` and vs `R0 (hybrid_nli_modernbert)` on `FalseSufficiencyRate`, `DefeaterRecall@1500tok`, `S6 AbstentionAccuracy`, `S1..S5 FalseAbstentionRate`, and measured `T_e2e_conc_measured`.
   - **F3b (`H1-C1` Incremental Comparative Family, `k = 6` vs `S0..S5`):** `wild01`, `wild02`, `pair_qps_l0_plus_gemma_exact`, `pair_qps_l0_plus_jina_exact`, `hybrid_reciprocal_expansion`, `hybrid_obligation_discovery` (`family-wise alpha = 0.05`, reporting every adjusted $p$-value and stratified CI without cherry-picking).
4. **Hard Fail-Closed Integrity Gate (`S3`):**
   - `0` custody/secret/consumed-panel leaks; `0` inferred edges promoted to authoritative provenance; bit-for-bit reproducible `blake3` index manifests.
5. **Terminal Dispositions (`Exactly One`):**
   - **`PASS`:** `S3` integrity passes, `F2` compression equivalence passes, `F1` beats `B3` and beats or meets non-inferiority+sufficiency gates vs `B0` at adjusted `p < 0.05` (with no hidden family collapse concealed behind aggregates), and `F3a` passes if `H1-C3` is co-nominated.
   - **`INCONCLUSIVE_UNDERPOWERED`:** `S3` clean and point estimates favor `H1-C1`, but `F1` vs `B0` CI crosses `0` due to `N=60` heterogeneity; withholds promotion and authorizes sample-size expansion only on new Owner GO.
   - **`FAIL`:** Integrity violation (`S3`), compression fidelity failure (`F2`), identifier precision regression on `S1_exact_id_symbol` (`delta R@10 < -0.03`), or statistically clear inferiority to simpler baselines (`B0`, `S0..S5`). Preserve all receipts without retuning.
   - **`PRE_INFERENCE_INTEGRITY_STOP`:** Corpus eligibility, `H1-C3` DEV calibration lock, or blinding fails before inference.
