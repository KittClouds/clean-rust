# Phoenix QPS `It3_RevC` — Source-Granularity & Steady-State Performance Qualification Report

**Disposition Basis:** `QPS_HELDOUT_CONFIRMED / OPT_IN_ADAPTER_FEASIBLE / SOURCE_GRANULARITY_QUALIFICATION`  
**Preserved Unchanged:** Confirmed `It3_RevC_FastLazy_StrictRevC_T4IdfCov085` research candidate, opt-in default (`RetrievalMode::IncumbentL0`), existing `phoenix-qps-revc-adapter` library (`adapter.rs`, `chunker.rs`, `shared_vocab_guard.rs`), `phoenix-native/` (QPS V2.01), and all frozen research archives (`00`–`03`).  
**Qualification Receipt:** `experiments/phoenix-qps-revc-integration/results/source_granularity_qual.json` (executed by read-only `src/bin/source_granularity_qual.rs` on `1,958` unique genuine Phoenix/Bonsai documents -> `3,128` chunks, `60.17 MB`).

---

## Executive Recommendation

**Recommendation: ACCEPT existing frozen chunk-granularity semantics (`It3_RevC`, `k_lock=8`, `32 KB / 4,000`-segment chunking) for opt-in staging/canary deployment — WITHOUT mutating `k_lock=8` or adding in-engine source capping — SUBJECT TO two explicit downstream operational safeguards:**

1. **Keep Frozen Chunk-Level Ranking Intact; Do Source Grouping Only at Presentation/Downstream Layer:** On the real 1,958-document Phoenix corpus, monolithic `k_lock=8` crowding is mild (`0 / 80` queries had `>= 4` slots from one source; max single-source concentration in top-8 was `3 / 8`; median unique sources in top-8 is `8.0`, mean `7.54`). On the judged staging set, post-merge `SourceCap-1` and `SourceCap-2` gained **`0` new relevant sources** while **losing `5` and `2` relevant chunks**, respectively.
2. **Require Downstream Adjacent-Context Expansion on Chunked Candidates (`was_chunked == true`):** Although **`1,170 / 1,170` (`100.0%`)** of real corpus chunk splits landed cleanly on logical newlines (`\n`) with `100%` valid UTF-8 and lossless byte provenance, our controlled boundary-crossing probes prove that `0`-overlap chunking detaches phrases (`B1`), versions (`B3`), qualifications (`B4`), governing negations (`B5`), and symptom-to-root-cause pairs (`B6`) whenever they straddle an exact chunk split. Downstream Phoenix UI and WITNESS verification MUST use the returned `(source_uri, source_sha256, byte_start, byte_end)` provenance to expand surrounding byte context (e.g., `±1–2 KB` or sibling chunks `chunk_index ± 1`) before interpreting any chunked hit. (Any future overlapping chunker such as `512 B` overlap would be a separately versioned ingestion revision, not a silent change.)
3. **Production Steady-State SLO Baseline Established:** Over warmed 5-second windows (`148,869` total queries, `0` determinism mismatches), `OptInRevC` sustains **`1,131.9 QPS` (`T=1`) -> `3,942.2 QPS` (`T=4`, `87.1%` eff) -> `7,302.3 QPS` (`T=8`, `80.6%` eff, `92.1%` of incumbent `7,932.1 QPS`)**, with `p50=827 us / p99=4,171 us` at 8 threads and only `+87.5 allocs / +6.5 KB` per query over incumbent `L0`.
4. **Keep Proposed Read-Only `QpsIndex` TermId Accessor Strictly Decoupled:** Zero-mismatch shared-vocab savings (`925` overflow terms = `0.87%`, `-5.30 MB` / `-37.0%` guard RAM) remain strictly orthogonal to retrieval semantics.

---

## 1. Source Concentration Analysis (`1,958` Docs -> `3,128` Chunks, `80` Genuine Phoenix Queries)

