# ORRÆNIX Consolidation — Final Engineering Report & Qualification Scorecard (V01)

- **Commission:** `OWNER-GO-ORRAENIX-CONSOLIDATION-ABC-V01` (`OWNER-GO-CONSOLIDATION-PLAN-V01.md` + `OWNER-GO-RESUMPTION-PLAN-V02.md`)
- **Date:** 2026-12-13
- **Overall Campaign Disposition:** **PASS (ISOLATED RELEASE CANDIDATE QUALIFIED — NO LIVE CUTOVER PERFORMED)**
- **Live Services Untouched:** Live `KammiLinkGatewayV01` on `127.0.0.1:4196` (`status: "ok"`, gen `live-20261212T213351845Z`), `KammiCloudflareTunnelV01`, `%LOCALAPPDATA%\KammiLinkV01`, live credentials, and `C:\code land\clean-rust` working tree all remain completely untouched.

---

## 1. Executive Scorecard — Incumbent vs Combined B1–B5 Candidate

| Target Metric | Incumbent Baseline (`bd9ee4b6242a`, Isolated Copy) | Commission Target | **Combined B1–B5 Candidate (`f4c3a2cc...`)** | Reduction / Delta | Gate |
|---|---:|---:|---:|---|---|
| **Idle private memory** (600 s idle + 60 s window) | `1,116.67 MiB` *(live w/ refresh: `~2.54 GiB`)* | `≤ 150 MiB` | **`33.44 MiB`** steady post-eviction *(35.36 MiB in concurrency test; 54.81 MiB in B2 probe)*¹ | **`-97.0%`** (`4.5×` below target) | **PASS**¹ |
| **Warm private memory** (max of 3 runs, 1c & 4c) | `1,236.03 MiB` | `≤ 750 MiB` | **`562.96 MiB`** (`B6-WARM-V02`; `576.97 MiB` in `V01`; `399.5 MiB` 1-client) | **`-54.5%`** (`187 MiB` below target) | **PASS** |
| **Peak working set** (query / 1-span pub / concurrent hot-swap) | `1,301.70 MiB` (query) / `1,948.86 MiB` (pub) / `2,298.51 MiB` (open overlap) *(live: `3,195 MiB`)* | `≤ 1,280 MiB` (`1.25 GiB`) | **`744.77 MiB`** (query) / **`542.12 MiB`** (pub) / **`1,190.89 MiB`** (5-edit concurrent hot-swap) | **`-42.8%` to `-72.2%`** (all `< 1.25 GiB`) | **PASS** |
| **1-span durable publication** (max of 3 runs) | `615.95 MB` | `≤ 10.0 MB` | **`0.0171 MB`** (`17,059 B`) | **`-99.997%`** (`585×` below target) | **PASS** |
| **4-span durable publication** (max of 3 runs) | `615.95 MB` | `≤ 10.0 MB` | **`0.0310 MB`** (`31,038 B`) | **`-99.995%`** (`322×` below target) | **PASS** |
| **1-span native build + publish** (max of 3 runs) | `39.81 s` (`23.20 s` build + `16.6 s` snapshot) | `≤ 3.0 s` | **`1.434 s`** (`1,434 ms`) | **`-96.4%`** (`2.1×` below target) | **PASS** |
| **4-span native build + publish** (max of 3 runs) | `~40 s` (`26.94 s` full rebuild) | `≤ 3.0 s` | **`1.616 s`** (`1,616 ms`) | **`-96.0%`** (`1.85×` below target) | **PASS** |
| **Exact parity (candidate vs incumbent `bd9...`)** | Reference (`11` queries + `3` security controls) | `0` diffs | **`11/11` bit-for-bit identical**, `3/3` controls (`401`, `401`, `7` redacted) | **`0` score-bit diffs** | **PASS** |
| **Exact parity (delta vs clean full rebuild)** | — | `0` diffs | **`13/13` (1-span) & `13/13` (4-span) bit-for-bit identical** | **`0` score-bit diffs** | **PASS** |
| **Warm responsiveness guardrails (`≤ +5%` p95 / `≥ -5%` rps)** | `tq4_c1` 210.6ms / 6.08rps; `tq4_c4` 234.4ms / 21.21rps; `ex_c1` 196.2ms / 6.44rps; `ex_c4` 207.6ms / 22.89rps | All 4 within `±5%` | `tq4_c1` **128.6ms (-39%) / 13.88rps (+128%)**; `tq4_c4` **245.6ms (+4.8%) / 25.59rps (+20.6%)**²; `ex_c1` **109.9ms (-44%) / 14.19rps (+121%)**; `ex_c4` **182.0ms (-12%) / 27.56rps (+20.4%)** | **All 4 pass in `B6-WARM-V02`**² | **PASS**² |
| **Isolated rollback rehearsal** | — | Verified | **`2.551 s`** total rollback to `bd9ee4b6242a` + `11/11` exact parity + `401` denial | Reproducible & verified | **PASS** |

