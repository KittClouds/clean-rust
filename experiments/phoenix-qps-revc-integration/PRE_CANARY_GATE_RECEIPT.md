# Phoenix QPS RevC — Pre-Canary Integration Gate Receipt (v1.1)

**Date:** 2026-11-23  
**Frozen Retrieval Candidate (Unchanged):** `It3_RevC_FastLazy_StrictRevC_T4IdfCov085`  
**Default Mode:** `RetrievalMode::IncumbentL0` (RevC disabled by default; `default_mode_remains_incumbent = true`)  
**Disposition:** `PRE_CANARY_INTEGRATION_GATE_COMPLETE / CONTEXT_EXPANSION_VERIFIED / COMPONENT_AND_E2E_SLOS_DEFINED / AWAITING_OWNER_CANARY_AUTHORIZATION`

> **Scope Boundary Preserved:** Zero changes were made to `phoenix-native/` (QPS V2.01), frozen `It3_RevC` (`k_lock=8`, `scale=0.50`, `T4` trigger `l0_len < 10 || top1_idf_cov < 0.85`), or any archived research lineage (`00`, `01`, `02`, `03`). Neither `VALIDATION` nor `HELD_OUT` was touched. No production canary has been enabled.

---

## 1. Bookkeeping Reconciliation (`148,669` -> `148,869`)

The total query count across the 8 warmed 5-second steady-state concurrency windows in [source_granularity_qual.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/source_granularity_qual.json) was audited directly:

```
6,246 + 5,660 + 10,709 + 9,701 + 20,610 + 19,729 + 39,683 + 36,531 = 148,869 queries
```

Both stale `148,669` references in [SOURCE_GRANULARITY_QUALIFICATION_REPORT.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/SOURCE_GRANULARITY_QUALIFICATION_REPORT.md) were reconciled to **`148,869`** (`0` cross-thread ranking mismatches).

---

## 2. Verified Fail-Closed Downstream Adjacent-Context Expansion

Implemented in [context_expansion.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/context_expansion.rs) (6/6 crate unit tests passing, zero compiler warnings):

- **Cryptographic Source Verification:** Pure-Rust zero-dependency FIPS 180-4 SHA-256 (`sha256_hex`, verified against NIST vectors) checks `sha256(authoritative_source_bytes) == ChunkProvenance.source_sha256` before slicing any byte range.
- **Line-Snapped Adjacent Context:** `expand_candidate_context` and per-query deduplicated `expand_candidates_context_dedup` reconstruct `±1,024 B` around `[byte_start..byte_end]`, snapped cleanly to UTF-8 character and logical newline (`\n`) boundaries.
- **Strict Fail-Closed Refusal (`5/5` security checks PASS in [pre_canary_gate_bench.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/pre_canary_gate_bench.json)):**

| Check ID | Fault Injected | Expected Error | Refused Closed | `chunk_text` Empty |
| :--- | :--- | :--- | :---: | :---: |
| `FC1_1bit_tamper_sha256_mismatch` | 1-bit flip in source bytes | `SourceHashMismatch` | **YES** | **YES** |
| `FC2_missing_source_file` | Missing/deleted URI | `SourceMissing` | **YES** | **YES** |
| `FC3_path_traversal_rejection` | `../escape_attempt.md` via `FilesystemSourceStore` | `InvalidSourcePath` | **YES** | **YES** |
| `FC4_out_of_bounds_byte_offset` | `byte_end > source_len` with intact SHA-256 | `ByteRangeOutOfBounds` | **YES** | **YES** |
| `FC5_invalid_utf8_content_refusal` | Invalid UTF-8 bytes even with matching SHA-256 | `InvalidUtf8Content` | **YES** | **YES** |

### Explicit Boundary Failure Taxonomy (WITNESS / WTNS-006 Contract)

Post-retrieval verified context expansion solves **detached interpretation**; it does **not** solve **retrieval-time misses**:

