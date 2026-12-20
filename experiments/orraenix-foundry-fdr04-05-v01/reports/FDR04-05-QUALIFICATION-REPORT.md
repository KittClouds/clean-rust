# ORRÆNIX Foundry FDR-04/05 · Unified Code Retrieval Qualification Report

**Campaign:** `orraenix-foundry-fdr04-05-v01`
**Authority Status:** `proposed`
**Qualification:** `HOLD` (exploratory evaluation; non-promoted)
**Review Discipline:** `exploratory_ai_only`
**Workspace:** `C:\code land\clean-rust\experiments\orraenix-foundry-fdr04-05-v01`
**Live Neural Transducer:** `phoenix-embed/jina-embeddings-v5-text-nano-retrieval` (`\\.\pipe\orraenix-r03-first-breath-v01`, `dim=768`, CUDA RTX 3080, config SHA `61d7b3f6f0caed246b213f2e2e15782ed9222ca5c4f79a9c9f34479743d70910`)

---

## 1. Executive Summary & Answers to Section 14 Scientific Questions

FDR-04/05 integrates ORRÆNIX's native retrieval organs—**Chrysalis** (`incremental-fst`), **Dragonfly** (`dragonfly-lev-chrysalis`), **GENESIS** (code-aware BM25F `bm25f-code-v1`), **First Breath + The Plug** (Jina v5 Nano RTX 3080 + 4-bit TQ4), and **Context Weaver / Live ACL**—directly over **FDR-02** and **FDR-03**.

Evaluating `E0`–`E5` across `2,154` code units (`6` first-party worktrees) and `R0`–`R8` across a stratified `1,000`-query benchmark (`DEV=443`, `SELECT=283`, `STRESS=274`, `10` query families) plus full-estate scaling over **`63` roots / `26,305` unique Rust+Python files / `416,662` symbols** answers all five questions from Section 14 directly:

1. **How much can we retrieve without loading a neural model?**
   `R3_exact_lexical` (Chrysalis + GENESIS `bm25f-code-v1`, **0% neural execution**, `3.148 ms` p95) achieves **`96.63%` Recall@10 (`89.37%` Recall@1, `0.9208` nDCG@10)** across all non-absent families, including **`100.0%` Recall@10 on exact identifiers, natural-language doc-grounded queries, cross-repo queries, historical revisions, confusable qualified symbols, and test discovery**. Adding Dragonfly fuzzy matching handles misspelled identifiers cleanly without neural execution (`chrysalis_approx_p95_ms = 2.751 ms` at 506K keys).
2. **Where does the optimized Jina embedder recover implementations that lexical retrieval misses?**
   Semantic retrieval excels on **misspelled identifiers (`95.0%` vs `63.0%` R1 lexical Recall@10)** and **partial/abstract mechanism queries (`R4_lexical_semantic` reaches `98.0%` vs `96.0%` R1 on algorithm/mechanism discovery, and `96.0%` vs `89.0%` on partial identifiers)**.
3. **Which structural representation produces the best semantic retrieval?**
   **`E1_sig_and_doc` (Language + Kind + Qualified Name + Signature + Documentation only)** decisively wins on both quality and compute: **`Recall@1 = 86.0%`, `Recall@10 = 100.0%`, `nDCG@10 = 0.9234`** in **`1,085.6 ms`**, beating raw source `E0` (`69.5%` R@1, `0.8133` nDCG, `4,809.7 ms`) by **`+16.5` points Recall@1** at **`4.4×` lower GPU cost**, and keeping `100.0%` parity between **TQ4 (`388 B/vec`)** and `f32`.
4. **How frequently can we avoid neural execution without sacrificing retrieval quality?**
   **`65.3%` of all queries** under **`R7_adaptive`** (`neural_executed_pct = 34.7%`), while achieving the **highest overall `Recall@1` (`95.47%`)**, `99.37%` Recall@10, and **`0.9666` nDCG@10** (virtually tied with full all-lane `R6_all_with_approx` at `0.9682` nDCG@10) with **`5.7×` lower p95 latency (`6.296 ms` vs `36.132 ms`)**.
