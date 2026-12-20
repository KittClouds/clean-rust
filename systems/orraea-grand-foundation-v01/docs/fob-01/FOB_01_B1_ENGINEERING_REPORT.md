# KAMMI FRONTIER · FOB-01 Package 01 Execution & Engineering Report

- **Track B Disposition:** `FOB_01_B1_ENGINEERING_READINESS_COMPLETE_NO_PROMOTION`
- **Stage B2 Readiness:** `READY_FOR_STAGE_B2_OPT_IN_WIRING_NO_DEFAULT_CHANGE`
- **Track A (`H1-C3`) Disposition:** `H1_C3_DEV_CALIBRATION_COMPLETE_NO_CONFIRMATION` (`calibration_stable = false`, `h1_c3_ready_for_confirmation = false`)
- **Confirmatory H1 Gate:** `ON_HOLD_UNCONSUMED_72_QUERY_PACKET`
- **Repository Identity:** `C:\code land\clean-rust` · branch `loopus-qwen35-08b-2026-10-02` · commit `4daf48d0` (`4daf48d04c9930255f2df05139f97343cc0c0f04`)
- **Parent Package:** `research:kammi-frontier-fob-01-package-v01`

---

## 1. Track B · Persistent Hybrid Runtime (`kammi-hybrid-runtime`)

### B1.1 In-Process Linking & Build Verification
- Workspace [`program-infrastructure/kammi-hybrid-runtime`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/Cargo.toml) (`Cargo.lock` sha256 `b4b92a077c19d1255bae5228aebe503a512a212e7696b32527464b2db2294f1e`) compiles cleanly offline under `CARGO_TARGET_DIR=D:\cargo-targets\kammi-hybrid-runtime`.
- `phoenix-lexical-qps` (via `experiments/phoenix-wild-02` shim) and `phoenix-wild-02` link **in-process** alongside `kammi-embed`, `phoenix-memory-embeddings`, `phoenix-turboquant`, and `kammi-link-library` with **`0` canonical crate modifications** and **`0.0 ms` IPC overhead**.
- Offline release suite (`cargo test --release --offline --workspace`): **`4 passed; 0 failed`** (`test_read_only_library_interface_smoke`, `test_access_policy_blocks_security_sealed_and_consumed_panels`, `test_ast_heading_stack_and_dedup_aliases`, `test_incremental_reuse_interrupted_build_rollback_and_revocation`).

### B1.2 Five-Bucket Authorized Corpus & Exclusion Snapshot
- Source SQLite: `library_index.sqlite` (`8,121` rows scanned in `6994.4 ms`).
- Admitted corpus (`gen-0001-live-library`): **`402` documents / `2,684` sections / `5,163` spans** (`0` AST hierarchy violations, `16` dedup aliases, `12` revision groups).
- Exclusions (`7,719` rows rejected fail-closed):
  - `1_security_and_authority`: `1,481`
  - `2_protected_and_consumed_evaluation`: `1,542`
  - `3_semantic_content_ineligible`: `864`
  - `4_unsupported_format_and_telemetry`: `3,816`
  - `5_exact_duplicate_alias`: `16`

### B1.3 Persistent Generation, Incremental Embed Lifecycle & Rollback
- Store path: `C:\Users\shuga\AppData\Local\KammiHybridRuntime\fob01-b1` (`generation_id = gen-0001-live-library`).
- Snapshot digests: `sha256 = bbf7c0d40f973da37f54f9fd958bcadc9e24ec2bc19f5d208e4423335650b071`, `blake3 = 1354291a7822d2a3797ae4932ae8e129f4c39a7990b2357568dc71b2228e44f1`.
- Incremental `embed_reuse_key` lifecycle (`5,163` spans): reused **`3,283`** (`63.59%`) from verified H0-SCALE `.phxe1`, live-embedded **`1,880`** new/changed spans, spot parity `min_cosine = 0.9999999716064717`, batch/single `min_cosine = 0.9999999716064717` (`parity_passed = True`).
- Live delta & fault-tolerance suite (`lc-gen-001` -> `lc-gen-002` -> interrupted `lc-gen-003` -> rollback to `lc-gen-001`):
  - Delta reuse: **`117` / `120` (`97.5%`)** with `+2 added docs, 1 modified doc, 1 deleted doc, 1 duplicate alias`.
  - Interrupted `.staging` preserved `CURRENT` (`interrupted_staging_preserves_current = True`, `contract_change_invalidation_verified = True`).
  - Rollback & live revocation: restored `lc-gen-001` cleanly and redacted `21` newly revoked hits (`security_revocation_effective_after_rollback = True`).
- Footprint: generation disk **`33.26 MiB`** (`34,873,093` B: `.phxe1` `16,356,800` B, TQ4 `.phxq1` `2,047,040` B, TQ2 `.phxq1` `1,054,784` B, QPS est `11,867,119` B, WILD-02 est `8,706,472` B across `61,228` / `112,832` accepted edges); process working set **`679.76 MiB`**.

