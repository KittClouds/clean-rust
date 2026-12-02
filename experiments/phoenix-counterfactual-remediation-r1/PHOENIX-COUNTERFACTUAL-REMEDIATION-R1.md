# ARGON | Phoenix Counterfactual Remediation R1 — Final Qualification Report

**Disposition:** `REMEDIATION_QUALIFIED_WITH_LIMITS`  
**Isolated Worktree:** `C:\code land\clean-rust-remediation-r1` (branch `phoenix-cf-remediation-r1`, branched from `5954cb8604af44b94ac88e2e59035679e22ee4b4`)  
**Primary Repo & Frozen Investigation Record:** Completely untouched (`17/17` pinned SHA-256 immutability checks verified matching Phase 0; `Cargo.lock` bitwise identical `8049293feada7fe002371019cb01fab0b05cf17fba5cec211b128af11b1b43a7`, zero external crates.io dependencies added)  
**Stage 5 Status:** `NOT_EXERCISED_NATIVE_SHADOW_ONLY` (no native BANK-v5 runtime wiring claimed or added)

---

## 1. Executive Summary

Phoenix Counterfactual Remediation R1 converted all four fault families (`CF-01`, `CF-02A..D`, `CF-03`, `CF-04`) plus the two baseline drift items (`BASE-01`, `BASE-02`) from the immutable [`phoenix-counterfactual-trace-01`](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-trace-01/REPORT.md) investigation into scoped, contract-backed Rust fixes in an isolated worktree without modifying production branches, running instances, sealed goldens, or model artifacts.

| Qualification Gate | Structural Result | Semantic / Contract Result | Evidence Artifact |
|---|---|---|---|
| Frozen investigation fixtures (`CF-01`..`CF-04`) | **21 / 21** executed | **21 / 21** semantic pass | [BEFORE-AFTER-TRACE-MATRIX.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/BEFORE-AFTER-TRACE-MATRIX.json) |
| Post-freeze `CF-03` saturation probe (`21+` disjoint decoys) | **1 / 1** executed | **1 / 1** semantic pass at matched `budget=20` | [PHASE4-CF03-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE4-CF03-RECEIPT.json) |
| Compound interaction fixtures (4 cross-family pairs) | **4 / 4** executed | **4 / 4** semantic pass | [COMPOUND-FIXTURES-R1.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/COMPOUND-FIXTURES-R1.json) |
| Full default `cargo test` across all 7 touched crates (no `--lib --tests`) | **7 / 7** crates + examples + bins + doc-tests compiled cleanly | **297 passed, 1 failed** (sole failure: `BASE-02` un-regenerated sealed `shortrun` golden) | [PHASE6-QUALIFICATION-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE6-QUALIFICATION-RECEIPT.json) |
| Downstream crate checks (`phoenix-graph-research`, `phoenix-ingest-overgraph`, `phoenix-api` bins, `jina-router` example) | **4 / 4** `cargo check --locked` exit 0 | **0 warnings** in touched targets | [PHASE6-QUALIFICATION-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE6-QUALIFICATION-RECEIPT.json) |
| Legacy pre-R1 JSON backwards compatibility | **5 / 5** structs round-trip | **5 / 5** deserialized cleanly with default `None`/empty fields | [post_repair_raw_traces.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/post_repair_raw_traces.json) |
| Clean vs incremental revision equivalence | **Pass** | Stale `v1` rejected (`0` facts admitted); rebuilt `v2` facts & projected edges identical to clean `v2` | [post_repair_raw_traces.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/post_repair_raw_traces.json) |
| Primary repo & frozen record immutability | **17 / 17** pinned SHA-256 hashes match | Zero tracked modifications under `rust-native/`, `docs/`, `src/`, `experiments/phoenix-counterfactual-trace-01/`, `experiments/ff-s15-bank-*` | [PHASE6-QUALIFICATION-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE6-QUALIFICATION-RECEIPT.json) |

---

## 2. Repair Summary by Issue