| Metric (`80` Queries) | `IncumbentL0` (OFF) | `OptInRevC` (ON) | Interpretation |
|---|---:|---:|---|
| Unique sources in **top-8** (`k_lock=8`): min / q25 / med / mean / max | `6 / 7 / 8.0 / 7.54 / 8` | **`6 / 7 / 8.0 / 7.54 / 8`** | High source diversity (`94.2%` of 8 slots unique on average) |
| Unique sources in **top-10**: min / q25 / med / mean / max | `7 / 9 / 10.0 / 9.43 / 10` | **`7 / 9 / 10.0 / 9.43 / 10`** | `94.3%` of top-10 slots are distinct sources |
| Unique sources in **top-100**: min / q25 / med / mean / max | `25 / 80 / 93.0 / 85.79 / 100` | **`25 / 80 / 93.0 / 85.79 / 100`** | Monolithic narrative queries can compress top-100 down to `25` unique sources |
| Max single-source slots in `k_lock=8`: med / p95 / max / mean | `1.0 / 2.0 / 3.0 / 1.38` | **`1.0 / 2.0 / 3.0 / 1.38`** | Worst-case single-source concentration in top-8 is `3 / 8` |
| Queries with `>= 2` slots from one monolithic source in `k_lock=8` | `29 / 80` (`36.2%`) | **`29 / 80` (`36.2%`)** | Moderate 2-chunk pairing on large multi-section files |
| Queries with `>= 4`, `>= 6`, or `8/8` slots from one source in `k_lock=8` | **`0 / 0 / 0`** | **`0 / 0 / 0`** | Zero monolithic takeovers of `k_lock=8` observed |
| Mean chunk slots per unique source (`top-8` / `top-10` / `top-100`) | `1.07 / 1.07 / 1.24` | **`1.07 / 1.07 / 1.24`** | Chunk-level count closely tracks source-level diversity in top-10 |

- **Highest-concentration example:** *"where does block_max accumulation prune posting ranges in index.rs"* placed `3 / 8` top-8 slots from `phoenix-lexical-qps/src/index.rs` (unique sources in top-8 = `6`, top-10 = `7`) — where `index.rs` is the exact target file containing multiple distinct `block_max` sections. Seven other queries had `2 / 8` slots from one chunked file (`qps_it3_eval/src/lib.rs`, `rev_b_safety.rs`, `it3_revc_ablation.rs`, `rev_c_safety.rs`, `docs/perfect_run.md`).

---

## 2. Chunk Boundary Verification & Boundary-Crossing Probes

### 2A. Corpus-Wide UTF-8, Line-Boundary & Lossless Provenance Audit
- **Real Phoenix Corpus (`1,170` split boundaries across `405` chunked files, `3,128` total chunks):**
  - Clean logical newline (`\n`) splits: **`1,170 / 1,170` (`100.0%`)** (`0` mid-line whitespace splits, `0` hard non-whitespace splits).
  - Valid UTF-8 char boundaries: **`3,128 / 3,128` (`100.0%`)**.
  - Exact lossless byte-slice matches (`&src.body[byte_start..byte_end] == chunk.body`): **`3,128 / 3,128` (`100.0%`)**.
  - Exact `source_sha256` preserved on every chunk.
- **Adversarial Multi-Byte UTF-8 Stress Test** (`CJK 中文`, `em-dash —`, `Greek αβγ`, `emoji 🦊` straddling exact byte limit): **`PASS`** (zero UTF-8 panics, 100% lossless byte reconstruction and SHA-256 preservation).

### 2B. Controlled Boundary-Crossing Probes (`0`-Overlap Current Chunker vs. `512 B` Overlap Diagnostic)

