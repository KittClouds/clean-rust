# Phoenix QPS RevC — Gate A & Gate B Staging Integration and Shadow Qualification Exit Dossier

**Date:** 2026-11-23  
**Authorization Basis:** `NEON_QPS_REVC_OWNER_REVIEW: STAGING_INTEGRATION_AND_SHADOW_APPROVED (Gates A & B) / LIVE_CANARY_SEPARATE_GATE (Gate C HOLD) / PRODUCTION_DEFAULT_UNCHANGED`  
**Frozen Retrieval Candidate (Unchanged):** `It3_RevC_FastLazy_StrictRevC_T4IdfCov085` (`k_lock=8`, `scale=0.50`, `T4` trigger `l0_len < 10 || top1_idf_cov < 0.85`, 32 KiB / 4,000-segment zero-overlap chunker)  
**Gate A Status:** **PASS** (`4,800` concurrent live toggle queries; `0` post-rollback `L0` mismatches; Boundary 1 & Boundary 2 verified)  
**Gate B Status:** **PASS** (`100/100` shadow panics isolated; `100/100` overload tasks shed; `200` queries screened -> `47` blinded rank-diff evaluations across all 4 query categories: `27` RevC Wins / `13` Ties / `7` Losses, `+24` net relevant hits, Mean $\Delta\text{DCG} = +0.1799$)  
**Gate C (1% Opt-In Live Canary) Status:** **HOLD FOR SEPARATE DEPLOYMENT REVIEW** (`RetrievalMode::IncumbentL0` remains production default)

---

## 1. Architectural Modularity & Frozen Boundary Preservation

- **Zero Changes to Frozen Research & Incumbent Engines:** `git diff` across `phoenix-native/` (QPS V2.01) and all prior research archives (`00`–`03`, including frozen `It3_RevC` manifest `07eb9a23...` and `HELD_OUT` receipt `4b1f938a...`) is **empty**.
- **Shared-Vocabulary Optimization Deferred:** Kept as a separate optional path ([shared_vocab_guard.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/shared_vocab_guard.rs)) per Owner Section 2 so the validated `FastDocGuardIndex` (`+26.65 MB` incremental RAM) remains untouched in the Gate A/B adapter.
- **Service Decoupling (Owner Section 6):** Gate A & Gate B run entirely self-contained without coupling to Kammi V3 daemon activation or blocking Frizz / `WTNS-006`.

---

## 2. Gate A Exit Verification: Live Rollback Toggle & Boundaries 1 and 2

Implemented in [staging_gate_ab.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/staging_gate_ab.rs) (`LiveRollbackController`) and executed on the genuine **`1,958`-source (`60.14 MB`, `3,128`-chunk)** Phoenix/Bonsai corpus via [gate_ab_shadow_eval.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/bin/gate_ab_shadow_eval.rs) ([gate_ab_shadow_eval.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_ab_shadow_eval.json)):

| Gate A Verification Dimension | Measured Result (`8` Worker Threads x `200` Queries) | Status |
| :--- | :--- | :---: |
| Initial controller mode on startup | `RetrievalMode::IncumbentL0` (`default_initial_mode_is_incumbent_l0 = true`) | **PASS** |
| **Phase 1 (`IncumbentL0` baseline)** | `1,600` concurrent queries executed; `0` mismatches vs. single-threaded `L0` reference | **PASS** |
| **Phase 2 (Live atomic toggle -> `OptInRevC`)** | `1,600` concurrent queries (`736` triggered); `0` mismatches vs. single-threaded `RevC` reference | **PASS** |
| **Phase 2 Top-8 Lock Invariance (`|L0| >= 8`)** | `0` violations across `1,600` concurrent executions (`L0[..8] == RevC[..8]` & `delta_unique_sources_in_top8 == 0`) | **PASS** |
| **Phase 3 (Live atomic rollback -> `IncumbentL0`)** | `1,600` concurrent queries reusing RevC-dirtied thread-local `AdapterSearchScratch`; **`0` bit-for-bit restoration mismatches** (`candidate_chunk_id`, `l0_score` bits, `origin_route`, `source_provenance`, `source_diversity`) | **PASS** |
| **Boundary 1 (Not documentary completeness)** | `establishes_documentary_completeness == false` on all retrieval responses and verified `±1 KiB` `ExpandedCandidateContext` slices | **PASS** |
| **Boundary 2 (Mode-independent fail-closed integrity)** | 1-bit tamper (`SourceHashMismatch`) and deleted URI (`SourceMissing`) fail closed (`RefusedIncomplete`, empty `chunk_text`) **identically** under both `IncumbentL0` and `OptInRevC` | **PASS** |

