# PHOENIX-HYBRID-01 · Assembly Flight H0 Initial Developmental Report

> [!IMPORTANT]
> **Status Boundary:** This is an isolated **Assembly Flight H0 developmental comparison** on 507 spans and 20 H0-authored dev queries. It establishes component assembly, offline repeatability, provenance separation, and initial developmental trade-offs. It does **NOT** claim production readiness, live custody integration, completed DiskANN/Vamana, or H1 confirmation.

---

## 1. Authorized Corpus & Fresh Workload Summary (Workstream A)

- **Documents:** `79` (`54` allowlisted open Kammi/Phoenix specification & closeout markdown files + `25` non-custody `research`/`agent` nodes from live Kammi V3 daemon revision `44` at `http://127.0.0.1:4193/mcp`).
- **Sections / Spans:** `364` heading sections, **`507` spans** (`305,393` span bytes) with deterministic `blake3`/`sha256` content digests and byte offsets.
- **Authoritative Kammi V3 Edges:** `13` edges exclusively among non-custody nodes.
- **Explicit Exclusions (`21` manifest entries + `16` custody nodes):** `16` `custody` namespace nodes from Kammi V3, `.kammi-dev`, `C:\ProgramData\KammiV3`, `D:\kammi-preservation`, consumed eval suites (`BEIR`, `WILD` artifacts, `Flight 01`, `WTNS`, `BANK-06`/`FF`/`FAS`/`JEV`/`E012` raw sealed assets), credentials/tokens, and non-text binary assets.
- **Fresh H0 Dev Query Suite ([dev_queries_h0.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/queries/dev_queries_h0.json)):** `20` queries (`4` each across `exact_keyword_and_id`, `semantic_paraphrase`, `cross_doc_and_graph`, `obligation_multi_hop`, `adversarial_precision`), all verified against non-custody span IDs.

---

## 2. Workstream B: Embedding Generation & `.phxe1` Page Store

Executed on pinned **ORT 1.30.0** (`onnxruntime.dll` SHA-256 `5e58353170...`), with exact per-family scheduler contracts preserved and verified (`max_abs_diff = 0.0`, `min_cosine >= 0.99999994` between single and batch paths):

| Model | Dims | Scheduler | Prefix (Q / D) | Load (ms) | 507 Spans Total (s) | Throughput (spans/s) | Query Embed Cold / Warm p50 / p95 (ms) | `.phxe1` Span Size | Status |
| :--- | ---: | :--- | :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| **Gemma 300M Q4** | 768 | `PadFree` | `task: search result \| query: ` / `title: none \| text: ` | 6,120.2 | 114.81 s | 4.42 | 45.17 / **50.59** / 68.21 | 1,606,592 B | Verified |
| **Jina v5 Nano Q4F16** | 768 | `Padded` | `Query: ` / `Document: ` | 19,919.8 | 92.16 s | 5.50 | 28.25 / **32.31** / 42.04 | 1,606,592 B | Verified |
| **BGE-small-en-v1.5 Q** | 384 | `Single` | `""` / `""` | 410.4 | 37.79 s | 13.42 | 14.71 / **12.70** / 18.23 | 827,840 B | Verified |
| **MDBR Leaf MT** | 768 | `PadFree` | — | — | — | — | — | — | **Blocked** (`D:\phoenix-models\mdbr-leaf-mt` absent) |

**Key takeaway:** `Gemma 300M Q4` achieves the strongest standalone dense `nDCG@10` (`0.718` vs Jina `0.697` vs BGE `0.607`), whereas `Jina v5 Nano` embeds queries `36%` faster on CPU (`32.31 ms` vs `50.59 ms`) and pairs best with lexical `QPS L0` (`R@10 = 0.900`). `BGE-small` runs `3x` faster than Gemma/Jina at half the storage (`827 KB`) and retains strong identifier matching (`adversarial_precision R@10 = 0.83`), but collapses on semantic paraphrases (`semantic_paraphrase nDCG@10 = 0.39`).

---

## 3. Workstream C: ANNS Fidelity vs Semantic Relevance (`Exact .phxe1`, `TurboQuant`, `PHXANN2`, CPU `LSH`)

Metrics below explicitly separate **ANNS Fidelity vs Exact `.phxe1`** from **Dev-Query Semantic Relevance** across all 507 spans (note: TurboQuant reranked lanes depend on the backing `.phxe1` exact slab, so both standalone and combined storage are reported).

