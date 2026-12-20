# PHOENIX-HYBRID-01 · Assembly Flight H0 Consolidated Receipt

**Disposition:** `H0_DEVELOPMENT_ASSEMBLY_COMPLETE_NO_PROMOTION`
**Branch / Audited Commit:** `loopus-qwen35-08b-2026-10-02` / `4daf48d04c9930255f2df05139f97343cc0c0f04`
**Workspace Isolation:** All new code, indices, corpus extracts, and reports reside solely inside [`experiments/phoenix-hybrid-01/`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01). No existing canonical files, Custody V02 records, live daemons, or consumed evaluation panels were modified or opened.

---

## Explicit Non-Promotion & Honesty Statements

- **No production readiness claim:** H0 is an isolated experimental assembly over `507` spans and `20` developmental queries.
- **No H1 qualification claim:** H1 confirmation requires separate owner approval and blinded fresh query curation under [`PROPOSED_H1_PROTOCOL.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/PROPOSED_H1_PROTOCOL.md).
- **`PHXANN2` is NOT completed DiskANN:** Verified `DiskAnnReadiness` reports `vamana_built = false`, `pq_codes = false`, `asynchronous_beam_io = false`.
- **Two exact host/offline blockers logged without distortion:**
  1. `mdbr-leaf-mt` ONNX model directory (`D:\phoenix-models\mdbr-leaf-mt`) missing on host.
  2. `vector-wgpu-kernel` offline Cargo check fails because `bit-set v0.10.0` is absent from the offline cache; CPU `16x8` hyperplane LSH + `f64` exact rescoring executed instead.

---

## Verified Deliverables Checklist

1. Component identity manifest: [`reports/component_identity_manifest.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/component_identity_manifest.json)
2. Authorized corpus, Kammi V3 non-custody graph (`25` nodes / `13` edges, `16` custody nodes excluded), and exclusion ledger: [`corpus/corpus_manifest.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/corpus/corpus_manifest.json), [`corpus/authorized_corpus.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/corpus/authorized_corpus.json), [`corpus/corpus_exclusions.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/corpus/corpus_exclusions.json)
3. Embedding generation & `.phxe1` stores (`Gemma300` PadFree, `JinaV5` Padded, `BGE-small` Single): [`reports/workstream_b_generation.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/workstream_b_generation.json)
4. Exact, TurboQuant `.phxq1` (2-bit & 4-bit), `PHXANN2`, and CPU LSH outputs: [`reports/workstream_c_semantic_anns.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/workstream_c_semantic_anns.json)
5. Lexical (`QPS L0`, `Frozen RevC k_lock=8`, `Unlocked RevC k_lock=0`, `V2.01`), `WILD-01`/`WILD-02`, and `OverGraph` outputs: [`reports/workstream_d_lexical_graph.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/workstream_d_lexical_graph.json)
6. Hybrid fusion, obligation discovery, ModernBERT/DeBERTa NLI reranking, and provenance traces: [`reports/workstream_e_hybrid.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/workstream_e_hybrid.json), [`reports/channel_traces.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/channel_traces.json)
7. Workstream F geometric retrieval suite: [`reports/workstream_f_geometry.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/workstream_f_geometry.json)
8. Unified metrics & per-query matrix (`47` methods total): [`reports/all_methods_comparison.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/all_methods_comparison.json), [`reports/per_query_eval_matrix.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/per_query_eval_matrix.json)
9. Reproducible build & run guide: [`BUILD_AND_RUN.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/BUILD_AND_RUN.md)
10. Initial developmental report: [`reports/INITIAL_DEV_REPORT.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/INITIAL_DEV_REPORT.md)
11. Proposed H1 scientific qualification protocol: [`reports/PROPOSED_H1_PROTOCOL.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/PROPOSED_H1_PROTOCOL.md)
12. Machine-readable receipt: [`reports/CONSOLIDATED_RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/CONSOLIDATED_RECEIPT.json)
