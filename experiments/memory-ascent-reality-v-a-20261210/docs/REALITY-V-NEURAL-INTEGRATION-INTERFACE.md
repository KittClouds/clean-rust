# REALITY V-A · NEURAL INTEGRATION INTERFACE (PREPARATION FOR V-B)

**Implementation:** [neural_seam.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/neural_seam.rs), [zipper.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/zipper.rs), [graph.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/graph.rs)  
**Test Proof:** `neural_convergence_seam_preserves_candidate_only_and_unavailable_modes` in [reality_v.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/tests/reality_v.rs)

---

## 1. Design Contract (`REALITY V-A` §7)

When the independent Dynamic NER evaluation (`Base` vs `Small` + selective rescue) completes and joins Reality in **V-B**, the neural model enters solely as an observational supplier via `NeuralObservationProvider` (`memory-ascent.reality.neural-seam/v1`):

```rust
pub trait NeuralObservationProvider {
    fn neural_provider_id(&self) -> &'static str;
    fn acquire_candidates(&self, input: &NeuralObservationInput<'_>) -> NeuralAcquisitionStatus;
}
```

### Non-Negotiable Invariants Enforced by Code

1. **Model-Agnostic Interface:** `NeuralCandidateOrigin` records `model_id`, `model_artifact_hash`, `config_hash`, `runtime_id`, and `inference_window_plan_id` as runtime data — zero model names, thresholds, or ONNX paths are hardcoded into `pharos-reality`.
2. **Inference Windows Stay Decoupled:** `inference_window_plan_id` belongs exclusively to the neural supplier. `StructuralGeometryProvider` and Pharos `PartitionPlan` (`65,536 B`) never inherit GLiNER sequence-length chunking.
3. **Strict UTF-8 Coordinate Validation:** `validate_neural_status(text, &status)` rejects empty `model_id`, empty `predicted_label`, empty/inverted spans (`start >= end`), out-of-bounds spans, or non-char-boundary offsets before entering Zipper.
4. **Candidate vs. Authority Separation (`ZipperFabric::align_with_neural` & `LivingGraphGeneration`):**
   - Each valid `NeuralCandidateSpan` enters Zipper as `ObservationKind::NeuralCandidate` (`NodeKind::NeuralCandidate`), linked to a non-authoritative `CaptureAssociation` with `blocked_reason: Some("neural_candidate_unpromoted")` and `promotion_rule: "neural_proposed_rescued"` or `"neural_proposed_link"`.
   - `NeuralCandidate` nodes NEVER self-promote to `NodeKind::Identity` (`registered_identities` / `AuthorityIdentity`) and NEVER mint `EdgeKind::Manifests` directly. Unmapped spans (for example `"Elena Vance"`, `"Velvet Pier"` in `neural_seam` test) remain distinct candidate proposals without polluting registered authorities.
5. **Deterministic-Only & Explicit Fail-Honest Unavailable Modes:**
   - Default pipeline executes `DeterministicOnlyNeuralProvider` (`NeuralAcquisitionStatus::DeterministicOnly`, summary `"deterministic_only"`).
   - `UnavailableNeuralProvider` returns `NeuralAcquisitionStatus::Unavailable { requested_model, reason }`. The deterministic graph **still builds completely**, `GenerationManifest.neural_status` and `EnvironmentSnapshot.neural_status` explicitly record `"unavailable:<model>:<reason>"`, and swapping between `DeterministicOnly`, `Supplied`, and `Unavailable` triggers `ChangeKind::NeuralStatusChanged` cache invalidation.

---

## 2. Historical R05 Responsibilities Intentionally Unmatched in V-A

| Historical R05 Component | R05 Empirical Role (`arm_a` / `run-002`) | V-A Disposition | V-B / Later Decision Boundary |
| :--- | :--- | :--- | :--- |
| **ModernBERT NLI Adjudicator** | Evaluated `59` relationship/coreference candidates (`59` adjudications, `0` promotions in `run-002`) | Intentionally **not** introduced in V-A | Explicit V-B functional decision: remain optional or omit without silent imposition |
| **Private `contextual_selection`** | `45` contextual pairs (`same_sentence: 41`, `same_paragraph_g2: 12`) in `phoenix-app-core` | Replaced by deterministic parameter-free `G²` log-likelihood + sentence co-occurrence in `semantics.rs` (`76` composed pairs on Shortrun) | Evaluate parity / tuning only if needed alongside V-B NER |
| **GLiNER Base / Small + Selective Rescue** | `1,115` mentions in Arm A (plus unmapped discovery) | Prepared via `NeuralObservationProvider` seam | Converges in **V-B · The Complete World** after NER specialist selection |
