# GENESIS-GEN · `GEN-04` V02.1 Field-Level Information Boundary Map & Track II Adjudication Readiness

**Document ID:** `GEN_04_INFORMATION_BOUNDARY_AND_TRACK2_AUDIT_V01`  
**Authority:** `DESIGN_ONLY` (`prospective_consumed: false`, `explicit_owner_go: false`, `production_promotion_authorized: false`)  
**Audited Code Sources:** `experiments/genesis-gen-02/crates/gen_02_phase1/src/{engine.rs, pack_eval.rs}`, `experiments/genesis-gen-03/crates/gen_03_flight/src/direct_runtime.rs`, `experiments/genesis-gen-04/crates/gen_04_qual/src/{frozen_arms.rs, custody_gates.rs, main.rs}`

---

## 1. Field-Level Information-Boundary Map Across Both Observability Brackets

| Struct & Field | `NAKED_LEXICAL_POS` (`ORD`, `POOLED`, `GEN`) | `OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META` (`+META`) | Actual Code Access & Boundary Role |
|---|---|---|---|
| `PassageRecord.id` (`u64`) | **Retriever-visible** | **Retriever-visible** | Mapped to internal doc ordinal (`docs.sort_unstable_by_key(\|p\| p.id)`); deterministic tie-breaker (`direct_runtime.rs:206, 894`). |
| `PassageRecord.title` (`String`) | **Retriever-visible** (`multi_field`) | **Retriever-visible** (`multi_field`) | Literal tokenization (`tokenize_qps_exact`), `M04.1` compound aliases, `M05.2` helpers, `M06.2` title stale cue check (`text_stale_marker`), `doc_tok_counts` (`278-394`). |
| `PassageRecord.text` (`String`) | **Retriever-visible** | **Retriever-visible** | Literal tokens/positions/segments, `M04.1`, `M05.2`, `M06.2` segment-0 stale cue (`text_stale_marker`), `doc_text_bytes` in `pack_direct_into` (`278-394, 1060`). |
| `PassageRecord.attachment_bytes` (`usize`) | **Pack-phase & Oracle-only** | **Pack-phase & Oracle-only** | **NEVER read during `DenseIndex::search_into` (`554-959`)**; read solely in Phase-2 attachment packing (`1131`) and oracle `minimum_feasible_alt` (`pack_eval.rs:231`). |
| `PassageRecord.validity_from_ms`, `validity_to_ms`, `revision_group` | **Inaccessible (Grader/Oracle-only)** | **Permitted Temporal Metadata** | Stored in `temporal_docs`; `search_into` skips blocks `693-706` and `874-884` whenever `m06_meta_mode == TemporalMode::Disabled` (`NAKED`). Used strictly for validity filtering/supersession in `+META` unless `m061_sd` standdown matches (`541-543`). |
| `PassageRecord.is_stale_revision` (`bool`) | **Grader-only** | **Grader-only** | Stored in `doc_is_stale`; **NEVER** enters `search_into` or `pack_direct_into` selection loops (`1024-1136`). Read solely at `1155` to grade `DirectPackSummary.n_stale_packed` (`doc_meta_tuple` telemetry). |
| `AtlasQuery.text` (`String`) | **Retriever-visible** | **Retriever-visible** | Only query payload tokenized (`563`) and scanned for `as_of_<ts>` / `m061_sd` / `m062_sd` intent (`531-550`). |
| `AtlasQuery.witness_alternatives` (`Vec<Vec<SpanWitness>>`, incl. `requires_attachment`) | **Grader / Oracle-only** | **Grader / Oracle-only** | Used only AFTER packing completes at `pack_direct_into:1138-1145` to grade `complete`, plus `minimum_feasible_alt` (`pack_eval.rs:203`) and IR computation. Zero influence on contender scores, menus, or packed IDs. |
| `AtlasQuery.semantic_foils` (`Vec<SemanticFoil>`) | **Grader-only** | **Grader-only** | Used only AFTER packing completes at `1146-1156` to grade `n_foils_packed` / `n_stale_packed`. |
| `AtlasQuery` metadata (`query_id`, `axis`, `cell_id`, `novelty_tier`, `family_id`, `seed`, `intended_property`, `pair_group_id`, `pair_contrast_type`, `sub_type`, `outcome_insufficient`, `incomplete_gold`, `is_matched_collision_case`, `is_zero_overlap_control`, `expected_status`, `sentinel_role`) | **Grader / Provenance-only** | **Grader / Provenance-only** | Never passed into `run_mode_e2e_one` or `DenseIndex`. (`sub_type` and `cell_id` are read only inside post-search `D4` telemetry accounting in `main.rs:246, 258`.) |
| `AtlasPacket` budgets & config (`primary_depth`, `multi_field`, `item_budget`, `byte_budget`, `token_budget`) | **Execution Contract** | **Execution Contract** | Matched identically across all contenders per regime (`primary_depth = 24`). |