| Probe | Failure Class | Boundary Condition | Intact Before Expansion | Repaired by Verified Context Expansion | Engineering Boundary Note |
| :--- | :--- | :--- | :---: | :---: | :--- |
| **B4** | `DetachedInterpretation` | Qualification detached (`ONLY when debug_mode is enabled:`) | No | **YES** | Retrieved chunk 1 omits governing precondition; expansion reliably re-attaches it. |
| **B5** | `DetachedInterpretation` | Negation detached (`DO NOT USE (deprecated in v3):`) | No | **YES** | Retrieved chunk 1 omits deprecation banner; expansion reliably re-attaches it. |
| **B6** | `DetachedInterpretation` | Symptom vs. root cause separated across chunks | No | **YES** | Retrieved chunk separates symptom from cause; expansion re-unites both. |
| **B2a** | `CleanLineBoundaryIntact` | Technical ID (`checkpoint-seal-v3`) on clean `\n` | **YES** | **YES** | Clean newline boundary already preserves identifier atomicity. |
| **B1** | `RetrievalTimeMiss` | Phrase split (`out of` \| `memory`) | No | **NO** | Post-retrieval expansion cannot fix phrase scoring if neither split half is retrieved. |
| **B2b** | `RetrievalTimeMiss` | Unbroken `>256 B` line bisects ID (`checkpoint-` \| `seal-v3`) | No | **NO** | Bisected token fails protected compound guard at retrieval time; unretrieved hits cannot be expanded. |
| **B3** | `RetrievalTimeMiss` | Version split (`TLS` \| `1.3`) | No | **NO** | Split protected version tokens fail retrieval-time matching; not reliably fixed post-retrieval. |

---

## 3. Source Diversity Telemetry & Presentation Grouping

- **Telemetry (`PhoenixRetrievalResponse.source_diversity` in [adapter.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/adapter.rs)):** Reports `unique_sources_in_top8`, `unique_sources_in_top10`, and `max_single_source_slots_in_top8` across all three execution paths (`IncumbentL0`, untriggered `OptInRevC`, triggered `OptInRevC`) with zero changes to frozen `k_lock=8` or ranking.
  - Verified on the `80` Phoenix engineering queries (`0/80` verification mismatches): `unique_sources_in_top8` **mean = `7.54`**, **median = `8.0`**, **min = `6`**, **max single-source slots = `3/8`** (identical distribution for OFF and ON).
- **Presentation Grouping (`group_candidates_by_source` in [context_expansion.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/context_expansion.rs)):** Downstream presentation helper grouping ranked candidates by `source_id` with optional display cap (`max_chunks_per_source`) while preserving exact `best_rank` order (`0/80` rank-order mismatches).

---

## 4. Component AND Joint End-to-End Latency & Byte Economics

Measured in `--release --offline` via [pre_canary_gate_bench.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/bin/pre_canary_gate_bench.rs) (`schema = phoenix_qps_revc_pre_canary_gate_v1_1`) on the genuine Phoenix/Bonsai corpus (**`1,958` source files**, **`60.14 MB`**, **`3,128` chunks**, **`405` chunked sources**, **`0` non-UTF-8 files**, corpus SHA-256 index pass `982.3 ms`) across `80` Phoenix queries (`5` measured passes = `400` executions per stage). Receipt: [pre_canary_gate_bench.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/pre_canary_gate_bench.json).

> **Accounting Discipline:** Separate component percentiles (`Stage A` and `Stage B`) are **never** summed to infer end-to-end `p99`. `Stage C` measures true joint per-query user-facing wall time (`adapter.search` + `expand_candidates_context_dedup`) inside a single continuous timing bracket so separate accounting never hides end-user latency.

### Stage A — Component SLO: QPS Retrieval ONLY

| Mode | Triggered / 80 | p50 (us) | p95 (us) | p99 (us) | Mean (us) | Unique Sources @8 (mean / min) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `IncumbentL0` (OFF) | `0 / 80` | `646.8` | `1,859.8` | `3,208.0` | `807.5` | `7.54` / `6` |
| `OptInRevC` (ON) | `10 / 80` (`12.5%`) | `723.6` | `2,012.2` | `3,056.0` | `929.8` | `7.54` / `6` |

### Stage B — Component SLO: Downstream Verified Context Expansion ONLY (`±1,024 B`, FIPS 180-4 SHA-256)

