# Phoenix QPS RevC — Pre-Canary & Gate A/B Receipt (v1.3)

**Date:** 2026-11-23  
**Supersedes / Amends:** [PRE_CANARY_GATE_RECEIPT.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/PRE_CANARY_GATE_RECEIPT.md) (`v1.2`, preserved unchanged at SHA-256 `03c3c0655c0c11eef4604163bdf24a5ff53533f9f13de50a253e37061740c5ad`) and [GATE_A_AND_B_EXIT_DOSSIER.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/GATE_A_AND_B_EXIT_DOSSIER.md) (preserved unchanged at SHA-256 `bf951b35626b39b6a55f3362ed142836382e25c44bf422796ba9679fbffdded7`)  
**Frozen Retrieval Candidate (Unchanged):** `It3_RevC_FastLazy_StrictRevC_T4IdfCov085` (`k_lock=8`, `scale=0.50`, `T4` trigger `l0_len < 10 || top1_idf_cov < 0.85`)  
**Incumbent Engine (Unchanged):** `phoenix-native/crates/phoenix-lexical-qps` V2.01 (`git diff` empty)  
**PR Staging Branch (Unmerged):** `neon/qps-revc-staging-gate-ab` (default `QpsRevCStagingConfig::default()` keeps `staging_installed = false` and `QpsRevCStagingMode::DisabledIncumbentL0`)  
**Disposition:** `GATES_A_AND_B_COMPLETE / INDEPENDENT_BLINDED_REVIEW_FROZEN_AND_UNBLINDED / PHOENIX_NATIVE_STAGING_QUALIFIED_DEFAULT_OFF / GATE_C_HOLD_FOR_OWNER_DECISION`

---

## 1. Corrections to v1.2 & Gate A/B Documentation Discrepancies

The following discrepancies in `PRE_CANARY_GATE_RECEIPT.md` (`v1.2`) and `GATE_A_AND_B_EXIT_DOSSIER.md` are formally corrected while preserving the original files intact:

1. **Version Header Mismatch:** `PRE_CANARY_GATE_RECEIPT.md` carried `# ... (v1.1)` on line 1 despite being delivered as `v1.2`. This document issues the properly versioned **`v1.3`** receipt.
2. **Automated Proxy Reclassification (`gate_ab_shadow_eval.rs`):** The `27W / 13T / 7L` outcome in `GATE_A_AND_B_EXIT_DOSSIER.md` (`gate_ab_shadow_eval.json`) was produced by the automated `grade_candidate_relevance_blinded` substring/concept-group heuristic, **not** independent semantic review. It is reclassified strictly as an **automated proxy diagnostic** (which disagreed with independent semantic judgment on **`34 / 47` (`72.3%`)** cards because of fiction-chapter and self-referential query-list matches). Replaced by the frozen-before-unblinding 47-card independent semantic review in Section 3 below.
3. **`phoenix-native/` Scope Statement:** Line 8 and line 166 of `PRE_CANARY_GATE_RECEIPT.md` stated `"Zero changes were made to phoenix-native/"`, which held prior to Gate A/B staging wiring. As of this `v1.3` receipt, `phoenix-native/crates/phoenix-lexical-qps` V2.01 remains **completely unchanged**, while minimal default-OFF staging integration exists solely on separate unmerged branch `neon/qps-revc-staging-gate-ab` inside `phoenix-native/crates/phoenix-memory-coordinator`.
4. **Concurrency Thread-Count Disambiguation:** Section 4 Stage A (`723.6 us` p50, `3,056.0 us` p99) is single-thread (`T=1`) adapter staging latency from `pre_canary_gate_bench.json`, whereas Section 5B (`0.83 ms` = `826.5 us` p50, `4.17 ms` = `4,170.9 us` p99, `7,302.3 QPS`, `415.45` allocs / `40.35 KiB/q`) is warmed 8-thread (`T=8`) concurrency from `source_granularity_qual.json`. Section 5B now states `T=8` (`source_granularity_qual.json`) explicitly, separate from the native coordinator `T=1`/`T=4` benchmark (`phoenix_native_staging_integration_qual.json`).
5. **Per-Pass vs. 5-Pass Expansion Refusal Denominator & P99 Composition:** In `pre_canary_gate_bench.json` (`FsDisk_Top8_Dedup_ChunkedOnly`), `0` refusals occurred over `311` chunked candidates per pass $\times$ `5` measured passes = **`0 / 1,555`** candidate expansions (not merely `0 / 311`). Joint `E2E_On_FsDisk_Top8_Dedup_ChunkedOnly` `p99` is `46.42 ms` (`Component QPS p99 = 3.18 ms`, `Component Exp p99 = 45.54 ms`, i.e., `98.1%` of joint `p99` in exact component ratio, while returned extra context is `4,831 B` = `4.72 KiB/q` mean).

