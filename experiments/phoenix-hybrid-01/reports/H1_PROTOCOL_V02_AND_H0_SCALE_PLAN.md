# PHOENIX-HYBRID-01 · Expanded-Corpus Development Plan (`H0-SCALE`) & Revised H1 Qualification Protocol (`H1-QUAL-v02`)

**Status:** **`PROPOSED_FOR_DUAL_SCIENTIST_REVIEW_AND_OWNER_GO`**
**Lineage:** Bound to frozen **Flight H0** (`H0_DEVELOPMENT_ASSEMBLY_ACCEPTED_NO_PROMOTION`), commit `4daf48d04c9930255f2df05139f97343cc0c0f04`
**Boundaries:** H0 files remain immutable. Execution of `H0-SCALE` requires corpus-eligibility approval; execution of `H1` requires separate Owner GO. No production migration, RevC reopening, Custody V02 modification, or consumed-panel (`BEIR`, `WILD`, `Flight 01`, `E012`, `FF`, `FAS`, `JEV`, `WTNS`) reuse is authorized.

---

## 1. Frozen H0 Evidence Binding & Timer Boundary Reconciliation

All Flight H0 artifacts inside [`experiments/phoenix-hybrid-01/`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01) remain preserved byte-for-byte without modification:

| Frozen H0 Artifact | Role | Bytes | SHA-256 |
| :--- | :--- | ---: | :--- |
| `corpus/authorized_corpus.json` | 79 docs / 364 sections / 507 spans | 952,957 | `8c74f65593085e6c3016a5be0d0696af4f8c2c4ba6ccca843661650119ea9aef` |
| `queries/dev_queries_h0.json` | 20 H0 developmental queries (DEV-ONLY) | 10,396 | `ed6b9271e778f3425ad68063038e1dceac648abf2e45fc4374c104af77d74a71` |
| `reports/INITIAL_DEV_REPORT.md` | H0 developmental report | 14,063 | `373970bd2a03af75c855733cd9d0e551df3fdd3a41b910070ee2ecd17eef7645` |
| `reports/PROPOSED_H1_PROTOCOL.md` | Initial v01 H1 draft (preserved unmodified) | 4,055 | `471282497b7634946abeb3677b9d10a90ed9de4599d380c2aa366a80f66e9972` |
| `reports/CONSOLIDATED_RECEIPT.json` | H0 machine-readable receipt | 4,740 | `20256056e3c604bb35289ff2c1e30751967a940c96e424d0df08d4a4c3bee924` |
| `reports/all_methods_comparison.json` | 47-method dev benchmark metrics | 83,232 | `dd9f674c75e439c8a6f2f82d89dceb03bfdc4aa365f61a415f794837dd3c22df` |

### 1.1 Reconciled H0 Timing Audit (Source-Verified)