| Scenario | Store | Per-Query Dedup | Scope | Top-K | Per-Query p50 (us) | Per-Query p95 (us) | Per-Query p99 (us) | Per-Query Mean (us) | Mean Bytes Read/Hashed per Query | p99 Bytes Read per Query | Mean Extra Context Returned per Query | Unexpected Refusals |
| :--- | :--- | :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `InMem_Top8_Naive_AllVerified` | InMemory | No | All hits | 8 | `1,599.4` | `9,410.2` | `63,549.8` | `3,419.8` | `613,819 B` | `7,016,112 B` | `4,831 B` | `0` |
| `InMem_Top8_Dedup_AllVerified` | InMemory | **Yes** | All hits | 8 | `1,417.8` | `7,545.0` | `43,472.0` | `2,891.9` | `519,968 B` | `6,500,029 B` | `4,831 B` | `0` |
| `InMem_Top8_Dedup_ChunkedOnly` | InMemory | **Yes** | Chunked only | 8 | `1,039.8` | `8,003.7` | `44,669.1` | `2,537.1` | `449,713 B` | `6,500,029 B` | `4,831 B` | `0` |
| `FsDisk_Top8_Naive_AllVerified` | Filesystem | No | All hits | 8 | `2,805.6` | `10,979.0` | `64,637.6` | `4,517.6` | `613,819 B` | `7,016,112 B` | `4,831 B` | `0` |
| `FsDisk_Top8_Dedup_AllVerified` | Filesystem | **Yes** | All hits | 8 | `2,551.9` | `8,669.1` | `45,490.6` | `3,938.8` | `519,968 B` | `6,500,029 B` | `4,831 B` | `0` |
| `FsDisk_Top8_Dedup_ChunkedOnly` | Filesystem | **Yes** | Chunked only | 8 | `1,658.8` | `8,501.2` | `47,604.5` | `3,129.2` | `449,713 B` | `6,500,029 B` | `4,831 B` | `0` |
| `FsDisk_Top10_Dedup_AllVerified` | Filesystem | **Yes** | All hits | 10 | `3,316.9` | `18,508.0` | `51,705.6` | `5,718.4` | `731,001 B` | `7,594,115 B` | `5,822 B` | `0` |
| `FsDisk_Top10_Dedup_ChunkedOnly` | Filesystem | **Yes** | Chunked only | 10 | `1,783.6` | `17,385.3` | `52,510.2` | `4,419.4` | `641,711 B` | `7,578,101 B` | `5,822 B` | `0` |

### Stage C — Measured Joint End-to-End User-Facing Latency (`QPS Retrieval + Verified Context Expansion`)

| Joint E2E Scenario | Mode | Store | Scope | E2E p50 (ms) | E2E p95 (ms) | E2E p99 (ms) | E2E Mean (ms) | Component QPS p99 (ms) | Component Exp p99 (ms) | Share of E2E Mean (QPS / Exp) | Refusals |
| :--- | :--- | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `E2E_Off_FsDisk_Top8_Dedup_ChunkedOnly` | `IncumbentL0` | Filesystem | Chunked @8 | `2.34` | `9.46` | `46.84` | `3.95` | `3.28` | `46.21` | `22.0%` / `78.0%` | `0` |
| `E2E_On_FsDisk_Top8_Dedup_ChunkedOnly` | `OptInRevC` | Filesystem | Chunked @8 | `2.41` | `9.15` | `46.42` | `3.92` | `3.18` | `45.54` | `23.8%` / `76.2%` | `0` |
| `E2E_On_FsDisk_Top8_Dedup_AllVerified` | `OptInRevC` | Filesystem | All @8 | `3.57` | `10.31` | `45.97` | `4.94` | `3.30` | `45.31` | `19.1%` / `80.9%` | `0` |
| `E2E_On_InMem_Top8_Dedup_ChunkedOnly` | `OptInRevC` | InMemory | Chunked @8 | `1.78` | `8.57` | `43.89` | `3.32` | `3.76` | `43.23` | `27.3%` / `72.7%` | `0` |
| `E2E_On_InMem_Top8_Dedup_AllVerified` | `OptInRevC` | InMemory | All @8 | `2.24` | `9.10` | `44.00` | `3.74` | `3.06` | `43.39` | `24.6%` / `75.4%` | `0` |
| `E2E_On_FsDisk_Top10_Dedup_ChunkedOnly` | `OptInRevC` | Filesystem | Chunked @10 | `2.71` | `20.70` | `51.94` | `5.34` | `3.20` | `51.28` | `18.1%` / `81.9%` | `0` |

### Key Operational Findings & Content-Addressed Storage Integrity Conditions

