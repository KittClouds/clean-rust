# KAMMI FRONTIER · Package 04 Operational Readiness Report
## C2 Operational Readiness & Candidate Freeze Preparation (`P4.1`–`P4.6`)

**Disposition:** `PACKAGE_04_OPT_IN_C2_READY_NO_CONFIRMATORY_PROMOTION`  
**H1 Confirmatory Status:** `ON_HOLD_UNCONSUMED_72_QUERY_PACKET`  
**Parent Record:** `research:kammi-frontier-p3-convergence-exec-v01`  
**Immutable References Preserved:** `gen-0002-b2-binary` (`fob01-b2`), `gen-0003-b3-revfix` (`fob01-b3`), Package 02 & 03 receipts, canonical Phoenix crates, `kammi-v3-custody-v02`, and default SQLite FTS5 (`library_search`)  
**Workspace Tests:** `kammi-hybrid-runtime` (`8 passed; 0 failed`) & `kammi-link-v01` (`9 passed; 0 failed`)

> [!NOTE]
> **Library Artifact ID Cross-Check:** Canonical Package 03 Library records verified cleanly on live `127.0.0.1:4196/mcp/library/v1` (`art_cf5054598894c231` = `PACKAGE_03_CONVERGENCE_REPORT.md`, `art_af0cf6160c31111c` = `PACKAGE_03_RAW_RESULTS.json`, `art_e6e9b17ba54ae74d` = `PACKAGE_03_EXECUTION_RECEIPT.json`, `art_33084e08d39e65ce` = `dev_queries_p3_fresh_dev.json`).
> **Scope Notice:** Reused `N = 20` (`dev_queries_b3_fresh_dev.json`) and `N = 24` (`dev_queries_p3_fresh_dev.json`) cohorts are strictly **regression diagnostics** and NOT independent generalization evidence.

---

## 1. Executive Summary

