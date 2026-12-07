# Evidence Dependency & Cross-Class Physical Occurrence Specification (`DV-WM-01C` · Stage C2)

- **Campaign:** `discovery-virus-wm-01c-integrity-and-economics-of-experience-v01`
- **Binding Contract:** Binding Refinement 4 (`C2.1` Cross-Class Overlap Provenance · `IE02` vs `IE03`) & Section 12
- **Frozen Sensing Generation:** `DVRVGEN2` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)
- **Target-Blind Firewall:** Operational types in `src/integrity/mod.rs` accept strictly frozen Pass-1 `OperationalDocument` / `OperationalCandidate` / `WitnessReadBundle` structures (zero gold spans, gold labels, coref chains, or source-family identifiers).

## 1. Explicit Epistemic Object Separation
| Concept | Rust Type (`src/integrity/mod.rs`) | Definition & Integrity Role |
|---|---|---|
| **Physical Mention** | `PhysicalMention` | Underlying textual byte locus `[start_byte, end_byte)` with canonical surface key and `ScopeCoordinate (sentence_id, paragraph_id, section_id)`. |
| **Candidate Hypothesis** | `CandidateHypothesis` | One frozen Pass-1 P6 candidate proposal (`cand_idx`, `disposition`, `reliability_cw`, `raw_weight`) carrying an immutable `ProvenanceTag`. |
| **Provenance Tag** | `ProvenanceTag` | Tracks `cand_idx`, byte span, `AcquisitionRule`, `RelationshipOrigin`, `derivation_rule`, `ScopeCoordinate`, `write_seq`, and `is_frozen_pass1: bool` (enforcing `IE16`). |
| **Physical Occurrence Group** | `PhysicalOccurrenceGroup` | Union-Find connected component of non-independent overlapping hypotheses from the same underlying physical text mention. Contributes **at most `1.0` total normalized vote weight across ALL classes combined**. |
| **Identity Hypothesis** | `IdentityHypothesis` | Discrete class binding (`BindingHypothesis::Typed(c)` or `OutOfOntology`) aggregated across `PhysicalOccurrenceGroup`s with normalized weight and fractional independent corroboration. |
| **Evidence Dependency** | `EvidenceDependency` | Pairwise typed relation: `DuplicateProposal`, `PartialOverlapDependence`, `TitleAliasOverlapDependence`, `SameClassContainmentDependence`, or `StructuralContainmentIndependent`. |
| **Independent Corroboration Count** | `IndependentCorroborationCount` | Sum of per-group fractional corroboration (`sum_k frac_k <= 1.0` per group) across physical groups; prevents duplicate (`IE01`) and cross-class overlap (`IE02`) inflation. |

## 2. Binding Refinement 4: Strict Containment (`IE03`) vs Cross-Class Overlap (`IE02`)
Given two candidate witness spans $a = [s_a, e_a)$ and $b = [s_b, e_b)$, `classify_span_geometry(a, b)` partitions every pair into four exhaustive, mutually exclusive geometric classes:
1. **`Disjoint`** ($e_a \le s_b \lor e_b \le s_a$): Independent physical mentions; never merged.
2. **`IdenticalSpan`** ($s_a = s_b \land e_a = e_b$) or identical `cand_idx`: `EvidenceDependency::DuplicateProposal` -> **merged into one `PhysicalOccurrenceGroup`**.
3. **`PartialCrossingOverlap`** (overlaps without containment): `EvidenceDependency::PartialOverlapDependence` -> **merged into one `PhysicalOccurrenceGroup`**.
4. **`StrictContainment`** ($s_{\text{inner}} \ge s_{\text{outer}} \land e_{\text{inner}} \le e_{\text{outer}} \land (s_{\text{inner}} > s_{\text{outer}} \lor e_{\text{inner}} < e_{\text{outer}})$):
   - **Always** recorded as an explicit `ContainmentRelation` in `EvidenceDependencyGraph::containment_relations`.
   - Checked via deterministic `is_title_prefix_alias(outer, inner)` (true ONLY when `outer` wraps `inner` solely by honorific/title tokens such as `Dr. Jordan` vs `Jordan`).
   - If `is_title_prefix_alias == true`: classified as `TitleAliasOverlapDependence` -> **merged into one `PhysicalOccurrenceGroup`** (`IE02`), bounding total vote weight across classes to $\le 1.0$ while preserving competing hypotheses.
   - If `is_title_prefix_alias == false` and dispositions differ (e.g., `New York` [`Place`] inside `New York Times` [`Org`]): classified as `StructuralContainmentIndependent` (`IE03`) -> **NEVER merged or suppressed**!
   - If `is_title_prefix_alias == false` and both propose the exact same class for the same target: classified as `SameClassContainmentDependence` so one textual locus cannot double-count same-class corroboration.

## 3. Unit-Weight Normalization Law Inside `PhysicalOccurrenceGroup`
For each `PhysicalOccurrenceGroup` $G$:
- Within each class $k \in \{0..3, \text{OOO}\}$ duplicate/overlapping same-class proposals collapse to $r_k = \max_{m \in G, \text{cls}(m)=k} w_m$ where $w_m = \text{clamp}(c_w \cdot r_{tw} \cdot \text{recency} \cdot \text{scope}, 0, 1)$.
- Let $R_G = \sum_k r_k$ and $M_G = \max_{m \in G} w_m \in [0, 1]$.
- Normalized fractional corroboration: $f_{G,k} = r_k / R_G$, satisfying $\sum_k f_{G,k} = 1.0$.
- Effective class weight: $e_{G,k} = M_G \cdot f_{G,k}$, strictly satisfying:
  $$\sum_k e_{G,k} = M_G \le 1.0$$
- **Phase B Backward Parity Property:** Whenever $G$ contains only a single class ($R_G = r_k = M_G$), $f_{G,k} = 1.0$ and $e_{G,k} = r_k$, matching frozen Phase B `compute_candidate_delta` bit-for-bit on every uncontested witness group.
- **Conflict Preservation Property:** Whenever $G$ contains competing classes (e.g. $0.85$ `Person` vs $0.80$ `Place`), relative ratios $e_{G,2}/e_{G,1} = r_2/r_1$ are preserved exactly for weighted conflict abstention (`cross_class_group_conflict`), while total weight is capped at $M_G \le 1.0$ instead of inflating to $1.65$.

## 4. Hard Epistemic & Lifecycle Invariants (`IE01..IE16` Verified)
- **Zero-Evidence Invariant:** `g_entity == 0.0 => delta_z_e == 0.0 && delta_z_t == [0.0; 4] && delta_z_u == 0.0`.
- **Anti-Self-Reinforcement (`IE16`):** Only immutable frozen Pass-1 `OperationalCandidate` records enter `ExactWitnessRegister`; Pass-2 `PostCorrectionCandidate` outputs never re-enter memory (`ProvenanceTag::is_frozen_pass1 == true`).
- **Read-Only Invariance (`IE13`):** Repeated `&self` reads preserve `register_state_sha256` and `RegisterMemoryAccounting` bit-for-bit.
- **Document Isolation (`IE14`):** `clear()` / `reset_or_release()` leaves `0` keys and `0` witnesses before reuse.
- **Generation Binding (`IE15`):** Any mismatch in `generation_id` or `generation_sha256` fails closed with `LifecycleViolation::GenerationMismatch`.