5. **What is the cheapest acquisition policy preserving the best observed results?**
   **`R7_adaptive`** backed by **Chrysalis Exact/Normalized + Dragonfly Typo Escalation + GENESIS `bm25f-code-v1` + lazy `E1_sig_and_doc` First Breath TQ4**—keeping the neural runtime idle/unloaded on `R0`/`R1`/`R3` and escalating to Jina only when exact+lexical confidence is low or queries are multi-term natural language.

---

## 2. Campaign Gate Matrix (`Camp 04/05-00` .. `04/05-11`)

| Camp | Deliverable | Status | Verification Evidence |
|---|---|---|---|
| `04/05-00` | Recover Chrysalis, Dragonfly, GENESIS, Plug & Weaver contracts + freeze population | **PASS** | Native paths verified; `6` worktrees, `2,154` rich units (`664` duplicates) |
| `04/05-01` | Establish `1,000`-query benchmark (`DEV=443`, `SELECT=283`, `STRESS=274`) | **PASS** | `10` query families incl. `50` absent negative controls & `50` historical pinned |
| `04/05-02` | Chrysalis sharded FST dictionary (`<= 180K` keys/shard) + `SymbolPosting` arrays | **PASS** | `506,810` keys across `3` shards on 416K symbols; `0.014 ms` p95 exact lookup |
| `04/05-03` | Dragonfly OSA radius `<= 2` approximate identifier acquisition | **PASS** | `99.0%` R@1 / `100.0%` R@10 typo recovery (`2.751 ms` p95 at 506K keys) |
| `04/05-04` | GENESIS `bm25f-code-v1` camelCase/snake tokenization + Raw vs PackedPruned | **PASS** | `416,662` docs / `21.83M` postings; `9.355 ms` p95 pruned vs `10.462 ms` raw |
| `04/05-05` | Live `PlugClient` Jina Nano RTX 3080 integration + passport BLAKE3 verification | **PASS** | `live_plug_jina_semantic_smoke_and_cache_reuse`; `6.30 ms` warm query eval p95 |
| `04/05-06` | `E0`–`E5` structural representation ablation on live GPU vectors | **PASS** | `E1_sig_and_doc` won (`86.0%` R@1, `100.0%` R@10, `0.9234` nDCG, `1.09 s`) |
| `04/05-07` | Content-addressed `VectorCache` reuse across duplicates & editions | **PASS** | `100%` unchanged pass-2 cache reuse; `705/2154` cross-repo body reuse in `E1` |
| `04/05-08` | `R0`–`R8` hybrid fusion & `R7_adaptive` policy experiments | **PASS** | `R7_adaptive`: `95.47%` R@1, `99.37%` R@10, `0.9666` nDCG, `65.3%` neural skipped |
| `04/05-09` | FDR-02 live ACL authorization & historical revision coherence | **PASS** | `0` unauthorized deliveries, `0` stale revision substitutions, unborn worktrees filtered cleanly |
| `04/05-10` | Actual-corpus `63`-root / `416,662`-symbol Chrysalis+GENESIS scale run | **PASS** | `full_corpus_scale` metrics recorded cleanly |
| `04/05-11` | Contracts, freeze manifest, report, and Workbench R02 registration | **PASS** | Verified below |

---

## 3. Embedding Representation Experiment (`E0`–`E5`, Live Jina v5 Nano 768-d CUDA)

Over `2,154` code units across `6` worktrees and `200` natural-language queries:

| Arm | Representation | Cache Hits | Newly Encoded | Encode ms | TQ4 Bytes | NL R@1 | NL R@10 (TQ4) | NL R@10 (f32) | NL nDCG@10 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `E0_raw_source` | Raw implementation source | 664 | 1,490 | 4,809.7 | 835,752 | 69.5% | 93.0% | 93.5% | 0.8133 |
| **`E1_sig_and_doc`** | **Signature + Documentation only** | **705** | **1,449** | **1,085.6** | **835,752** | **86.0%** | **100.0%** | **100.0%** | **0.9234** |
| `E2_sig_doc_source` | Signature + Doc + Raw Source | 664 | 1,490 | 4,744.6 | 835,752 | 71.5% | 94.0% | 93.0% | 0.8178 |
| `E3_context_source` | Enclosing Container + Doc + Source | 450 | 1,704 | 5,828.1 | 835,752 | 78.5% | 96.5% | 97.5% | 0.8527 |
| `E4_identifier_expanded` | Identifier-split Concepts + Context + Source | 450 | 1,704 | 7,285.3 | 835,752 | 84.0% | 97.5% | 97.5% | 0.8911 |
| `E5_split_decl_impl` | Dual Decl (`0.55`) + Impl (`0.45`) vectors | 460 | 3,848 | 6,674.2 | 835,752* | 82.0% | 99.5% | 99.5% | 0.9076 |

