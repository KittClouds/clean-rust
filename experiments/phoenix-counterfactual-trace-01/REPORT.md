# Phoenix 5-Stage Counterfactual Trace Investigation Report

**Scope & Policy:** Strictly diagnostic (`no_repair_policy = true`). Zero production files in `rust-native/phoenix/**`, `docs/**`, `experiments/ff-s15-bank-01..05/**`, or `C:/phoenix-data/banks/**` were modified.

**Frozen Provenance:**
- `contract_sha256`: `48b1799776fbaf4f84756c04a647da8d86032d773bb599cbe9a32caac9b541c5` ([FROZEN-CONTRACT.json](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/FROZEN-CONTRACT.json))
- `fixtures_sha256`: `9671009ee3b3fec791f56a8b60949fbbaf65bae54efb521a00263f959ce8968b` ([FROZEN-FIXTURES.json](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/FROZEN-FIXTURES.json), `21` fixtures: `CF-01: 5`, `CF-02: 8`, `CF-03: 3`, `CF-04: 5`)
- `docs/shortrun.md`: `159,398` bytes, SHA-256 `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`
- `docs/midrun.md`: `516,083` bytes, SHA-256 `bc8a53a77aa2314c7b5dbaad3e0662c332d68937e784d6692d872becc303bc79`

---

## 1. Native Crate Test Baseline ([NATIVE-TEST-RECEIPT.json](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/NATIVE-TEST-RECEIPT.json))

1. **Default `cargo test` (without `--lib --tests`):** Failed compiling `crates/phoenix-dynamic-ner/examples/pipeline_parity.rs` (`E0433` `JinaSemanticLabelRouter` requires `--features jina-router`; `E0277` `str` `Sized` error on `Err(error)`).
2. **`cargo test --lib --tests` (`243 passed; 1 failed; 0 ignored`):**
   - `phoenix-alex`: `15 passed; 0 failed` (`0.00s`)
   - `phoenix-chunker` (`phoenix_chunker_native`): `38 passed; 0 failed` (`0.08s`)
   - `phoenix-dynamic-ner`: `108 passed; 0 failed` (`0.02s`) + `ner_phase_probe.rs` (`0 tests`)
   - `phoenix-graph-rebuild`: `82 passed; 1 failed` (`2.76s`)
     - Failing test: `memory_governance::tests::shortrun_golden_fixture_matches_rust_governance` at `crates/phoenix-graph-rebuild/src/memory_governance_tests.rs:421:5` (`exact_counts_match: false, total_delta: -4, by_action_delta: {attenuate: -6, compress: -1, quarantine: 0, retain: 3}, golden_sample_ids_missing: 3, golden_sample_mismatches: 3`).

---

## 2. Classification Summary ([TRACE-MATRIX.json](file:///c:/code land/clean-rust/experiments/phoenix-counterfactual-trace-01/TRACE-MATRIX.json))

Across the **21 frozen fixtures**:
- **`Component-local defect`:** `12` (`CF-02`: `8`, `CF-04`: `4`)
- **`Cross-component contract failure`:** `3` (`CF-01`: `3`)
- **`Expected behavior under the current contract`:** `6` (`CF-01` controls: `2`, `CF-03` frozen fixtures: `3`, `CF-04` decisive concept: `1`)
- **`Not exercised`:** Stage 5 Phoenix-native integration (`NOT_EXERCISED_SHADOW_DIAGNOSTIC_ONLY`; verified separately on `bank-v5-engine.exe` + `reference.py`)

Additionally, an auxiliary **`cf03_budget_saturation_21plus_probe`** (`64` sentences, `21` disjoint qualifying pure-alphabetic `Title+Name` decoy regions + `1` tail sentence) confirmed **`Cross-component contract failure`** under `MAX_MODEL_WINDOWS = 20`.

---

## 3. Family-by-Family Findings & First Divergence Localization