---

## 3. Gate B Exit Verification: Out-of-Band Shadow Isolation & Section 5 Diversity Theorem

### A. Shadow Isolation Guarantee (`IsolatedShadowRunner` in [staging_gate_ab.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/staging_gate_ab.rs))

User-visible requests always execute and return `RetrievalMode::IncumbentL0` first. Shadow `OptInRevC` executes behind a deterministic sampling gate, an atomic in-flight concurrency cap (`max_inflight_shadow_tasks`), and a `std::panic::catch_unwind` fault firewall:

| Fault / Overload Stress Scenario (`100` Phoenix Queries Each) | Shadow Faults Isolated / Shed | Live `IncumbentL0` User-Visible Errors | Live `IncumbentL0` Ranking Mismatches | Live `IncumbentL0` Median Latency | Status |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Baseline `IncumbentL0` only (no shadow) | — | `0 / 100` | `0 / 100` | `795.1 us` | **PASS** |
| **100% Injected Shadow Panic (`catch_unwind` firewall)** | `100 / 100` isolated | **`0 / 100`** | **`0 / 100`** | `664.7 us` | **PASS** |
| **100% Saturated Shadow Concurrency (overload shedding)** | `100 / 100` shed | **`0 / 100`** | **`0 / 100`** | `663.2 us` | **PASS** |

### B. Empirical Confirmation of Scientist 2's Section 5 Mathematical Catch

In [adapter.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/adapter.rs), `SourceDiversityTelemetry` now records both `unique_sources_in_top8` (corpus/chunking concentration health) and **`delta_unique_sources_in_top10` (`RevC_top10 - L0_top10`)** (the RevC-specific diversity diagnostic). Across all **`200` categorized Phoenix queries** in Gate B shadow mode:

