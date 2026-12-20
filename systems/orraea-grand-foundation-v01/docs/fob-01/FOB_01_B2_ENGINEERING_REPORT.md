# KAMMI FRONTIER · FOB-01 Stage B2 Engineering & Acceptance Report

- **Directive:** `KAMMI-FRONTIER-FOB-01-STAGE-B2` (`DUAL_SCIENTIST_CONCURRENCE_FOB_01_STAGE_B2`)
- **Track B Disposition:** `FOB_01_B2_OPT_IN_OPERATIONAL_COMPLETE_NO_DEFAULT_PROMOTION`
- **Stage B3 Recommendation:** `READY_FOR_STAGE_B3_PRIORITY2_AND_3_OPT_IN_DEV_HILLCLIMB`
- **Scientific Disposition:** `H1_C3_MAX_ENTAILMENT_NOT_QUALIFIED` · Confirmatory H1 `ON_HOLD_UNCONSUMED_72_QUERY_PACKET`
- **Queued Investigation:** `PHOENIX-INGEST-01` registered as `research:phoenix-ingest-01-queued-proposal-v01` (`proposed`, excluded from B2 acceptance & baseline)

---

## 1. Disabled-by-Default Overhead, Static Schema & Strict Lazy Loading
- Gateway binary supports `--enable-hybrid-runtime-exp` (default **`false`**), `--hybrid-store-dir`, `--hybrid-telemetry-jsonl`, and `--hybrid-model-dir`.
- **Static MCP tool schema (`/mcp/library/v1` & `/mcp/v1`):** Permanently registers **`library_search_hybrid_exp`** (`9` Library tools; `static_schema_identical_across_flag = True`). Existing `library_search` contract is untouched.
- **Disabled baseline memory & ORT isolation:**
  - Isolated disabled RSS: **`12.78 MiB`** (`13,402,112` B startup; `ort_dll_loaded = False` startup & `False` after calls).
  - Live `127.0.0.1:4196` gateway deployed Stage B2 binary (disabled-default): `13.02 MiB` (`13,647,872` B vs `16.95 MiB` pre-B2 process; `0` ORT DLLs, `hybrid_runtime_exp_enabled = false`, `hybrid_runtime_exp_loaded = false`, `public_origin_health = ok`).
  - Disabled tool calls return `status = "HYBRID_RUNTIME_DISABLED"` (`actual_backend_used = "none"`) or explicitly labeled `actual_backend_used = "sqlite_fts5_reference"` (`fallback_hits = 9`) when `fallback_fts5 = true`.
- **Strict lazy-load verification (enabled BEFORE 1st opt-in query):**
  - Pre-lazy RSS = **`13.31 MiB`** (`+0.527 MiB` vs disabled baseline — well within normal OS process variance), `ort_dll_loaded = False`, `health_loaded = False`.
  - Post-lazy RSS (after 1st `library_search_hybrid_exp` query) = **`384.79 MiB`** (`+371.48 MiB`, `ort_dll_loaded = True`).

---

## 2. Binary Index Persistence (`gen-0002-b2-binary`) & Zero-Edit Parity
- Published immutable `gen-0002-b2-binary` in `C:\Users\shuga\AppData\Local\KammiHybridRuntime\fob01-b2` (`100%` reuse of `5,163` `.phxe1` span vectors from preserved B1 `gen-0001-live-library`).
- Added BLAKE3-verified mmap binary files cleanly without editing any canonical Phoenix crate (`canonical_crates_modified = 0`):
  - `corpus_spans.phxsp` (`8,229,287` B)
  - `wild02_graph.phxw2` (`31,311,992` B — direct zero-rebuild persistence of `TypedGraphIndex` + `DiscourseAnalysis` + `IDF` + `Passages`)
  - `qps_feed.phxqps` (`3,948,884` B — BLAKE3-verified binary feed + `QpsStats` parity guard, reconstructed concurrently on worker thread while keeping canonical `phoenix-lexical-qps` untouched).
- **Startup load speedup:** B1 legacy open `1,310.99 ms` (`wild02 = 1,014.32 ms`) -> **B2 binary cold `326.35 ms`, warm `p50 = 306.43 ms`** (**`4.28×` faster**; `wild02_load_ms = 127.82 ms`, `qps_load_ms = 185.85 ms`).
- **Exact parity vs B1 rebuild (`28/28` H0-SCALE queries):** `qps_top10_exact_matches = 28/28` (`max_score_diff = 0.0`), `wild02_top10_exact_matches = 28/28` (`max_score_diff = 0.0`).

---

## 3. Reconciled Timer Audit & Operational Latency Separation
- **Timer bug resolved:** B1 `evaluate_packets` aggregated `t_*_warm_p50_ms` over `first_packets` (`sweep 0`, containing cold first ORT invocation) while `direct_e2e_wall_ms` aggregated `sweeps 1..2`. Fixed via `evaluate_packets_with_warm` + per-invocation `check_packet_containment` before percentile aggregation (**`0` violations across `56` checked warm runs per backend**):