1. **End-user latency is dominated by verification, not RevC:** Across joint `FsDisk_Top8_Dedup_ChunkedOnly`, `OptInRevC` ON (`2.41 ms` p50 / `46.42 ms` p99 / `3.92 ms` mean) is virtually indistinguishable from `IncumbentL0` OFF (`2.34 ms` p50 / `46.84 ms` p99 / `3.95 ms` mean). `76%–81%` of mean user-facing latency — and `~98%` of `p99` — comes from full-file scalar SHA-256 verification on multi-MB monoliths (`6.50 MB` p99 bytes hashed vs. only `4.7 KB` extra context returned).
2. **Per-query source deduplication is mandatory:** Deduplicating `(source_uri, source_sha256)` per request cuts expansion `p99` by `-29.6%` on filesystem (`64.64 ms -> 45.49 ms`) and `-31.6%` in-memory (`63.55 ms -> 43.47 ms`), and cuts bytes hashed by `-15.3%` (`613.8 KB -> 520.0 KB`).
3. **Integrity conditions required before avoiding full-file re-hashing via content-addressed storage:**
   - **Mutable workspace files (current `FilesystemSourceStore`):** Full-file SHA-256 verification MUST remain mandatory and fail-closed on every read, because an external edit can mutate bytes anywhere in the file without changing its path.
   - **Content-addressed immutable blob storage (future production optimization):** Repeated full-file SHA-256 hashing can be avoided safely **only if** all of the following integrity guarantees hold:
     1. Blobs are written **write-once / append-only** and addressed strictly by their ingest-verified cryptographic digest (`blob_id == source_sha256`), with store/OS-level immutability enforced against in-place mutation.
     2. For defense-in-depth against silent bit-rot or storage corruption without re-hashing an entire 7 MiB monolith on read, pair the blob with a **fixed-block Merkle hash tree** (e.g., 64 KiB leaves committed into an authenticated root digest at ingest): expanding a `±1 KiB` context window then cryptographically verifies only the 1–2 touched 64 KiB blocks plus their Merkle inclusion path (`O(log N)` hashes, `<0.5 ms` even for 10 MiB monoliths) while remaining strictly fail-closed.
     3. Periodic background scrubbing audits full-blob digests against `source_sha256` on disk.
   - Independently, switching the pure-Rust scalar SHA-256 path to hardware-accelerated SHA-NI (`sha2` asm) also cuts full-file verification latency substantially without relaxing the verification model.

---

## 5. Pre-Canary Rollback Thresholds, Component/E2E SLOs & Non-Rollback Alerts

Grounded in the warmed 5-second concurrency qualification (`T=8`: `7,302 QPS` = `92.1%` of incumbent `7,932 QPS`, `p50 = 0.83 ms`, `p99 = 4.17 ms` vs. incumbent `4.20 ms`, `415.4` allocs / `40.3 KB/q`) and the v1.1 measurements above:

### A. Immediate Hard Rollback (Auto-Revert `OptInRevC` -> `IncumbentL0`)

| Signal | Threshold | Baseline Measured | Action |
| :--- | :--- | :---: | :--- |
| Cross-thread ranking determinism mismatch | `> 0` | `0 / 148,869` | Immediate revert to `IncumbentL0` |
| `IncumbentL0` OFF-mode parity mismatch | `> 0` | `0` | Immediate revert & block release |
| `SegmentIdOverflow` or adapter runtime error | `> 0` | `0` (`3,128` chunks) | Immediate revert to `IncumbentL0` |
| Unexpected `SourceHashMismatch` on live intact source | `> 0` (tamper/drift) | `0 / 80` (`0%`) | Fail closed on candidate; alert custody/WITNESS; investigate index staleness |

### B. Sustained QPS Retrieval Component SLO Rollback (5-Minute Rolling Window During Canary)

> **Operational Tightening (Owner & Scientist 2 Section 5 Decision):** Automatic rollback is strictly reserved for deterministic correctness, runtime failures, and substantial QPS performance regressions. Because `M1_LockTopP(k_lock=8)` locks `L0[..8]` verbatim whenever `|L0| >= 8`, `unique_sources_in_top8` and `max_single_source_slots_in_top8` are **mathematically identical** between `OptInRevC` and `IncumbentL0` (`delta_unique_sources_in_top8 == 0` on `200 / 200` Phoenix queries). Rolling back to `IncumbentL0` cannot change top-8 source concentration on `|L0| >= 8` queries, nor can arbitrary small workspaces satisfy a fixed `6.5` floor. Source diversity metrics are therefore classified under **Section 5C (Workload-Normalized Diagnostics)** rather than automatic rollback triggers.

| Signal | Canary Rollback Threshold | Measured Reference Baseline (`T=8` / Staging) |
| :--- | :--- | :---: |
| QPS retrieval `p99` latency (`OptInRevC`) | `> 6.0 ms` **or** `> 1.35x` concurrent `IncumbentL0` `p99` | `4.17 ms` (`0.99x` incumbent `4.20 ms`) |
| QPS retrieval `p50` latency (`OptInRevC`) | `> 1.25 ms` **or** `> 1.35x` concurrent `IncumbentL0` `p50` | `0.83 ms` (`1.07x` incumbent `0.78 ms`) |
| Sustained 8-thread QPS throughput ratio | `< 80%` of concurrent `IncumbentL0` QPS | `92.1%` (`7,302` vs. `7,932 QPS`) |