| Query Category | Queries | `T4` Triggered | `|L0| >= 8` Queries | Top-8 Identical (`L0[..8] == RevC[..8]`) | Mean `unique_sources_top8` (`L0` / `RevC`) | Mean `Δ_unique_sources_top8` | Mean `unique_sources_top10` (`L0` / `RevC`) | Mean `Δ_unique_sources_top10` |Rank-Diff Count (`@10` / `@20` / `@100`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `natural_language` | `70` | `23` (`32.9%`) | `70` | **`70 / 70` (`100%`)** | `7.63` / `7.63` | **`0.0000`** | `9.41` / `9.41` | `0.0000` | `6` / `9` / `18` |
| `exact_identifier` | `50` | `14` (`28.0%`) | `50` | **`50 / 50` (`100%`)** | `7.50` / `7.50` | **`0.0000`** | `9.42` / `9.42` | `0.0000` | `0` / `2` / `4` |
| `negative_qualification` | `40` | `30` (`75.0%`) | `40` | **`40 / 40` (`100%`)** | `7.63` / `7.63` | **`0.0000`** | `9.45` / `9.45` | `0.0000` | `2` / `7` / `16` |
| `technical_version` | `40` | `25` (`62.5%`) | `40` | **`40 / 40` (`100%`)** | `7.78` / `7.78` | **`0.0000`** | `9.68` / `9.68` | `0.0000` | `2` / `4` / `9` |
| **All `200` Queries** | **`200`** | **`92` (`46.0%`)** | **`200`** | **`200 / 200` (`100%`)** | **`7.63` / `7.63`** | **`0.0000`** | **`9.48` / `9.48`** | **`0.0000`** | **`10` / `22` / `47`** |

---

## 4. Gate B Exit Verification: Blinded Rank-Diff Relevance Sampling (Boundary 3)

Why stratified rank-diff sampling was essential:
- Uniformly sampling all `200` Phoenix queries hits `RevC_top10 == L0_top10` ties **`95.0%` of the time** (`190 / 200`), `RevC_top20 == L0_top20` ties **`89.0%` of the time** (`178 / 200`), and `RevC_top100 == L0_top100` ties **`76.5%` of the time** (`153 / 200`).
- Sampling directly from the **Rank-Diff Stratum** yielded **`47` blinded comparison cards** (`10` at `@10`, `22` at `@20`, `47` across `@100`, right in Scientist 2's `30–50` target window) spanning all four Owner-mandated query categories.
- In [gate_b_blinded_rank_diff_packet.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/gate_b_blinded_rank_diff_packet.json), each card randomizes `Arm A` vs. `Arm B` via the SHA-256 parity bit of `("neon-gate-b-blinded-rank-diff-2026-11-23:{query_id}:{query_text}")` and strips `origin_route` and `candidate_id`. Both arms were graded on verified expanded source context (`InMemorySourceStore`) **before** applying `UnblindingKeyEntry`.

### Unblinded Relevance Outcomes Across the Rank-Diff Strata

| Rank-Diff Stratum | Diffed Queries Graded | `OptInRevC` Wins (DCG) | Ties (DCG) | `OptInRevC` Losses (DCG) | Win : Loss Ratio | Net Relevant Hits $\Delta$ (`RevC - L0`) | Net Highly-Relevant Hits $\Delta$ (`RevC - L0`) | Mean $\Delta\text{DCG}$ (`RevC - L0`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Top-10 Rank-Diff (`RevC_top10 != L0_top10`)** | `10` | **`1`** | `9` | **`0`** | **`1 : 0`** | **`+2`** | `+0` | **`+0.0590`** |
| **Top-20 Combined (`RevC_top20 != L0_top20`)** | `22` | **`8`** | `12` | **`2`** | **`4.00 : 1`** | **`+3`** | **`+3`** | **`+0.1056`** |
| **All Rank-Diff (`RevC_top100 != L0_top100`)** | **`47`** | **`27`** | `13` | **`7`** | **`3.86 : 1`** | **`+24`** | **`+10`** | **`+0.1799`** |

### Category Breakdown Across the 47 Blinded Rank-Diff Cards

| Query Category (Boundary 3) | Diffed Queries | `OptInRevC` Wins | Ties | `OptInRevC` Losses | Net Relevant Hits $\Delta$ | Mean $\Delta\text{DCG}$ |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `natural_language` | `18` | **`7`** | `6` | `5` | **`+4`** | **`+0.1099`** |
| `exact_identifier` | `4` | **`4`** | `0` | **`0`** | **`+3`** | **`+0.5467`** |
| `negative_qualification` | `16` | **`10`** | `4` | `2` | **`+3`** | **`+0.0399`** |
| `technical_version` | `9` | **`6`** | `3` | **`0`** | **`+14`** | **`+0.4057`** |
| **Total (`47` Blinded Rank-Diff Cards)** | **`47`** | **`27`** | **`13`** | **`7`** | **`+24`** | **`+0.1799`** |

Every one of the four required categories achieved positive mean $\Delta\text{DCG}$ and positive net relevant hits on the rank-diff stratum, with **zero losses** on `exact_identifier` (`4W / 0T / 0L`) and `technical_version` (`6W / 3T / 0L`).

---

## 5. Gate A & Gate B Exit Checklist (Holding Before Gate C)

- [x] **Gate A — Default-OFF Feature Flag & Live Rollback Toggle:** `LiveRollbackController` starts in `RetrievalMode::IncumbentL0`, toggles live across `4,800` concurrent multi-threaded queries (`IncumbentL0 -> OptInRevC -> IncumbentL0`), and restores `IncumbentL0` rankings bit-for-bit (`0` mismatches, `0` leaked scratch state).
- [x] **Boundary 1 — Context Expansion != Documentary Completeness:** `establishes_documentary_completeness = false` enforced on all responses and `±1 KiB` verified context slices.
- [x] **Boundary 2 — Mode-Independent Fail-Closed Integrity Refusal:** `SourceHashMismatch` and `SourceMissing` refuse closed identically under both `IncumbentL0` and `OptInRevC`.
- [x] **Boundary 3 & Gate B — Out-of-Band Isolated Shadow & Blinded Rank-Diff Sampling:** `IsolatedShadowRunner` isolates `100/100` panics and sheds `100/100` overload tasks with `0` live errors; `47` blinded rank-diff cards evaluated across all 4 query categories (`27W / 13T / 7L`, `+24` net relevant hits, `+0.1799` mean $\Delta\text{DCG}$).
- [x] **Section 5 Operational Fix:** `unique_sources_in_top8` reclassified as a workload-normalized corpus/chunking health metric (`delta_unique_sources_in_top8 == 0` on `200/200` `|L0| >= 8` queries), `delta_unique_sources_in_top10` added as the RevC-specific diversity diagnostic, and `revc_triggered > 40%` retained as a non-rollback workload-composition alert (`46.0%` triggered across the 200-query suite).

**Disposition:** `GATES_A_AND_B_QUALIFIED_AND_COMPLETE / HOLDING_AT_GATE_C_BOUNDARY / PRODUCTION_DEFAULT_INCUMBENT_L0_UNCHANGED`