1. **`P4.1` Comparative-Version Preservation:** Fixed both root causes behind `P3Q03` and `P3Q04` delivery failures (`comparative_multi_version` `WitnessDeliv@1500`: **`0.000 -> 1.000`**; both operands packed, `0` stale hits), lifting overall `N = 24` complete delivery from `0.667` (`12/18`) to **`0.778` (`14/18`)** with **zero regressions** on either `N = 20` (`0.562` `9/16`) or `N = 24`.
2. **`P4.2` Packing Latency Optimization:** Replaced per-iteration `HashSet` allocations, `O(K^2 * N)` Jaccard scans, and `format!` string allocation in [`pack_evidence_p4`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/p4_readiness.rs) with zero-allocation `serialized_token_cost_fast` (`0` token drift), incremental Jaccard/overlap state, and sorted FNV-1a hashes + bitmasks: **`5.765 ms -> 0.323 ms` warm mean (`17.8×` speedup; `p95 = 0.408 ms`, `max = 0.876 ms`)**. End-to-end warm `C2_ctrl_r2a_i0_revpack` p95 improved to **`74.5–79.3 ms`** across both cohorts and backends (well below `< 100 ms` and `<= 150 ms`).
3. **`P4.3` Bounded Adjudication Diagnostic (`P3_ADJ` Unchanged):** Evaluated unchanged `P3_ADJ_subject_conditioned` on C2 `I0` packets (`N = 24` & `N = 20`): achieved **`0.000` end-to-end false acceptance** across all 4 panels, `0.833–0.900` e2e task completion, `0.750–0.800` defeater specificity (`1.000` recall), `1.45–1.61 s` NLI warm mean latency, and cleanly reconciled Package 02's strict vs semantic alternative-witness denominator (`6/15` -> `5/14`). Kept strictly off the hot path and outside primary H1 candidates.
4. **`P4.4` Opt-In Runtime & `gen-0004-p4-c2` Acceptance:** Published `gen-0004-p4-c2` (`403` docs, `5,182` spans, `5,163` vectors reused bit-exact from `fob01-b3`), verified rollback & interrupted-staging safety, confirmed `Exact` vs `TQ4-rerank64` fidelity (`1.000` top-10, `0.9962` at `acq=48`, `0.9991` at `fused=24`), and passed full live isolated HTTP MCP checks (`0` containment failures, `0` post-revocation leaks, `6` redacted, disabled-default FTS5 intact, static `9` tools).
5. **`P4.6` Pre-Freeze Protocol:** Drafted [`H1_QUAL_PROTOCOL_V04.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V04.md) nominating `H1-C1` (exact C2) and `H1-C2` (TQ4-rerank64 C2) under conjunctive IUT + Holm-Bonferroni (`k = 2`), leaving confirmatory H1 **strictly on HOLD**.

---

## 2. `P4.1` — Comparative Revision Failure & Correction Traces

### Root Cause Established Before Patch
- **`P3Q03` (`Compare ... 20261112-v2 R&D-C packet results against the 20261112-v3 Stage 5 next-steps handoff instructions`):** Both gold spans (`span:09758397c6a76031` `#04` in `v2`, `span:0feceaa6f1e1446e` `#09` in `v3`) were inside top-24 pool, **yet failed packing** because `extract_query_clauses` did not split on `" against "` (merging both operands into 1 monolithic clause), dropped `"5"`, treated `"next-steps"` monolithically, and let `base_sig` spend 7 slots / `1,404` tokens before `#09` (`170` tok), filling the last `96` tokens with `#14` (`span:0b1ab3a5ad64154a`, `v2`). Additionally, `infer_requested_revision_families` matched generic bare words (`"results"`, `"report"`), pulling `13–16` unrelated families.
- **`P3Q04` (`Contrast the original BANK-06-DEV-REPORT ... against the BANK-06-DEV-REPORT-v1.3 ...`):** Unsplit `" against "` merged both operands into 1 clause; `4` distinct `-v1.3` docs crowded pool `#01..#10` while unversioned original `BANK-06-DEV-REPORT.md` Table 1 (`span:4eaade2082cbc3b4`, `#11`, `264` tok) was crowded out as all `6` packed spans (`1,426` tok) came from `-v1.3` files.

### Purely Syntactic Runtime Fix (`p4_readiness.rs`, Zero Query-ID/Gold Knowledge)
Implemented `extract_comparative_spec`, `infer_requested_revision_families_p4`, `revision_multiplier_p4` (requiring version agreement when `op.version_tuple.is_some()` so date match alone cannot promote unversioned snapshots when a specific `date-vX` was requested; suppressing non-target-family `-v1.3` spillover to `1.10x` vs `1.75x` for named family operands), and operand-balanced allocation + `0.25×` cross-revision template Jaccard dampening in `pack_evidence_p4`:

| Query | Baseline `pack_evidence_p3` Gold Delivered | Polished `pack_evidence_p4` Gold Delivered | Token Budget (`<= 1,500`) |
|---|---|---|---|
| `P3Q03` | `1/2` (`span:09758397c6a76031` only; missed `v3` `span:0feceaa6f1e1446e`) | **`2/2`** (`pack#4`: `span:0feceaa6f1e1446e` `v3`, `pack#6`: `span:09758397c6a76031` `v2`) | `1,500` -> **`1,415`** (`8` spans) |
| `P3Q04` | `1/2` (`span:79035e24f6079ead` `v1.3` only; missed base `span:4eaade2082cbc3b4`) | **`2/2`** (`pack#1`: `span:79035e24f6079ead` `v1.3`, `pack#2`: `span:4eaade2082cbc3b4` base) | `1,426` -> **`1,491`** (`7` spans) |

Non-comparative `explicit_version` (`P3Q01–02`, `B3Q01–02`), `historical_as_of` (`P3Q05–07`, `B3Q05–06`), and `implicit_current_state` (`P3Q08–10`, `B3Q07–10`) all stayed intact (`Stale = 0` on both cohorts).

---

## 3. `P4.2` — Packing Performance Optimization & Parity

Direct profiling across `N = 44` queries × `4` warm sweeps (`176` matched invocations on identical pools):

| Packer | Cold (ms) | Warm Mean (ms) | Warm p50 (ms) | Warm p95 (ms) | Warm p99 (ms) | Warm Max (ms) | Serialized Token Diff |
|---|---:|---:|---:|---:|---:|---:|---:|
| `pack_evidence_p3` (P3) | `6.155` | `5.765` | `5.783` | `7.154` | `7.476` | `7.851` | reference |
| **`pack_evidence_p4` (P4)** | **`0.290`** | **`0.323`** | **`0.308`** | **`0.408`** | **`0.700`** | **`0.876`** | **`0` tokens (`100%` exact)** |

- **Speedup:** **`17.8×` warm mean** (`0.323 ms < 1.0 ms` target even at `max = 0.876 ms`).
- Exact serialized `[heading_path]\n{text}` `1,500`-token accounting, deterministic ordering, same-doc complementary witnesses, and `0.0` duplicate wasted tokens were all preserved cleanly.

---

## 4. `P4.5` — Regression Diagnostics (`N = 20` and `N = 24`)

Evaluated across `3` matched sweeps per configuration (`check_packet_containment` passed on `100%` of invocations; **reused DEV cohorts — regression diagnostic only, not generalization**):

### Fresh DEV Cohort (`dev_queries_p3_fresh_dev.json`, `N = 24`, `18` Answerable)
| Arm | MRR@10 | Disc@24 | Deliv@1500 | Comp Stratum | Stale | DupTok | E2E Warm Mean / p95 (ms) | Pack Warm Mean / p95 (ms) | Oracle (`Deliv / Abs / PackMiss / NoFit`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `C2_r2a_conc_i0_exact` (Ord) | `0.8194` | `0.833` | `0.722` (`13/18`) | `0.50` | `0` | `0.0` | `64.1 / 78.4` | `0.033 / 0.079` | `13 / 3 / 2 / 0` |
| `C2_r2a_conc_i0_tq4` (Ord) | `0.8194` | `0.833` | `0.722` (`13/18`) | `0.50` | `0` | `0.0` | `63.9 / 78.4` | `0.043 / 0.079` | `13 / 3 / 2 / 0` |
| **`C2_ctrl_r2a_i0_revpack_exact`** | `0.8194` | `0.833` | **`0.778` (`14/18`)** | **`1.00`** | **`0`** | `0.0` | **`63.8 / 78.4`** | **`0.387 / 0.484`** | **`14 / 3 / 1 / 0`** |
| **`C2_ctrl_r2a_i0_revpack_tq4`** | `0.8194` | `0.833` | **`0.778` (`14/18`)** | **`1.00`** | **`0`** | `0.0` | **`63.1 / 79.3`** | **`0.398 / 0.585`** | **`14 / 3 / 1 / 0`** |

### `B3` Regression Cohort (`dev_queries_b3_fresh_dev.json`, `N = 20`, `16` Answerable)
| Arm | MRR@10 | Disc@24 | Deliv@1500 | Stale | DupTok | E2E Warm Mean / p95 (ms) | Pack Warm Mean / p95 (ms) | Oracle (`Deliv / Abs / PackMiss / NoFit`) |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `C2_r2a_conc_i0_exact` (Ord) | `0.5417` | `0.750` | `0.438` (`7/16`) | `0` | `0.0` | `58.8 / 70.6` | `0.029 / 0.041` | `7 / 4 / 5 / 0` |
| `C2_r2a_conc_i0_tq4` (Ord) | `0.5417` | `0.750` | `0.438` (`7/16`) | `0` | `0.0` | `59.8 / 76.7` | `0.038 / 0.091` | `7 / 4 / 5 / 0` |
| **`C2_ctrl_r2a_i0_revpack_exact`** | `0.5417` | `0.750` | **`0.562` (`9/16`)** | **`0`** | `0.0` | **`60.1 / 74.5`** | **`0.401 / 0.492`** | **`9 / 4 / 3 / 0`** |
| **`C2_ctrl_r2a_i0_revpack_tq4`** | `0.5417` | `0.750` | **`0.562` (`9/16`)** | **`0`** | `0.0` | **`59.7 / 77.6`** | **`0.423 / 0.525`** | **`9 / 4 / 3 / 0`** |

- **Zero Regressions Confirmed:** Package 03 previously completed `12/18` (`N = 24`) and `9/16` (`N = 20`); Package 04 completed **`14/18`** (`+P3Q03`, `+P3Q04` vs Package 03, and `+P3Q18`!) on `N = 24` and **`9/16`** on `N = 20`, with **every latency target (`<= 100 ms` & `<= 150 ms` warm E2E p95) passed**.
- **Bounded Future Research Opportunity (Multi-Hop Acquisition):** Remaining misses are concentrated in multi-hop upstream pool discovery (`P3Q12`, `P3Q14`, `P3Q16` and `B3Q11`, `B3Q16` `pool_absent` + `B3Q03`, `B3Q04` single-hop pool misses; plus `P3Q11`, `B3Q08`, `B3Q13`, `B3Q14` `present_fit_missed_by_packer`). Without adding clause-decomposition machinery in Package 04, cross-document multi-hop acquisition remains logged as a bounded future research item.

---

## 5. `P4.3` — Bounded Adjudication Diagnostic (`P3_ADJ` Unchanged on C2 `I0` Packets)

Executed `P3_ADJ_subject_conditioned` **unchanged** (zero retuning) via `modernbert-base-nli-onnx` over all `4` C2 `I0` AST packet sets:

| Panel | Strict-ID Packet (`TP/FP/TN/FN`) | Packet Acc / Prec / FPR / FAbst | E2E Acc / False Acc / False Abst | Defeater Prec / Rec / Spec / FPR | NLI Cold / Mean / p95 (ms) |
|---|---|---|---|---|---|
| `fresh_n24_c2_ord` | `11 / 2 / 9 / 2` | `0.833 / 0.846 / 0.182 / 0.154` | `0.792 / 0.000 / 0.278` | `0.500 / 1.000 / 0.800 / 0.200` | `2,328 / 1,466 / 2,013` |
| **`fresh_n24_c2_rev`** | **`12 / 2 / 8 / 2`** | **`0.833 / 0.857 / 0.200 / 0.143`** | **`0.833 / 0.000 / 0.222`** | `0.444 / 1.000 / 0.750 / 0.250` | `2,584 / 1,567 / 2,207` |
| `reg_n20_c2_ord` | `5 / 5 / 8 / 2` | `0.650 / 0.500 / 0.385 / 0.286` | `0.700 / 0.000 / 0.375` | `0.429 / 1.000 / 0.765 / 0.235` | `1,164 / 1,448 / 2,313` |
| **`reg_n20_c2_rev`** | **`9 / 5 / 6 / 0`** | **`0.750 / 0.643 / 0.455 / 0.000`** | **`0.900 / 0.000 / 0.125`** | `0.429 / 1.000 / 0.765 / 0.235` | `1,420 / 1,607 / 2,383` |

- **Claim-Conditioned Refutation & Defeated Premise Separation (`100%` accurate on `c2_rev`):**
  - Refutation queries (`P3Q17`, `P3Q18`, `B3Q15`, `B3Q16`): `4/4` classified `SUFFICIENT_REFUTATION` (`predicted_sufficient = true, defeater_flagged = true`).
  - Defeated-premise negative controls (`P3Q23`, `P3Q24`, `B3Q20`): `3/3` classified `DEFEATED_PREMISE` (`predicted_sufficient = false, defeater_flagged = true`); `0` false acceptances across ALL `10` negative controls (`0/6` on `N=24`, `0/4` on `N=20`).
- **Strict Gold-ID vs. Semantic Sufficiency Distinction (Packet-Conditioned `FP`/`FN` Audit):**
  - On `fresh_n24_c2_rev`: `FP = 2` (`P3Q11`, `P3Q14`: `P3Q11` packed sibling `VALIDATION_REVB_REPORT` + `PRE_VALIDATION_REVIEW_REVB_REPORT` sections alongside V1 manifest SHA-256 while missing exact gold `span:02ee287bebf9d5c1`; `P3Q14` missed `2/4` NEON sub-clauses — genuine partial support); `FN = 2` (`P3Q10`, `P3Q15`: complete gold witnesses rejected due to strict `def` trigger / `0.121` entailment).
  - On `reg_n20_c2_rev`: `FP = 5` (`B3Q03`, `B3Q04`, `B3Q11`, `B3Q14`, `B3Q16`); **`B3Q16` carried valid sibling `CF-03` witnesses** (`span:6542d319c88a4541`, `span:f17d8594b184a6ad`), while `B3Q03`, `B3Q11`, `B3Q14` packed incomplete evidence matching single-span heuristics. If `B3Q16` is relabeled semantically sufficient on `reg_n20_c2_rev`, packet-conditioned FPR becomes `4/10 = 0.400` (`Acc = 0.800, Prec = 0.714`).
- **Append-Only Package 02 Alternative-Witness Denominator Reconciliation:**
  - Package 02 `R5` strict-ID false-positive rate: **`6/15` (`0.400`)** (`B3Q03, B3Q05, B3Q07, B3Q11, B3Q12, B3Q16`).
  - If `B3Q16` is relabeled sufficient (`TP = 5, FP = 5, TN = 9, FN = 1`): **`5/14` (`0.3571`)** (`Acc = 14/20 = 0.700`, `Prec = 5/10 = 0.500`, `FAbst = 1/6 = 0.167`). Package 02 files remain unmodified.

---

## 6. `P4.4` — Generation `gen-0004-p4-c2` & Opt-In MCP Acceptance

- **Generation & Rollback (`fob01-p4`, leaving `fob01-b2` & `fob01-b3` untouched):**
  - Published `gen-0004-p4-c2` (`403` docs, `2,691` sections, `5,182` spans, `0` AST violations, `16` dedup aliases, `13` revision families; `5,163` vectors reused from `fob01-b3`, `17` new spans embedded). Manifest SHA-256: `9497d05c5c12d902b849492c350914c5c3395826cb8bd5e2a3664fbc033b923a`.
  - Interrupted build preserved `CURRENT == gen-0004-p4-c2`; rollback restored `gen-0003-b3-revfix-ref` cleanly (`0` errors) with live revocation verified (`revocations.json`); re-restored `gen-0004-p4-c2`.
- **Exact vs. TQ4 Rerank-64 Fidelity on `gen-0004-p4-c2` (`44` Queries):**
  - Raw Dense Channel: **`1.000`** overlap / top-1 / order at `top-10` and `depth-24`; **`0.9962`** overlap (`1.000` top-1) at actual channel **`acq_depth = 48`**.
  - End-to-End C2 Hybrid: **`1.000`** overlap / `nDCG` / order at **`top-10`**; **`0.9991`** overlap (`0.9994` `nDCG`, `1.000` top-1, `0.9773` order parity) at **`fused_depth = 24`**.
- **Isolated Gateway MCP Acceptance ([`FOB_01_P4_MCP_ACCEPTANCE_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/FOB_01_P4_MCP_ACCEPTANCE_RECEIPT.json)):**
  - Tool count **`9`** (`static_schema_identical_across_flag = true`, `dynamic_mcp_discovery_introduced = false`), default FTS5 `library_search` unchanged (`default_fts5_unchanged = true`), disabled-default `HYBRID_RUNTIME_DISABLED` with `0` ORT DLL loads (`pre_lazy_minus_disabled_mib = 0.539`).
  - Lazy init triggered on first hybrid call (`generation_load_ms = 269.3 ms`, `cold_first_mcp_rtt_ms = 4,180.9 ms`), then **zero** containment failures across `48` warm queries spanning all 4 C2 variants (`packing_mode = "revised" | "ordinary"` × `tq4_rerank64 | exact`):
    - `C2_ctrl_r2a_i0_revpack_tq4_rerank64`: internal `p50 = 46.4 ms`, `p95 = 67.0 ms` (`pack p95 = 0.516 ms`), MCP handler `p95 = 67.9 ms`, local loopback RTT `p95 = 118.0 ms`.
    - `C2_ctrl_r2a_i0_revpack_exact`: internal `p50 = 48.9 ms`, `p95 = 66.4 ms`, MCP handler `p95 = 67.2 ms`, local loopback RTT `p95 = 107.6 ms`.
    - `C2_r2a_conc_i0_tq4_rerank64` / `_exact` (ordinary lightweight): internal `p95 = 70.4 / 65.1 ms`.
  - Live `revocations.json` update (without server restart, including UTF-8 BOM hardening fixed in `policy.rs` / `service.rs`): **`0` post-revocation leaks**, **`6` redacted**, `401` unauthenticated, `-32003` custody denial, `GENERATION_UNAVAILABLE` graceful fallback to `sqlite_fts5_reference`, and `50` telemetry JSONL lines verified.
  - Production `127.0.0.1:4196` gateway untouched pending explicit Owner permanent-endpoint activation.

---

## 7. Deliverables & Programmatic Digests

- Readiness Report: [`PACKAGE_04_OPERATIONAL_READINESS_REPORT.md`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_04_OPERATIONAL_READINESS_REPORT.md)
- Execution Receipt: [`PACKAGE_04_EXECUTION_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_04_EXECUTION_RECEIPT.json)
- Raw P4 Results & Traces: [`PACKAGE_04_RAW_RESULTS.json`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_04_RAW_RESULTS.json)
- MCP Acceptance Receipt: [`FOB_01_P4_MCP_ACCEPTANCE_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/FOB_01_P4_MCP_ACCEPTANCE_RECEIPT.json)
- Proposed Confirmatory Freeze Protocol: [`H1_QUAL_PROTOCOL_V04.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V04.md)
- Core P4 Implementation: [`p4_readiness.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/p4_readiness.rs) & [`service.rs`](file:///C:/code%20land/clean-rust/program-infrastructure/kammi-hybrid-runtime/src/service.rs)