### B1.4 Direct End-to-End Retrieval & Fidelity Benchmarks (`n = 21` live-mapped DEV queries)
- Library SQLite `FTS5` reference (`28` DEV queries): `256` hits, cold `1192.11 ms`, warm `p50 = 64.56 ms`, `p95 = 105.34 ms`.
- Direct concurrent 3-way RRF (`hybrid_rrf_3way_exact`, `k=30`, QPS `1.0`, Gemma `1.25`, WILD-02 `0.85`, pool `24`, `1,500`-token pack) achieved **`warm p50 = 54.63 ms`, `p95 = 75.75 ms`** (clearing `E1 <= 150 ms` by `~2×`, `1.62×` speedup vs sequential `88.62 ms` p50 with negligible ORT/QPS/WILD-02 thread contention).
- **`tq4_rerank64` Equivalence:** `1.000 / 1.000 / 1.000 / 1.000` fidelity (`overlap / nDCG / top1 / order_parity`) at **both** `top-10` AND `fusion_depth = 24` (`conc warm p50 = 56.70 ms`, `p95 = 76.64 ms`).

| Method | Mode | nDCG@10 | Recall@10 | MRR@10 | pkN@1500 | Witness@1500 | Cold (ms) | p50 (ms) | p95 (ms) | Max (ms) | Exact Fidelity (overlap/nDCG or k24) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `qps_l0` | `sequential` | 0.4409 | 0.5794 | 0.4480 | 0.4275 | 0.333 | 1.40 | 0.63 | 1.20 | 1.43 | reference / exact |
| `exact_gemma300_q4` | `sequential` | 0.4490 | 0.5714 | 0.5009 | 0.4490 | 0.286 | 78.91 | 57.39 | 109.20 | 126.72 | reference / exact |
| `wild02` | `sequential` | 0.4419 | 0.5873 | 0.4639 | 0.4355 | 0.381 | 27.61 | 29.93 | 40.71 | 45.66 | reference / exact |
| `hybrid_rrf_3way_exact` | `sequential` | 0.5596 | 0.6746 | 0.6389 | 0.5512 | 0.381 | 81.02 | 88.62 | 111.39 | 142.19 | reference / exact |
| `hybrid_rrf_3way_exact` | `concurrent` | 0.5596 | 0.6746 | 0.6389 | 0.5512 | 0.381 | 54.10 | 54.63 | 75.75 | 76.34 | reference / exact |
| `hybrid_rrf_3way_tq4_rerank64` | `sequential` | 0.5596 | 0.6746 | 0.6389 | 0.5512 | 0.381 | 79.87 | 87.65 | 110.16 | 122.38 | top10=1.000/1.000; k24=1.000/1.000 |
| `hybrid_rrf_3way_tq4_rerank64` | `concurrent` | 0.5596 | 0.6746 | 0.6389 | 0.5512 | 0.381 | 53.29 | 56.70 | 76.64 | 83.80 | top10=1.000/1.000; k24=1.000/1.000 |
| `hybrid_rrf_3way_tq2_rerank64` | `concurrent` | 0.5596 | 0.6746 | 0.6389 | 0.5512 | 0.381 | 53.71 | 55.01 | 72.75 | 72.92 | top10=0.996/0.997; k24=0.996/0.893 |

### B1.5 Stage B2 Readiness Assessment
- **Recommendation:** `READY_FOR_STAGE_B2_OPT_IN_WIRING_NO_DEFAULT_CHANGE`.
- **Tracked Engineering Gap (Non-Blocking):** `QpsIndex` (`139.6 ms`) and `TypedGraphIndex` (`855.8 ms`) currently rebuild from serialized spans in `~1.0 s` when loading a generation. Persisting mmap-ready binary QPS/WILD-02 tables is deferred cleanly to Stage B2 optimization without blocking opt-in runtime wiring.

---

## 2. Track A · Independent `H1-C3` DEV Calibration & Protocol Clarification

