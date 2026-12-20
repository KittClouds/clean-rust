# Phoenix QPS RevC — Gate A & Gate B Completion Amendment Report

**Date:** 2026-11-23  
**Directive:** `NEON · Owner Directive · Gate A/B Completion Amendment`  
**PR Staging Branch (Unmerged):** `neon/qps-revc-staging-gate-ab`  
**Production Default:** `RetrievalMode::IncumbentL0` / `QpsRevCStagingMode::DisabledIncumbentL0` (`staging_installed = false`)  
**Gate C Status:** **HOLD** (awaiting separate owner decision on 1% live opt-in canary)

---

## Part A — Audit of `gate_ab_shadow_eval.rs` Proxy Scorer & Independent 47-Card Blinded Semantic Review

### 1. Audit of Exact Proxy Scoring Logic in `gate_ab_shadow_eval.rs`

Inspection of `grade_candidate_relevance_blinded` and `score_arm_list_blinded` ([gate_ab_shadow_eval.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/bin/gate_ab_shadow_eval.rs#L740-L806)) confirms why the prior `27W / 13T / 7L` figure in [GATE_A_AND_B_EXIT_DOSSIER.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/GATE_A_AND_B_EXIT_DOSSIER.md) was **not** an independent semantic judgment:

1. **Pure Substring / Concept-Group Matcher:** After checking `required_identifiers` case-insensitively with `_ -> -` normalization, `grade_candidate_relevance_blinded` counted how many author-supplied `concept_groups` had at least one keyword substring present anywhere in `title + full_expanded_text()`, assigning `Grade 2` if `ratio >= 0.80` and `Grade 1` if `ratio >= 0.50`.
2. **Failure Modes Unchecked by the Proxy:**
   - **Fiction & Narrative False Positives:** Phoenix workspace fiction chapters (`docs/a story/...`, `docs/reborn*.md`, `docs/perfect_run*.md`) frequently contain generic English terms (`"memory"`, `"workers"`, `"rollback"`, `"boundary"`, `"manifest"`) that satisfied `>= 0.50` of concept groups.
   - **Unrelated Experiment Leakage:** Files from `drosophila-heresy`, `fas-frozen-*`, `s15-frizz-*`, and `Claudia` matched generic metric/architecture words without answering the Phoenix QPS query.
   - **Self-Referential Query-List Benchmarks:** Benchmark harnesses such as `it3_revc_ablation.rs` (chunk `2033`), `it3_claim_audit.rs`, and `qps_alt_eval` embed literal `vec![...]` arrays of test queries, scoring `Grade 1`/`Grade 2` via string echo rather than substantive code or documentation.
   - **No Polarity / Proposition Assessment:** Substring matching could not verify whether a chunk respected governing negations, deprecations, or semantic intent.
3. **Formal Reclassification:** The prior **`27W / 13T / 7L`** result in [gate_ab_shadow_eval.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_ab_shadow_eval.json) is formally reclassified as an **automated proxy diagnostic only**. Comparing against independent blinded judgment revealed **`34 / 47` (`72.3%`)** outcome disagreements at `@100`.

### 2. Independent Arm-Blinded Review Protocol (Frozen Before Unblinding)

1. **Preserved Source Packet:** [gate_b_blinded_rank_diff_packet.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_blinded_rank_diff_packet.json) (`47` rank-diff cards out of `200` screened queries; `SHA-256: 6533d8e590e6ac2abd7333868bf64adb716a2f9cf55ba2085470151e618276aa`) was preserved byte-for-byte.
2. **Stripped Evidence Sheet:** [prepare_blinded_review_sheet.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/bin/prepare_blinded_review_sheet.rs) generated [gate_b_47_cards_blinded_review_sheet.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_47_cards_blinded_review_sheet.json) and [gate_b_47_cards_all_diffs_compact.txt](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_47_cards_all_diffs_compact.txt), stripping all unblinding keys, `origin_route`, and `candidate_id` fields, and sorting differing chunks deterministically by `chunk_id` with `Arm A` / `Arm B` ranks and verified expanded context excerpts.
3. **Independent Arm-Blinded Reviewers:** Two isolated `research` subagents with zero access to the unblinding key or prior reports graded all `47` cards independently against fixed semantic criteria:
   - Reviewer 1 ([conversation](conversation://fb17cf4c-2823-40a2-8547-88d67e6daf01)): `blind-card-001..blind-card-024`
   - Reviewer 2 ([conversation](conversation://bd045df6-81a2-474e-8050-b514b1ee82b2)): `blind-card-025..blind-card-047`
   - Fixed rubric explicitly penalized fiction chapters (`Grade 0`), unrelated experiments (`Grade 0`), self-referential query-list strings (`Grade 0`), and any identifier/version/negation violation (`Grade 0`).
4. **Frozen & Hashed Before Unblinding:** All `47` blinded judgments were written to [gate_b_47_cards_frozen_blinded_judgments.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_47_cards_frozen_blinded_judgments.json) and hashed **before** running [unblind_independent_review.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/bin/unblind_independent_review.rs):
   - Pre-unblinding SHA-256: `876d530a8b42d87ff00f2703daf6c921838408c989e3ca8c8fbaea6ca168578b`

### 3. Independent Unblinded Outcomes by Cutoff & Prevalence Over All `200` Queries

Output artifact: [gate_b_independent_unblinded_report.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_independent_unblinded_report.json).

#### Rank-Diff Prevalence Across the `200` Categorized Phoenix Queries

| Cutoff | Rank-Diff Queries | Prevalence Over `200` Queries | Notes |
| :--- | :---: | :---: | :--- |
| **`@8`** (`k_lock=8`) | `0` | **`0.0%`** | `L0[..8] == RevC[..8]` guaranteed on `200/200` queries (`|L0| >= 8`). |
| **`@10`** | `10` | **`5.0%`** | Only slots `9..=10` can differ when `T4` triggers (`46.0%` trigger rate). |
| **`@20`** | `22` | **`11.0%`** | Includes `10` `@10` diff cards + `12` additional `@11..=20` diff cards. |
| **`@100`** | `47` | **`23.5%`** | All `47` blinded review cards evaluated independently. |

#### Independent Blinded Results Reported Separately at `@10`, `@20`, and `@100`

| Evaluation Cutoff | Diff Cards Evaluated | Independent Reviewer Preference (`RevC Better` / `Tie` / `L0 Better`) | Independent DCG Outcomes (`RevC Win` / `Tie` / `L0 Win`) | Net Relevant Hits $\Delta$ (`RevC - L0`) | Net High-Rel Hits $\Delta$ | Mean $\Delta\text{DCG}$ Over Diff Cards |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`@10`** | `10` (`5.0%`) | **`0 / 8 / 2`** | **`0 / 8 / 2`** | **`-1`** | `0` | **`-0.0337`** |
| **`@20`** | `22` (`11.0%`) | **`3 / 15 / 4`** | **`3 / 15 / 4`** | **`+3`** | `0` | **`+0.1015`** |
| **`@100`** | `47` (`23.5%`) | **`9 / 25 / 13`** | **`12 / 25 / 10`** | **`+9`** | **`+4`** | **`+0.0724`** |

#### Category Breakdown (Independent Blinded Review)

| Cutoff & Category | Diff Cards | Pref (`RevC / Tie / L0`) | DCG (`W / T / L`) | Net Rel Hits $\Delta$ | Mean $\Delta\text{DCG}$ |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`@10`** · `natural_language` | `6` | `0 / 4 / 2` | `0 / 4 / 2` | `-1` | `-0.0562` |
| **`@10`** · `negative_qualification` | `2` | `0 / 2 / 0` | `0 / 2 / 0` | `0` | `0.0000` |
| **`@10`** · `technical_version` | `2` | `0 / 2 / 0` | `0 / 2 / 0` | `0` | `0.0000` |
| **`@20`** · `exact_identifier` | `2` | `1 / 0 / 1` | `1 / 0 / 1` | `0` | `+0.2459` |
| **`@20`** · `natural_language` | `9` | `1 / 6 / 2` | `1 / 6 / 2` | `+1` | `+0.0184` |
| **`@20`** · `negative_qualification` | `7` | `0 / 6 / 1` | `0 / 6 / 1` | `0` | `-0.0033` |
| **`@20`** · `technical_version` | `4` | `1 / 3 / 0` | `1 / 3 / 0` | `+2` | **`+0.3997`** |
| **`@100`** · `exact_identifier` | `4` | `2 / 0 / 2` | `3 / 0 / 1` | **`+2`** (`+1` high) | `+0.1727` |
| **`@100`** · `natural_language` | `18` | `3 / 10 / 5` | `5 / 10 / 3` | **`+3`** | `+0.0221` |
| **`@100`** · `negative_qualification` | `16` | `3 / 7 / 6` | `3 / 7 / 6` | **`+2`** (`+1` high) | `+0.0471` |
| **`@100`** · `technical_version` | `9` | `1 / 8 / 0` | `1 / 8 / 0` | **`+2`** (`+2` high) | `+0.1731` |

#### Explicit Negation / Qualification & Identifier / Version Assessment

- **Negation / Qualification Fidelity:** **`15 Pass / 0 Fail / 32 NA`** (`0` cards promoted chunks violating negative constraints or safety qualifications).
- **Exact Identifier / Technical Version Fidelity:** **`13 Pass / 0 Fail / 34 NA`** (`0` cards substituted wrong versions or mismatched identifiers; e.g., `blind-card-015` elevated `rerank_v3_generated_top_k_in_place` from rank 23 to 17, `blind-card-043` elevated `k_lock 8` merge code in `qps_alt_eval` / `rev_c` into top-20 and top-100).
- **Honest Scientific Interpretation:** Once fiction/query-list noise is stripped by independent review, **`25 / 47` (`53.2%`)** of rank-diff cards are genuine ties at `@100` (and `8 / 10` at `@10`). On this small Phoenix sample, `@10` is neutral-to-slightly-negative (`0W / 8T / 2L`, `-0.0337` $\Delta\text{DCG}@10$ on `5.0%` of queries; inspecting `blind-card-013` shows its `@10` swap reversed into a `@20`/`@100` gain, while `blind-card-014` demoted `atlas_rich_scan` from 9 to 11), while `@20` (`+0.1015` $\Delta\text{DCG}$, `+3` rel hits) and `@100` (`+0.0724` $\Delta\text{DCG}$, `+9` rel hits, `+4` Grade-2 hits, `12W / 25T / 10L` DCG vs `9W / 25T / 13L` strict pairwise pref) are modestly positive overall with zero constraint failures.

---

## Part B — Phoenix Native Staging Integration & Sustained Shadow Interference Qualification

### 1. Minimal Default-OFF Integration on Separate PR Branch `neon/qps-revc-staging-gate-ab`

Implemented inside [phoenix-memory-coordinator](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-memory-coordinator/src/revc_staging.rs) (`DualFaceIngestionCoordinator`, `CoordinatorConfig::revc_staging`) while leaving `phoenix-lexical-qps` V2.01 completely untouched:

- **Default OFF:** `QpsRevCStagingConfig::default()` has `staging_installed = false`, `initial_mode = QpsRevCStagingMode::DisabledIncumbentL0`. Zero RevC adapter build or recall work executes unless explicitly enabled.
- **Native Staging Verification Tests ([revc_staging_tests.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-memory-coordinator/src/revc_staging_tests.rs)):**
  - `phoenix_native_default_config_leaves_revc_staging_off_and_preserves_incumbent_l0`: **PASS** (`PositionalV1` path, `0` RevC calls).
  - `phoenix_native_staging_off_on_off_toggle_and_mode_independent_provenance_refusal`: **PASS** — proves `DisabledIncumbentL0` (misses `checkpoint_seal_v3`), live toggle `OptInStagingRevC` (recovers `checkpoint_seal_v3`), and live rollback `rollback_revc_to_incumbent_l0()` restoring `ContextPacket.items`, `proposed_candidates`, and `returned_bytes` **bit-for-bit** (`rollback_count = 1`). Also verifies `verify_context_item_provenance` enforces `establishes_documentary_completeness = false` (Boundary 1) and refuses `SourceHashMismatch` closed with empty `chunk_text` identically in `DisabledIncumbentL0` and `OptInStagingRevC` (Boundary 2).
  - `phoenix_native_shadow_mode_isolates_panics_and_sheds_queue_overload_without_affecting_l0`: **PASS** — injected shadow worker panics caught (`shadow_errors_isolated = 1`) and bounded queue saturation (`shadow_shed_queue_full > 0`) never block or alter authoritative `ContextPacket` items.
- **Crate Suite:** `cargo test -p phoenix-memory-coordinator --offline` — **`20 passed, 0 failed`** (`2` manual release performance gates ignored by default).

### 2. Sustained Realistic Load Shadow Interference Measurement

Executed in `--release --offline` via `revc_staging_sustained_load_interference_profile` against a `160`-item `DualFaceIngestionCoordinator` (`120` workspace documents + `40` committed turns), `20` realistic queries, `2,000` interleaved single-client recalls per arm, and `1,600` 4-thread concurrent burst recalls per arm ([phoenix_native_staging_integration_qual.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/phoenix_native_staging_integration_qual.json)):

| Coordinator Mode | Single-Client `p50` (us) | Single-Client `p99` (us) | Single-Client Ratio vs. Incumbent (`p50` / `p99`) | 4-Thread Burst Throughput (`recalls/sec`) | Burst % of Incumbent | 4-Thread `p99` (us) | Shadow Completed / Shed / Errors | Auth Item Mismatches |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`DisabledIncumbentL0` (Default OFF)** | `42.80` | `107.30` | `1.000x` / `1.000x` | `35,884.7` | `100.0%` | `307.50` | `—` | `0` |
| **`ShadowOutOfBand` (100%, `denom=1`, `q=8`)** | `44.80` | `108.90` | **`1.047x`** / **`1.015x`** | `35,222.0` | **`98.15%`** | `190.60` | `893` / `2,807` shed / `0` | **`0`** |
| **`ShadowOutOfBand` (10%, `denom=10`, `q=8`)** | `44.70` | `110.80` | **`1.044x`** / **`1.033x`** | `37,963.3` | **`105.79%`** | `189.00` | `370` / `0` shed / `0` | **`0`** |

Under realistic sustained load on `phoenix-memory-coordinator`, out-of-band shadow mode with bounded queue (`cap = 8`) preserves **100% authoritative `ContextPacket` identity (`0` mismatches)**, sheds excess burst shadow load (`2,807 / 3,700` at 100% sampling; `0 / 370` at 10% sampling), and keeps incumbent single-client `p99` within `1.015x–1.033x` and 4-thread concurrent throughput at `98.15%–105.79%` of incumbent.

---

**Ready for separate Owner Decision on Gate C (1% Opt-In Live Canary).** Production defaults remain unchanged (`DisabledIncumbentL0`), no merge performed, and Gate C remains ON HOLD.