| Method / Index | Index Size | Combined w/ `.phxe1` | B/vec (idx / comb) | Build (ms) | Search Warm p50 / p95 (ms) | Fid R@10 vs Exact | Top-1 Agreement | Dev R@10 | Dev nDCG@10 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `exact_gemma300_q4` (`.phxe1`) | 1,606,592 B | 1,606,592 B | 3,168.8 | 0.00 | 0.047 / 0.056 | 1.000 (ref) | 1.00 | 0.771 | 0.718 |
| `tq2_raw_gemma300_q4` (`.phxq1`) | 104,960 B | 104,960 B (no slab) | 207.0 | 12.14 | 0.063 / 0.098 | 0.885 | 0.80 | 0.758 | 0.717 |
| `tq2_rerank32_gemma300_q4` | 104,960 B | 1,711,552 B | 207.0 / 3,375.8 | 12.14 | 0.077 / 0.105 | **1.000** | **1.00** | 0.771 | 0.718 |
| `tq4_raw_gemma300_q4` (`.phxq1`) | 203,264 B | 203,264 B (no slab) | 400.9 | 11.76 | 0.114 / 0.159 | 0.960 | 0.95 | 0.771 | **0.730** |
| `tq4_rerank32_gemma300_q4` | 203,264 B | 1,809,856 B | 400.9 / 3,569.7 | 11.76 | 0.117 / 0.159 | **1.000** | **1.00** | 0.771 | 0.718 |
| `phxann2_sphere_gemma300_q4` | 1,652,808 B | 1,652,808 B (self) | 3,260.0 | 3,985.76 | 0.834 / 1.149 | **1.000** | **1.00** | 0.771 | 0.718 |
| `lsh_cpu_f64_gemma300_q4` | 0 B (RAM 517 KB) | 1,606,592 B | 1,019.8 | 46.14 | 0.197 / 0.239 | 0.495 | 0.65 | 0.543 | 0.566 |
| `exact_jina_v5_nano_q4f16` | 1,606,592 B | 1,606,592 B | 3,168.8 | 0.00 | 0.050 / 0.056 | 1.000 (ref) | 1.00 | 0.729 | 0.697 |
| `tq4_rerank32_jina_v5` | 203,264 B | 1,809,856 B | 400.9 / 3,569.7 | 11.62 | 0.125 / 0.171 | **1.000** | **1.00** | 0.729 | 0.697 |
| `tq2_rerank32_jina_v5` | 104,960 B | 1,711,552 B | 207.0 / 3,375.8 | 12.38 | 0.068 / 0.106 | **1.000** | **1.00** | 0.729 | 0.697 |
| `phxann2_sphere_jina_v5` | 1,652,808 B | 1,652,808 B (self) | 3,260.0 | 3,951.21 | 0.894 / 1.338 | **1.000** | **1.00** | 0.729 | 0.697 |
| `exact_bge_small_q` | 827,840 B | 827,840 B | 1,632.8 | 0.00 | 0.027 / 0.033 | 1.000 (ref) | 1.00 | 0.662 | 0.607 |
| `tq2_rerank32_bge_small_q` | 55,808 B | 883,648 B | 110.1 / 1,742.9 | 179.01 | 0.057 / 0.068 | 0.990 | **1.00** | 0.646 | 0.600 |
| `tq4_rerank32_bge_small_q` | 104,960 B | 932,800 B | 207.0 / 1,839.8 | 11.80 | 0.061 / 0.087 | **1.000** | **1.00** | 0.662 | 0.607 |
| `phxann2_sphere_bge_small_q` | 874,568 B | 874,568 B (self) | 1,725.0 | 2,725.81 | 0.418 / 0.550 | **1.000** | **1.00** | 0.662 | 0.607 |
| `lsh_cpu_f64_bge_small_q` | 0 B (RAM 291 KB) | 827,840 B | 574.9 | 22.09 | 0.209 / 0.360 | 0.890 | 0.95 | 0.596 | 0.547 |

- **`PHXANN2` DiskANN Truth Check:** On all three `.phxann2` archives, `DiskAnnReadiness` verified `page_aligned_sections=true`, `full_precision_vectors=true`, `stable_external_ids=true`, `base_graph_csr=true`, `filter_tags=true`, `tombstones=true`, **`vamana_built=false`**, **`pq_codes=false`**, **`asynchronous_beam_io=false`**. Strict `TagFilter` (`open_research` bitmask) passed on all three models (`tag_filter_smoke_passed = true`).
- **`vector-wgpu-kernel` Blocker:** `cargo check --offline --locked` fails because `bit-set v0.10.0` (used by `wgpu 30.0.0`) is missing from local offline Cargo cache. CPU 16x8 multi-band hyperplane LSH + exact `f64` rescoring executed cleanly instead, revealing 768-d random-hyperplane sparsity (`fidR@10 = 0.485–0.495`) vs strong 384-d behavior (`fidR@10 = 0.890`).
- **2-bit vs 4-bit TurboQuant:** 4-bit `.phxq1` achieves 7.9x index compression with `0.940–0.980` raw fidelity and `1.000` exact-reranked fidelity; 2-bit `.phxq1` reaches 15.3x index compression but needs the backing `.phxe1` exact rerank pass (`0.785–0.915` raw `fidR@10` -> `0.990–1.000` reranked). Note: on 507 spans, linear SIMD `.phxe1` exact scan (`~0.047 ms`) is faster than graph HNSW (`~0.834 ms`) or quantized LUT setup (`~0.07–0.12 ms`); TurboQuant and HNSW exist to scale memory/latency at $10^4\text{–}10^7$ rows.