| Method | Mode | nDCG@10 | E2E p50 (ms) | E2E p95 (ms) | Embed p50 | Lex p50 | ANN p50 | Graph p50 | Checked | Violations | Matched |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `qps_l0` | `sequential` | 0.4409 | 0.60 | 0.99 | 0.00 | 0.33 | 0.00 | 0.00 | 56 | 0 | True |
| `exact_gemma300_q4` | `sequential` | 0.4490 | 58.23 | 76.94 | 57.02 | 0.00 | 0.98 | 0.00 | 56 | 0 | True |
| `wild02` | `sequential` | 0.4419 | 35.14 | 43.58 | 0.00 | 0.00 | 0.00 | 34.90 | 56 | 0 | True |
| `hybrid_rrf_3way_exact` | `sequential` | 0.5596 | 96.03 | 120.39 | 57.78 | 0.45 | 1.03 | 35.33 | 56 | 0 | True |
| `hybrid_rrf_3way_exact` | `concurrent` | 0.5596 | 58.41 | 76.30 | 57.01 | 0.46 | 0.97 | 36.78 | 56 | 0 | True |
| `hybrid_rrf_3way_tq4_rerank64` | `sequential` | 0.5596 | 94.64 | 132.84 | 61.36 | 0.45 | 0.79 | 36.95 | 56 | 0 | True |
| `hybrid_rrf_3way_tq4_rerank64` | `concurrent` | 0.5596 | 56.55 | 76.82 | 55.73 | 0.44 | 0.65 | 37.07 | 56 | 0 | True |
| `hybrid_rrf_3way_tq2_rerank64` | `concurrent` | 0.5596 | 56.01 | 77.39 | 55.00 | 0.43 | 0.35 | 35.70 | 56 | 0 | True |

- **Three-tier MCP Latency Separation (Warm Opt-In & Live Connector):**
  1. **Internal Query-to-Context Latency (`t_e2e_wall_ms`, `n = 16`, `0` containment failures):** `p50 = 37.56 ms`, `p95 = 63.92 ms` (`cold_generation_load_ms = 407.21 ms`, `cold_first_mcp_rtt_ms = 5651.93 ms`).
  2. **Local Loopback MCP Round-Trip Latency:** Opt-in `127.0.0.1:4198` `p50 = 43.44 ms`, `p95 = 68.83 ms` (`mcp_handler_wall p50 = 38.58 ms`); Live disabled-default `127.0.0.1:4196` FTS5-fallback warm `p50 = 43.02 ms`.
  3. **Remote Permanent Endpoint (`https://kammi-link.kittcloudworx.dpdns.org/health`, tunnel hop check):** `cold=98.24 ms, warm p50=130.05 ms (status=ok)`.

---

## 4. Revision-Group Discrepancy Audit & Security Acceptance
- **H0-SCALE (`469` docs, `23` groups) vs SQLite B1/B2 (`402` docs, `12` v1 groups):**
  - `11` groups preserved identically in both.
  - **`10` groups split into singletons by `normalize_revision_stem` v1** (`-v1.1` / `-v1.3` dotted-version suffix stopped `.rfind(['-','_','.'])` at `.`, including 9 `bonsai-05-osg` families).
  - **`2` groups absent** (`program-infrastructure/`, `rust-native/`) because SQLite Lab Library only roots `docs/`, `experiments/`, `preservation/`.
  - **`normalize_revision_stem_v2` verified:** recovers **`23` multi-revision groups** on the live SQLite corpus (all in-scope families recovered for Priority 2!).
- **Negative & Security Acceptance:** Unauth -> `401`; `custody:*` (`library_get_record` & `library_search_hybrid_exp`) -> `-32003`; opaque `art_*` handles + live revocation update redacted `1` revoked hit with `0` leaks; missing/corrupt generation returned `status = "GENERATION_UNAVAILABLE"`, `actual_backend_used = "sqlite_fts5_reference"`; JSONL telemetry wrote `19` structured lines.

---

## 5. Deliverable Digest Ledger

| Artifact | Workspace Relative Path | Size (B) | Verified SHA-256 |
|---|---|---:|---|
| [`FOB_01_B2_EXECUTION_RECEIPT.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B2_EXECUTION_RECEIPT.json) | `docs/fob-01/FOB_01_B2_EXECUTION_RECEIPT.json` | 30,811 | `b70b7d2de2021a1b4dde6baa660c67039da5c3bf39de1741e00f19e3855f2b9b` |
| [`FOB_01_B2_BINARY_INDEX_MANIFEST.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B2_BINARY_INDEX_MANIFEST.json) | `docs/fob-01/FOB_01_B2_BINARY_INDEX_MANIFEST.json` | 3,101 | `185a2c0824ad2a59bf2055b8d9f566c04999fed0c64aa3823a30875124df0386` |
| [`FOB_01_B2_REVISION_GROUP_AUDIT.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B2_REVISION_GROUP_AUDIT.json) | `docs/fob-01/FOB_01_B2_REVISION_GROUP_AUDIT.json` | 10,730 | `ec44585e954ba653741da36bec40c124c0d425a42acfd424c434cc7da9a51094` |
| [`FOB_01_B2_LIFECYCLE_AND_BENCHMARK_RESULTS.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B2_LIFECYCLE_AND_BENCHMARK_RESULTS.json) | `docs/fob-01/FOB_01_B2_LIFECYCLE_AND_BENCHMARK_RESULTS.json` | 22,495 | `1f437a6bda438bb2437c077b78a95b71b878f818bf2918b023c53f4abac02268` |
| [`FOB_01_B2_MCP_ACCEPTANCE_RECEIPT.json`](file:///C:/code land/clean-rust/docs/fob-01/FOB_01_B2_MCP_ACCEPTANCE_RECEIPT.json) | `docs/fob-01/FOB_01_B2_MCP_ACCEPTANCE_RECEIPT.json` | 2,210 | `864873099e1c5e41c68f0067376e966823220c632a497604f16092eb8d2368b5` |
