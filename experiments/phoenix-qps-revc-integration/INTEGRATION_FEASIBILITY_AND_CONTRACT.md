# Phoenix QPS `It3_RevC` — Integration Feasibility Report, Interface Contract, and Rollback Plan

**Confirmed Research Candidate:** `It3_RevC_FastLazy_StrictRevC_T4IdfCov085` (HELD_OUT Question A: **6 / 6 PASS**; BEIR `HELD_OUT` permanently retired).  
**Adapter Crate (Isolated, Opt-In):** `experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/` (`phoenix-qps-revc-adapter v0.1.0`).  
**Default Status:** **DISABLED BY DEFAULT** (`RetrievalMode::IncumbentL0`). Default Phoenix retrieval path (`phoenix-native/`) is **100% unmodified**. No live Kammi custody credentials or production authority decisions included.

---

## 1. Research Archive Integrity & HELD_OUT Execution Chronology Clarification

All frozen research artifacts across Iterations 0, 1, 2, 3-T8, and 3-RevC remain bit-for-bit untouched:
- Preregistration: `experiments/phoenix-contextual-retrieval-03/rev_c/HELDOUT_PREREGISTRATION.json` (SHA-256 `75ee7ff142aa1a0ae21114f43dbb474c41eaad1bf486d34d726e05e504d2a041`)
- Compiled Frozen Executable *(Pre-Run == Post-Run)*: `it3_revc_heldout_eval.exe` (SHA-256 `47280ddfe81cb5b0a2d55133917490974332cb6bb337f30165995563ef746529`)
- Execution Receipt: `experiments/phoenix-contextual-retrieval-03/rev_c/HELDOUT_EXECUTION_RECEIPT.json` (SHA-256 `4b1f938a0a1e362ceb59a2d597b669e9dcf5df267c595dbf38b45c81706a7324`)
- Predictions (`3,539` rows): `results/it3_revc_heldout_predictions.jsonl` (`36d087aa57cbc0d9944f9d854ffdc53d9b4b8234630c8dbed40be228916f09ef`)
- Raw Metrics: `results/it3_revc_heldout_eval.json` (`05e946d0f0e694a0fe87fa19adcb6acd3766ee60e04eee76309e678c4f4c07dc`)
- Raw Execution Log: `results/it3_revc_heldout_exec.log` (`2a697e8adab4638142163a57d2852064291d2d7cdea92b6783fef5c6921ee4cb`)

### Clarification of the `HELD_OUT` Execution Chronology
There was **NO initial failed `HELD_OUT` invocation and ZERO repeated runs**. The frozen HELD_OUT executable ran **exactly once** (`task-1338`). The `Command exited with code 1` / `NativeCommandError` header visible on lines 6–11 of `it3_revc_heldout_exec.log` was a **Windows PowerShell 5.1 pipeline artifact** caused by piping native Rust `stderr` (`eprintln!`) through `2>&1 | Tee-Object`:
1. `materialize_heldout_cohort.py` verified `HELDOUT_PREREGISTRATION.sha256`, verified all BEIR source hashes and zero overlap against `DEVELOPMENT` and `VALIDATION`, and wrote `heldout_queries_and_qrels.json` (`3,539` queries).
2. `it3_revc_heldout_eval.exe` then started ONCE, printed its first `eprintln!` progress header (`=== C6: Verifying Pinned Safety Regression Suites ===`), which PowerShell 5.1 wrapped as a `RemoteException / NativeCommandError` in `2>&1 | Tee-Object` and reflected as shell exit code `1` after the process finished.
3. The binary itself executed cleanly to normal completion (`0` internal errors), evaluating C6, `arguana` (280), `quora` (3,057), `trec-covid` (11), and `scidocs` (191) exactly once and writing all `3,539` prediction records and full metrics in that single invocation.

---

## 2. Production Economics Investigation (Full Genuine Phoenix/Bonsai Corpus)

Benchmarked via `staging_integration_bench` (`results/staging_integration_bench.json`) on **ALL `1,958` deduplicated genuine Phoenix/Bonsai documents `>= 4 KB`** (`60.17 MB` raw text across `docs/`, `phoenix-native/`, `rust/`, `program-infrastructure/`, `experiments/`, excluding BEIR/validation/held-out/build artifacts).