---

## 4. Workstreams D & E: Lexical, Typed Graph & Hybrid Comparison

| Method | Category | R@5 | R@10 | R@20 | DocR@10 | MRR@10 | nDCG@10 | Warm p50 / p95 (ms) | Notes |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| **`hybrid_nli_modernbert`** | `hybrid_nli_rerank` | 0.767 | **0.900** | **0.946** | **0.983** | 0.904 | **0.820** | 3,987.8 / 5,547.2 | Highest nDCG@10; heavy CPU ORT rerank |
| **`hybrid_obligation_discovery`** | `hybrid_obligation_multi_hop` | 0.757 | 0.896 | **0.946** | **0.983** | 0.917 | **0.819** | 0.847 / 1.292 | Best quality/latency frontier (+batched subq embed) |
| **`hybrid_reciprocal_expansion`** | `hybrid_reciprocal` | **0.786** | 0.867 | **0.946** | **0.983** | 0.917 | 0.815 | 0.015 / 0.026 | Highest R@5; labels inferred sibling expansions |
| **`hybrid_rrf_3way`** | `hybrid_parallel_rrf` | 0.757 | 0.825 | 0.929 | **0.983** | **0.942** | 0.808 | 0.029 / 0.043 | Best MRR@10; QPS L0 + Gemma + WILD-02 |
| **`hybrid_rrf_v3graph`** | `hybrid_authoritative_graph` | 0.775 | 0.842 | **0.946** | **0.983** | 0.917 | 0.807 | 0.006 / 0.009 | Strictly uses 13 authoritative V3 graph edges |
| `pair_qps_l0_plus_jina_exact` | `hybrid_pairwise` | 0.733 | **0.900** | 0.929 | **0.983** | 0.904 | 0.806 | 0.016 / 0.026 | Best 2-channel pair |
| `hybrid_rrf_multi` | `hybrid_parallel_rrf` | 0.765 | 0.842 | **0.946** | **0.983** | 0.917 | 0.806 | 0.027 / 0.043 | 5-channel parallel RRF without `k_lock=8` |
| `hybrid_nli_deberta` | `hybrid_nli_rerank` | 0.736 | 0.871 | **0.946** | 0.967 | 0.908 | 0.802 | 5,562.4 / 16,747.3 | Slower & weaker than ModernBERT on multi-hop |
| `wild01` | `graph_wild01` | 0.699 | 0.887 | 0.942 | 0.958 | 0.902 | 0.801 | 12.478 / 25.255* | Strong standalone CSR + obligation solver |
| `wild02` | `graph_wild02` | 0.705 | 0.825 | 0.854 | **0.983** | 0.908 | 0.782 | 12.478 / 25.255* | `cross_doc_and_graph` R@10=1.00 / nDCG=0.95 |
| `revc_unlocked_k0` | `lexical_revc_unlocked` | 0.752 | 0.825 | 0.875 | **0.983** | 0.887 | 0.768 | 0.265 / 0.561 | Beat frozen `k_lock=8` on MRR & nDCG |
| `qps_l0` / `qps_revc_frozen_k8` | `lexical_qps` | 0.752 | 0.825 | 0.875 | **0.983** | 0.879 | 0.760 | 0.100 / 0.295 | Strong exact lexical baseline; identical top-8 lock |
| `qps_v2_01_experiment` | `lexical_qps_v201` | 0.752 | 0.825 | 0.875 | **0.983** | 0.879 | 0.758 | 0.048 / 0.156 | Fastest lexical scorer |

*\*`wild01` & `wild02` bridge latencies reflect full `wild-bridge` per-query combined solve over stdin/stdout JSON.*

### Regime Breakdown (Where Hybrid Beats Single Channels)

