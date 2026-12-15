# Consumer Interface Specification (`DV-WM-01B · Phase B Research Instrument`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Crate:** `discovery_virus_wm_01b` (`Edition 2021`, zero external dependencies, single-threaded CPU execution)
- **Qualification:** `HOLD` (Exploratory Research & Instrument Consumption Only; zero production activation)

## 1. Immutable Sensing Intake

1. Load `PortableRendezvousGenV2` from `DVRVGEN2_FROZEN_BIN_PATH` (`877,755` B, `SHA-256: 91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`).
2. Reconstruct `ComposedCapsule` + `HeadSpecificUniverse` and build `KernelTables::build(&univ, LookupBackend::DenseHybrid)` (`RV_E3`, default fast operational lookup) or `LookupBackend::PerNsOpenAddr` (`RV_E2`).
3. Verify generation pinning before instantiating any session: `PINNED_DVRVGEN2_GENERATION_ID` (`"DVRVGEN2"`) and `PINNED_DVRVGEN2_SHA256` (`DocumentMemorySession` fails closed with `LifecycleViolation::GenerationMismatch` on mismatch).

## 2. Target-Blind Document Execution Pipeline (`src/lifecycle/mod.rs`)

1. **Frozen Pass-1 Build:** Call `build_operational_document_from_frozen(text, &doc_id, &engine, &tables, &mut frontend, &mut base_cache, defer_policy)` to produce an `OperationalDocument` containing strictly `text`, sentence/paragraph offsets, `P6` `OperationalCandidate` spans, and Pass-1 `DVRVGEN2` logits/decisions (`q`, `best_type`, `best_tp`, `margin`, `u`, `orig_disp`). Zero gold spans, types, clusters, or source labels enter `OperationalDocument`.
2. **Operational Witness Acquisition:** Call `acquire_witness_relationships_fast(&op_doc, &acq_cfg)` (`src/acquisition/mod.rs`, `AQ0..AQ7` rules; `acquire_operational_relationships` for full diagnostic edge census).
3. **Document Memory Execution:** Call `execute_document_lifecycle_fast(&op_doc, &rels, &reg_cfg, &elig_cfg, regime_policy, generation_id, generation_sha256)` (`execute_document_lifecycle` retains cloned relationship provenance for audit) implementing the strict 7-step lifecycle (`INITIALIZE_EMPTY` -> `POPULATE_PASS1_FROZEN` -> `READ_ELIGIBLE_ONLY(&self)` -> `COMPUTE_SELECTIVE_DELTA` -> `RECOMPUTE_BC1_AND_FINALIZE` -> `EMIT_FINAL_DECISIONS_AND_ACCOUNTING` -> `RESET_OR_RELEASE`).
4. **Hard Runtime Invariants Guaranteed by Contract:**
   - **Zero Read Mutation (`&self`):** `ExactWitnessRegister::read_eligible_witnesses` never alters state or `RegisterMemoryAccounting`.
   - **Anti-Self-Reinforcement:** Pass-2 corrected `PostCorrectionCandidate` decisions NEVER write back into `ExactWitnessRegister`.
   - **Zero-Evidence Identity:** When `witness_count_used == 0`, `CandidateCorrectionDelta::g_entity == 0.0` and `final_disp == orig_disp` bitwise (`WB-NC20`, verified across 486 docs).
   - **Zero Cross-Doc Leakage:** `RESET_OR_RELEASE` resets buckets (`active_keys == 0 && active_witnesses == 0`).

## 3. Recommended Frozen Incumbent Configuration (`DR7_SP7_RG3`)

- **Comparator / Execution Mode:** `RegisterComparator::Dr7BoundedMultiWitness`, `ExecutionMode::OfflineSymmetric` (2-pass document) or `ExecutionMode::CausalPrefixOnly` (single-pass causal prefix `w.end_byte <= t.start_byte`).
- **Bounds & Eviction:** `ReadCardinality::Bounded(4)`, `RetainedCapacity::Bounded(4)`, `EvictionPolicy::CompetingPreserving`, `max_keys_per_doc = 4096` (bounded key capacity guard).
- **Eligibility & Selective Policy:** `SelectivePolicy::Sp7SelectivePreservation` (`alpha_type = 2.5`, `alpha_exist = 0.0` typing-only safe incumbent, `rescue_q_min = 0.12`, `preserve_tp_floor = 0.68`, `preserve_margin_floor = 0.35`, weighted conflict guard).
- **Regime Conditioning:** `RegimePolicy::Rg3ContinuousModulated` (`observe_document_regime` + `evaluate_regime_hook` using strictly observable document telemetry; bit-invariant under `doc_id` relabeling).

## 4. Associative & Hybrid Extension Interface (`src/associative_register/`)

- `AssociativeRegister` (`AM0_OUTER_PRODUCT`, `AM1_GLOBAL_DECAY`, `AM2_NORMALIZED_DELTA`, `AM3_RELIABILITY_GATED_MAX`, `AM4_SELECTIVE_ERASE_WRITE`), `Am5ScopedBank` (`ScopeId`), `AssociativeMemoryLedger` (`F64`/`F32`/`QUANTIZED_I16`/`QUANTIZED_I8` byte accounting), and `Am6ExactPlusAssociativeCombiner` (`Am6CombinationPolicy`, `ExactRegisterSignal`).
- Atomic rejection of non-finite inputs (`NaN`/`+/-Inf`), overflow Frobenius norms, or over-budget ledgers without mutating memory state (`WB-NC35..36, NC45`).

## 5. Consumer Quarantine & Output Boundaries

- Consumers reading natural Linguistic-Atlas views MUST route through `StrictCrossBankComponentQuarantine` (`src/consumers/mod.rs`), stripping `Re2 M1_LLM_ASSISTED` edges (`1,285`), quarantining `DV2_COMP_FRESH_TAINTED_DA_SELECT_4`, and blocking `*fresh*`/`DA-ACQ`/`DA-CAL`/`Atlas-Q`/`SciER`.
- `DocumentLifecycleOutput` returns `post: Vec<PostCorrectionCandidate>`, `accounting: RegisterMemoryAccounting`, `regime_telemetry: ObservableRegimeTelemetry`, `regime_mod: RegimeModulation`, `lifecycle_receipt: LifecycleSessionReceipt`, and `doc_sha256` without any evaluator labels attached.