### Phase 1 — `CF-01`: Source-Revision & Evidence Admission Contract
- **Contract introduced:** `phoenix-source-binding/v1` in [`source_binding.rs`](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-types/src/source_binding.rs) (`sha256_hex`, `SourceRevisionBinding`, `SourceRevisionAuthority`, `EvidenceAdmissionStatus`, `EvidenceAdmissionDisposition`, `admit_source_bound_evidence`).
- **Enforced boundaries:** Stage 2 (`phoenix-alex` bound `SurfaceHitBatch`, `phoenix-dynamic-ner` admission filtering in `engine.rs`/`hints.rs`), Stage 3 (`phoenix-chunker/src/lens.rs` — removed silent `clamp_to_document` and added `build_lens_chunks_with_admissions`), Stage 4a (`GraphRebuildSnapshot.source_binding`), Stage 4c (`compile_legacy_snapshot_against_source`, `compile_legacy_snapshot_strict_against_source`, `compile_dual_write_snapshot_against_source`, and prepared compiler verification).
- **Before vs After (5 frozen fixtures):**
  - All 4 stale/contradicting/OOB/cosmetic probes (`cf01_inbounds_contradicting`, `cf01_shortened_oob`, `cf01_cosmetic_neg_ctrl`, `cf01_shortrun_passage`): Stage 2 admits `0` stale hits (rejects `2`–`4`), Stage 3 rejects `6`–`11` stale sidecars with `0` OOB chunks and zero silent clamping, and Stage 4c admits `0` stale situation hyperedge facts (emits `2` rejection dispositions).
  - Positive control (`cf01_fresh_sidecar_pos_ctrl`): admits fresh same-revision evidence cleanly (`s2_admitted=2`, `s4c_facts=1`, `rejected=0`).
- **Receipt:** [PHASE1-CF01-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE1-CF01-RECEIPT.json)

### Phase 2 — `CF-04`: Order-Invariant Identity Disambiguation & Explicit Deferral
- **Implementation:** Created [`identity_disambiguation.rs`](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-graph-rebuild/src/identity_disambiguation.rs) and wired it into Stage 4a (`builder.rs`, `types.rs`) and Stage 4b (`semantic.rs`), plus permutation-invariant seed resolution in `phoenix-machine/src/lib.rs` and `phoenix-ingest-overgraph/src/lib.rs`, aligned with Stage 2 `resolve_identity_dag`.
- **Policy:** Deduplicate and canonically sort candidates by `EntityId`; apply explicit declared-surface vs synthetic `AutoAlias` specificity tiering (preventing `AutoAlias` collisions on `"Dynamis"` / `"Dynamis Tower"` without hiding real homonyms); score clause-local context (resolve only when top score `>= 0.25` and margin `>= 0.15`, else mark `deferred_ambiguous` with `entity_id: None` and preserved sorted `candidate_entity_ids`).
- **Before vs After (5 frozen fixtures):** All 5/5 fixtures are **100% permutation-invariant across Stages 4a, 4b, and 4c** (`orderA == orderB` modulo `_orderA`/`_orderB` `doc_id` tags). `cf04_ambiguous_alex` stays `deferred_ambiguous` with `['e-alex-char', 'e-alex-concept']`; `cf04_conflicting_alex` resolves each occurrence to its own clause-local sense (`e-alex-char` then `e-alex-concept`); `cf04_decisive_character_alex`, `cf04_decisive_concept_alex`, and `cf04_shortrun_quicksave_homonym` resolve cleanly and identically under both lexicon orders.
- **Receipt:** [PHASE2-CF04-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE2-CF04-RECEIPT.json)

### Phase 3 — `CF-02A..D`: Directed Roles, Active/Passive Parity, Negation & Causal Direction
- **`CF-02A` (Directed endpoints & warning cue):** Added `is_symmetric_relation` in `facts.rs` (canonical sorting restricted to symmetric relations only); preserved directed `source -> target` through `upsert_typed_edge`, `edge_key`, `relationship_group_key`, and `ProjectedGraphEdge`; added `WARNING_CUES -> warns`.
- **`CF-02B` (Passive-active parity):** Added passive `was/were/... <participle> by <agent>` swap + truncated passive `"review"` guard in `facts.rs` and passive `"by"`-agent -> `subject`, surface subject -> `object` mapping in `phoenix-machine/src/structure_syntax.rs`.
- **`CF-02C` (Negation / speculation / quote guards + bare verb retag):** Clause-local negation/speculation/reported-quote guards on typed relations, `approval_event`, and `decision_state` in `facts.rs`; enforced `PosTag::Adverb` for `not`/`never` post-`rustling` and retagged bare verbs after `do/does/did/modal (+adverb)` to `PosTag::Verb` in `phoenix-machine/src/syntax.rs`; skipped rejected/negated/speculative facts in compiler.
- **`CF-02D` (Causal direction):** Single-sentence non-quoted intra-chunk causal event & edge builder (`Because <C>, <E>`, `<C>, so/therefore <E>`, `<E> because <C>`) plus directional cross-chunk causal edges in `facts.rs`, rejecting mere adjacency and hypotheticals.
- **Before vs After (8 frozen fixtures):** All 8/8 (`cf02_active_approve`, `cf02_active_warn`, `cf02_active_betray`, `cf02_passive_approve`, `cf02_passive_warn`, `cf02_causal_clause_swap`, `cf02_negation_flip`, `cf02_shortrun_role_swap`) pass semantically across Stage 4a/4b/4c.
- **Receipt:** [PHASE3-CF02-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE3-CF02-RECEIPT.json)