### 2A. Monolithic Document Chunking & Lossless Byte-Offset Provenance
Unchanged `QpsBuilder` V2.01 increments per-document `segment` (`u16`, max `65,535`) on every `.`, `!`, `?`, `\n`, `\r` (`phoenix-lexical-qps/src/tokenize.rs:30`). With `ChunkingConfig { max_chunk_bytes: 32_768, max_chunk_segments: 4_000 }`:
- **Rescued Monolithic Sources:** All **`19` files `> 256 KB`** — including both `> 65,535`-segment files (`docs/perfect_run2.md`: `2.69 MB` / `79,394` segs -> `87` chunks; `docs/perfect_run.md`: `2.69 MB` / `79,392` segs -> `87` chunks) and `docs/tor.md` (`4.37 MB` / `53,279` segs -> `141` chunks) — ingested with **`0` `SegmentIdOverflow` errors**.
- **Chunk Totals & Lossless Verification:** `405` of `1,958` documents split -> **`3,128` indexed chunks** in **`0.33 s`** (`~182 MB/s`). **`3,128 / 3,128` (`100.0%`)** chunks passed exact byte-range verification (`&source.body[byte_start..byte_end] == chunk.body`, `0` mismatches).

### 2B. Memory & Build-Time Economics + `QpsIndex` TermId Vocabulary Reuse

| Component (`1,958` docs -> `3,128` chunks, `60.17 MB` raw, `106,813` QPS terms) | Build Time | RAM (MB) | `%` of `QpsIndex` | Parity vs. Frozen `It3_RevC` |
|---|---:|---:|---:|---|
| Incumbent `QpsIndex` V2.01 (`index.stats().estimated_bytes`) | `1.90 s` | **`111.98 MB`** | `100.0%` | Incumbent baseline |
| Ingestion Chunker + `ChunkProvenance` table | `0.33 s` | `0.64 MB` | `+0.6%` | Lossless byte slices |
| **Adapter Mode A (Zero-Mod `phoenix-native/` — Ready Today):** | | | | |
| — Independent `FastDocGuardIndex` (`vocab=5.35 MB` + `CSR=8.96 MB`) | `1.82 s` | `14.31 MB` | `+12.8%` | `0` mismatches |
| — Independent `DatasetLexicon` (`df` + `idf` + `stems` maps) | `2.42 s` | `11.70 MB` | `+10.4%` | `0` mismatches |
| — **Total Adapter Mode A Incremental Overhead** | **`+4.57 s`** | **`+26.65 MB`** | **`+23.8%`** | **`0` mismatches** |
| **Adapter Mode B (Reusing `QpsIndex` TermIds via Read-Only Accessor):** | | | | |
| — `SharedVocabGuardIndex` (`sub_only_overflow`: **`925` terms = `0.87%`**, `0.04 MB` + `CSR=8.97 MB`) | `1.81 s` | **`9.01 MB`** | **`+8.0%`** | **`0 / 80` queries (`0` mis)** |
| — Compact TermId-indexed `df` vector (`Vec<u32>`, replaces duplicate `df`/`idf` string maps) | (folded) | **`0.41 MB`** | **`+0.4%`** | Exact IDF parity |
| — **Guard RAM Saved by Reusing `QpsIndex` TermIds** | — | **`-5.30 MB`** | **`-37.0%` Guard RAM** | **Zero semantic change** |

**Vocabulary Reuse Finding:** Because `phoenix-lexical-qps` tokenizes on `ch.is_alphanumeric() || ch == '_'` (lowercased), **100% of `FastDocGuardIndex::exact_terms` tokens already exist in `QpsIndex::term_ids`**. Only **`925` underscore-only sub-tokens (`0.87%` of vocabulary, `0.04 MB`)** require an overflow table. Exposing a minimal ~10-line read-only `QpsIndex::term_id(&str) -> Option<u32>` and `QpsIndex::term_df(u32) -> Option<u32>` accessor in a future authorized `phoenix-native` PR cuts guard RAM by **`37.0%`** (`14.31 -> 9.01 MB`) and reduces total adapter incremental RAM from **`26.65 MB` (`+23.8%` of `QpsIndex`)** to **`~12.5 MB` (`~11%`)** without changing a single ranking or guard semantic.

---