---

## 2. Synthetic Non-Prospective Perturbation Probe Verification (`PASS`)

Verified via standalone offline binary (`scratch/boundary_probe`, importing unmodified `engine.rs`, `pack_eval.rs`, `policy.rs`, `direct_runtime.rs`, and `frozen_arms.rs`):
- Output: **`INFO_BOUNDARY_SYNTHETIC_PERTURBATION_ALL_6_ARMS_PASS`** (`0` failures across all 6 contenders).
- Mutating `PassageRecord.is_stale_revision`, `witness_alternatives`, and `semantic_foils` produced **bit-for-bit identical** `out_ids`, `pool_scored`, and `out_packed` across all 6 arms.
- Mutating `PassageRecord.attachment_bytes` (`512 -> 999,999`) produced **bit-for-bit identical** `out_ids` and `pool_scored` across all 6 arms.
- Mutating `validity_from_ms` / `validity_to_ms` produced **bit-for-bit identical** outputs across all 3 `NAKED_LEXICAL_POS` contenders while triggering expected validity filtering on all 3 `+META` contenders.

---

## 3. Procedural Generator Novelty Definitions (`N1`–`N3`)

Confirmed in `GEN_04_PROSPECTIVE_QUALIFICATION_DESIGN_V02.md` §2, `.json:131`, and enforced by `custody_gates::validate_track1_world_manifest`:
- **`N1` (`N1_InstanceNovelty`):** Unseen seeds and parameterized entity/identifier instances sampled from familiar structural templates.
- **`N2` (`N2_CompositionalNovelty`):** Unseen multi-constraint combinations across known `G1`–`G6` primitives (e.g., joint multi-passage witness sets paired with temporal/lexical constraints).
- **`N3` (`N3_MechanismBoundaryNovelty`):** Boundary-stressing shifts probing known contender ceilings (e.g., long-window/modal passives `w > 6`, non-agentive `'by'` decoys, unmarked temporal staleness, tight budgets, and compound boundary ambiguities).
- **Enforced Structural Containment:** `120` unique `world_id`s and `120` unique `generator_template_id`s (`20` per `G1`–`G6` axis, `>= 24` per `N1`–`N3` stratum) with `independent_of_gen00_to_gen03 == true` and `no_passive_enrichment_applied == true`.

---

## 4. Track II Natural-Prose Adjudication Readiness (`EXP-4B`)

- **Preserved Structure:** Fresh, independently constructed `60`-slot packet (`6` families $\times$ `10` queries, strictly disjoint from `GEN-00` `tier2_gf_adjudication_pack_v02.json` and statistically separated from Track I `EXP-4A`).
- **Frozen Rubric Components (`GEN_00_TIER2_GF_ADJUDICATION_GUIDE.md` & `GEN_04_V02_1_PROTOCOL_LOCK.json` `D3`):**
  1. Minimal sufficient witness sets and alternative valid sets ($\mathcal{A}(q)$, `adjudicator_final_spans`);
  2. Required attachments & payloads (`requires_attachment`);
  3. Temporal validity (active vs superseded evidence spans);
  4. Outcome insufficiency (`outcome_insufficient` and `ambiguous_flag`);
  5. Evidence span boundaries (character/byte spans, relevance grade `0/1/2`).
- **Pre-Registered Agreement Thresholds:** Blinded two-annotator adjudication (`Cohen's kappa >= 0.70`, mean `span_iou >= 0.75`), with third-reviewer tie adjudication. Supplementary facet agreement checks may not override failed registered thresholds.
- **Verified Pooling-Depth Contract & Explicit Menu Limitation:**
  - `primary_depth = 24` (`top_k = 24`) selects the returned menu from candidate pool limit `min(256, max(64, 16*top_k)) = 256` (`96` when `group_count == 1`). Judgment pools combine the anonymized top-`24` returned menus across all frozen lexical contenders + an independent **dense retriever** (pool discovery only) + **source discovery**, strictly before any contender outcome disclosure.
  - **Documented Limitation:** While pooling at full menu depth `24` (rather than depth `10`) avoids unjudged gaps inside the `24`-item packing menu where `M01.2`/`M01.3` operates, diverging lexical/dense arms still yield `> 24` union candidates capped by annotation budget and leave deep non-pooled pool rankers unjudged (`25..256`); all remaining unjudged items must be bounded cleanly via `bpref` plus explicit pessimistic (`unjudged = 0`) and optimistic (`unjudged = 2`) sensitivity bounds.