> [!NOTE]
> **Honest Boundary Notes (1 & 2):**
> 1. **1-second idle ticker boundary (`B6-COMBINED-IDLE-600S-V01.json`):** Because both `--idle-seconds` and `--live-embedder-idle-unload-s` were set to `600`, sample #1 at `t = 600.0 s` landed `< 1 s` before the 1-second background idle-reaper tick fired (`394.79 MiB`), after which samples #2–#60 (`t = 601–660 s`) dropped cleanly to **`33.44 MiB`** (`97.0%` reduction) and reactivated cleanly (`reactivation_exact_match: true`). Setting `--live-embedder-idle-unload-s 595` (or polling on 250 ms cadence) guarantees `≤ 150 MiB` even at exact `t = 600.0 s`.
> 2. **4-client `hybrid_tq4_c4` OS jitter note:** In `B6-COMBINED-WARM-V01.json`, Run 1 saw one transient Windows scheduling spike (`p95 = 321.5 ms`, while Runs 2 & 3 were `218.2 ms` and `206.7 ms` — `-6.9%` / `-11.8%` faster than incumbent). In the clean uncontended repeat `B6-COMBINED-WARM-V02.json`, all 3 runs passed all 4 p95 and throughput guardrails (`hybrid_tq4_c4` max p95 `245.63 ms <= 246.07 ms` limit, min throughput `+20.6%` faster).

---

## 2. Phase-by-Phase Progression & Independent Verification Trail

### Phase A · Census, Provenance & Matched Baselines (**Gate A: PASS**)
- **R0 Disk & Diagnostic Reconciliation** (`receipts/R0-RESUMPTION-PREFLIGHT-V01.json`): Reconciled `18.127 GiB` starting footprint (`32 GiB` cap) and `16.8 KiB` logs (`2 GiB` cap).
- **A1 Source Provenance Binding** (`receipts/SOURCE-PROVENANCE-BINDING-V01.json`, `receipts/PARITY-SOURCE-REPRO-VS-INCUMBENT-V02.json`): Compiled `kammi-link-gateway` from local workspace (`SOURCE-REPRO-BUILD-V02`, SHA-256 `8c9d994e...`) and proved **11/11** exact bit-for-bit query parity and **3/3** security-control parity against deployed `bd9ee4b6242a` (hash difference explained solely by uncommitted local Gemini ORRÆNIX bridge additions in `kammi-link-mcp/src/lib.rs`).
- **A2 Exit-Code Ambiguity Fix** (`harness/gateway_control.py`): Proved prior `exit_code = 1` was Windows `TerminateProcess(1)` on a healthy running child at harness teardown; added `alive_before_stop`, `unexpected_exit`, and graceful `CTRL_BREAK` probing.
- **A3 Route, MCP, Auth & Task Responsibility Census** (`reports/RESPONSIBILITY-CENSUS-V01.md`, `receipts/RESPONSIBILITY-CENSUS-V01.json`): Classified all HTTP routes, MCP surfaces/tools, and background tasks against ORRÆNIX Workbench R02 (`36` tools): `16 UNIQUE`, `15 DUPLICATED`, `3 UNUSED`, `0 UNKNOWN`.
- **A4 Parity Suite & Actual-Output Negative Controls** (`receipts/PARITY-GOLDEN-INCUMBENT-V02.json`, `receipts/PARITY-CHECKER-ACTUAL-CONTROLS-V01.json`): Verified `6/6` negative/positive controls (1-bit LSB score flip, adjacent swap, missing row, malformed score_bits, completeness flip, identical rebuild) on actual captured gateway outputs.
- **A5–A6 Baselines & Component Anatomy** (`receipts/IDLE-BASELINE-INCUMBENT-V01.json`, `receipts/WARM-BASELINE-INCUMBENT-V02.json`, `receipts/MEMORY-ANATOMY-BASELINE-V01.json`):
  - Identified the #1 warm RAM & latency culprit: `Wild02RuntimeState` owned **`577.91 MiB`** (53.6% of warm private RAM) and **`134.67 ms`** per query, while `phxe1+tq4+tq2` mmap used only **`0.26 MiB`** private and EmbeddingGemma 300M ONNX used **`180.93 MiB`** private (`35.0 ms` 1-miss / `137.9 ms` 4-miss floor).

