# PHOENIX-HYBRID-01 · Flight H0-SCALE Consolidated Receipt

**Disposition:** `H0_SCALE_DEVELOPMENT_FLIGHT_COMPLETE__AWAITING_DUAL_SCIENTIST_REVIEW_AND_H1_OWNER_GO`  
**Confirmatory H1 Executed:** `false` (held cleanly pending Scientist 1 & Scientist 2 review + Owner `GO`)  
**Branch / Commit:** `loopus-qwen35-08b-2026-10-02` · `4daf48d04c9930255f2df05139f97343cc0c0f04`  
**Release Unit Tests Verified (`cargo test --release --offline`):** `4 passed; 0 failed; 0 ignored` (`eval_helpers_sanity`, `phxe1_and_turboquant_roundtrip_tempdir`, `authorized_corpus_and_queries_integrity`, `h0_scale_corpus_and_queries_integrity`).

## Verified H0-SCALE Deliverables

- Detailed report: [H0_SCALE_DEV_REPORT.md](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_DEV_REPORT.md)
- Machine receipt: [H0_SCALE_RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_RECEIPT.json)
- Exporter & query scripts: [export_h0_scale_corpus.py](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/scripts/export_h0_scale_corpus.py), [build_h0_scale_queries.py](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/scripts/build_h0_scale_queries.py)
- Expanded corpus & exclusions: [h0_scale_corpus.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/corpus/h0_scale_corpus.json) (`469` docs, `2,978` sections, `5,040` AST spans, `0` AST violations), [h0_scale_manifest.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/corpus/h0_scale_manifest.json), [h0_scale_exclusions.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/corpus/h0_scale_exclusions.json), [h0_scale_v3_graph.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/corpus/h0_scale_v3_graph.json)
- Queries: [dev_queries_h0_scale.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/queries/dev_queries_h0_scale.json) (`28` total: `24` answerable across 5 regimes + `4` abstention probes; `0` overlap with H0 gold spans)
- Reports & timing: [h0_scale_workstream_b.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/h0_scale_workstream_b.json), [h0_scale_workstream_c.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/h0_scale_workstream_c.json), [h0_scale_workstream_d.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/h0_scale_workstream_d.json), [h0_scale_workstream_e.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/h0_scale_workstream_e.json), [h0_scale_workstream_f.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/h0_scale_workstream_f.json), [h0_scale_timing_breakdown.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/h0_scale_timing_breakdown.json), [h0_scale_channel_traces.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/h0_scale_channel_traces.json), [h0_scale_all_methods_comparison.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/h0_scale_all_methods_comparison.json), [h0_scale_per_query_eval_matrix.json](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/h0_scale_per_query_eval_matrix.json)

## Headline Results (`5,040` Spans · `28` Queries · `--mode h0-scale` DEV ONLY)

- **Top retrieval methods (`nDCG@10` / `R@10` / `1,500`-token packed `pkN`):**
  1. `hybrid_nli_modernbert`: **`0.647`** (`R@10=0.750`, `MRR=0.760`, `pkN=0.636`, `supTrap=0.020`, `par E2E=4,166.35 ms`, `seq E2E=4,263.69 ms`, **100% abstention probe score separation `[0.527..0.555]` vs `[0.571..0.775]`**)
  2. `hybrid_rrf_3way`: **`0.646`** (`R@10=0.688`, `MRR=0.785`, `pkN=0.640`, `supTrap=0.040`, `par E2E=53.84 ms`, `seq E2E=84.57 ms`)
  3. `hybrid_obligation_discovery`: **`0.605`** (`R@10=0.715`, `MRR=0.689`, `pkN=0.589`, `T_fuse=0.04 ms`, `T_acquire=334.60 ms`, `par E2E=237.33 ms`, `seq E2E=334.66 ms`)
- **Baselines & Scale Findings:**
  - Incumbent `qps_l0`: `0.569` nDCG (`par/seq E2E = 0.35 ms`); `wild01`: `0.589` (`177.02 ms`); `exact_gemma300_q4`: `0.478` (`53.77 ms` E2E, `0.405 ms` linear ANN).
  - **ANNS scale:** CPU `16x8` LSH missed `56.1%` (Gemma) / `58.2%` (Jina) of exact top-10 neighbors; **`tq4_rerank64_gemma300_q4`** achieved `0.0%` shortlist loss in `0.330 ms` (`1.90 MiB` `.phxq1`).
  - **Geometric controls:** `geom_cos_plus_depth_ctrl` (`0.554`, `3.901 ms`) outperformed Poincare `geom_hybrid_interior` (`0.526`, `12.299 ms`); full `769D` Lorentz (`0.244`) exceeded 4D-folded `geom_lorentz_h4` (`0.007`).
  - **Frozen H0 Integrity:** `10/10` frozen H0 artifacts & plan SHA-256 verified unchanged; `git status` confirms zero edits outside `experiments/phoenix-hybrid-01/`.