### C. Workload-Composition & Source-Diversity Diagnostic Alerts (Explicitly NON-Rollback)

| Signal | Diagnostic Alert Band | Baseline / Reference Context | Interpretation Rule |
| :--- | :--- | :--- | :--- |
| `revc_triggered` rate | `> 40%` sustained shift vs. deployment baseline (`12.5%` on 80-query set; `46.0%` on 200-query Gate B suite) | Natural-language workloads legitimately trigger much higher (BEIR `quora` `~63%`, `scidocs` `~91%`). | **Never auto-rollback on trigger rate alone.** Interpret jointly alongside query-type distribution, guard rejection rates, QPS latency/throughput SLOs, and retrieval outcomes. |
| `delta_unique_sources_in_top10` (`RevC_top10 - L0_top10`) | Sustained negative shift (`< -0.20` mean across rank-diff stratum) | `0.0000` across 200-query Phoenix suite (`9.475` unique sources @10 for both `L0` and `RevC`). | **RevC-specific diversity diagnostic** (captures unlocked slots `9..=10` and `<8`-hit queries). Pair with blinded rank-diff relevance review before acting. |
| `unique_sources_in_top8` & `max_single_source_slots_in_top8` | Workspace-normalized drift vs. workspace's own `IncumbentL0` baseline | `7.54–7.63` mean on `1,958`-file Phoenix corpus (`delta_unique_sources_in_top8 == 0` whenever `|L0| >= 8`). | **Corpus/chunking concentration health metric**, not a RevC regression metric. Small workspaces (e.g., 4 files) naturally have lower values. |
| Guard rejection ratio (`rejected_total / candidates_checked`) | Significant upward shift vs. rolling baseline | Tracks whether alternate-query fanout is producing high-precision candidates or noise under workload shift. | Investigate query-class shift; roll back only if retrieval SLOs or judged relevance degrade. |

### D. Downstream Context-Expansion Component SLO & User-Facing End-to-End Latency Tracking

| Metric Scope | Signal | Alert Threshold | Measured Baseline (`OptInRevC`, `FsDisk_Top8_Dedup_ChunkedOnly`) | Action |
| :--- | :--- | :--- | :---: | :--- |
| **Expansion Component** | Fail-closed refusal rate (`RefusedIncomplete`) | `> 0.1%` of requested expansions | `0.0%` (`0 / 311`) | Refuse incomplete interpretation; page storage/custody owner |
| **Expansion Component** | Per-query expansion latency (`p50` / `p95` / `p99`) | `> 5 ms` / `> 20 ms` / `> 75 ms` | `1.66 ms` / `8.50 ms` / `47.60 ms` | Do **not** roll back QPS retrieval; investigate storage I/O or adopt SHA-NI / block-verified content-addressed blobs |
| **User-Facing End-to-End (Joint)** | Joint `search + verified expansion` latency (`p50` / `p95` / `p99`) | `> 6 ms` / `> 25 ms` / `> 80 ms` (or `> 1.25x` matched `IncumbentL0` E2E) | `2.41 ms` / `9.15 ms` / `46.42 ms` (vs. `IncumbentL0` E2E `2.34 ms` / `9.46 ms` / `46.84 ms`) | Track user experience directly; decompose into QPS vs. expansion share before acting (roll back QPS only if QPS component violates Section 5B) |

---

## 6. Readiness Statement

All pre-canary integration gate items and sign-off tightenings are complete:
1. `148,669 -> 148,869` bookkeeping typo reconciled in [SOURCE_GRANULARITY_QUALIFICATION_REPORT.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/SOURCE_GRANULARITY_QUALIFICATION_REPORT.md).
2. Verified fail-closed downstream adjacent-context expansion implemented and tested (`5/5` fail-closed security checks, `B4`/`B5`/`B6` detached-interpretation repair verified, `B1`/`B2b`/`B3` retrieval-time miss boundary explicitly distinguished).
3. `unique_sources_in_top8` telemetry and downstream `group_candidates_by_source` presentation helper added without altering frozen `It3_RevC` or `k_lock=8`.
4. **Both** separated component SLOs (QPS retrieval; verified context expansion) **and** directly measured joint end-to-end user-facing latency (`Stage C`) are recorded without summing separate percentiles, alongside integrity preconditions for content-addressed immutable storage.
5. `revc_triggered > 40%` is reclassified strictly as a **workload-composition diagnostic alert (non-rollback)**, separated cleanly from hard and SLO rollback triggers.

**Stopped cleanly pending explicit owner authorization before any staging/canary rollout or changes to `phoenix-native/`.**