Source inspection confirms exact timer scopes in H0 ([`src/hybrid.rs#L525-L613`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/src/hybrid.rs#L525-L613)):
1. **`hybrid_obligation_discovery` (`cold = 103.93 ms`, `warm p50 = 0.847 ms`):** Timed **only** post-acquisition clause QPS lookup + dense dot-scoring against pre-embedded `subq_vecs` + merge over already-materialized `v3graph_map`. Model loading and batched ORT embedding of unique sub-queries happened before the loop, and upstream channel latency (`Gemma query ~50.59 ms p50`, `Jina query ~32.31 ms p50`, `QPS L0 0.100 ms`, `Unlocked RevC 0.265 ms`, `wild-bridge JSON IPC 12.48 ms p50`) was reported separately.
2. **Mandatory Three-Tier Timer Contract (enforced in `H0-SCALE` and `H1`):**
   - **`T_fuse`**: Score fusion, RRF/obligation aggregation, and 1,500-token evidence packing over prepared candidate lists.
   - **`T_acquire` (component vector)**:
     - `T_decompose` (query protection analysis + obligation clause extraction)
     - `T_embed_main` and `T_embed_subq` (ORT query & sub-query forward pass)
     - `T_lexical` (QPS L0 / RevC compile & merge)
     - `T_ann` (Exact `.phxe1`, `TurboQuant` raw / rerank, `PHXANN2` HNSW, CPU LSH)
     - `T_graph` (Kammi V3 1-hop + `WILD-01`/`WILD-02` graph solve — eliminating subprocess stdio JSON overhead OR timing IPC separately)
     - `T_nli` (optional `ModernBERT-NLI` cross-encoder batch pass)
   - **`T_e2e` (Full Query-to-Context Wall Clock)**: Uncached cold/warm `p50 / p95 / p99 / max` from raw UTF-8 query input to final provenance-tagged, 1,500-token-packed context packet.

---

## 2. Part I — Expanded-Corpus Development Plan (`H0-SCALE`)

Scientist 2 designates **`H0-SCALE`** as an intermediate developmental scaling flight **prior** to confirmatory `H1`. Its goal is to characterize retrieval behavior, index scaling, duplicate/revision collision, geometric controls, and true uncached latency on an expanded corpus derived from the `8,078`-artifact / `310 MB` Kammi Library inventory.

### 2.1 Library Inventory & Pre-Indexing Eligibility Gate (Amendment 10)

Verified from [`lab-library-qualification-receipt-v01.json`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-link-v01/receipts/lab-library-qualification-receipt-v01.json) and [`kammi-link-library/src/lib.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-link-v01/crates/kammi-link-library/src/lib.rs#L779-L803):
- Existing LabLibrary SQLite store (`library_artifacts`, `library_fts`) holds **`8,078` indexed rows** across **`209` campaigns** totaling **`310,527,214 B`** (`docs: 205 / 13,977,099 B`; `experiments: 6,403 / 282,485,643 B`; `preservation: 1,470 / 14,064,472 B`), with `0` leaked blocked rows and hard `custody:*` rejection (`-32003`).
- **`8,078` is an inventory, NOT an automatic scientific corpus.** Before any extraction, embedding, or indexing occurs in `H0-SCALE`, an offline immutable exporter builds `corpus/h0_scale_corpus.json` and `corpus/h0_scale_exclusions.json` from a read-only SQLite snapshot + live Kammi V3 non-custody export under five mandatory filters:
  1. **Security & Custody Hard-Fail Check:** Reject any `custody*`, `.kammi-dev`, `C:\ProgramData\KammiV3`, token files, or regex secret hits prior to reading full bytes.
  2. **Consumed-Panel Quarantine Extension:** Unlike general agent lookup, `H0-SCALE` explicitly strips every artifact whose `rel_path`, `campaign`, or `sha256` belongs to consumed evaluation suites (`BEIR`, `WILD` query/qrel JSONs, `Flight 01`, `E012`, `FF`, `FAS`, `JEV`, `WTNS-004..008` qualification packets/answers).
  3. **Artifact-Type & Telemetry Triage:** Split `8,078` candidates by extension/structure:
     - **Tier 1 (Prose & Spec Markdown/Text):** `.md`, `.txt` research notes, architectures, closeouts, pain signals;
     - **Tier 2 (Structured Receipts / Manifests):** small `.json` / `.toml` summary/contract files (`<= 32 KiB`, non-array-dump);
     - **Excluded Telemetry Noise:** multi-thousand-line per-sample eval traces, raw CSV shard tables, machine-generated cache logs (`exclusion_reason` recorded cleanly).
  4. **Exact Deduplication & Version Clustering (Measured Variable):**
     - Collapse identical `sha256` files across `docs`, `experiments`, and `preservation` into one canonical artifact with an `alias_uris` provenance array.
     - Group near-duplicate filename/version stems (`*-v01`, `*-v02`, `draft` vs `final`, pain-signal updates) under a shared `revision_group_id` with extracted timestamp/version ordinal so **supersession and revision collisions** are directly measurable rather than hidden.
  5. **True AST/Heading Hierarchy Extraction (Fixes H0's 383 Synthetic Violations):**
     - [`src/geometry.rs#L656-L667`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/src/geometry.rs#L656-L667) previously chained sequential chunks `prev -> curr` as `"parent"`, generating `383/441` hierarchy violations when headings reset from `h3` back to a sibling `h2`.
     - In `H0-SCALE`, span graph construction maintains an **ATX heading ancestor stack**: `parent_span_id` points strictly to the nearest preceding **strictly shallower heading (`level < child.level`)** or document root, while same-level transitions are typed `sibling` edges — never synthetic `"parent"` edges.

### 2.2 `H0-SCALE` Experimental Matrix & Scaling Measurements

Execute all retained H0 configurations at the true expanded corpus span count ($N_{\text{spans}}$ measured from eligibility filter output):
- **Retained Comparators:** `QPS V2.01 (L0)`, `Frozen RevC (k_lock=8)`, `Unlocked RevC (k_lock=0)`, `Exact Gemma300`, `Exact Jina v5 Nano`, `Exact BGE-small` (diagnostic reference), `WILD-01`, `WILD-02`, `QPS + Jina`, `Three-way RRF`, `Reciprocal Expansion`, `Authoritative V3 Graph Hybrid`, **`Hybrid Obligation Discovery` (Primary)**, `ModernBERT NLI`.
- **Compression & ANN Backends at Scale:** Measure build time, `.phxq1` bytes, backing `.phxe1` bytes, combined footprint, resident RAM, exact `ShortlistRecall@10`, `nDCG@10 vs Exact`, Top-1 agreement, and crossover latency vs linear `.phxe1` SIMD across:
  - `Exact .phxe1`
  - `TurboQuant 2-bit raw` & `TurboQuant 2-bit + .phxe1 exact rerank (top-32, top-64)`
  - `TurboQuant 4-bit raw` & `TurboQuant 4-bit + .phxe1 exact rerank (top-32, top-64)`
  - `PHXANN2 mmap HNSW` (`ef_search = 64, 128`, `SphereCosine` and `HybridInterior`, strictly labeled DiskANN-ready HNSW, non-Vamana)
  - `CPU 16x8 LSH + f64 exact rescore` (preserving `vector-wgpu-kernel` offline `bit-set v0.10.0` blocker; optionally sweep 24-band LSH / tuned bits to check 768-d recall recovery).
- **Geometric Retrieval Controls (Amendment 8 & Section 4):**
  - **Ordinary Depth-Weighted Cosine Control (`geom_cos_plus_depth_ctrl`):**
    $$s_{\text{ctrl}}(q, d) = \alpha \cos(q, d) + (1 - \alpha)\, h_{\text{ord}}(q, d), \qquad h_{\text{ord}}(q, d) = \exp(-\beta\,|\text{depth}(q) - \text{depth}(d)|)$$
    matched across identical weights $(\alpha = 0.72)$ and normalized heading depths used by `HybridPointMetric` (`geom_hybrid_interior`), isolating hyperbolic manifold contribution from linear structural information.
  - **Full-Dimensional Lorentz Control (`geom_lorentz_full_dim`):** Evaluate `AnnMetric::Lorentz(LorentzMetric::new(c))` in full $(d+1) = 769$ dimensions alongside 4D-folded `LorentzForest` to test whether loss was dimensionality reduction rather than hyperboloid geometry.
  - **Validated Hierarchy Edges Only:** Evaluate `evaluate_relation_cone` and `Siegel-Finsler` strictly over true heading-stack parent edges and Kammi V3 typed edges.
- **Scale & Collision Dev Cohort (Diagnostic Only):** Author 25–30 `H0-SCALE` diagnostic queries targeting cross-campaign collisions, superseded versions, near-duplicate closeouts, and needle-in-a-haystack spans across $N_{\text{spans}}$ (quarantined separately from both H0's 20 queries and future H1 queries).

---

## 3. Part II — Revised H1 Scientific Qualification Protocol (`H1-QUAL-v02`)

Supersedes draft `PROPOSED_H1_PROTOCOL.md` (which remains frozen in `reports/`) and incorporates all 10 dual-scientist protocol amendments before any Owner GO.

### 3.1 Frozen System Configurations & Two-Tier Comparison Design (Amendments 1, 2)

Prior to H1 execution, commit exact SHA-256 hashes for binary, weights, prompt prefixes, RRF constants (`k=30`), NLI blend weights, and token-packer code:
- **Primary Candidate (`H1-C1`):** `hybrid_obligation_discovery` (`revc_unlocked_k0` + `exact_gemma300` + `exact_jina_v5` + `wild01` + `wild02` + bounded 1-hop authoritative Kammi V3 boost + batched clause obligation discovery).
- **Compressed Serving Candidate (`H1-C2` + Exploratory `H1-C2-raw2b` / `H1-C2-raw4b`):** `H1-C1` backed by `tq4_rerank32` (`.phxq1` 4-bit + exact `.phxe1` top-32 rerank) and `PHXANN2`, plus raw 2-bit / 4-bit quantized arms preserved independently.
- **Semantic Adjudication Arm (`H1-C3`):** `H1-C1` + bounded top-20 `modernbert_nli_q4f16` (`0.62 * rrf_norm + 0.38 * (entailment - 0.30 * contradiction)`).
- **Mandatory Two-Tier Comparators:**
  - *Tier 1 (Incumbents & Single Channels)*: `B0: qps_l0`, `B1: qps_revc_frozen_k8`, `B2: revc_unlocked_k0`, `B3: exact_gemma300`, `B4: exact_jina_v5`.
  - *Tier 2 (Stronger Simpler Hybrids & Graphs)*: `S0: wild01`, `S1: pair_qps_l0_plus_jina_exact`, `S2: hybrid_rrf_3way`, `S3: hybrid_reciprocal_expansion`, `S4: hybrid_rrf_v3graph`.

### 3.2 Blinded Fresh Query Curation, Sample Size & Multiplicity Policy (Amendment 1)

1. **Zero Overlap:** All 20 `dev_queries_h0.json` queries and all `H0-SCALE` tuning queries are excluded from `H1`. Consumed panels (`BEIR`, `WILD`, `Flight 01`, `E012`, `FF`, `FAS`, `JEV`, `WTNS`) remain quarantined.
2. **Blinded Independent Curation ($N = 72$ Queries across 6 Equal Strata, 12 each):**
   An independent curator (blind to H0 per-query channel errors) constructs `72` queries paired with adjudicated complete witness sets and known defeater lists over the frozen `H0-SCALE` authorized corpus:
   - `S1_exact_id_symbol` (12): identifiers, constants, flags, SHA/domain-prefix invariants;
   - `S2_semantic_paraphrase` (12): conceptual paraphrases avoiding canonical terminology;
   - `S3_cross_campaign_synthesis` (12): facts split across 2+ distinct research campaigns/V3 nodes;
   - `S4_multi_hop_obligation` (12): comparative or conditional claims with >=2 mandatory clauses;
   - `S5_contradiction_supersession` (12): active specifications paired with pain signals, rollbacks, or newer revisions acting as defeaters;
   - `S6_abstention_negative_control` (12): plausible queries whose required witness is genuinely absent or excluded (must abstain cleanly rather than fabricate sufficiency).
3. **Sample-Size Justification & Multiplicity Control:**
   - Across $N = 60$ answerable queries (`S1..S5`, plus 12 control queries in `S6`), paired bootstrap (`10,000` resamples, query-cluster BCa 95% CIs) achieves `> 85%` power (two-sided $\alpha = 0.05$) to detect an incremental `nDCG@10` lift of `+0.04` assuming observed paired difference SD $\le 0.10$.
   - **Pre-declared Multiplicity Policy:** Split confirmatory testing into two ordered hypothesis families (no post-hoc cherry-picking across the 47 H0 variants):
     - *Primary Claim (`H1-A`)*: Does `H1-C1` outperform best single-channel incumbent `max(B0, B3, B4)` on `nDCG@10` and `WitnessSetComplete@1500tok`? Tested once at $\alpha = 0.05$.
     - *Incremental Claim (`H1-B`)*: Does `H1-C1` outperform each retained simpler hybrid (`S0..S3`) and does `H1-C3` improve contradiction/defeater fidelity over `H1-C1`? **Holm-Bonferroni step-down correction** across the family of `k = 5` pairwise tests (`family-wise alpha = 0.05`), reporting adjusted $p$-values and 95% CIs for every comparator!

### 3.3 Common Budget & Evidence Sufficiency Gates (Amendments 4, 5)

Every arm is evaluated strictly over the **identical `1,500`-token packed output context budget** ([`budget_truncate_spans`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/src/eval.rs#L112-L130)), scored by blinded dual adjudicators:

1. **`WitnessSetComplete@1500tok`:** Fraction of `S1..S5` queries where **all** curator-defined mandatory witness elements appear inside the packed 1,500-token context (strictly separates getting *one* relevant chunk from delivering the *whole* answer).
2. **`ContradictionDefeaterRecall@1500tok`:** Fraction of known caveats, pain signals, or superseding revisions (especially `S5`) delivered inside the packed budget alongside the primary claim.
3. **`FalseSufficiencyRate`:** Fraction of non-abstaining system packets judged insufficient or misleadingly one-sided because a required witness or defeater was omitted while confidence/top score appeared high.
4. **`AbstentionAccuracy` (`S6` negative controls + unanswerable probes):** Explicit insufficiency / abstention detection rate when mandatory evidence is missing vs false abstention on answerable queries.
5. **Standard IR Metrics (`Recall@10`, `nDCG@10`, `MRR@10`) + Complete Provenance Integrity:** `100%` unambiguous distinction between `authoritative_corpus_or_v3_graph` and `experimental_inferred_only`; `0` inferred edges promoted.

### 3.4 Reconciled Compression & Rerank Fidelity Thresholds (Amendments 6, 7)

1. **Admitted-Candidate Exactness Invariant (Hard Invariant):** For any candidate shortlist produced by `.phxq1` or `PHXANN2`, rescoring against backing `.phxe1` vectors MUST achieve **100% exact score order parity** among all admitted candidates (`0` unexplained inversions outside IEEE-754 tie tolerance `<= 1e-6`).
2. **Shortlist Miss Accounting (Explicit Measurement):** Report exact missing Top-10 neighbors (`1 - ShortlistRecall@10`) separately from rank-order loss caused by those missing neighbors (`nDCG@10 vs Exact`).
3. **Locked H1-C2 (`tq4_rerank32` / `PHXANN2`) Fidelity Gate:**
   - `ShortlistRecall@10 vs Exact >= 0.980`
   - `nDCG@10 vs Exact >= 0.990`
   - `Top-1 Exact Agreement >= 0.950`
   - `tq2_rerank32` and `tq2/4_raw` remain measured arms under identical accounting; if `tq4_rerank32` beats `0.98 / 0.99` on `H0-SCALE`, keep 4-bit as the primary compressed backend while recording 2-bit shortlist-size (`k_cand = 64/128`) sensitivity.

### 3.5 Separation of Scientific Capability vs Engineering Objectives (Amendment 9)

| Evaluation Plane | Metric / Check | Gate Status in H1 |
| :--- | :--- | :--- |
| **Scientific Gate S1 (vs Incumbent)** | `H1-C1` beats `B0..B4` (`nDCG@10` + `WitnessSetComplete@1500tok`, $\alpha = 0.05$) & non-inferior on `S1_exact_id_symbol` (`delta nDCG >= -0.02`) | **Confirmatory Pass/Fail** |
| **Scientific Gate S2 (Incremental Machinery)** | `H1-C1` Holm-Bonferroni comparison vs `S0..S3` + sufficiency (`WitnessSetComplete`, `DefeaterRecall`, `FalseSufficiencyRate`, `Abstention`) | **Confirmatory Claim Separation** (distinguishes genuine gain from simpler fusion) |
| **Scientific Gate S3 (Compression & Security)** | `100%` admitted-set exactness, `ShortlistRecall@10 >= 0.98`, `0` custody/secret/consumed-panel leaks, `0` mislabeled inferred edges | **Hard Fail-Closed Gate** |
| **Scientific Gate S4 (Geometric Control)** | `HybridInterior` vs cosine + `h_ord` control evaluated with paired CIs on true heading-tree edges | **Diagnostic Scientific Gate** |
| **Engineering Target E1 (Runtime Envelope)** | Non-NLI `H1-C1/C2` `T_e2e` warm `p95 <= 150 ms` on single host CPU; complete component breakdown (`T_fuse`, `T_acquire`, `T_e2e`) reported; `H1-C3` (`ModernBERT NLI`) tracked separately | **Engineering Objective Only** (exceeding 150 ms records an engineering optimization gap, NOT suppression of a scientific capability gain) |

---

## 4. Phased Readiness Sequence & Stop Boundary

1. **Current Gate (Done):** H0 frozen (`H0_DEVELOPMENT_ASSEMBLY_ACCEPTED_NO_PROMOTION`).
2. **Next Authorized Step (Requires Dual-Scientist Agreement on §2):** Build the `H0-SCALE` corpus eligibility exporter over the `8,078`-artifact Library manifest, wire the 3-tier latency timers, cosine+depth geometric control, and heading-tree AST parser, and run `H0-SCALE` developmental measurement.
3. **Final Qualification Gate (Requires Separate Owner GO):** Freeze `H1-C1/C2/C3` checksums + blinded `72`-query packet and execute `H1-QUAL-v02` once.