*\*`E5` reports primary declaration vector slab size (`835,752 B`); plus equal-sized secondary implementation TQ4 vectors.*

---

## 4. Retrieval Policy Experiment (`R0`–`R8` over 1,000 Queries)

| Arm | Policy | R@1 | R@5 | R@10 | nDCG@10 | Absent FP | Neural % | p50 ms | p95 ms |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `R0_exact` | Chrysalis Exact / Prefix | 51.5% | 53.5% | 53.7% | 0.5264 | 0.0% | 0.0% | 0.137 | **1.164** |
| `R1_lexical` | GENESIS `bm25f-code-v1` | 83.6% | 92.0% | 94.1% | 0.8730 | 0.0% | 0.0% | 2.172 | 3.817 |
| `R2_semantic` | First Breath Jina + TQ4 | 84.7% | 96.8% | 98.7% | 0.9089 | 0.0% | 100.0% | 8.340 | 39.151 |
| `R3_exact_lexical` | Chrysalis + GENESIS | 89.4% | 94.7% | 96.6% | 0.9208 | 0.0% | 0.0% | 2.095 | **3.148** |
| `R4_lexical_semantic` | GENESIS + First Breath | 89.2% | 97.8% | 98.8% | 0.9306 | 0.0% | 100.0% | 5.507 | 7.527 |
| `R5_exact_lexical_semantic` | R3 + First Breath | 94.0% | 98.8% | 99.3% | 0.9597 | 0.0% | 100.0% | 4.740 | 18.608 |
| `R6_all_with_approx` | All 4 lanes + Dragonfly | 95.4% | **99.3%** | **99.6%** | **0.9682** | 0.0% | 100.0% | 8.625 | 36.132 |
| **`R7_adaptive`** | **Adaptive Query Router** | **95.5%** | 98.9% | 99.4% | **0.9666** | **0.0%** | **34.7%** | **2.005** | **6.296** |
| `R8_native_rrf` | Native RRF composition | 94.0% | 98.8% | 99.3% | 0.9597 | 0.0% | 100.0% | 4.986 | 6.302 |

### `R7_adaptive` Per-Family Breakdown (1,000 Queries)

| Query Family | Queries | Recall@1 | Recall@5 | Recall@10 | nDCG@10 |
|---|---:|---:|---:|---:|---:|
| Exact identifiers | 200 | 99.0% | 100.0% | 100.0% | 0.9949 |
| Partial identifiers | 100 | 82.0% | 93.0% | 96.0% | 0.8869 |
| Misspelled identifiers | 100 | 99.0% | 100.0% | 100.0% | 0.9950 |
| Natural-language discovery | 200 | 98.0% | 99.5% | 100.0% | 0.9735 |
| Algorithm & mechanism discovery | 100 | 91.0% | 98.0% | 98.0% | 0.9063 |
| Cross-repo discovery | 100 | 99.0% | 100.0% | 100.0% | 0.9935 |
| Historical revision discovery | 50 | 100.0% | 100.0% | 100.0% | 0.9933 |
| Test & benchmark discovery | 50 | 100.0% | 100.0% | 100.0% | 1.0000 |
| Confusable implementations | 50 | 84.0% | 100.0% | 100.0% | 0.9357 |
| Absent negative controls | 50 | **0.0% FP** | — | — | 1.0000 |

---

## 5. Full-Corpus Chrysalis & GENESIS Scale (`63` Roots, `416,662` Indexed Symbols)