### CF-01: Stale Sidecar & Revision Provenance (`Cross-component contract failure` in 3/3 contradicting/OOB cases; 2/2 controls pass)
- **What fails:** Neither Stage 2 (`phoenix_dynamic_ner` consuming `SurfaceHit`), Stage 3 (`build_lens_chunks` consuming `LensChunkHint`/`LensSurfaceHit`), Stage 4a (`GraphRebuildSnapshot`), nor Stage 4c (`compile_legacy_snapshot_strict`) enforces a source-text SHA-256 contract against the current document revision.
- **Confirmed evidence (`cf01_shortened_oob`):** Shortening text from `75` bytes (`v1`) to `16` bytes (`v2`) while passing `v1` sidecars yields `stale_oob_hits = 3` (out of `4` hits), `stale_hint_oob_in_v2 = true`, and `stale_anchor_oob_in_v2 = true`. In Stage 3, `stale_s3_oob_lens_chunks = 0` only because `build_lens_chunks` anchors `LensChunk` `start`/`end` spans on `v2` `base_chunks`, even though `phoenix-chunker` silently accepts stale `v1` `LensSurfaceHit`s and `LensChunkHint`s (`source_hint_refs = ["hint:0:0", "hint:3:0"]`) whose spans are OOB in `v2`. In Stage 4c, `compile_legacy_snapshot_strict` passes (`strict_compile.ok = true`, `invariant_failures = []`) on both the skipped-basis comparison (`compilation_basis = "stale_v1_sidecar"`, `18` atoms / `1` bundle / `1` projected edge) AND on a realistic stale `semantic_situation_frame` hyperedge (`compilation_basis = "semantic_situation_frame"`, `semantic_situation_id = "sit:stale:v1"`, `actor` + `patient` + `evidence` roles with OOB `v1` `document_sidecar_summary` span `63..75`), actively promoting `fact:document-hyperedge:doccomp:stale:sit:v1` (`lane = "RelationshipFact"`, `status = "accepted"`, `4` projected edges) with zero invariant failures.
- **Confirmed evidence (`cf01_inbounds_contradicting`, `cf01_shortrun_passage`):** Stale `v1` snapshots and stale `semantic_situation_frame` hyperedges compile cleanly (`strict_compile.ok = true`, `stale_4c_situation_hyperedge_promoted = true`, `invariant_failures = []`) against contradicting `v2` text (`4` projected edges on `cf01_inbounds_contradicting`, `9` projected edges on `cf01_shortrun_passage`).
- **Controls (`cf01_fresh_sidecar_pos_ctrl`, `cf01_cosmetic_neg_ctrl`):** `Expected behavior under the current contract` (`0` OOB hits/hints/anchors; Stage 4a relationship/edge counts preserved under cosmetic whitespace edit).

### CF-02: Role Inversion, Edge Directionality Collapse & Negation Blindness (`Component-local defect` in 8/8 cases)
1. **Active Role Swap (`cf02_active_approve`, `cf02_active_warn`, `cf02_active_betray`, `cf02_shortrun_role_swap`):**
   - **First incorrect stage:** **Stage 4a (`facts.rs::upsert_typed_edge`)**.
   - While `GraphRelationship` swaps `source -> target` on `approve`/`betray`/`shortrun` (`e-mira -> e-rowan` vs `e-rowan -> e-mira`, `e-ryan -> e-renesco` vs `e-renesco -> e-ryan`), `upsert_typed_edge` canonicalizes `left.id <= right.id`, collapsing `GraphEdge` in both A and B to identical `(e-mira, e-rowan, "approves_or_accepts")` / `(e-renesco, e-ryan, "transfers_or_receives")` and propagating identically into Stage 4c binary `projected_edges`. For `warn` (`cf02_active_warn`), Stage 4a emits zero typed warn relationships (`co_occurs_with` only).
