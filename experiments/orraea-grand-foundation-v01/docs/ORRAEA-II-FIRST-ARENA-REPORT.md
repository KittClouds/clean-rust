# ORRÆA · Engineering Block II · First Recall Arena Report (Post-Weaver Repair)

**Campaign / Block:** `ORRÆA · ENGINEERING BLOCK II · THE ARCHITECTURE OF RECALL`  
**Binary:** `D:/orraea-grand-foundation-target/release/orraea_recall_arena.exe`  
**Receipts:** [ORRAEA-II-INTEGRATED-TOURS-RECEIPT.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-II-INTEGRATED-TOURS-RECEIPT.json), [ORRAEA-II-LONGMEMEVAL-S-RECEIPT.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-II-LONGMEMEVAL-S-RECEIPT.json)  
**Paired Weaver Diagnosis Artifacts:** [ORRAEA-II-WEAVER-BASELINE-DIAGNOSIS.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-II-WEAVER-BASELINE-DIAGNOSIS.json), [ORRAEA-II-WEAVER-AFTER-DIAGNOSIS.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-II-WEAVER-AFTER-DIAGNOSIS.json)

---

## Part I · Integrated Application & Regression Tours (Section 28)

Executed live in release mode against real SQLite Schema v4 databases, live CUDA `phoenix-embedd.exe` (`phoenix-embed/jina-embeddings-v5-text-nano-retrieval`, 768d, `space_id = dfc27a77c95d1d329cb432fe04f8de45e261506969755900a581cd66d43f598a`), and `the-joining-gateway.exe --job-self-test` (`job_memory_limit_bytes = 268435456`, `pharos_budget_bytes = 50331648`, `over_limit_commit_refused_after_accounting_nesting = true`).

- **Overall Tour Verdict:** `all_passed = true` (`7 / 7` tours passed, `total_elapsed_ms = 2158.63 ms` including CUDA warmup).

| Tour | Outcome | Elapsed (ms) | Key Verification Observed |
|---|---|---:|---|
| `tour_1_scientific_library_v2` | PASS | 59.50 | Bob (`Reader`) excludes Private & Sealed records; `attempt-01` & `attempt-02` (identical payload bytes) stay distinct; compound obligation `min_witnesses >= 3` satisfied |
| `tour_2_scientist_notebook_v2` | PASS | 42.41 | Semantic paraphrase retrieves negative-result `neg-int8` as top hit while preserving `Lifecycle::Proposed` |
| `tour_3_foxglove_v2` | PASS | 29.71 | Unified pre-candidate eligibility blocks Chapter 4 `world_truth` inside both lexical and `NumericalPlug` organs for Chapter 2 `pov_alice` |
| `tour_4_agent_memory_and_lifeboat` | PASS | 31.62 | `LifeboatResume` merges capsule continuity items with fresh domain recall (`total_blocks = 2`, `estimated_tokens = 365`) |
| `tour_5_programmable_context_environment` | PASS | 48.15 | Budget pagination (`spec-b` -> `spec-a`), exact UTF-8 slice `"Frame layout"`, `digest_changed = true` revision diff |
| `tour_6_representation_failure_and_plug_fallback` | PASS | 25.77 | Failed generation leaves active generation intact; Stale generation + offline Plug recovers via `RawSourceFallback` (`partial_stale_fallback`) |
| `tour_7_schema_migrations_v4_verification` | PASS | 94.52 | Pure v1 BC1 schema upgrades cleanly to `schema_version = 4` (`integrity_check` OK), builds index, and recalls |

---

## Part II · Context Weaver Paired Bottleneck Diagnosis & Repair

Before modifying `ContextWeaver`, paired trace instrumentation across the first `80` `LongMemEval-S` cases (`74` answerable) isolated the exact causes of delivery loss between `Hit@10` (`98.94%`) and delivered blocks (`88.30%` Arm D, `83.19%` Arm E):