---

## 2. Preserved & New Artifact Registry (SHA-256 Digests)

### A. Preserved Prior Receipts & Frozen Inputs (Untouched)

| Artifact | Path | SHA-256 Digest |
| :--- | :--- | :--- |
| Research Candidate Manifest (Frozen) | [IT3_REVC_CANDIDATE_MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-03/rev_c/IT3_REVC_CANDIDATE_MANIFEST.json) | `07eb9a2310bfe9ca4a36c81e3c09c28554516ca076790fd8f6183efa41520a1b` |
| Preregistered HELD_OUT Receipt (Closed) | [HELDOUT_EXECUTION_RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-03/rev_c/HELDOUT_EXECUTION_RECEIPT.json) | `4b1f938a0a1e362ceb59a2d597b669e9dcf5df267c595dbf38b45c81706a7324` |
| Source Granularity JSON (`148,869` queries) | [source_granularity_qual.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/source_granularity_qual.json) | `b7284f60c028b2727f13d6d8e50cb0215b7194e7c346a53bf51751ec0a89ec7` |
| Pre-Canary Benchmark JSON (`v1_1`) | [pre_canary_gate_bench.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/pre_canary_gate_bench.json) | `15d33ebe6a465b044117d8c17d5ffd1b5d844b8a8b84a4cf30f3930c004f0960` |
| Pre-Canary Receipt (`v1.2`, preserved) | [PRE_CANARY_GATE_RECEIPT.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/PRE_CANARY_GATE_RECEIPT.md) | `03c3c0655c0c11eef4604163bdf24a5ff53533f9f13de50a253e37061740c5ad` |
| Gate A/B Proxy Harness JSON (`v1`) | [gate_ab_shadow_eval.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_ab_shadow_eval.json) | `8ef7dbf6392da66f1a1a32734cbcfa6252e1ec0565a4eb9daf0ceb9599e14ef9` |
| Frozen 47-Card Blinded Packet & Sealed Key | [gate_b_blinded_rank_diff_packet.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_blinded_rank_diff_packet.json) | `6533d8e590e6ac2abd7333868bf64adb716a2f9cf55ba2085470151e618276aa` |
| Gate A/B Prior Exit Dossier (preserved) | [GATE_A_AND_B_EXIT_DOSSIER.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/GATE_A_AND_B_EXIT_DOSSIER.md) | `bf951b35626b39b6a55f3362ed142836382e25c44bf422796ba9679fbffdded7` |

### B. New Gate A/B Completion Amendment Artifacts (Hashes Checked Live)

| Artifact | Path | SHA-256 Digest |
| :--- | :--- | :--- |
| Stripped 47-Card Blinded Review Sheet | [gate_b_47_cards_blinded_review_sheet.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_47_cards_blinded_review_sheet.json) | `908b29bdb5df72c09de268ee91b70213b0f38e414b226c0dd97a9eb85225a6d6` |
| Compact 47-Card Blinded Key-Diff Digest | [gate_b_47_cards_key_diff_digest.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_47_cards_key_diff_digest.json) | `28a964b0873f8481e9f31d8f0577b813a3e7d5e1b42dcd2783d9ed3e71a6bedd` |
| Compact Blinded Text Summary | [gate_b_47_cards_all_diffs_compact.txt](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_47_cards_all_diffs_compact.txt) | `1308e85bc36062243a458a806673c4c89d585632c007d6fca03c6d89599a0a63` |
| **Frozen Pre-Unblinding Blinded Judgments** | [gate_b_47_cards_frozen_blinded_judgments.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_47_cards_frozen_blinded_judgments.json) | `876d530a8b42d87ff00f2703daf6c921838408c989e3ca8c8fbaea6ca168578b` |
| Independent Unblinded Relevance Report | [gate_b_independent_unblinded_report.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_independent_unblinded_report.json) | `42e923d3d53dbf0656524482121b00a2216bad0992164c2d986fb9b38b4d05bf` |
| Phoenix Native Staging Qualification JSON | [phoenix_native_staging_integration_qual.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/phoenix_native_staging_integration_qual.json) | `588bf21feaacf77391a8a92b4e22decb4aba65788787cb6418c76eee6a510052` |
| Gate A & B Completion Amendment Report | [GATE_A_AND_B_COMPLETION_AMENDMENT_REPORT.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/GATE_A_AND_B_COMPLETION_AMENDMENT_REPORT.md) | `cdde03fdb704dfb4a70c9765acbfc20fd605882d0cc86dfc912178c7532fb152` |

---

## 3. Summary of Independent 47-Card Blinded Review & Phoenix Native Staging Qualification

