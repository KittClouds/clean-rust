# Consumer Interface Specification (`DV-WM-01C` · `discovery-virus-wm-01c`)

- **Crate:** `discovery-virus-wm-01c` (`version = "0.1.0"`, zero external crate dependencies, native single-threaded CPU Rust).
- **Contract Status:** `Qualification: HOLD` (`OWNER_GO__DEMAND_DRIVEN_ATTENTION__SELECTIVE_ACQUISITION_AND_EXPERIENCE_INTEGRITY`).

## 1. Fail-Closed Generation Binding
Every operational entrypoint requires the pinned generation identity and SHA-256 digest:
- `PINNED_DVRVGEN2_GENERATION_ID = "DVRVGEN2"`
- `PINNED_DVRVGEN2_SHA256 = "91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb"`
Mismatched IDs or SHA-256 digests immediately fail closed (`Err(DemandError::GenerationMismatch)` or `Err(LifecycleViolation::GenerationMismatch)`).

## 2. Primary Execution Entrypoints
### A. Zero-Copy Demand-Driven Attention (`demand_driven::mod`)
1. `run_demand_on_text(doc_id, text, sys, cap, &mut engine, use_deferral, &cfg, &mut arena, &mut ledger) -> Result<(Vec<CompactPostDecision>, RegimeModulation), DemandError>`
   - Recommended high-level entrypoint. Extracts `DemandDocWorkspace<'_>` without allocating per-candidate `String`s, builds `CsrPostings`/`SlabPostings`, executes `AT1`/`AT2` early exit + lazy retrieval, resets `arena`, and verifies `active_keys == 0 && active_witnesses == 0`.
2. `extract_borrowed_from_engine(...) -> Result<DemandDocWorkspace<'a>, DemandError>` + `execute_demand_prepared(...) -> Result<RegimeModulation, DemandError>` + `arena.reset()`
   - Two-phase zero-copy entrypoint for reusable arenas (`0` steady-state heap allocations on `W1_shortrun` and across all `24/24` workloads under `DD4`).
3. Presets on `DemandConfig`:
   - `DemandConfig::dd3_cap3_exact(mode)` — **exact 0-diff parity** with Phase B `DR7_SP7_RG3` (`BoundedCap1` + `AT1` + `AT2`), `OfflineSymmetric` or strict memory-layer `CausalPrefixOnly`.
   - `DemandConfig::dd3_cap2_uncapped(mode)` — exact uncapped lazy acquisition (`CAP2`).
   - `DemandConfig::dd2_exact_surface(mode)` — `AQ0` exact surface only.
   - `DemandConfig::dd4_narrow_aq0_aq2_aq7(mode)` — narrow lowest-damage exploratory config (`EXPOSED_DEVELOPMENTAL_SELECT`).

### B. Provenance & Integrity Reference (`integrity::mod`)
- `execute_document_with_integrity(doc, cap, use_deferral, reg_cfg, sel_cfg, regime_policy, scope_policy, gen_id, gen_sha) -> Result<IntegrityDocumentOutput, LifecycleViolation>`
  - Exercises `PhysicalOccurrenceGroup` (`<= 1.0` cross-class vote capping, `ContainmentRelation` separating strict nesting), `EvidenceDependencyGraph`, `ScopeRetentionPolicy`, and immutable `register_state_sha256`.

### C. Four-Gate Attention Controller (`attention::mod`)
- `execute_attention_controller(doc, cap, use_deferral, &cfg, gen_id, gen_sha) -> Result<AttentionDocumentOutput, LifecycleViolation>`
  - Research entrypoint exposing independent `G1..G4` gates (`AT0..AT7`), `RegimeGateCell` (`RG_C0..C7`), `C4ResidualConfig`, `PrefixRegimeAccumulator`, and complete `AttentionGateTrace`. Note: prototype operates over owned `&OperationalDocument` (`53.88 ms` p50 on `W1_shortrun`), whereas production-track zero-copy execution belongs in `demand_driven`.

## 3. Consumer Partition Quarantine (`consumers::mod`)
- `Wm01aConsumer::default().validate_doc_authority(doc_id, corpus, partition)` enforces `StrictCrossBankComponentQuarantine`: rejects `DV2_COMP_FRESH_TAINTED_DA_SELECT_4` (`4` CRAFT docs), `LA02_FRESH_EXPOSED_IN_V2_NONFRESH_14`, and `GUM_COURT_MENTAL_EXCLUDED`.
- Operational inputs must never contain gold labels, `partially_annotated` flags, or `Re2 M1_LLM_ASSISTED` edges.