- **Disjoint DEV Probe Set:** [`dev_probes_h1_c3_calibration.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/queries/dev_probes_h1_c3_calibration.json) (`16` queries `PC01..PC16`; `0` span overlap and `0` doc overlap with `dev_queries_h0.json` and `dev_queries_h0_scale.json`).
- **Parsimonious Pre-Declared Rule:** `max(entailment) >= tau_abstain` over `1,500`-token `hybrid_rrf_3way` packed packet (`6–13` spans, median `8`), flagging `contradiction >= 0.50` defeaters cleanly (`defeater_flag_recall = 1.000`, `defeater_retention_rate = 1.000`).
- **Cohort A Fit (`N = 28`):** Selected `tau_abstain = 0.10` (`youden_j = 0.958`, `accuracy = 0.964`, `false_abstention = 0.042`, `false_sufficiency = 0.000`).
- **Independent Cohort B OOS (`N = 16`):** **`accuracy = 0.750`**, `false_abstention = 0.000` (`0/7`), **`false_sufficiency = 0.444` (`4/9` negatives fooled `tau = 0.10`: `PC05 = 0.397`, `PC08 = 0.167`, `PC10 = 0.143`, `PC16 = 0.452`)**, `youden_j = 0.556`; LOQO (`n = 44`) `tau_mean = 0.0998 [0.09, 0.10]`, `acc = 0.864`, `TPR = 0.968`, `TNR = 0.615`.
- **Latency (`H1-C3`):** Post-pack NLI cold `1692.3 ms`, warm `p50 = 1416.8 ms`, `p95 = 2093.8 ms`; total E2E cold `1748.6 ms`, warm `p50 = 1511.1 ms`, `p95 = 2163.2 ms`.
- **Calibration Verdict:** **`calibration_stable = false`, `h1_c3_ready_for_confirmation = false`**. Recorded transparently in [`H1_QUAL_PROTOCOL_V03_CLARIFICATION_01.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03_CLARIFICATION_01.md) alongside conjunctive `nDCG@10` + `WitnessSetComplete@1500tok` IUT Holm-Bonferroni rules and explicit `CI_95_low > -Delta_NI` margins. `H1-C3` is withheld from confirmatory H1 unless redesigned in an independent DEV cycle.

---

## 3. Deliverable Integrity & Hash Ledger

All `21` preserved baseline/protocol/query artifacts verified intact on disk (`all_preserved_files_verified = true`, `protected_path_edits = 0`, `synthetic_l0_board_posts = 0`). Primary Package 01 execution artifacts:

| Artifact | Workspace Relative Path | Size (B) | Verified SHA-256 |
|---|---|---:|---|
| [`FOB_01_B1_EXECUTION_RECEIPT.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B1_EXECUTION_RECEIPT.json) | `docs/fob-01/FOB_01_B1_EXECUTION_RECEIPT.json` | 39,398 | `0fe92fbd12b29d4d9518c7532d74a2a2eefffa9024e2097f2c75e45e89d571ac` |
| [`FOB_01_B1_COMPONENT_DEPENDENCY_MANIFEST.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B1_COMPONENT_DEPENDENCY_MANIFEST.json) | `docs/fob-01/FOB_01_B1_COMPONENT_DEPENDENCY_MANIFEST.json` | 2,191 | `cfeabf9fd9433eb4fbac08b7bf74ab2e054ade4103000f0f6b325643f0cac36f` |
| [`FOB_01_B1_CORPUS_AND_EXCLUSION_MANIFEST.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B1_CORPUS_AND_EXCLUSION_MANIFEST.json) | `docs/fob-01/FOB_01_B1_CORPUS_AND_EXCLUSION_MANIFEST.json` | 1,169 | `46c00e33e95c19a5db7d544850650d24dc00edb7e99c9f501b38094a792286b3` |
| [`FOB_01_B1_HYBRID_GENERATION_MANIFEST.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B1_HYBRID_GENERATION_MANIFEST.json) | `docs/fob-01/FOB_01_B1_HYBRID_GENERATION_MANIFEST.json` | 5,234 | `bacc62175e210c5d46676ead4f0f4c711df4c8ebf807398069e4be6105054967` |
| [`FOB_01_B1_LIFECYCLE_AND_BENCHMARK_RESULTS.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B1_LIFECYCLE_AND_BENCHMARK_RESULTS.json) | `docs/fob-01/FOB_01_B1_LIFECYCLE_AND_BENCHMARK_RESULTS.json` | 16,911 | `61e34947fbfd6acd9b0ff157c165e6c7e6006767a2a538b097d6c00d685796ac` |
| [`H1_C3_DEV_CALIBRATION_RECEIPT.json`](file:///C:/code land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_C3_DEV_CALIBRATION_RECEIPT.json) | `experiments/phoenix-hybrid-01/reports/H1_C3_DEV_CALIBRATION_RECEIPT.json` | 113,766 | `730b8fc957ee84d41e565cbe3c0fe711353df220c6784903a5fffc4cab45050d` |
| [`dev_probes_h1_c3_calibration.json`](file:///C:/code land/clean-rust/experiments/phoenix-hybrid-01/queries/dev_probes_h1_c3_calibration.json) | `experiments/phoenix-hybrid-01/queries/dev_probes_h1_c3_calibration.json` | 7,425 | `07fe8aa69ec973b275da8e3b54f8c8634397e9f75f3cd08d7d6b2d93d0944a20` |
| [`H1_QUAL_PROTOCOL_V03_CLARIFICATION_01.md`](file:///C:/code land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03_CLARIFICATION_01.md) | `experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V03_CLARIFICATION_01.md` | 6,871 | `26768cd1771ea875a54e8310fb953be16d5728ceb27faf94dadac42d748dea05` |
