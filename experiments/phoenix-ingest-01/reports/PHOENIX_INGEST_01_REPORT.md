# PHOENIX-INGEST-01 — Intelligent Ingestion Ablation Report

**Disposition:** `PHOENIX_INGEST_01_DEV_ABLATION_COMPLETE_NO_PROMOTION`  
**Parent Proposal:** `research:phoenix-ingest-01-queued-proposal-v01`  
**Reference Substrate:** Immutable B2 Corpus (`402` authorized docs, `2,968,091` bytes raw UTF-8)  
**H1 Confirmatory Status:** `ON_HOLD_UNCONSUMED_72_QUERY_PACKET`

---

## 1. Component & Dataflow Audit (`I.1` & `CF-03` Root Cause)

Audited and executed canonical Phoenix ingestion crates directly from `rust-native/phoenix/crates/*` inside an isolated workspace ([experiments/phoenix-ingest-01](file:///C:/code%20land/clean-rust/experiments/phoenix-ingest-01/Cargo.toml)) with **zero canonical crate edits** and **zero mock substitutions**:

1. **Real ONNX Models Loaded Sequentially (no mocks):**
   - GLiNER Bi-Encoder (`GlinerBiModel`): `D:\phoenix-models\gliner-linker-base-v1.0-onnx` (`1,502.2 ms` load; `threshold = 0.35`, `max_model_windows = 4`, batch size `2`, `model_quantized.onnx`).
   - EmbeddingGemma 300M Q4: `D:\phoenix-models\embeddinggemma-300m-ONNX` (`6,698.4 ms` load, `768-d`, `PadFree`).
   - Jina v5 Nano Retrieval Q4F16: `D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval` (`3,918.4 ms` load, `768-d`, `Padded`).
   - ModernBERT Base NLI: `D:\phoenix-models\modernbert-base-nli-onnx` (bounded sequence microbatching).
2. **`CF-03` Disconnection Verified Empirically:**
   - Calling `phoenix_graph_rebuild::build_graph_rebuild_snapshot` (`builder.rs` L52–120) with `entities: &[]` scans only caller-provided lexicon entries via `phoenix_alex::api::scan_text` and never invokes Stage 2 `SurfaceNerOutput`. Across all `402` docs, legacy `CF-03` produced **`0` entities and `0` graph edges**.
   - Bridging Stage 2 `PhoenixNerEngine` (`GlinerBiModel`) -> `LexiconEntry` -> `phoenix-alex` -> `phoenix_chunker_native::build_lens_chunks` -> `build_graph_rebuild_snapshot` yielded **`873` exportable mentions**, **`364` unique entities**, **`9,215` lens chunks**, **`363` graph nodes**, and **`157` co-occurrence candidate edges** (tagged strictly `candidate_inferred_computational_only`, never authoritative). Total Stage 2 extraction wall time across 402 docs: `503.7 s` (`ner_cache_v1.json`).

---

## 2. Structural, Storage & Incremental Delta Metrics (`I0..I4`)

| Arm | Description | Spans | Mean Tokens/Span | QPS Build (ms) | WILD-02 Build (ms) | TQ4 Build (ms) | Disk Footprint (Bytes) |
|---|---|---:|---:|---:|---:|---:|---:|
| `I0_ast_baseline` | B2 AST heading-stack (`ast_heading_stack_v1`) | `5,163` | `144.12` | `168.64` | `882.98` | `32.44` | `78,361,705` (`74.7 MB`) |
| `I1_dynamic_chunker` | `phoenix-chunker` (`500` chars / `100` overlap) | `6,893` | `114.89` | `144.29` | `728.39` | `62.55` | `97,621,490` (`93.1 MB`) |
| `I2_ast_plus_ner` | `I0` AST + Stage 2 GLiNER-Bi `[NER: ...]` tags | `5,163` | `144.97` | `136.56` | `680.89` | `31.74` | `78,482,153` (`74.8 MB`) |
| `I3_chunker_plus_ner` | `I1` dynamic chunks + GLiNER-Bi `[NER: ...]` tags | `6,893` | `115.59` | `178.09` | `747.59` | `37.84` | `97,734,278` (`93.2 MB`) |
| `I4_combined_plus_cf03_graph` | `I3` + `CF-03`-bridged candidate graph (`157` edges) | `6,893` | `115.59` | `178.09` | `747.59` | `37.84` | `97,734,278` (`93.2 MB`) |

**Incremental 5-doc Update Delta:** Re-chunking + running `PhoenixNerEngine` (`GlinerBiModel`) + `CF-03` graph rebuild on `5` documents produced `81` chunks in **`1,984.2 ms`** (`1.98 s` total; `~0.40 s/doc`), demonstrating linear per-document incremental rebuild stability when cached by `source_sha256`.

---

## 3. Canonical Source Byte-Range Anchor Retrieval Matrix (`I0..I4`)

Every gold witness span on `dev_queries_b3_fresh_dev.json` (`16` answerable + `4` abstention probes) was mapped back to its canonical `(doc_id, start_byte, end_byte)` range so overlapping or smaller chunks receive **at most 1 witness credit per anchor** and redundant overlapping hits are tracked explicitly as wasted duplicate tokens (`DupTok`).

| Arm | Method | MRR@10 | Disc@24 (Cov) | Deliv@1500 (Cov) | DupTok/Q | Boundary Intact >=85% | Chunks/Anchor | Warm Lat (ms) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `I0_ast_baseline` | `qps_l0` | `0.5235` | `0.438` (`0.719`) | `0.250` (`0.557`) | `0.0` | `1.000` | `1.00` | `0.5` |
| `I1_dynamic_chunker` | `qps_l0` | `0.5312` | **`0.688`** (`0.786`) | **`0.625` (`0.745`)** | `33.4` | `0.448` | `1.17` | `0.6` |
| `I2_ast_plus_ner` | `qps_l0` | `0.5235` | `0.438` (`0.719`) | `0.250` (`0.557`) | `0.0` | `1.000` | `1.00` | `0.6` |
| `I3_chunker_plus_ner` | `qps_l0` | `0.5312` | **`0.688`** (`0.786`) | **`0.625` (`0.745`)** | `33.8` | `0.448` | `1.17` | `0.7` |
| `I0_ast_baseline` | `exact_gemma300_q4` | `0.4917` | **`0.438` (`0.693`)** | **`0.375` (`0.557`)** | `0.0` | `1.000` | `1.00` | `62.3` |
| `I1_dynamic_chunker` | `exact_gemma300_q4` | `0.4871` | `0.250` (`0.552`) | `0.250` (`0.531`) | `0.0` | `0.550` | `1.00` | `61.5` |
| `I2_ast_plus_ner` | `exact_gemma300_q4` | `0.4917` | `0.438` (`0.693`) | `0.375` (`0.557`) | `0.0` | `1.000` | `1.00` | `63.0` |
| `I3_chunker_plus_ner` | `exact_gemma300_q4` | `0.4714` | `0.250` (`0.552`) | `0.188` (`0.500`) | `0.0` | `0.579` | `1.00` | `63.3` |
| `I0_ast_baseline` | `exact_jina_v5_nano_q4f16` | `0.3689` | **`0.375` (`0.672`)** | **`0.312` (`0.490`)** | `0.0` | `1.000` | `1.00` | `39.2` |
| `I1_dynamic_chunker` | `exact_jina_v5_nano_q4f16` | `0.4240` | `0.250` (`0.583`) | `0.188` (`0.479`) | `0.0` | `0.556` | `1.00` | `40.4` |
| `I2_ast_plus_ner` | `exact_jina_v5_nano_q4f16` | `0.3669` | `0.375` (`0.672`) | `0.312` (`0.521`) | `0.0` | `1.000` | `1.00` | `38.9` |
| `I3_chunker_plus_ner` | `exact_jina_v5_nano_q4f16` | **`0.4260`** | `0.250` (`0.562`) | `0.188` (`0.479`) | `0.0` | `0.556` | `1.00` | `40.0` |
| `I0_ast_baseline` | `wild02` | `0.3995` | `0.688` (`0.859`) | `0.312` (`0.469`) | `0.0` | `1.000` | `1.00` | `27.0` |
| `I1_dynamic_chunker` | `wild02` | **`0.5333`** | `0.625` (`0.755`) | **`0.438` (`0.630`)** | `20.6` | `0.520` | `1.12` | `37.5` |
| `I2_ast_plus_ner` | `wild02` | `0.3995` | `0.688` (`0.859`) | `0.312` (`0.469`) | `0.0` | `1.000` | `1.00` | `27.9` |
| `I3/I4` | `wild02` | **`0.5333`** | `0.625` (`0.755`) | **`0.438` (`0.630`)** | `20.9` | `0.520` | `1.12` | `33.3–34.8` |
| `I0_ast_baseline` | `hybrid_rrf_3way_exact` | `0.4542` | **`0.750` (`0.896`)** | `0.375` (`0.630`) | `0.0` | `1.000` | `1.00` | `62.1` |
| `I1_dynamic_chunker` | `hybrid_rrf_3way_exact` | **`0.5792`** | `0.688` (`0.818`) | **`0.438` (`0.661`)** | `26.8` | `0.538` | `1.15` | `63.1` |
| `I2_ast_plus_ner` | `hybrid_rrf_3way_exact` | `0.4542` | `0.750` (`0.865`) | `0.375` (`0.630`) | `0.0` | `1.000` | `1.00` | `61.5` |
| `I3/I4` | `hybrid_rrf_3way_exact` | `0.5680` | `0.688` (`0.818`) | **`0.438` (`0.661`)** | `27.4` | `0.538` | `1.15` | `61.3` |
| `I0..I4` | `hybrid_rrf_3way_tq4_rerank64` | Matches exact per-arm (`0` TQ4-64 loss vs Exact Gemma) | Matches exact | Matches exact | Matches exact | Matches exact | `1.15` (`I1..I4`) | `60.8–63.6` |
| `I0` vs `I1` | `cosine_plus_depth_control` | `0.5564` vs `0.5365` | `0.438` vs `0.250` | `0.375` vs `0.188` | `0.0` | `1.000` vs `0.579` | `1.00` | `61.7` / `62.2` |

### Bounded ModernBERT NLI Diagnostics Across Arms

| Arm | Answerable Mean Max Entailment | Insufficient Mean Max Entailment | Separation Gap | Warm Mean NLI (ms) |
|---|---:|---:|---:|---:|
| `I0_ast_baseline` | `0.3201` | `0.1151` | `+0.2050` | `1,283.3` |
| `I1_dynamic_chunker` | `0.2917` | `0.1302` | `+0.1615` | `1,059.5` |
| **`I2_ast_plus_ner`** | **`0.3207`** | `0.1109` | **`+0.2097`** | `1,293.6` |
| `I3_chunker_plus_ner` | `0.2868` | `0.1031` | `+0.1838` | `1,010.4` |
| `I4_combined_plus_cf03_graph` | `0.2868` | `0.1031` | `+0.1838` | `1,022.2` |

---

## 4. Key Scientific & Negative Findings

1. **Compact Dynamic Chunks Unlock Lexical & Budget Packing, While Fragmenting Dense Embeddings:**
   - Shrinking chunks (`144.1 -> 114.9` tokens) via `phoenix-chunker` (`500/100`) drove massive lexical/hybrid packing improvements: `qps_l0` complete delivery@1500 **doubled** (`0.250 -> 0.625`), `wild02` rose `0.312 -> 0.438`, and 3-way RRF rose `0.375 -> 0.438` delivery and `+0.125` MRR@10 (`0.4542 -> 0.5792`).
   - Simultaneously, **boundary-blind `500/100` windows degraded standalone dense retrieval (`Gemma300` `Disc@24`: `0.438 -> 0.250`)**, dropped `>=85%` intact witness coverage from `1.000` (`I0`) -> `0.448–0.579`, and wasted `20.6–33.8` tokens per query on overlapping fragments.
2. **Inline NER Tag Concatenation Does Not Move Dense Retrieval (`I2`, `I3` Negative Finding):**
   - Appending `[NER: entity(label)]` strings marginally improved AST NLI entailment gap (`+0.2050 -> +0.2097`), but left RRF retrieval flat on `I2` and slightly penalized Gemma Q4 dense MRR (`0.4871 -> 0.4714` on `I3` vs `I1`). NER belongs in structured lexicon/graph routing rather than concatenated into dense chunk text.
3. **`CF-03` Bridge Works Computationally, Yet Within-Doc Re-Scoring Alone Yields Zero Top-24 Gain (`I4` Negative Finding):**
   - Bridging `PhoenixNerEngine` -> `phoenix-alex` -> `phoenix-graph-rebuild` converted `0 -> 363` graph nodes and `157` candidate co-occurrence edges, proving `CF-03` disconnection is cleanly bridgeable without modifying canonical crates. However, scoring only pre-retrieved within-doc candidates changed `0` top-24 pool winners vs `I3` (`MRR = 0.5680`, `Deliv = 0.438`). Cross-document entity-to-entity expansion at acquisition time is required for graph edges to change recall.
4. **Gemma300 Q4 vs Jina v5 Nano Q4F16:**
   - Exact `Gemma300 Q4` beat `Jina v5 Nano Q4F16` on every arm (`0.4917` vs `0.3689` MRR on `I0`), while Jina ran ~`1.5x` faster (`~40 ms` vs `~62 ms`) and gained substantially from shorter chunks (`0.3689 -> 0.4260` MRR).
5. **Preserved Geometric Control:** `cosine_plus_depth_control` (`+0.85 cos + 0.15 depth`) improved MRR over raw cosine (`0.5564` vs `0.4917` on `I0`) without closing the gap to 3-way RRF discovery (`0.438` vs `0.750`).

---

## 5. Primary Artifact

- [`PHOENIX_INGEST_01_RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-ingest-01/reports/PHOENIX_INGEST_01_RECEIPT.json) (`34,744` bytes, SHA-256 `12690f600346627fdd4d9f121de51e2901ea582554eb5cdfd2afda6e0c15d644`)