### Phase 4 — `CF-03`: Production Connectivity Audit & Matched-Budget Routing Benchmark
- **Three production paths audited:**
  1. [`phoenix-analysis-bridge/src/ner.rs:64-137`](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-analysis-bridge/src/ner.rs#L64-L137) (`LoadedNer`) — **connected** when a `DynamicNerModel` is loaded.
  2. [`phoenix-graph-rebuild/src/compiler/prepared.rs`](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-graph-rebuild/src/compiler/prepared.rs) (`compile_graph_snapshot`) — **connected** to Stage 2/3 `surface_hits`, `mention_graph`, `lens_frames`.
  3. [`phoenix-graph-rebuild/src/builder.rs`](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-graph-rebuild/src/builder.rs) (`build_graph_rebuild_snapshot`) — **disconnected** (scans `phoenix_alex::Lexicon` directly without Stage 2 `SurfaceNerOutput`).
- **Fixes applied (keeping `MAX_MODEL_WINDOWS = 20` and `need_priority(&need)` unchanged):**
  - [`phoenix-dynamic-ner/src/router.rs`](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-dynamic-ner/src/router.rs): purely observable template-signature repetition damping, known-seed + causal/temporal/event/relation synergy (`+6`), and Pass 1 uncovered-sentence-first selection so `3x` overlapping decoys cannot starve novel tail windows.
  - [`phoenix-dynamic-ner/src/engine.rs`](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-dynamic-ner/src/engine.rs): fixed `surface_noise()` period guard via `has_only_valid_honorific_or_initial_periods()` so title-prefixed person spans discovered by a model (`"Dr. Vance"`, `"Mr. Wave"`) are no longer silently dropped by `accept_model_span()`.
- **6-Policy × 7-Metric Matched-Budget Benchmark (`controlled_injected_model = true`) on `cf03_budget_saturation_21plus_probe` (64 sentences, 21 disjoint high-priority decoy regions + tail `"Dr. Vance approved Mira after the alarm."`):**

| Policy | `windows_routed` | `model_calls_executed` | `chars_scanned` | `new_entities_discovered` | `Stage 3 Lens` | `downstream_graph_facts_changed` (`proj_edges`) | Shadow Stage 5 (`NOT_EXERCISED_NATIVE_SHADOW_ONLY`) | `latency_ms` |
|---|---:|---:|---:|---:|:---:|---:|---|---:|
| `DeterministicOnly` (`budget=0`) | 0 | 0 | 0 | 0 | `false` | +0 (+0) | `ASK_OR_ABSTAIN_UNKNOWN_ACTOR` | 131.86 |
| `UnpatchedLegacySurfaceRouter_b20` (`budget=20`) | 20 | 20 | 3,462 | 0 | — | +0 (+0) | `ASK_OR_ABSTAIN_UNKNOWN_ACTOR` | 2.64 |
| **`PatchedObservableSurfaceRouter_b20` (`budget=20`)** | **20** | **20** | **3,347** | **1 (`Dr. Vance`)** | **`true`** | **+1 (+4)** | **`ACT`** | **125.31** |
| `ExpandedBudget_b64` (`budget=64`) | 22 | 22 | 3,703 | 1 (`Dr. Vance`) | `true` | +1 (+4) | `ACT` | 131.30 |
| `oracle_informed_diagnostic` (`diagnostic_only=true`) | 1 | 1 | 40 | 1 (`Dr. Vance`) | `true` | +3 (+0) | `ACT` | 22.27 |
| `bank_v5_shadow_oracle` (`NOT_EXERCISED_NATIVE_SHADOW_ONLY`) | 1 | 1 | 40 | 1 | — | +1 | `ACT` | 0.00 |

- Full 5-case benchmark (all 3 frozen `CF-03` fixtures + `cf03_budget_saturation_21plus_probe` + 45-sentence real `docs/midrun.md` passage): [PHASE4-CF03-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE4-CF03-RECEIPT.json).

### Phase 5 — `BASE-01` & `BASE-02`: Baseline Build & Sealed Golden Drift
- **`BASE-01` (Fixed & Verified):** Feature-gated `JinaSemanticLabelRouter`, `PathBuf`, and `jina_model_root()` behind `#[cfg(feature = "jina-router")]` in [`pipeline_parity.rs`](file:///C:/code%20land/clean-rust-remediation-r1/rust-native/phoenix/crates/phoenix-dynamic-ner/examples/pipeline_parity.rs). Full default `cargo test` now compiles all examples, binaries, and doc-tests across all 7 crates with 0 errors and 0 warnings; `--features jina-router` also passes `cargo check --locked` with 0 warnings.
- **`BASE-02` (Root-Caused, Sealed Golden Kept Immutable):**
  1. **Primary baseline drift (`LF` vs `CRLF`):** `memory-governance-shortrun-golden.json` was frozen at `43960b9d` under Windows `core.autocrlf = true` against CRLF `docs/shortrun.md` (`161,490` bytes, `2,092` CRLF). The primary repo holds LF `docs/shortrun.md` (`159,398` bytes, `0` CRLF — `2,092` fewer bytes), shifting `phoenix-chunker`'s byte-length sliding window (`chunk_size = 500`, `overlap = 100`) and producing `total_delta = -4` (`attenuate: -7, compress: -1, retain: +4` post-R1; `-6 / -1 / +3` pre-R1) and 3 missing sample IDs.
  2. **Worktree CRLF confirmation:** Under worktree CRLF `docs/shortrun.md` (`161,490` bytes), `shortrun_golden_fixture_matches_rust_governance` **passed 100% (`0` delta across all 410 candidates)** after Phase 1 and Phase 2.
  3. **Post-Phase 3 (`CF-02`) 1-chunk semantic shift:** After Phase 3's legitimate `CF-02` extraction fixes, CRLF `docs/shortrun.md` has `total_delta = 0` (`410` vs `410`), `golden_sample_ids_missing = []`, and a 1-chunk governance shift (`attenuate: 23 vs 24 [-1]`, `retain: 340 vs 339 [+1]`, `compress: 12 vs 12 [0]`, `quarantine: 35 vs 35 [0]`). Neither `docs/shortrun.md` nor `memory-governance-shortrun-golden.json` was modified.
- **Receipt:** [PHASE5-BASELINE-DRIFT-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE5-BASELINE-DRIFT-RECEIPT.json)

---

## 3. Compound Interaction Fixtures (Phase 6)

All 4 newly authored cross-family compound fixtures passed semantically ([COMPOUND-FIXTURES-R1.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/COMPOUND-FIXTURES-R1.json)):

1. **`compound_cf01_x_cf04` (`CF-01 × CF-04`):** Replaying stale `v1` sidecars carrying ambiguous `"Alex"` against `v2 = "Alex appeared in the log."` rejects all stale Stage 2/3/4c evidence (`s2_rej=5`, `s3_rej=11`, `s4c_admitted_facts=0`, `s4c_rej=1`) while fresh `v2` stays order-invariant and keeps `"Alex"` `deferred_ambiguous` with 2 sorted candidates.
2. **`compound_cf02_x_cf03` (`CF-02 × CF-03`):** Past 21 disjoint high-priority decoys, matched `budget=20` routes the tail (`20` windows), discovers `"Dr. Vance"`, suppresses the negated passive approval (`"Rowan was not approved by Mira..."` -> zero `approves_or_accepts`), and preserves directed `"Dr. Vance -> warns -> Quicksave"`.
3. **`compound_cf01_x_cf02` (`CF-01 × CF-02`):** Revision flipping `v1` `"Mira approved Rowan before the council."` to `v2` `"Rowan warned Mira. Mira did not approve Rowan."` blocks stale `v1` positive approval against `v2` (`0` admitted facts, `1` rejection) and compiles directed `e-rowan -> warns -> e-mira` with zero phantom approval.
4. **`compound_cf02_x_cf04` (`CF-02 × CF-04`):** `"Alex was approved by Rowan."` and `"Rowan was approved by Alex."` are 100% order-invariant under both lexicon orders, keep `"Alex"` `deferred_ambiguous`, and emit zero arbitrary `entries.first()` directed edges.

---

## 4. Full Worktree Test Results (No `--lib --tests` Workaround)

Command:
```powershell
cargo test --manifest-path "C:/code land/clean-rust-remediation-r1/rust-native/phoenix/Cargo.toml" --locked --no-fail-fast -p phoenix-types -p phoenix-alex -p phoenix-dynamic-ner -p phoenix-chunker -p phoenix-machine -p phoenix-proposition -p phoenix-graph-rebuild --target-dir D:/cargo-targets/phoenix-remediation-r1-native
```

| Crate | Passed | Failed | Ignored | Notes |
|---|---:|---:|---:|---|
| `phoenix-types` | 32 | 0 | 0 | Includes NIST SHA-256 & `source_binding` admission gate tests |
| `phoenix-alex` | 15 | 0 | 0 | Bound surface-hit tests |
| `phoenix-chunker` | 39 | 0 | 0 | Includes `stage3_admission_rejects_oob_stale_and_unbound_sidecars_without_clamping` |
| `phoenix-dynamic-ner` | 111 | 0 | 0 | Includes `pipeline_parity` example (0 warnings), `cf03_injected_model_positive_control_and_matched_budget_routing`, `cf04_stage2_identity_dag_defers_ambiguous_homonym_surfaces` |
| `phoenix-machine` | 11 | 0 | 0 | Includes `cf02_passive_and_negated_bare_verb_roles_align_with_active` |
| `phoenix-proposition` | 4 | 0 | 0 | All passing |
| `phoenix-graph-rebuild` | 85 | **1** | 0 | Sole failure: `memory_governance::tests::shortrun_golden_fixture_matches_rust_governance` (`BASE-02`, 1-chunk semantic shift on un-regenerated sealed golden) |
| **Total** | **297** | **1** | **0** | All doc-tests, bins, and examples compiled cleanly |

---

## 5. Honest Limits & Follow-Up Recommendations (`REMEDIATION_QUALIFIED_WITH_LIMITS`)

1. **`BASE-02` sealed golden (`shortrun_golden_fixture_matches_rust_governance`):** Remains failing because R1 intentionally preserved the sealed golden and `docs/shortrun.md` untouched. Follow-up governance PR should normalize CRLF->LF before byte-length chunking (or pin `.gitattributes eol=lf`) and explicitly review/ratify the 1-chunk `CF-02` semantic shift before cutting a v2 golden.
2. **Stage 2 -> Stage 4a builder disconnect:** `build_graph_rebuild_snapshot()` still scans `phoenix_alex::Lexicon` directly without ingesting Stage 2 `SurfaceNerOutput`. Newly discovered Stage 2 entities alter downstream Stage 4a/4c facts only when callers promote them into the working lexicon or `compile_graph_snapshot()`.
3. **Stage 5 bounded inquiry:** BANK-v5 remains `NOT_EXERCISED_NATIVE_SHADOW_ONLY`; native Stage 5 integration is out of R1 scope.
4. **Multi-occurrence `pair_window` in `facts.rs`:** `EntityInChunk` tracks `first_start`/`first_end` per chunk, so when the same entity recurs across multiple sentences within one chunk, cross-sentence pair windows anchor at its first occurrence.
5. **Controlled offline model in `CF-03`:** The matched-budget routing benchmark uses a deterministic offline injected `DynamicNerModel` (`controlled_injected_model = true`); no neural weights were trained, fine-tuned, or executed.

---

## 6. Artifact Index

- [REPAIR-LEDGER.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/REPAIR-LEDGER.json)
- [PHASE0-BASELINE-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE0-BASELINE-RECEIPT.json)
- [PHASE1-CF01-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE1-CF01-RECEIPT.json)
- [PHASE2-CF04-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE2-CF04-RECEIPT.json)
- [PHASE3-CF02-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE3-CF02-RECEIPT.json)
- [PHASE4-CF03-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE4-CF03-RECEIPT.json)
- [PHASE5-BASELINE-DRIFT-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE5-BASELINE-DRIFT-RECEIPT.json)
- [PHASE6-QUALIFICATION-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/PHASE6-QUALIFICATION-RECEIPT.json)
- [BEFORE-AFTER-TRACE-MATRIX.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/BEFORE-AFTER-TRACE-MATRIX.json)
- [COMPOUND-FIXTURES-R1.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/COMPOUND-FIXTURES-R1.json)
- [post_repair_raw_traces.json](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/post_repair_raw_traces.json)
- [harness/src/main.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-counterfactual-remediation-r1/harness/src/main.rs)