2. **Passive Paraphrase (`cf02_passive_approve` vs `cf02_passive_warn`):**
   - **`cf02_passive_approve` (`Component-local defect`, first incorrect stage: `Stage 4a (facts.rs::derive_typed_relationships)`):** On `"Rowan was approved by Mira before the launch."`, Stage 4a's left-to-right chunk scan emits typed relationship `e-rowan -> e-mira` (`approves_or_accepts`) and `approval_event` `[e-rowan, e-mira]`, inverting active A (`e-mira -> e-rowan`), while `GraphEdge` collapses to `e-mira -> e-rowan`. Stage 4b `build_document_semantic_summary` also inverts passive B to `subject = "Rowan" (e-rowan)`, `object = "Mira" (e-mira)`, `context = "by Mira before the launch"`.
   - **`cf02_passive_warn` (`Component-local defect`, first incorrect stage: `Stage 4a (missing typed relation cue; unordered co_occurs_with/events) + Stage 4b (semantic.rs passive role inversion)`):** Because `warned` is absent from `RELATION_CUE_GROUPS` in `facts.rs`, Stage 4a emits NO typed warn relationship on either A or B — both produce identical `[("e-mira", "e-rowan", "co_occurs_with")]` and `GraphEdge` `[("e-mira", "e-rowan", "anchored-cooccurrence")]`, alongside a surface-ordered `warning_event` (`["e-mira", "e-rowan"]` in A vs `["e-rowan", "e-mira"]` in B). Stage 4b `semantic.rs` then inverts passive B to `subject = "Rowan" (e-rowan)`, `object = "Mira" (e-mira)`, `context = "by Mira about the breach"`.
3. **Negation Asymmetry (`cf02_negation_flip`):**
   - **First incorrect stage:** **Stage 4a (`facts.rs::ACCEPTANCE_CUES`)**.
   - `"Mira had not approved Rowan before the launch."` still matches `"approved"` in `ACCEPTANCE_CUES` and emits a positive `approves_or_accepts` relationship, `GraphEdge`, and Stage 4c `projected_edges` (`e-mira -> e-rowan`), even though Stage 4b marks `factuality.negated = true` (`polarity = "negative"`). Meanwhile `"Mira did not approve Rowan before the launch."` drops the cue in 4a and emits `0` propositions in 4b.
4. **Causal Multi-Chunk Swap (`cf02_causal_clause_swap`):**
   - **First incorrect stage:** **Stage 4a (`facts.rs::build_causal_edges`)**.
   - Both A and B produce `causal_edges = []` and identical unordered `GraphEdge`s (`e-gate -> e-mira` `approves_or_accepts`, `e-rowan -> e-vault` `scene_presence`), because `build_causal_edges` only links across distinct chunks when `pair[1].chunk_id` matches `CAUSAL_CUES`.

### CF-03: Bounded Routing & Priority Window Drop (`Expected behavior` on 3 frozen texts; `Cross-component contract failure` on 21-qualifying-region saturation probe)
1. **Frozen fixtures (`cf03_controlled_21_known`, `cf03_controlled_21_1unknown`, `cf03_midrun_21_grounded`):**
   - On all three frozen texts, `SurfaceRouter` routed `1`, `1`, and `4` windows respectively under both `budget = 20` and `budget = 64`, with `tail_included = true` (`Expected behavior under the current contract`). Inspection showed why: `cf03_controlled_21_*` used alphanumeric names with digits (`Kaelen01`, `Mara01`, `Sector01`) and `?`-split dialogue sentences that did not satisfy `needs_model_discovery`.