| Probe ID | Boundary-Crossing Scenario | `0`-Overlap Preserved in 1 Chunk? | `512 B` Overlap Diagnostic Preserved? | Observed `0`-Overlap Behavior |
|---|---|:-:|:-:|---|
| `B1_phrase_cross` | Audited phrase `out of\n` \| `memory` | **No (Split)** | **Yes** | Chunk 0 ends with `out of`, Chunk 1 starts with `memory`; top-1 (`chunk 1`) loses phrase trigger |
| `B2a_tech_id_ws_wrap` | Kebab ID `checkpoint-seal-v3` crossing wrap with preceding space | **Yes (Intact)** | **Yes** | Whitespace snapping moves full `checkpoint-seal-v3` cleanly into Chunk 1 |
| `B2b_tech_id_no_ws` | Kebab ID `checkpoint-seal-v3` inside >256B unbroken no-whitespace line | **No (Bisected)** | **Yes** | Hard byte split bisects `checkpoint` \| `v3`; top-1 returns `None` |
| `B3_version_cross` | Protocol `TLS\n` \| `1.3` across newline | **No (Split)** | **Yes** | Chunk 0 has `TLS`, Chunk 1 has `1.3`; cross-chunk compound co-occurrence lost |
| `B4_qualification_cross` | Condition `ONLY when debug_mode is enabled:\n` \| `disable checkpoint-seal-v3...` | **No (Split)** | **Yes** | Top-1 (`chunk 1`) returns action detached from qualifying condition in Chunk 0 |
| `B5_contradiction_cross` | Negation `DO NOT USE (deprecated in v3):\n` \| `Set --dense-simd-threshold to 0...` | **No (Split)** | **Yes** | Top-1 (`chunk 1`) returns deprecated command detached from governing negation in Chunk 0 |
| `B6_evidence_cross` | Symptom `shard-worker-01 stalled.\n` \| `Root cause: arena allocator OOM.` | **No (Split)** | **Yes** | Top-1 (`chunk 0`) returns symptom without root cause in Chunk 1 |

**Boundary Conclusion:** `B4` and `B5` directly reinforce the Phoenix/WITNESS architecture boundary: a retrieved chunk (`was_chunked == true`) MUST NEVER be treated as a self-contained proposition without inspecting adjacent byte context from the original source via `(source_uri, source_sha256, byte_start, byte_end)`.

---

## 3. Source-Aware Diagnostic vs. Frozen Chunk-Level Retrieval (Independently Judged Staging Set)

Evaluated across `20` judged staging queries (`32` total judged relevant source URIs existing in the `>= 4 KB` corpus; 4 initial candidate URIs such as 2.2 KB `tokenize.rs` were below the `4 KB` corpus threshold) comparing frozen chunk-level `OptInRevC` against read-only post-merge `SourceCap-1` and `SourceCap-2` diagnostics (no change to frozen `k_lock=8`):

| Read-Only View | Mean Unique Sources (`top-8` / `top-10`) | Source `Hit@10` | Source `MRR@10` | Source `Recall@8` / `Recall@10` | Relevant Sources Found (`top-10`) | Relevant Chunks in `top-10` | Lost Relevant Chunks vs. Frozen | Queries Gaining New Source / Losing Chunk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`Frozen_ChunkLevel_It3_RevC`** *(Current)* | `7.65 / 9.45` | **`0.500`** | **`0.356`** | **`0.475 / 0.475`** | **`16 / 32`** | **`21`** | `0` | `0 / 0` |
| `Diag_SourceCap_1_PerSource` | `8.00 / 10.00` | `0.500` | `0.356` | `0.475 / 0.475` | `16 / 32` | `16` | **`-5`** | **`0` gained / `3` lost** |
| `Diag_SourceCap_2_PerSource` | `7.70 / 9.55` | `0.500` | `0.356` | `0.475 / 0.475` | `16 / 32` | `19` | **`-2`** | **`0` gained / `1` lost** |

- **Exact Lost Relevant Chunks:** `SourceCap-1` dropped `3` of `4` relevant chunks from `phoenix-lexical-qps/src/index.rs` (`block_max` query) plus `1` secondary relevant chunk each on the `FastDocGuardIndex` and `checkpoint-seal-v3` queries, while surfacing **`0`** additional relevant sources. `SourceCap-2` dropped `2` relevant `index.rs` chunks with **`0`** new relevant sources.

---

## 4. Steady-State Concurrency Performance (Warmed 5-Second Measurement Windows)

*Supersedes the earlier `0.15 s` short-burst run as the production SLO reference.* Each row reflects a **1-second untimed warmup** followed by a **5.00-second steady-state window** (`148,869` total queries executed across all 8 windows; **`0` cross-thread deterministic ranking mismatches**). Process CPU measured via Windows `GetProcessTimes`; heap allocations measured via a benchmark-local counting `GlobalAlloc`.