- **`semantic_paraphrase`:** Single lexical `qps_l0` stalls at `R@10 = 0.67 / nDCG = 0.66` (e.g., `Q06` `nDCG = 0.31`, missing vocabulary-shifted geometry phrasing). Gemma jumps `Q06` to `0.69`, `hybrid_obligation_discovery` hits `0.80`, and `hybrid_nli_modernbert` reaches `0.83`.
- **`obligation_multi_hop`:** `hybrid_obligation_discovery` dominates at **`R@10 = 0.94 / nDCG = 0.86`** (`Q15` rises from `0.65` in L0/Gemma -> `0.82`; `Q16` rises from `0.37` L0 / `0.39` Gemma -> `0.63`), because sub-obligation search surfaces both clauses of two-part comparisons.
- **`exact_keyword_and_id` & `adversarial_precision`:** Pure Gemma drops to `R@10 = 0.58` on `adversarial_precision` (missing exact token invariants in `Q17`, `Q18`, `Q20`), whereas QPS lexical + ModernBERT NLI achieves `R@10 = 0.92–1.00` (`exact_keyword_and_id R@10 = 1.00`, `adversarial_precision nDCG = 0.85`).
- **Observed Failures:**
  1. `Q08` remained at `R@10 = 0.50` across L0, Gemma, Obligation, and NLI because `FROZEN-GATE` / `phoenix-turboquant` multi-span splits dilute relevance across 4 closely matched chunks.
  2. `DeBERTa-v3-small NLI` dropped `obligation_multi_hop` (`nDCG 0.861 -> 0.738`) and exhibited a `16.75 s` p95 tail latency (512-token truncation lost key spans).

---

## 5. Workstream F: Geometric Retrieval Suite (Mathematical Coordinates Only)

Evaluated strictly on 768-d Gemma semantic unit directions + corpus heading/section structural depth (no UI display coordinates):

| Geometry Method | Curvature / Space | R@10 | MRR@10 | nDCG@10 | Warm p50 (ms) | Key Finding |
| :--- | :--- | ---: | ---: | ---: | ---: | :--- |
| **`geom_hybrid_interior`** | Product $S^{767} \times \mathbb{B}^{768}_1$ (`0.72` sem / `0.28` hier) | 0.767 | **0.863** | **0.730** | 1.320 | Outperformed pure `SphereCosine` (`0.718` nDCG; lifted `semantic_paraphrase` `0.65->0.70`) |
| `geom_sphere_cosine` | $S^{767}$ `AnnMetric::Sphere(Cosine)` | **0.771** | 0.858 | 0.718 | 1.079 | Exact semantic match on sphere |
| `geom_hopf_v15cones` | Hopf Anchor+Fiber (`ConeExecutor`) | 0.663 | 0.721 | 0.593 | 2.025 | `v15cones` logged 7,644 aperture rejections cleanly under default policy |
| `geom_poincare_c25/100/200` | $\mathbb{B}^{768}_c$ pure geodesic (`c=0.25/1/2`) | 0.251 | 0.384 | 0.260 | 0.365–0.597 | Pure Poincaré distance fails semantic lookup when target section depths vary (`max_r=0.307..0.291`) |
| `geom_lorentz_h4` | Lorentz H4 5D forest (`2` trees) | 0.072 | 0.121 | 0.062 | 0.307 | Confirms deterministic 4D sign-folding discards 768-d semantic geometry; requires full-dim `LorentzMetric` or trained projection |

- **Additional Geometric Audits:**
  - **Busemann Signature (`3` corpus category centroids):** `0/507` promotion-ready (`mean_margin = 0.0307`, `mean_entropy = 0.9998`) due to shallow radii near origin across overlapping markdown/graph categories.
  - **Hierarchy Cones (`evaluate_relation_cone`):** `428` adjacent same-doc section edges checked (`43` strong, `35` weak parent-child).
  - **Siegel-Finsler Kernel:** `507` targets, `441` directed edges (`428` parent + `13` V3 bridge), `882` distance evals, `441` asymmetric pairs, `383` hierarchy violations (sibling subheading transitions where section level resets `h3 -> h2`), `27,864 B` estimated contract.

---

## 6. Provenance Separation & Verification Summary

- All `WILD-01`/`WILD-02` and `reciprocal` graph links carry `inferred_provenance = true`, `authoritative_provenance = false`, distinct from the `13` authoritative `kammi_v3_authorized_graph.json` edges (`authoritative_provenance = true`).
- `channel_traces.json` preserves full rank, raw scores, RRF contribution, token budget truncation (`<= 1,500` tokens across `Q13`/`Q14`: `1,354` / `1,455` tokens admitted cleanly), and NLI entailment/contradiction scores (`313` ModernBERT and `193` DeBERTa contradiction flags recorded without mutating authority state).
- Release unit tests passed (`3/3` in `phoenix-hybrid-01`, `0/0` test suite cleanly compiled in `wild-bridge`), plus `OverGraph` isolated smoke check passed.
