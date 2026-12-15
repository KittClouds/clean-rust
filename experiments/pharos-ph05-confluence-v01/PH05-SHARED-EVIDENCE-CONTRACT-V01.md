# PH-05 · Shared Evidence Contract & Environment Specification

**Campaign:** `pharos-ph05-confluence-v01`  
**Contract Reference:** `PH05-FROZEN-CONTRACT-V01.md`  
**Implementation:** [`workspace/crates/pharos-confluence/src/types.rs`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/types.rs), [`workspace/crates/pharos-confluence/src/env.rs`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/env.rs)

---

## 1. Common Computational Language

Confluence separates evidence, hints, candidate supersets, and mechanism outcomes so downstream callers never confuse heuristic discovery with sound completeness or geometric similarity with identity:

| Type | Variant / Field | Epistemic Status & Contract |
|---|---|---|
| `ObligationKind` | `DirectLexical`, `RegisteredIdentity`, `IdentityConditionedSources`, `StructuralWitness`, `ApproximateLexical`, `NumericalNeighbor`, `RegisteredGraphTraversal`, `CompoundComposition` | Explicit acquisition obligation; scheduler refuses silent substitution or undocumented truncation. |
| `ObligationStatus` | `Requested`, `Satisfied`, `PartiallySatisfied { detail }`, `Refused { code, reason }`, `NotAttempted`, `Remaining` | Explicit per-obligation completion accounting. |
| `ConfluenceWitness` | `supplied_by`, `source_binding`, `observed_identity`, `canonical_identity`, `canonical_status`, `numerical_score`, `approximate_distance`, `provenance` | Source-bound observation anchored to `(store_instance, store_namespace, resource_id, revision_id, interval, SHA-256 content_digest)`. |
| `RankedHint` | `soundness: RestrictionSoundness::HeuristicRecruitment`, `exhaustive: false` | Heuristic candidate ordering (e.g., GENESIS lexical top-k); never guarantees absence. |
| `CandidateSuperset` | `soundness: RestrictionSoundness::SoundWithinDeclaredObligation`, `prerequisites_digest`, `complete_within_authorized_set` | Complete within the declared authorized source population under explicit `ReadPolicy` when `complete_within_authorized_set == true`. |
| `MechanismOutcome` | `CompletedWithEvidence { items }`, `CompletedEmpty`, `Incomplete { reason }`, `Refused { code, reason }`, `Unavailable { reason }`, `NotRequested`, `SkippedUnderPolicy { reason }` | Explicitly separates empty completion, incomplete truncation/denial, refusal, unavailability, and deliberate policy skip. |

---

## 2. Pinned Environment Without Fabricated Cross-Organ Locks

`ConfluenceEnvironment` does **not** fabricate an atomic transaction across independent engines. Instead, [`ConfluenceEnvironment::pin`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/env.rs#L40) records each participating organ's immutable digest/version pin:

- **BC1-03 Source Store & Population:** `store_instance`, `store_namespace`, `population` (`AuthorizedSourcePopulation`), per-resource `resource_heads`.
- **Pharos Lexicon:** `authority_pins` (`Vec<(String, u64)>`), `pharos_generation_digest`, `pharos_canonical_seal`, `pharos_profile_digest`.
- **GENESIS & Graph:** `genesis_spec_id`, `graph_topology_digest`, `graph_authority_digest`.
- **First Breath Numerical:** `numerical_space_id`, `numerical_generation_id`, `numerical_representation_id`.
- **Access & Policy:** `access_context_digest`, `read_policy` (`ReadPolicy::RequireCurrent` or `ReadPolicy::AllowHistorical`).

[`ConfluenceEnvironment::revalidate_resource_currentness`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/env.rs#L105) checks live `access.context_digest()`, Pharos `evaluate_currentness`, pinned `pharos_generation_digest`/`pharos_canonical_seal`/`pharos_profile_digest`, `authority_pins`, and pinned `resource_heads`. Any mismatch under `ReadPolicy::RequireCurrent` returns `Err(ConservationError::NotCurrent(_))`.

---

## 3. Permission & Coordinate Join Boundaries

- **Authorized Interval Wrapper:** All evidence resolution across Confluence uses [`resolve_verified_interval_authorized`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/env.rs#L190), enforcing `revalidate_resource_currentness(..., PermissionCheckStage::BeforeRead)` before calling [`Bc1SourceProvider::resolve_verified_interval`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-lexicon/src/source_provider.rs).
- **Exact Coordinate Geometry:** [`relate_coordinates`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/types.rs#L112) compares two `DurableSourceBinding`s strictly on matching `(store_instance, store_namespace, resource_id, revision_id, content_digest, digest_algorithm)`:
  - `Equal`, `Contains`, `Overlaps`, `Adjacent { gap_bytes }`, `RegisteredPath`, or `Distinct`.
  - Equal payload SHA-256 across distinct `resource_id`/`revision_id` never merges sources (`Distinct`, proven on `doc://dup1` vs `doc://dup2` in `controls_01_to_10`).
  - Dense 32-bit worker ordinals (`NumericalHitRecord::ordinal`) never serve as semantic keys across organs.

---

## 4. Discovery Virus Disposition

No compatible Discovery Virus BC1-03 interface was admitted in PH-05. Confluence records `DiscoveryVirusLane::Omitted { reason: "no compatible Discovery Virus BC1-03 interface admitted; HOLD preserved".into() }` cleanly on `ResourceLedger` without fabricating compatibility shims.