| Engine | Scale Volume | Build Wall Time | Lookup Latency p95 | Resident / Footprint Notes |
|---|---|---:|---:|---|
| **Chrysalis** + **Dragonfly** | `416,662` symbols (`506,810` normalized keys across **3 shards**, `<= 180K` keys/shard) | `15,019.0 ms` (`15.02 s`) | **0.014 ms** exact / **2.751 ms** OSA radius-1 | Respects Chrysalis 200K key limit via sharding |
| **GENESIS (`bm25f-code-v1`)** | `416,662` docs, `457,499` unique terms, **`21,834,919` postings** | `35,253.1 ms` (`35.25 s`) | `10.462 ms` raw / **`9.355 ms`** packed pruned | Combined WS `1,413.2 MiB` when full 416K-doc bodies stay in heap |

---

## 6. Target Scorecard & Negative / Failure Ledger

### Target Scorecard
- Exact lookup p95 (`<= 5 ms`): **`1.164 ms` (`R0`) / `1.350 ms` (`R7`) / `0.014 ms` (`416K` Chrysalis)** -> **PASS**
- Lexical retrieval p95 (`<= 30 ms`): **`3.817 ms` (`R1`) / `9.355 ms` (`416K` GENESIS pruned)** -> **PASS**
- Warm hybrid retrieval p95 incl. encoding (`<= 200 ms`): **`6.296 ms` (`R7`) / `36.132 ms` (`R6`)** -> **PASS**
- Quality (`>= 95%` typo R@5, `>= 90%` NL R@10, `>= 0.85` Hybrid nDCG@10, `0` auth/stale errors): **`100.0%` typo R@5, `100.0%` NL R@10, `0.9666` nDCG@10, `0` auth/stale breaches** -> **PASS**

### Negative & Empirical Failure Ledger (Preserved)
1. **Unborn Worktree Error on Pinned Historical Generation (Resolved):** Initial run of `R0_exact` panicked when resolving `GenerationId(1)` against a second worktree whose first revision started at `GenerationId(2)` (`NotFound`). Resolved in `foundry-retrieval` so unborn worktrees under `RevisionMode::Pinned` filter cleanly via `scope_filtered` instead of aborting multi-worktree queries.
2. **Curated Section-10 Probe Truncation (`5/6` misses in `curated_section10_audit`):** Because `foundry-lab45` capped semantic pool ingestion at the **first `450` symbols alphabetically by path** per repo (`repo_units >= 450`), target files located alphabetically later (`plug.rs`, `foundry-catalog/src/lib.rs`, `incremental-fst` inside `clean-rust/rust`) were excluded from the 2,154-unit index, leaving only `crates/foundry-structure/src/chunks.rs` (`build_structural_chunks`, which hit on all three arms `R1`, `R2`, `R7`). Preserved honestly; full-estate semantic indexing (`FDR-05/07`) will cover all `26,299` unique files using `E1_sig_and_doc` (~140 s estimated via GPU batching, or `153 MiB` TQ4 @ 768-d / `52 MiB` @ 256-d!).
3. **In-Heap `416K` Document Bodies (`1,413 MiB` Working Set):** Storing full raw `body_text` `String`s inside `CodeIndexDocument` for all `416,662` symbols consumed `1.41 GiB` WS during `full_corpus_scale`; production GENESIS indexing should stream snippets lazily via **FDR-02 `CatalogStore::read_span`** after ranking, keeping only inverted postings + compact `SymbolPosting`s resident!

---

## 7. Handoffs to FDR-06 & FDR-07

- **FDR-06 (Pharos Computational Graph):** Combine Chrysalis's exact/normalized trait & method `SymbolPosting` slices with FDR-03's `RelationCandidateRecord` (`Calls`, `Implements`, `Inherits`) to answer multi-hop queries like *"All implementations of the same trait"*.
- **FDR-07 (Context Weaver & MCP Tools):** Expose `FoundryRetriever::search` (`R7_adaptive` default, explicit `lanes` override supported) behind `codebase_search`, `codebase_context`, and `implementation_lookup`, using **FDR-02 `read_span` lazy materialization** rather than keeping document strings in `GenesisCodeIndex` heap.