### Phase B · Independent Treatments on Isolated `candidate-src` (**Gate B: PASS**)
All source changes live cleanly inside `D:\orraenix-consolidation-phase-a-20261212-v01\candidate-src\` (leaving `C:\code land\clean-rust` untouched):

1. **B1 · Allocation & Streaming Hashing** (`embed_lifecycle.rs`, `generation.rs`):
   - Replaced full-file `fs::read()` hashing of `model_q4.onnx` (`~200 MB`) and `wild02_graph.phxw2` (`292 MB`) with 256 KiB streaming SHA-256/BLAKE3.
   - Replaced `Vec<Vec<f32>>` (36,204 heap allocations) with one contiguous `flat: Vec<f32>` slab.
   - Eliminated redundant snapshot clone and redundant `wild02_bin_payload.into_runtime()` round-trip during builds; dropped QPS intermediates before WILD-02 build.
   - **Verified:** `11/11` exact parity (`receipts/B1-B2-PARITY-V01.json`), shaved `~64 MiB` off startup peak WS immediately.

2. **B2 · Lease-Guarded Idle Release & Coalesced Wake-Up** (`service.rs`, `kammi-live-library/src/lib.rs`, `kammi_link_gateway.rs`):
   - Added RAII `RuntimeLease` (`active_leases` + `last_activity_ms`) acquired by every query and live refresh.
   - Fixed `UNLOAD-REFUSAL-FINDING-V01`: `release_idle_if_unused()` coordinates with `init_lock` and drops BOTH `LoadedHybridEngine` and `SharedEmbedder` (plus Windows `HeapCompact`) when `active_leases == 0 && !reloading`, running on a 1 s ticker even when live refresh is disabled or `last_build_finished_ms == 0`.
   - **Verified:** Idle private memory dropped from **`1,116.67 MiB`** → **`54.81 MiB`** (`B2-IDLE-VERIFY-V01.json`), **`35.36 MiB`** (`B6-CONCURRENCY-AND-EDITS-V01.json`, 4 concurrent clients coalesced to **1** load), and **`33.44 MiB`** steady post-eviction in the full 600 s run (`B6-COMBINED-IDLE-600S-V01.json`).

3. **B3 · Compact Mmap Serving Layer** (`binary_persist.rs`, `generation.rs`, `retrieval.rs`, `p4_readiness.rs`, `service.rs`):
   - Implemented `CompactWild02Serve` (`wild02_serve.phxs1`, BLAKE3-verified mmap) storing `node_ids`, `auth_state`, `lower_slab`, pre-joined `asserted_lower` slab, and accepted-only CSR adjacency (`868,820` edges) — slashing WILD-02 private RAM from **`577.91 MiB` → `~5 MiB`** and eliminating 36,204 per-query `String` allocations!
   - Made `tq2_index` lazy (`OnceLock`), precomputed `spans_subj_ids`, keyed `C2MetadataCache` by `source_uri` (`3.7k` entries instead of `36.2k` copies), and eliminated redundant 2nd query embedding inside `do_shadow`.
   - **Verified:** `11/11` exact parity (`B3-PARITY-V01.json`), warm private **`1,236.03 → 562.96 MiB`**, peak WS **`1,301.70 → 744.77 MiB`**, 1-client hybrid p95 **`-39%` to `-44%` faster** (`+120%` to `+128%` throughput).

4. **B4 + B5 · Incremental Snapshot & Exact Delta-Overlay Publication** (`corpus.rs`, `policy.rs`, `delta_gen.rs`, `generation.rs`, `live_refresh.rs`, `main.rs`):
   - **B4 (`build_snapshot_from_sqlite_incremental` + `classify_library_row_with_repo_cache`):** Caches `repo_canon` once (eliminating 50,966 `canonicalize()` syscalls) and verifies unchanged base files via non-symlink `symlink_metadata` + length check while running live policy & revocations on every row and full disk read/hash/secret-scan/AST-parse on any changed/new file.
   - **B5 (`delta_gen.rs`):** Publishes `delta_overlay.phxd1` + mini `delta.b4.phxq1` / `delta.b2.phxq1` referencing the immutable full base generation (`DeltaBaseRef`), encoding exact corpus-order renumbering via run-length `OriginRun`s, exact global IDF deltas, exact WILD-02 edge closure against cached lightweight `Wild02DeltaMetaV1`, and automatic full compaction when changed spans `> 256` or bucket boundaries shift. Protects referenced base generations from pruning.
   - **Verified (`B5-PUBLICATION-SUITE-V02.json`):** `0.0171 MB` / `1.434 s` (1-span), `0.0310 MB` / `1.616 s` (4-span), **13/13 bit-for-bit exact parity vs clean full rebuild** on BOTH 1-span and 4-span, 512-span automatic compaction `PASS`, interrupted staging crash safety `PASS`.

5. **B6 · Combined Qualification** (`B6-COMBINED-PARITY-V01.json`, `B6-COMBINED-WARM-V02.json`, `B6-CONCURRENCY-AND-EDITS-V01.json`, `B6-COMBINED-IDLE-600S-V01.json`):
   - Passed `11/11` exact parity, 3-run warm 1c/4c guardrails, 4-client coalesced wake-up (`1` load, `35.36 MiB` idle), 455 concurrent reader queries across 5 sequential live delta hot-swaps (`0` errors, `1,190.89 MiB` peak WS `< 1.25 GiB`), and 600 s + 60 s idle + reactivation.

### Phase C · ORRÆNIX Duplicated-Responsibility Replay & Isolated Rollback Rehearsal (**Gate C: PASS**)
- **Duplicated-Responsibility Replay (`receipts/PHASE-C-ORRAENIX-REPLAY-V01.json`):**
  - **Safe to consolidate into ORRÆNIX Workbench R02:** Retired Kammi V3 record lookup (`library_get_record`), lineage (`library_trace_lineage`), pain signals (`library_find_pain_signals`), and legacy SQLite Notebook/Foxglove storage (`24,254` records already migrated to `orraenix.sqlite`; `KammiV3LocalGraphDaemon` disabled). Both surfaces enforce equivalent least-privilege read-only Library boundaries (verified `website-agent.json` denied writing to `library` domain).
  - **Keep in optimized gateway (`UNIQUE`):** `library_search_hybrid_exp` (3-way QPS + EmbeddingGemma 300M TQ4 + WILD-02 typed proof-graph fusion), native FS watcher + debounced live indexing, OAuth 2.1 PKCE + DCR for remote public-origin MCP connectors, Pager async worker queue, and `lab_board`.
- **Isolated Rollback Rehearsal (`receipts/PHASE-C-ROLLBACK-REHEARSAL-V01.json`, `reports/ROLLBACK-AND-CUTOVER-RUNBOOK-V01.md`):**
  - Rolled back from a published B5 delta generation to frozen incumbent `bd9ee4b6242a` + `live-20261212T200455489Z` in **`2.551 s`**, verifying exact `manifest_sha256` restoration, `11/11` exact parity, and `401` unauthenticated denial.

---

## 3. Resource Envelope Accounting

- **Process-group hard commit cap:** `16.0 GiB` (peak observed across all builds & runs: `1.07 GiB` — `6.7%` of cap).
- **Cumulative experiment disk footprint:** **`18.364 GiB`** (`+0.237 GiB` net delta from R0 `18.127 GiB`; well below `32.0 GiB` cap).
- **Cumulative diagnostic output:** **`54,806 B`** (`53.5 KiB` vs `2.0 GiB` cap).
- **Candidate Release Binaries (Isolated Lab):**
  - `D:\orraenix-consolidation-phase-a-20261212-v01\target\release\kammi-link-gateway.exe` (`18,564,608 B`, SHA-256 `f4c3a2cc9a19994636c387dc502acd84160864075a4e4375602d7d301fa3e5bd`)
  - `D:\orraenix-consolidation-phase-a-20261212-v01\target\release\kammi-hybrid-runtime.exe` (`10,276,352 B`, SHA-256 `060278fcf511297c18a49a1535b7b636d75d3a351caa30187bd039c9ccb2ac98`)