1. **Whole-Session Span Swallowing**: When both `NumericalPlug` (`(0, payload.len())`) and `ContextualLexical` (`ParagraphMessage` spans) hit the same session, `merge_overlapping_or_adjacent` swallowed focused spans into the entire 8–12 KiB session, consuming ~2,100 tokens per block (`4,046.7 / 4,096` tokens on just `3.16` blocks).
2. **Rank-Skipping Greedy Packer (`continue` bug)**: When high-rank session #2 or #3 exceeded remaining byte/token headroom under `4,096` tokens, the packer skipped it (`continue`) and filled remaining `max_items = 5` slots with small lower-rank filler (5/5 `d_only_delivered_lost_in_e` cases on the 80-case slice occurred at `gold_rank_in_e = 2` or `3` despite `e_delivered = 4` or `5`).
3. **Repairs Implemented (`weaver.rs` & `organs.rs`)**:
   - Prefer focused sub-document intervals + compact first-line header anchor instead of full-payload root spans.
   - Deterministic `select_query_aligned_spans` paragraph windowing capped symmetrically to fair per-block share when only a whole-document root hit exists (`db.read_text_range` verbatim UTF-8 slices).
   - Rank-preserving tail compaction / `break` (eliminating rank #2/#3 skips) + per-source `family_counts` + accurate `ordered` pagination cursor + query-term ranking inside `TemporalIndex` windows.
4. **Measured Impact on Matched 80-Case Diagnostic (`74` answerable)**:
   - **Arm D `DelivHit@Budget`**: `0.824` -> **`1.000`** (`lost_due_to_byte_or_token_budget`: `13` -> **`0`**).
   - **Arm E `DelivHit@Budget`**: `0.784` -> **`0.973`** (`mean_delivered_blocks`: `3.16` -> **`5.0`**, `mean_estimated_tokens`: `4,046.7` -> **`1,140.3`**, zero budget/skip losses).

---

## Part III · Full 500-Question Official Cleaned `LongMemEval-S` Results (Post-Repair)

### 1. Custody, Firewall & Infrastructure
- **Dataset:** `D:\phoenix-memory-cut0\longmemeval-small.plmw` (`PHXLMW01`, `freeze_id = longmemeval-cleaned-2026-07-29`, SHA-256 `d6f21ea9d60a0d56f34a05b609c79c88a451d2ae03597821ea3d5a9678c3a442`).
- **Gold Firewall (`gold_firewall_verified = true`):** `load_workload_artifact` explicitly rejects `longmemeval-small.plmg` (`PHXLMG01`). Gold labels are loaded strictly after all `500 × 5` recall predictions finish.
- **Scale:** `500` total questions (`470` answerable + `30` `_abs` abstention questions), `23,867` chat sessions ingested and embedded on RTX 3080 CUDA (`phoenix-embedd.exe`, startup `1610.18 ms`, ingestion + indexing `750,471.48 ms`, total wall `911,364.14 ms`).

### 2. Comparative Five-Arm Results (`470` Answerable Questions)

| Arm | Strategy | Hit@1 | Hit@3 | Hit@5 | Hit@10 | MRR | AllSupp@10 | DelivHit@Budget | Mean Blocks | Mean Tokens | Lost After Hit@10 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Arm A** | Contextual Lexical BM25F only | 0.8213 | 0.9170 | 0.9426 | 0.9660 | 0.8751 | 0.8511 | **0.9660** | 9.46 | 2,435.7 | **0** |
| **Arm B** | `The Plug` CUDA FP16 + 4-bit TQ4 + exact shortlist | **0.8553** | **0.9532** | **0.9660** | 0.9830 | **0.9062** | **0.9511** | **0.9830** | 9.30 | 6,775.4 | **0** |
| **Arm C** | Lexical + Numerical RRF (`k = 60`) | 0.8191 | 0.9149 | **0.9660** | **0.9894** | 0.8771 | 0.9489 | **0.9894** | **10.00** | 4,441.5 | **0** |
| **Arm D** | Full Cooperative (Planner + Temporal + Lexical + Numerical + Graph RRF) | 0.8170 | 0.9234 | 0.9532 | **0.9894** | 0.8764 | 0.9383 | **0.9894** | **10.00** | 4,170.3 | **0** |
| **Arm E** | Arm D + Context Weaver (`5 items / 20 KiB / 4096 tok`) | 0.8170 | 0.9234 | 0.9532 | **0.9894** | 0.8764 | 0.9383 | **0.9532** | **5.00** | **1,168.5** | **17** (`100%` `max_items=5` cap) |

### 3. Paired Arm D vs Arm E Loss Attribution Across All 470 Answerable Questions
- `both_delivered`: `448` (`95.32%`)
- `both_missed_delivery`: `5` (`1.06%`, rank > 10)
- `d_only_delivered_lost_in_e`: **`17`** (`e_only_delivered = 0`)
  - `lost_due_to_byte_or_token_budget`: **`0`** (down from ~50+ prior to repair)
  - `lost_due_to_other_or_redundant`: **`0`**
  - `lost_due_to_max_items_cap`: **`17`** (`mean_first_dropped_rank = 7.53` — strictly ranks `6..10` excluded by `max_items = 5`)
- **Budget Utilization**: Arm E fits all `5.0` top distinct sessions into `1,168.5` estimated tokens (`28.5%` of its `4,096`-token budget, `6,905.0` mean bytes), eliminating the `99.1%` token saturation observed prior to the repair while raising `DelivHit@Budget` from **`83.19%` -> `95.32%` (+12.13 pp)** and raising Arm D `DelivHit@Budget` from **`88.30%` -> `98.94%` (+10.64 pp)**.

### 4. Per-Category Breakdown (`Hit@1 / Hit@5 / Hit@10 / MRR`)

| Question Type (`N`) | Arm A (Lexical) | Arm B (`Plug` TQ4) | Arm C (Lex+Num RRF) | Arm D (Cooperative) |
|---|---:|---:|---:|---:|
| `knowledge-update` (72) | 0.917 / 1.000 / 1.000 / 0.955 | 0.903 / 1.000 / 1.000 / 0.951 | **0.944 / 1.000 / 1.000 / 0.970** | **0.944 / 1.000 / 1.000 / 0.970** |
| `multi-session` (121) | 0.793 / 0.959 / 0.975 / 0.866 | **0.950 / 0.992 / 1.000 / 0.968** | 0.835 / 0.983 / 1.000 / 0.892 | 0.826 / 0.942 / 1.000 / 0.885 |
| `single-session-assistant` (56) | **1.000 / 1.000 / 1.000 / 1.000** | **1.000 / 1.000 / 1.000 / 1.000** | **1.000 / 1.000 / 1.000 / 1.000** | **1.000 / 1.000 / 1.000 / 1.000** |
| `single-session-preference` (30) | 0.233 / 0.633 / 0.767 / 0.396 | **0.733 / 0.900 / 0.933 / 0.817** | 0.367 / 0.733 / 0.900 / 0.504 | 0.400 / 0.700 / 0.900 / 0.534 |
| `single-session-user` (64) | **0.891 / 1.000 / 1.000 / 0.935** | 0.719 / 0.922 / 0.953 / 0.808 | 0.781 / 0.969 / 1.000 / 0.862 | 0.781 / 0.984 / 1.000 / 0.863 |
| `temporal-reasoning` (127) | **0.819** / 0.913 / 0.953 / **0.866** | 0.772 / 0.945 / 0.976 / 0.851 | 0.780 / **0.969 / 0.984** / 0.852 | 0.772 / 0.961 / **0.984** / 0.848 |

### 5. External Reference Benchmarks (Non-Equivalent Scope)
- Historical `Phoenix Memory Cut 0` BM25 cleaned-S (`longmemeval-small-run1.plmr`): `hit_at_k = 0.982`, `mrr = 0.90737` (session retrieval vs `ORRÆA` `Arm B MRR = 0.9062`, `Arm C/D Hit@10 = 0.9894`, `Arm D DelivHit@Budget = 0.9894`).
- External published Hindsight `LongMemEval-S` score (`0.914` end-to-end LLM-judged QA): relies on an external LLM answer reader and ingestion extractor; intentionally not executed locally and reported solely for comparative context.