## 3. Staging Integration & Concurrency Benchmark Receipts (`80` Genuine Phoenix Queries)

### 3A. Single-Thread End-to-End Comparison (Feature Flag OFF vs. ON)

| Mode | Triggered | End-to-End Med / p95 / p99 (`us`) | Triggered Stage 1 / 2 / 3 Med (`us`) | Stage 3 p99 (`us`) | Guard Checked / Rejected (`prot / cov`) | Fallbacks | Chunked Monolithic Hits `@10` | Parity Mis (`Naive` / `SharedVocab`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **OFF (`IncumbentL0`, Default)** | `0 / 80` (`0.0%`) | `610.8 / 1,539.2 / 2,188.6` | `—` | `—` | `0 / 0` | `0` | `79 / 80` | `—` |
| **ON (`OptInRevC`)** | `10 / 80` (`12.5%`) | **`617.3 / 1,787.4 / 2,339.6`** (`+1.1%` med / `+6.9%` p99) | `123.9 / 441.3 / 25.8` | **`29.1`** | `36 / 33 (33 / 0)` | `0 / 0` | `79 / 80` | **`0 / 0`** |

- **Observation on Rich Exact-Match Staging Corpus:** When exact technical terms already appear in `L0`, `T4` stays quiet on `87.5%` of queries (`+6.5 us` median E2E overhead), and on the `12.5%` triggered queries the RevC protected-ID guard rejected `33 / 36` mismatched candidates cleanly (`0` fallbacks, `0` ranking parity discrepancies).

### 3B. Multi-Reader Concurrency Scaling (`Arc<PhoenixQpsRevCAdapter>`, Zero Locks)

| Reader Threads | Mode | Total Queries | Wall Sec | Throughput (`QPS`) | Per-Query Med / p95 / p99 (`us`) | Cross-Thread Determinism Mismatches |
|---:|---|---:|---:|---:|---:|---:|
| 1 | `IncumbentL0` (OFF) | 160 | `0.125 s` | `1,284.1` | `613.4 / 1,705.9 / 2,306.6` | **`0`** |
| 1 | `OptInRevC` (ON) | 160 | `0.174 s` | `920.1` | `801.5 / 2,388.6 / 3,497.1` | **`0`** |
| 2 | `IncumbentL0` (OFF) | 320 | `0.149 s` | `2,141.5` | `696.1 / 2,123.8 / 3,290.8` | **`0`** |
| 2 | `OptInRevC` (ON) | 320 | `0.178 s` | `1,801.9` | `847.9 / 2,252.4 / 4,639.3` | **`0`** |
| 4 | `IncumbentL0` (OFF) | 640 | `0.152 s` | `4,212.6` | `711.7 / 1,965.4 / 3,058.0` | **`0`** |
| 4 | `OptInRevC` (ON) | 640 | `0.173 s` | `3,696.9` | `833.3 / 2,187.8 / 3,653.4` | **`0`** |
| **8** | **`IncumbentL0` (OFF)** | **1,280** | **`0.158 s`** | **`8,095.5`** | **`732.0 / 1,998.0 / 3,939.7`** | **`0`** |
| **8** | **`OptInRevC` (ON)** | **1,280** | **`0.171 s`** | **`7,474.9`** (`92.3%` of OFF; `8.12x` scaling) | **`785.6 / 2,185.6 / 3,683.0`** | **`0`** |

### 3C. Adapter Pinned Protected-Identifier Regressions
All three pinned regression suites passed through `PhoenixQpsRevCAdapter` (`0` regressions, `0` parity mismatches):
- 20-case RevC repair suite: **`20 / 20`**.
- 48-case sealed It3 suite: **`0` unauthorized admissions**, **`10 / 10` positive controls**, `0` parity mismatches.
- 36-case legacy It0 suite: **`0` unauthorized admissions**, **`8 / 8` allow controls**, `0` parity mismatches.

---

## 4. Interface Contract (Phoenix, WITNESS, and Kammi Downstream Boundary)

Defined in `phoenix-qps-revc-adapter/src/adapter.rs` and `src/chunker.rs`:

```rust
pub enum RetrievalMode {
    #[default]
    IncumbentL0, // Default: RevC disabled; unchanged QPS V2.01 literal retrieval
    OptInRevC,   // Opt-in: confirmed It3_RevC_FastLazy_StrictRevC_T4IdfCov085
}

pub struct PhoenixRetrievalConfig {
    pub mode: RetrievalMode,        // Default: IncumbentL0
    pub output_k: usize,            // Default: 100
    pub chunking: ChunkingConfig,   // Default: 32,768 bytes / 4,000 QPS segments
}
```

Every `PhoenixRetrievalResponse` (`schema_version = "phoenix.qps_revc_adapter.response/v1"`) returns:
1. **Execution Identity:** `mode_requested`, `mode_executed`, `candidate_id` (`"QPS_V2.01_L0_Incumbent"` or `"It3_RevC_FastLazy_StrictRevC_T4IdfCov085"`).
2. **Explicit Downstream Boundary Contract (`DownstreamBoundaryContract`):**
   - `role: "CANDIDATE_DISCOVERY_ONLY"`
   - `establishes_proposition_truth: false`
   - `establishes_entailment: false`
   - `establishes_governing_authority: false`
   - `establishes_documentary_completeness: false`
   - `intended_downstream_consumers: ["phoenix-ui-and-review", "witness-provenance-verifier", "kammi-custody-consumer"]`
3. **Candidates (`Vec<RetrievedCandidate>`):** Each entry provides `candidate_chunk_id`, `rank` (`1..=k`), `l0_rank`, `l0_score`, `origin_route` (`L0Incumbent` | `L0Locked` | `L0Tail` | `AltAdmitted`), and lossless `source_provenance` (`source_id`, `source_uri`, `source_sha256`, `chunk_index`, `total_chunks`, `byte_start`, `byte_end`, `was_chunked`) so WITNESS can verify exact byte spans against the source artifact and Kammi consumers can resolve custody independently without any Kammi credentials inside QPS.
4. **Telemetry:** `TriggerDiagnostics` (`triggered`, `l0_len`, `l0_top1`, `top1_idf_cov`, `alternates_generated`), `GuardDiagnostics` (`candidates_checked`, `rejected_by_prot_id`, `rejected_by_orig_cov`, `streaming_fallback_calls`), and `LatencyDiagnosticsUs` (total + Stage 0/1/2/3).

---

## 5. Rollback Plan & Pre-Promotion Gates

### Instant Rollback (Zero Re-Indexing, Zero Code Revert)
1. **Runtime Feature Flag Rollback (`< 1 ms`):** Set `PhoenixRetrievalConfig.mode = RetrievalMode::IncumbentL0` (the compile-time default). All queries immediately bypass `T4` triggering, `A123` generation, alternate search, and Stage 3 guard merging, returning bit-for-bit incumbent `QpsIndex` V2.01 rankings.
2. **Memory/Binary Rollback (Full Removal):** Because `phoenix-qps-revc-adapter` is an isolated wrapper crate with zero edits to `phoenix-lexical-qps` or `phoenix-native/`, removing the optional adapter dependency reverts build time, RAM, and binary footprint to pure QPS V2.01 cleanly.

### Mandatory Gates Before Any Future Owner-Authorized Promotion
1. **Explicit Owner Promotion Decision:** RevC remains disabled by default until separately authorized.
2. **Optional Shared-Vocab PR (`phoenix-lexical-qps`):** If production RAM budgets require reducing adapter overhead from `+23.8%` (`26.65 MB`) to `~11%` (`~12.5 MB`), submit a narrow read-only PR adding `QpsIndex::term_id(&str) -> Option<u32>` and `QpsIndex::term_df(u32) -> Option<u32>` with a `0`-mismatch parity gate (no change to `QpsIndex` scoring or ranking).
3. **Behavioral Change Rule:** Any future change to thresholds (`0.85`), merge scaling (`k_lock=8, scale=0.50`), phrase rules, or guard predicates constitutes a **new engineering revision** requiring separate qualification on a fresh evaluation population (BEIR `HELD_OUT` is permanently retired).
4. **Canary Rollout Guardrails (When Authorized):** Shadow-mode parity check (`0` mismatches vs naive reference) -> opt-in internal dogfood (`1% -> 10%` opt-in workspaces) monitoring p99 total latency, `top1_idf_cov` trigger rate, guard rejection rate, and streaming fallback rate, with automatic fallback to `RetrievalMode::IncumbentL0` on any latency SLO breach.
