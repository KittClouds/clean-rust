# DV-RV-01 · Consumer Interface Specification (`WM-01A` & Future Downstream Campaigns)

**Contract:** `dv-rv01.consumer-interface-specification/v1`  
**Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`  
**Implementation Module:** [src/consumers/mod.rs](file:///c:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs)  
**Authority Audit Script & Receipt:** [audit_wm01a_consumer_authority.py](file:///c:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/instruments/audit_wm01a_consumer_authority.py) · [WM01A-CONSUMER-AUTHORITY-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/receipts/WM01A-CONSUMER-AUTHORITY-RECEIPT.json)  
**Qualification:** `HOLD` (`authority_status: proposed`, exploratory, single-threaded CPU-only native Rust)

---

## 1. Execution & ABI Binding Contract

Downstream consumers bind to `DV-RV-01` strictly through the frozen generation capsule (`DV7-FROZEN-GENERATION.dv7cap` / `DV7CAP01` 3-namespace geometry: `Base = 15,343 + RF3 = 10,465 + RF1 = 9,315 = 35,123` keys) and the dual execution modes:

1. **`OperationalExact`**: Production-equivalent single-threaded CPU-only flat-table execution (`ComposedCapsule::execute_flat_deferred`), preserving exact `f64` accumulation order (`Base` followed by `RF3`/`RF1`), Platt calibration (`cal_scale`, `cal_shift`, `tau_exist`), `BC1` unary nested pruning (`tok_len >= 4`, inner `q > outer q + 0.08`), `U4` ontology support (`tau_u`), and ambiguity deferral (`use_deferral = true`, `tau_defer`).
2. **`DiagnosticAllHeads`**: All-candidate instrumentation emitting `DvRv01DiagnosticCandidate` (convertible directly from `diagnostics::DiagnosticCandidateRecord` via `DvRv01DiagnosticCandidate::from_diagnostic_pair` / `from_official_record`, or scored directly via `diagnose_document_with_capsule`). Exposes BOTH:
   - **`RecognitionPolicyArm::OfficialDeferralOn`** (`use_deferral = true`): `EntityTypeUnknown` when admitted, `U4 >= tau_u`, and `best_type_prob < tau_defer`.
   - **`RecognitionPolicyArm::DiagnosticOa10NoDeferral`** (`use_deferral = false`, `OA10` comparator): identical admission, `BC1`, `U4`, and weights, emitting `EntityTyped(best_type)` without ambiguity deferral.

Consumers MUST NOT modify parent capsule bytes, alter `f64` accumulation order, or inject external pretrained/neural state.

---

## 2. Rust Consumer Trait & Data Model (`src/consumers/mod.rs`)

### 2.1 Core Trait
```rust
pub trait DvRv01Consumer {
    fn consumer_id(&self) -> &'static str;
    fn enforce_authority(&self, doc: &Wm01aRecognizedDoc) -> Result<(), String>;
    fn bind_document(&self, raw: RawConsumerDocInput<'_>) -> Result<Wm01aRecognizedDoc, String>;
}
```
The primary `WM-01A` implementation is `Wm01aConsumer { quarantine_policy: ConsumerQuarantinePolicy }`.

### 2.2 Bound Document & Observation Types
- **`Wm01aRecognizedDoc`**: Immutable, SHA-256-verified document bundle containing `document_id`, `root_id`, `component_root_id`, `source_id`, `partition: PermittedConsumerPartition`, `sentence_spans`, `paragraph_spans`, `partially_annotated`, bound `candidates: Vec<Wm01aCandidateObs>`, `gold_observations`, filtered `relations: Vec<DiscourseRelationEdge>`, and `stripped_llm_edges`.
- **`Wm01aCandidateObs`**: Aligns every `DvRv01DiagnosticCandidate` (and any unproposed `GoldObservationRecord`) with:
  - Byte/token/sentence/paragraph coordinates and `AccessibilityResidual` (all 12 `Stage L1.2` categories)
  - Full `DvRv01DiagnosticCandidate` logits/probabilities and both `official_disposition` and `oa10_disposition`
  - Supervision authority flags (`is_gold_entity`, `is_gold_typed`, `is_gold_ooo`, `is_out_of_task`, `craft_role: Option<CraftSemanticRole>`)
  - Structural/cluster tags (`identity_cluster_id`, `nesting_depth`, `overlaps_gold_entity`, `expands_gold_entity`)
  - Preclassified evaluation outcomes (`official_outcome`, `oa10_outcome`: `CandidateEvalOutcome`).

---

## 3. Fail-Closed Data Firewalls (`LA-02` × `DV-BANKV2-00 V01.2`)

### 3.1 Partition Isolation (`W1–W2` Zero-Fresh Guarantee)
- **Permitted Partitions in `WM-01A W1–W2`:** ONLY `DA-REG` and `DA-SELECT` (`PermittedConsumerPartition::{DaReg, DaSelect}`).
- **Hard-Rejected Partitions:** `DA-FRESH`, `eval_fresh`, `ag_natural_fresh`, `DA-ACQ`, `DA-CAL`, and any unknown partition string return an immediate error in `PermittedConsumerPartition::parse`.
- **`DA-REG` Reconciled Population:** `327` raw `LA-02` rows minus `1` excluded (`atlas:document:gum:GUM_court_mental`) = **`326` eligible documents** (`226 GUM + 100 LitBank`, `94,157` occurrences, `167,649` relationships, `0` cross-bank conflicts).
- **`DA-SELECT` Reconciled Population:**
  - **`LA-02` Canonical (`ConsumerQuarantinePolicy::La02Canonical`):** **`164` documents** (`154 Re-DocRED + 10 CRAFT`, `18,910` occurrences, `25,652` relationships). `0` overlap with the `14` `LA02_FRESH_EXPOSED_IN_V2_NONFRESH` roots, `0` overlap with `W0`'s `6` exact-match component-tainted docs, `0` overlap with `la02:comp:*` fresh components. (`5` CRAFT docs — `15040800`, `16103912`, `16433929`, `16579849`, `17022820` — are in `PROMOTED_TO_V2_FRESH_19` because Bank V2 promoted them to `DA-FRESH`, so they are quarantined from Bank V2 `DA-FRESH` while remaining non-fresh `DA-SELECT` in `LA-02`.)
  - **Strict Cross-Bank Component Union (`ConsumerQuarantinePolicy::StrictCrossBankComponentQuarantine`, default):** Additionally quarantines the **`4` `DA-SELECT` CRAFT documents** (`15040800`, `16110338`, `16579849`, `17022820`) that share a Bank V2 6-gram component (`dv2:comp:0005` or `dv2:comp:0011`) with an `LA-02 DA-FRESH` CRAFT document, leaving **`160` strictly untainted documents** (`154 Re-DocRED + 6 CRAFT`).

### 3.2 Source, LLM-Leak, and Semantic Authority Masks
1. **`SciER` (`LA2-X`):** Strictly rejected (`0` docs in `DA-REG`/`DA-SELECT`).
2. **`Re2-DocRED` (`M1_LLM_ASSISTED`):** `0` docs in `LA-02`; any `M1_LLM_ASSISTED` or `LA2-X`-only relationship edges (specifically `1,285` semantic relation edges present in `DV-BANKV2-00` `normalized/relationships.parquet` for `safe_da_select` IDs) are stripped automatically during `bind_document` and forbidden by `enforce_authority`.
3. **`CRAFT` Ontology Authority (`0` `K=4` Positives):** `validate_gold_observations` fails closed if any `CRAFT` observation carries `type_supervision_available == true` or `mapped_type.is_some()`. All `CRAFT` observations (`14,712` in `DA-SELECT`; `110,923` across all `67` Bank V2 articles) are partitioned via `classify_craft_observation_role`:
   - `CL` (`756` in `DA-SELECT`), `SO` (`1,161` in `DA-SELECT`), `UBERON` (`0`) -> `CraftSemanticRole::GroundedNominalConcept` (concept recognition & containment/identity only).
   - `PR` (`1,980`), `CHEBI` (`1,356`), `NCBITaxon` (`1,414`), `MONDO` (`0`) -> `CraftSemanticRole::BiomedicalOooConcept` (biomedical OOO + identity only).
   - Ungrounded coreference spans (`8,045` in `DA-SELECT`: `7,311 common_nominal`, `379 pronominal_mention`, `355 discourse_referent`) -> `CraftSemanticRole::CoreferenceOnly`.
4. **`Re-DocRED` Partial Annotation:** Treated strictly as `partially_annotated = true`: unannotated predictions disjoint from gold entities are classified as `CandidateEvalOutcome::UnannotatedUnknownStatus` and never treated as confirmed negatives.

---

## 4. `WM-01A W1` & `W2` Analytical Obligations

### 4.1 `W1` Discourse Opportunity Atlas (`compute_w1_discourse_opportunity_atlas`)
Computed independently for both `OfficialDeferralOn` and `DiagnosticOa10NoDeferral`:
- **Occurrence Residual Census:** All 12 `AccessibilityResidual` categories + `CandidateEvalOutcome` census, stratified by `source_id` and `CraftSemanticRole`.
- **Surface, Case, Alias, Containment & Distance:** `SurfaceMatchKind` (`ExactSurface`, `CaseVariant`, `DistinctAlias`, `PronominalOrNominal`), `case_shape_breakdown`, `containment_edges_count`, `nested_gold_count`, `nested_bc1_pruned_count`, sentence distance (`0`, `1..=3`, `4..=10`, `>10`), and paragraph distance (`0`, `>=1`).
- **Witness Reachability (Zero Self-Evidence):** Strictly excludes `wi == ci`; separates `NoWitness`, `PotentialGoldWitnessOnly`, `OperationalWitnessResolvedSameSentence`, `OperationalWitnessResolvedEnlargedWindow`, `OperationalWitnessResolvedLongRange`, and `ContradictoryOperationalWitness`.
- **Controlled Twins & Contradictory Cues:** Tracks ambiguous surface twin groups carrying distinct gold labels with remote witness disambiguation, plus contradictory predicted-type cluster counts.

### 4.2 `W2` Oracle Information Sufficiency (`compute_w2_oracle_sufficiency`)
- **Explicit Privileged Oracle Hierarchy (`OracleTier`):**
  1. `L0_BASELINE_FROZEN`
  2. `L1_ENLARGED_LOCAL_WINDOW` (precommitted baseline comparator: `sentence_distance <= local_window_sents`)
  3. `L2_CAUSAL_OPERATIONAL_DISCOURSE` (strictly preceding `start_byte`, excluding `OMNISCIENT_WRITER_GOLD`)
  4. `L3_BIDIRECTIONAL_OPERATIONAL_DISCOURSE` (operational witness recognition required across full doc)
  5. `L4_PRIVILEGED_GOLD_ORACLE_UPPER_BOUND` (`is_privileged_gold_oracle = true`; non-operational ceiling)
- **Partial-Annotation Bounds:** Reports both `*_precision_conservative` and `*_precision_verified_only`.
- **Precommitted Grouped Component Bootstrap:** Resamples by independent `component_root_id` (`B = 2000`, `PRECOMMITTED_BOOTSTRAP_ITERS`) comparing `L2`, `L3`, and `L4` against `L1_ENLARGED_LOCAL_WINDOW`, evaluating `delta_joint_f1_pp_mean >= 2.0` (`PRECOMMITTED_ORACLE_DELTA_PP`).

---

## 5. Rules for Future Downstream Campaigns (`WM-01B`, `WM-01E`, Memory Ascent)

1. **Reserved Splits:** `DA-ACQ` (`491` LA-02 / `854` safe Bank V2) and `DA-CAL` (`164` LA-02 / `307` safe Bank V2) remain sealed from `WM-01A` and unlock only under explicit `WM-01B+` owner authorization.
2. **`DA-FRESH` Unsealing:** `DA-FRESH` (`150` LA-02; and in Bank V2, `UNER_English-EWT` `256` + `FantasyCoref` `20` after excluding `PROMOTED_TO_V2_FRESH_19` and `SciER`) remains strictly untouched until frozen `WM-01E` final evaluation under a separate `DvRv01Consumer` implementation explicitly authorized for fresh evaluation.
3. **Immutable Cross-Bank Overlay:** Every future consumer MUST apply `CROSS-BANK-CONSUMER-OVERLAY.json` and `WM01A-CONSUMER-AUTHORITY-RECEIPT.json` (`19` promoted-to-V2-FRESH quarantined from V2 `DA-FRESH`, `14` reverse `LA02-FRESH` quarantined from V2 non-fresh) without mutating `LA-02` or `DV-BANKV2-00`.