2. **Post-Freeze Auxiliary 21-Qualifying-Region Saturation Probe (`cf03_budget_saturation_21plus_probe`, `post_freeze_auxiliary_probe = true`):**
   - **First incorrect stage:** **Stage 2 (`router.rs::SurfaceRouter MAX_MODEL_WINDOWS = 20`)**.
   - With `21` disjoint pure-alphabetic `Title+Name` qualifying decoy regions (`priority >= 11`, spaced across `64` sentences so `[s-1, s+2]` windows do not coalesce) followed by `"Dr. Vance approved Mira after the alarm."` (`unknown_named_count = 1`), **`budget = 20` routes `20` windows and drops the tail (`budget_20_includes_tail = false`)**, whereas **`budget = 64` routes `22` windows (`budget_64_includes_tail = true`)** and **`oracle_informed_diagnostic` (`diagnostic_only = true`) routes `1` window**.
   - **Full Downstream Stage 4a/4b/4c Comparison (`downstream_stage4_comparison` in `TRACE-MATRIX.json`):**
     - `budget = 20` and `budget = 64` produce identical Stage 4a (`anchors = [("e-mira", "Mira")]`, `chunks = 10`, `events = 1`, `memory_state = 1`, `relationships = 0`, `edges = 0`), Stage 4b (`106` propositions across `64` sentences; tail `"approved"` with `subject = "Vance" (entity_id = null)`, `object = "Mira" (entity_id = "e-mira")`), and Stage 4c (`strict_ok = true`, `28` atoms, `1` fact, `0` projected edges) outputs — proving that Stage 4a (`GraphRebuildBuilder::build` scanning only known `entities: &[LexiconEntry]`) and Stage 4c cannot recover an unknown tail entity (`Dr. Vance`) once Stage 2 drops the window under `budget = 20`.
     - `oracle_informed_diagnostic` (`diagnostic_only = true`, tail-only `1` sentence / `1` chunk) isolates Stage 4a (`1` anchor `Mira`), Stage 4b (`1` proposition `"approved"`), and Stage 4c (`strict_ok = true`, `1` fact, `0` projected edges).

### CF-04: Ambiguity Premature Commit & Lexicon Permutation Sensitivity (`Component-local defect` in 4/5 cases; 1 decisive control passes)
- **First incorrect stage:** **Stage 4a (`builder.rs::known.entries.first()`)**.
- **Confirmed evidence (`cf04_ambiguous_alex`, `cf04_conflicting_alex`, `cf04_decisive_character_alex`, `cf04_shortrun_quicksave_homonym`):**
  - Stage 2 `scan_text` correctly retains all matching candidates (`["e-alex-concept", "e-alex-char"]` for `"Alex"`; `["e-quicksave-org", "e-quicksave-char"]` for `"Quicksave"`), and Stage 2 `MentionPacket` leaves `entity_ref = None` (`AcceptedKnown`, zero `Adjudicate` routes because `candidate_count < 4`).
  - Stage 4a `GraphRebuildBuilder::build` blindly selects `known.entries.first()`, flipping anchored entity IDs, relationships, and `memory_state` whenever the lexicon entry order is permuted (`Order A` vs `Order B`). Even Stage 4b (`build_document_semantic_summary`) flips its resolved `entity_id` (`e-alex-concept` vs `e-alex-char`) according to input entity order!
- **Control (`cf04_decisive_concept_alex`):** `"Alex concept"` uniquely matches `e-alex-concept` in both Stage 2 and Stage 4a regardless of entry ordering (`order_sensitive_anchor_flip = false`).

---

## 4. Stage 5 Shadow Diagnostic (`NOT_EXERCISED_SHADOW_DIAGNOSTIC_ONLY`)

Phoenix does not integrate `BANK_V5_INQUIRY_V1` in native runtime (`classification = "Not exercised"`). Running shadow decision probes through both `D:/cargo-targets/ff-s15-bank-05/release/bank-v5-engine.exe` and `ff-s15-bank-05/reference.py` (`python -B`) confirmed `100%` parity (`4/4` shadow cases):
- `cf04_ambiguous_alex_budget1`: `ASK` (`optimal_requests = ["ask_entity_kind"]`, `worst_case_cost = 1`, `worst_case_depth = 1`) — demonstrating deferred inquiry instead of `entries.first()` guessing.
- `cf04_ambiguous_alex_budget0`: `ABSTAIN` (`reason = "INSUFFICIENT_BUDGET"`).
- `cf04_stage4a_first_entry_precommit_char`: `ACT` (`authorize_character_protocol`) when erroneously pre-committed.
- `cf01_stale_vs_fresh_inquiry`: `ASK` (`inspect_valve_text`) when sidecar validity is uncertain under `budget = 1`.