| Threads | Mode | Queries (5s) | Steady Throughput (`QPS`) | Scaling Eff vs. `1T` | Per-Query `p50 / p95 / p99` (`us`) | Effective CPU Cores (`%` of Threads) | Heap Allocs / Query | Determinism Mismatches |
|---:|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | `IncumbentL0` (OFF) | 6,246 | `1,248.9` | `100.0%` | `627.0 / 1,838.3 / 3,221.2` | `0.96` (`95.9%`) | `327.9` calls / `33.7 KB` | **`0`** |
| 1 | **`OptInRevC` (ON)** | 5,660 | **`1,131.9`** (`90.6%` of OFF) | `100.0%` | **`676.1 / 1,951.0 / 3,253.7`** | `0.99` (`99.4%`) | `415.4` calls / `40.2 KB` | **`0`** |
| 2 | `IncumbentL0` (OFF) | 10,709 | `2,141.4` | `85.7%` | `718.3 / 2,082.3 / 3,676.1` | `1.97` (`98.6%`) | `327.9` calls / `33.8 KB` | **`0`** |
| 2 | **`OptInRevC` (ON)** | 9,701 | **`1,939.6`** (`90.6%` of OFF) | `85.7%` | **`783.5 / 2,217.8 / 3,707.8`** | `1.94` (`97.0%`) | `415.4` calls / `40.3 KB` | **`0`** |
| 4 | `IncumbentL0` (OFF) | 20,610 | `4,121.0` | `82.5%` | `733.9 / 2,166.5 / 4,096.3` | `3.82` (`95.5%`) | `327.9` calls / `33.8 KB` | **`0`** |
| 4 | **`OptInRevC` (ON)** | 19,729 | **`3,942.2`** (`95.7%` of OFF) | `87.1%` | **`769.2 / 2,180.2 / 3,756.5`** | `3.93` (`98.2%`) | `415.4` calls / `40.3 KB` | **`0`** |
| **8** | `IncumbentL0` (OFF) | 39,683 | **`7,932.1`** | `79.4%` | `775.5 / 2,290.0 / 4,197.8` | `7.56` (`94.5%`) | `327.9` calls / `33.8 KB` | **`0`** |
| **8** | **`OptInRevC` (ON)** | 36,531 | **`7,302.3`** (`92.1%` of OFF) | **`80.6%`** | **`826.5 / 2,336.3 / 4,170.9`** | **`7.69` (`96.1%`)** | **`415.4` calls / `40.3 KB`** | **`0`** |

- **Allocation & Scaling Takeaway:** `OptInRevC` adds only `+87.5` allocations / `+6.5 KB` per query over incumbent `L0` (`+19%` bytes/q, stable across 1–8 threads with zero allocator contention), tracks incumbent scaling efficiency (`80.6%` vs `79.4%` at 8 threads), and delivers **`7,302 QPS`** at **`827 us` p50 / `4.17 ms` p99** on a `60.2 MB` / `3,128`-chunk corpus.

---

## 5. Shared Vocabulary Accounting (Re-Verified & Decoupled)

Re-verified on the exact same `3,128`-chunk corpus: `QpsVocab = 106,814` terms, `sub_only_overflow = 925` (`0.87%`, `0.04 MB`), Guard RAM **`14.31 MB -> 9.01 MB`** (**`-5.30 MB` / `-37.0%` saved**), **`0` parity mismatches**. The proposed ~10-line read-only `QpsIndex::term_id` / `term_df` accessor remains strictly separated from any retrieval-behavior change and is not applied to `phoenix-native/` here.

---

## Hard Stop Status
- `phoenix-native/` remains untouched (`git diff --name-only` empty).
- Frozen `It3_RevC`, `It3_T8`, `It2_RevB`, and `HELD_OUT` receipts remain untouched.
- Production default remains `RetrievalMode::IncumbentL0` (RevC disabled by default).
- Ready for owner decision on opt-in staging/canary authorization under the two operational safeguards above.