Full audit tables appear in [GATE_A_AND_B_COMPLETION_AMENDMENT_REPORT.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/GATE_A_AND_B_COMPLETION_AMENDMENT_REPORT.md):

1. **Rank-Diff Prevalence over `200` Queries:** `@8`: `0/200` (`0.0%`); `@10`: `10/200` (`5.0%`); `@20`: `22/200` (`11.0%`); `@100`: `47/200` (`23.5%`).
2. **Independent Blinded Semantic Outcomes (frozen before unblinding at `876d530a...`):**
   - **`@10` (`10` cards):** Reviewer Preference & DCG `0W / 8T / 2L` (`NetRel = -1`, `Mean ΔDCG@10 = -0.0337`).
   - **`@20` (`22` cards):** Reviewer Preference & DCG `3W / 15T / 4L` (`NetRel = +3`, `Mean ΔDCG@20 = +0.1015`).
   - **`@100` (`47` cards):** Reviewer Preference `9W / 25T / 13L`; Independent DCG `12W / 25T / 10L` (`NetRel = +9`, `NetHighRel = +4`, `Mean ΔDCG@100 = +0.0724`). Negation/Qualification fidelity: `15 Pass / 0 Fail / 32 NA`; Identifier/Version fidelity: `13 Pass / 0 Fail / 34 NA`.
3. **Phoenix Native Staging Interface (`neon/qps-revc-staging-gate-ab`, `phoenix-memory-coordinator`):**
   - `20/20` tests pass (`cargo test --offline`, 2 manual perf gates ignored by default).
   - Verified through `DualFaceIngestionCoordinator`: default `DisabledIncumbentL0` (`LexicalRecallPathId::PositionalV1`), live `OFF -> ON -> OFF` bit-for-bit `ContextPacket.items` restoration, mode-independent `verify_context_item_provenance` `SourceHashMismatch` fail-closed refusal (`establishes_documentary_completeness = false`), shadow panic isolation, and bounded queue shedding (`cap = 8`).
   - **Sustained Realistic Load Shadow Interference (`120` workspace docs + `40` turns = `160` items):**
     - `2,000` interleaved single-client recalls: Incumbent `p50 = 42.80 us / p99 = 107.30 us` vs. `100%` shadow `44.80 us (1.047x) / 108.90 us (1.015x)` vs. `10%` sampled shadow `44.70 us (1.044x) / 110.80 us (1.033x)`.
     - `1,600` concurrent 4-thread burst recalls: Incumbent `35,884.7 recalls/sec` vs. `100%` shadow `35,222.0 recalls/sec (98.15%)` (`2,807` shed gracefully) vs. `10%` sampled shadow `37,963.3 recalls/sec (105.79%, 0 shed)`. **`0` authoritative `ContextPacket` mismatches.**

---

## 4. Updated Pre-Canary Rollback & Diagnostic Policy (Unchanged Threshold Intent, Reconciled Baselines)

- **Hard Auto-Rollback (`OptInRevC -> DisabledIncumbentL0`):** Any cross-thread determinism mismatch (`> 0`), default-OFF parity mismatch (`> 0`), `SegmentIdOverflow`/runtime error (`> 0`). Unexpected `SourceHashMismatch` (`0 / 1,555` per-5-pass baseline) fails closed on the affected candidate identically in both `L0` and `OptInRevC` and alerts custody/WITNESS.
- **Sustained Retrieval Component SLO Rollback (`T=8` / Staging Reference):** Retrieval `p99 > 6.0 ms` or `> 1.35x` concurrent `IncumbentL0` (measured `T=8`: `4.17 ms` vs `4.20 ms`; `T=1` adapter: `3.06 ms`; native coordinator `T=1`: `0.11 ms`), `p50 > 1.25 ms` or `> 1.35x` concurrent `L0` (measured `T=8`: `0.83 ms` vs `0.78 ms`), or 8-thread throughput `< 80%` of concurrent `L0` (measured `T=8`: `92.1%`; native 4-thread burst under shadow: `98.15%–105.79%`).
- **Non-Rollback Workload-Composition & Diversity Alerts:** `revc_triggered > 40%` (diagnostic only), `delta_unique_sources_in_top10 < -0.20` (RevC-specific diversity diagnostic; measured `0.0000` over 200 Phoenix queries), `unique_sources_in_top8` (corpus health metric, mathematically equal to `L0` whenever `|L0| >= 8`).
- **Decoupled Context-Expansion & Joint E2E Tracking:** Track `FsDisk` expansion component (`p50 = 1.66 ms / p99 = 47.60 ms`) AND joint E2E (`p50 = 2.41 ms / p99 = 46.42 ms` vs. `IncumbentL0` E2E `2.34 ms / 46.84 ms`) separately.

**Gate C (1% Opt-In Live Canary) remains strictly ON HOLD awaiting separate owner deployment authorization.**
