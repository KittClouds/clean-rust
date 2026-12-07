//! Stage C2: Experience Integrity, Cross-Class `PhysicalOccurrenceGroup` Provenance (Binding Refinement 4),
//! Evidence Dependency Graph, Scope/Retention Policies, and Bounded Corruption Injection Harness.
//!
//! HARD DATA-TYPE FIREWALL:
//! Accepts ONLY target-blind operational structures (`OperationalDocument`, `OperationalCandidate`,
//! `WitnessReadBundle`, `ExactWitnessRegister`, `RegimeModulation`, `ComposedCapsule`).
//! Zero gold spans, gold labels, coref chains, or source-family labels exist anywhere in this module.

use std::collections::BTreeMap;

use crate::acquisition::{
    acquire_operational_relationships, acquire_witness_relationships_fast, canonical_surface_key,
    AcquisitionRule, OperationalAuthorityClass, OperationalCandidate, OperationalDocument,
    OperationalRelationship, RelationshipOrigin,
};
use crate::corpus_synth::EntityClass;
use crate::eligibility::{
    compute_candidate_delta, finalize_post_correction_decisions, CandidateCorrectionDelta,
    EligibilityConfig, PostCorrectionCandidate, SelectivePolicy, WitnessFactorScores,
};
use crate::exact_register::{
    BindingHypothesis, ExactWitnessRegister, ExecutionMode, RegisterConfig,
    RegisterMemoryAccounting, RetrievedWitness, WitnessEntry, WitnessReadBundle,
};
use crate::head_abi::ComposedCapsule;
use crate::kernel_m2::RecognitionDisposition;
use crate::lifecycle::LifecycleViolation;
use crate::regime::{evaluate_regime_hook, ObservableRegimeTelemetry, RegimeModulation, RegimePolicy};
use crate::sha256;

/// Observable document scope coordinate for a candidate or witness mention.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ScopeCoordinate {
    pub sentence_id: u32,
    pub paragraph_id: u32,
    pub section_id: u32,
}

/// Distinct physical text mention at byte interval `[start_byte, end_byte)`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PhysicalMention {
    pub start_byte: u32,
    pub end_byte: u32,
    pub surface_key: String,
    pub surface_raw: String,
    pub scope: ScopeCoordinate,
}

/// Immutable provenance tag attached to every witness hypothesis entering integrity evaluation.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ProvenanceTag {
    pub cand_idx: usize,
    pub start_byte: u32,
    pub end_byte: u32,
    pub rel_rule: AcquisitionRule,
    pub rel_origin: RelationshipOrigin,
    pub derivation_rule: &'static str,
    pub scope: ScopeCoordinate,
    pub write_seq: u64,
    /// Anti-self-reinforcement provenance flag: MUST always be `true` (frozen Pass-1 ONLY).
    pub is_frozen_pass1: bool,
}

/// A single candidate hypothesis inside a target's witness read bundle.
#[derive(Clone, Debug, PartialEq)]
pub struct CandidateHypothesis {
    pub local_idx: usize,
    pub cand_idx: usize,
    pub mention: PhysicalMention,
    pub disposition: RecognitionDisposition,
    pub reliability_cw: f64,
    pub rel_strength_rtw: f64,
    pub recency_weight: f64,
    pub scope_weight: f64,
    /// Unnormalized bounded weight `c_w * r_tw * recency_weight * scope_weight` in `[0.0, 1.0]`.
    pub raw_weight: f64,
    pub provenance: ProvenanceTag,
}

/// Discrete identity/class binding hypothesis aggregated across `PhysicalOccurrenceGroup`s.
#[derive(Clone, Debug, PartialEq)]
pub struct IdentityHypothesis {
    pub binding: BindingHypothesis,
    pub normalized_weight: f64,
    pub independent_corroboration: f64,
    pub contributing_group_ids: Vec<usize>,
    pub max_cw: f64,
    pub has_exact_or_alias: bool,
}

/// Pairwise byte-interval geometry classification between two candidate spans.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SpanGeometryRelation {
    Disjoint,
    IdenticalSpan,
    PartialCrossingOverlap,
    StrictContainment { outer_is_first: bool },
}

/// Classify exact byte-interval geometry between spans `a` and `b`.
/// Strictly distinguishes `StrictContainment` (`inner subsetneq outer`) from
/// `IdenticalSpan` and `PartialCrossingOverlap` (Binding Refinement 4).
#[inline]
pub fn classify_span_geometry(a: (u32, u32), b: (u32, u32)) -> SpanGeometryRelation {
    if a.1 <= b.0 || b.1 <= a.0 {
        return SpanGeometryRelation::Disjoint;
    }
    if a == b {
        return SpanGeometryRelation::IdenticalSpan;
    }
    if a.0 <= b.0 && b.1 <= a.1 {
        return SpanGeometryRelation::StrictContainment { outer_is_first: true };
    }
    if b.0 <= a.0 && a.1 <= b.1 {
        return SpanGeometryRelation::StrictContainment {
            outer_is_first: false,
        };
    }
    SpanGeometryRelation::PartialCrossingOverlap
}

/// Deterministic honorific/title token check used ONLY to distinguish same-mention title prefixes
/// (e.g., `Dr. Jordan` wrapping `Jordan`) from genuine nested entities (e.g., `New York` inside
/// `New York Times`, `London` inside `Bank of London`).
#[inline]
fn is_honorific_or_title_token(tok_lower: &str) -> bool {
    matches!(
        tok_lower.trim_end_matches('.'),
        "dr" | "mr"
            | "mrs"
            | "ms"
            | "miss"
            | "prof"
            | "professor"
            | "pres"
            | "president"
            | "sen"
            | "senator"
            | "rep"
            | "representative"
            | "gen"
            | "general"
            | "gov"
            | "governor"
            | "sir"
            | "lord"
            | "lady"
            | "rev"
            | "reverend"
            | "capt"
            | "captain"
            | "col"
            | "colonel"
            | "lt"
            | "lieutenant"
            | "sgt"
            | "sergeant"
            | "king"
            | "queen"
            | "prince"
            | "princess"
            | "hon"
            | "judge"
            | "justice"
            | "ambassador"
            | "mayor"
            | "chancellor"
            | "director"
            | "chief"
            | "minister"
            | "secretary"
    )
}

/// Returns `true` ONLY when `outer_surface` strictly wraps `inner_surface` solely by prepending
/// one or more honorific/title tokens (e.g. `Dr. Jordan` vs `Jordan`).
/// Returns `false` for genuine nested entities such as `New York Times` vs `New York` or
/// `Bank of America` vs `America`.
pub fn is_title_prefix_alias(outer_surface: &str, inner_surface: &str) -> bool {
    let outer = outer_surface.trim();
    let inner = inner_surface.trim();
    if outer.len() <= inner.len() || inner.is_empty() {
        return false;
    }
    let outer_l = outer.to_ascii_lowercase();
    let inner_l = inner.to_ascii_lowercase();
    if !outer_l.ends_with(&inner_l) {
        return false;
    }
    let prefix = outer_l[..outer_l.len() - inner_l.len()].trim();
    if prefix.is_empty() {
        return false;
    }
    let toks: Vec<&str> = prefix
        .split_whitespace()
        .map(|t| t.trim_matches(|c: char| !c.is_alphanumeric() && c != '.'))
        .filter(|t| !t.is_empty())
        .collect();
    !toks.is_empty() && toks.iter().all(|t| is_honorific_or_title_token(t))
}

/// Explicit structural containment record (`inner subsetneq outer`) preserved separately
/// from `PhysicalOccurrenceGroup` overlap collapsing (`IE03`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ContainmentRelation {
    pub outer_cand_idx: usize,
    pub inner_cand_idx: usize,
    pub outer_span: (u32, u32),
    pub inner_span: (u32, u32),
    pub outer_surface: String,
    pub inner_surface: String,
    pub outer_disposition: RecognitionDisposition,
    pub inner_disposition: RecognitionDisposition,
    /// `true` iff `outer` is solely a title-prefix wrapper around `inner` (same underlying entity);
    /// `false` for genuine nested entities (e.g., `New York` inside `New York Times`).
    pub is_title_prefix_alias: bool,
}

/// Explicit dependency classification between two candidate hypotheses.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum EvidenceDependency {
    /// Same `cand_idx` or identical byte span `(start_byte, end_byte)` -> merged into one group.
    DuplicateProposal {
        a_cand_idx: usize,
        b_cand_idx: usize,
    },
    /// Non-nested partial crossing overlap -> merged into one group.
    PartialOverlapDependence {
        a_cand_idx: usize,
        b_cand_idx: usize,
    },
    /// Title/honorific wrapper around the same underlying mention (e.g., `Dr. Jordan` vs `Jordan`) -> merged.
    TitleAliasOverlapDependence {
        outer_cand_idx: usize,
        inner_cand_idx: usize,
    },
    /// Strictly nested witnesses proposing the exact same class for the same target -> collapsed
    /// within the class so one textual locus cannot double-count corroboration.
    SameClassContainmentDependence {
        outer_cand_idx: usize,
        inner_cand_idx: usize,
    },
    /// Genuine nested entity containment (`New York` inside `New York Times`) -> NEVER merged or suppressed.
    StructuralContainmentIndependent { relation: ContainmentRelation },
}

/// A single physical occurrence group representing one underlying textual locus.
///
/// INVARIANT (Binding Refinement 4):
/// - `effective_total_weight = sum_k effective_class_weights[k] + effective_ooo_weight <= 1.0`
/// - `sum_k fractional_class_corroboration[k] + fractional_ooo_corroboration <= 1.0 + 1e-12`
/// - Competing class hypotheses inside the group are preserved proportionally rather than
///   summing to `> 1.0` independent votes across classes.
#[derive(Clone, Debug, PartialEq)]
pub struct PhysicalOccurrenceGroup {
    pub group_id: usize,
    pub envelope_span: (u32, u32),
    pub members: Vec<CandidateHypothesis>,
    pub raw_class_weights: [f64; 4],
    pub raw_ooo_weight: f64,
    pub raw_total_weight: f64,
    pub effective_class_weights: [f64; 4],
    pub effective_ooo_weight: f64,
    pub effective_total_weight: f64,
    pub fractional_class_corroboration: [f64; 4],
    pub fractional_ooo_corroboration: f64,
    pub max_member_weight: f64,
    pub distinct_class_hypotheses: usize,
    pub has_cross_class_competition: bool,
}

impl PhysicalOccurrenceGroup {
    /// Verify Binding Refinement 4 unit-weight invariant on this group.
    #[inline]
    pub fn satisfies_unit_weight_invariant(&self) -> bool {
        let eff_sum: f64 = self.effective_class_weights.iter().sum::<f64>() + self.effective_ooo_weight;
        let frac_sum: f64 =
            self.fractional_class_corroboration.iter().sum::<f64>() + self.fractional_ooo_corroboration;
        eff_sum <= 1.0 + 1e-9
            && (eff_sum - self.effective_total_weight).abs() <= 1e-9
            && frac_sum <= 1.0 + 1e-9
    }
}

/// Independent corroboration accounting across `PhysicalOccurrenceGroup`s.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct IndependentCorroborationCount {
    pub by_class: [f64; 4],
    pub ooo: f64,
    pub total_physical_groups: usize,
    pub uncontested_groups_by_class: [usize; 4],
    pub contested_cross_class_groups: usize,
}

/// Complete evidence dependency graph built for a target's witness read bundle.
#[derive(Clone, Debug, Default)]
pub struct EvidenceDependencyGraph {
    pub hypotheses: Vec<CandidateHypothesis>,
    pub dependencies: Vec<EvidenceDependency>,
    pub containment_relations: Vec<ContainmentRelation>,
    pub groups: Vec<PhysicalOccurrenceGroup>,
    pub identity_hypotheses: Vec<IdentityHypothesis>,
    pub corroboration: IndependentCorroborationCount,
    pub duplicate_pair_count: usize,
    pub partial_overlap_pair_count: usize,
    pub title_alias_pair_count: usize,
    pub same_class_containment_pair_count: usize,
    pub genuine_nested_pair_count: usize,
    pub cross_class_overlap_pair_count: usize,
    pub groups_exceeding_unit_raw_weight: usize,
}

struct UnionFind {
    parent: Vec<usize>,
}

impl UnionFind {
    fn new(n: usize) -> Self {
        Self {
            parent: (0..n).collect(),
        }
    }

    fn find(&mut self, mut x: usize) -> usize {
        while self.parent[x] != x {
            let p = self.parent[x];
            self.parent[x] = self.parent[p];
            x = p;
        }
        x
    }

    fn union(&mut self, a: usize, b: usize) {
        let ra = self.find(a);
        let rb = self.find(b);
        if ra != rb {
            if ra < rb {
                self.parent[rb] = ra;
            } else {
                self.parent[ra] = rb;
            }
        }
    }
}

/// Stage C2 retention and scope conditioning policy comparators.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum ScopeRetentionPolicy {
    /// Persistent exact witness retention across paragraphs and sections (`DR7` baseline semantics).
    PersistentExact,
    /// Hard-reset witness visibility/state on every observable `section_id` transition.
    GlobalResetOnSection,
    /// Soft cross-section/cross-paragraph attenuation (`same_section=1.0`, `cross_par=0.90`, `cross_sec=0.72`)
    /// with same-section dominance when a conflict is solely cross-section.
    ScopeConditionedRetention,
    /// Competing-binding preservation (`DR7` + `CompetingPreserving` + `PhysicalOccurrenceGroup`).
    CompetingBindingRetention,
    /// Selective eviction under bounded capacity pressure (`R=2`, `CompetingPreserving`).
    SelectiveEvictionBoundedR2,
}

impl ScopeRetentionPolicy {
    pub const ALL: [Self; 5] = [
        Self::PersistentExact,
        Self::GlobalResetOnSection,
        Self::ScopeConditionedRetention,
        Self::CompetingBindingRetention,
        Self::SelectiveEvictionBoundedR2,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::PersistentExact => "PERSISTENT_EXACT",
            Self::GlobalResetOnSection => "GLOBAL_RESET_ON_SECTION",
            Self::ScopeConditionedRetention => "SCOPE_CONDITIONED_RETENTION",
            Self::CompetingBindingRetention => "COMPETING_BINDING_RETENTION",
            Self::SelectiveEvictionBoundedR2 => "SELECTIVE_EVICTION_BOUNDED_R2",
        }
    }

    /// Multiplicative scope weight applied to a witness relative to target scope.
    #[inline]
    pub fn scope_weight(self, target: ScopeCoordinate, witness: ScopeCoordinate) -> f64 {
        match self {
            Self::GlobalResetOnSection => {
                if target.section_id == witness.section_id {
                    1.0
                } else {
                    0.0
                }
            }
            Self::ScopeConditionedRetention => {
                if target.section_id != witness.section_id {
                    0.72
                } else if target.paragraph_id != witness.paragraph_id {
                    0.90
                } else {
                    1.0
                }
            }
            Self::PersistentExact
            | Self::CompetingBindingRetention
            | Self::SelectiveEvictionBoundedR2 => 1.0,
        }
    }
}

impl EvidenceDependencyGraph {
    /// Construct the full `EvidenceDependencyGraph` and `PhysicalOccurrenceGroup` partition
    /// from a target's `WitnessReadBundle` under `scope_policy`.
    pub fn from_witness_bundle(
        target: &OperationalCandidate,
        bundle: &WitnessReadBundle,
        scope_policy: ScopeRetentionPolicy,
    ) -> (Self, usize) {
        let target_scope = ScopeCoordinate {
            sentence_id: target.sentence_id,
            paragraph_id: target.paragraph_id,
            section_id: target.section_id,
        };
        let mut hypotheses: Vec<CandidateHypothesis> = Vec::with_capacity(bundle.witnesses.len());
        let mut scope_attenuated = 0usize;

        for rw in &bundle.witnesses {
            if !matches!(
                rw.witness.frozen_disposition,
                RecognitionDisposition::EntityTyped(cls) if cls.index() < 4
            ) && rw.witness.frozen_disposition != RecognitionDisposition::EntityOutOfOntology
            {
                continue;
            }
            let w_scope = ScopeCoordinate {
                sentence_id: rw.witness.sentence_id,
                paragraph_id: rw.witness.paragraph_id,
                section_id: rw.witness.section_id,
            };
            let sw = scope_policy.scope_weight(target_scope, w_scope);
            if sw < 1.0 {
                scope_attenuated += 1;
            }
            if sw <= 0.0 {
                continue;
            }
            let c_w = rw.witness.reliability_cw.clamp(0.0, 1.0);
            let r_tw = (rw.rel_strength_rtw * rw.recency_weight).clamp(0.0, 1.0);
            let raw_weight = (c_w * r_tw * sw).clamp(0.0, 1.0);
            let local_idx = hypotheses.len();
            hypotheses.push(CandidateHypothesis {
                local_idx,
                cand_idx: rw.witness.cand_idx,
                mention: PhysicalMention {
                    start_byte: rw.witness.start_byte,
                    end_byte: rw.witness.end_byte,
                    surface_key: rw.witness.surface_key.clone(),
                    surface_raw: rw.witness.surface_key.clone(),
                    scope: w_scope,
                },
                disposition: rw.witness.frozen_disposition,
                reliability_cw: c_w,
                rel_strength_rtw: rw.rel_strength_rtw.clamp(0.0, 1.0),
                recency_weight: rw.recency_weight.clamp(0.0, 1.0),
                scope_weight: sw,
                raw_weight,
                provenance: ProvenanceTag {
                    cand_idx: rw.witness.cand_idx,
                    start_byte: rw.witness.start_byte,
                    end_byte: rw.witness.end_byte,
                    rel_rule: rw.rel_rule,
                    rel_origin: rw.rel_origin,
                    derivation_rule: rw.derivation_rule,
                    scope: w_scope,
                    write_seq: rw.witness.write_seq,
                    is_frozen_pass1: true,
                },
            });
        }

        let graph = Self::build_from_hypotheses(hypotheses);
        (graph, scope_attenuated)
    }

    /// Build `EvidenceDependencyGraph` directly from explicit `CandidateHypothesis` items
    /// (used both by operational execution and controlled integrity experiments `IE01..IE16`).
    pub fn build_from_hypotheses(mut hypotheses: Vec<CandidateHypothesis>) -> Self {
        // Deterministic ordering: descending raw_weight, then ascending cand_idx, then span
        hypotheses.sort_by(|a, b| {
            b.raw_weight
                .total_cmp(&a.raw_weight)
                .then_with(|| a.cand_idx.cmp(&b.cand_idx))
                .then_with(|| a.mention.start_byte.cmp(&b.mention.start_byte))
                .then_with(|| a.mention.end_byte.cmp(&b.mention.end_byte))
        });
        for (idx, h) in hypotheses.iter_mut().enumerate() {
            h.local_idx = idx;
        }

        let m = hypotheses.len();
        let mut uf = UnionFind::new(m);
        let mut dependencies = Vec::new();
        let mut containment_relations = Vec::new();
        let mut duplicate_pair_count = 0usize;
        let mut partial_overlap_pair_count = 0usize;
        let mut title_alias_pair_count = 0usize;
        let mut same_class_containment_pair_count = 0usize;
        let mut genuine_nested_pair_count = 0usize;
        let mut cross_class_overlap_pair_count = 0usize;

        for i in 0..m {
            for j in (i + 1)..m {
                let hi = &hypotheses[i];
                let hj = &hypotheses[j];
                let span_i = (hi.mention.start_byte, hi.mention.end_byte);
                let span_j = (hj.mention.start_byte, hj.mention.end_byte);
                let same_disp = hi.disposition == hj.disposition;

                if hi.cand_idx == hj.cand_idx {
                    duplicate_pair_count += 1;
                    if !same_disp {
                        cross_class_overlap_pair_count += 1;
                    }
                    dependencies.push(EvidenceDependency::DuplicateProposal {
                        a_cand_idx: hi.cand_idx,
                        b_cand_idx: hj.cand_idx,
                    });
                    uf.union(i, j);
                    continue;
                }

                match classify_span_geometry(span_i, span_j) {
                    SpanGeometryRelation::Disjoint => {}
                    SpanGeometryRelation::IdenticalSpan => {
                        duplicate_pair_count += 1;
                        if !same_disp {
                            cross_class_overlap_pair_count += 1;
                        }
                        dependencies.push(EvidenceDependency::DuplicateProposal {
                            a_cand_idx: hi.cand_idx,
                            b_cand_idx: hj.cand_idx,
                        });
                        uf.union(i, j);
                    }
                    SpanGeometryRelation::PartialCrossingOverlap => {
                        partial_overlap_pair_count += 1;
                        if !same_disp {
                            cross_class_overlap_pair_count += 1;
                        }
                        dependencies.push(EvidenceDependency::PartialOverlapDependence {
                            a_cand_idx: hi.cand_idx,
                            b_cand_idx: hj.cand_idx,
                        });
                        uf.union(i, j);
                    }
                    SpanGeometryRelation::StrictContainment { outer_is_first } => {
                        let (outer, inner) = if outer_is_first { (hi, hj) } else { (hj, hi) };
                        let title_alias = is_title_prefix_alias(
                            &outer.mention.surface_raw,
                            &inner.mention.surface_raw,
                        );
                        let rel = ContainmentRelation {
                            outer_cand_idx: outer.cand_idx,
                            inner_cand_idx: inner.cand_idx,
                            outer_span: (outer.mention.start_byte, outer.mention.end_byte),
                            inner_span: (inner.mention.start_byte, inner.mention.end_byte),
                            outer_surface: outer.mention.surface_raw.clone(),
                            inner_surface: inner.mention.surface_raw.clone(),
                            outer_disposition: outer.disposition,
                            inner_disposition: inner.disposition,
                            is_title_prefix_alias: title_alias,
                        };
                        containment_relations.push(rel.clone());

                        if title_alias {
                            // Same underlying entity mention wrapped only by a title/honorific
                            // (e.g., `Dr. Jordan` [0..10] vs `Jordan` [4..10]): group!
                            title_alias_pair_count += 1;
                            if !same_disp {
                                cross_class_overlap_pair_count += 1;
                            }
                            dependencies.push(EvidenceDependency::TitleAliasOverlapDependence {
                                outer_cand_idx: outer.cand_idx,
                                inner_cand_idx: inner.cand_idx,
                            });
                            uf.union(i, j);
                        } else if same_disp {
                            // Strictly nested spans proposing the same class for the same target
                            // cannot count as 2 independent same-class corroborations.
                            same_class_containment_pair_count += 1;
                            dependencies.push(EvidenceDependency::SameClassContainmentDependence {
                                outer_cand_idx: outer.cand_idx,
                                inner_cand_idx: inner.cand_idx,
                            });
                            uf.union(i, j);
                        } else {
                            // Genuine nested entity containment with distinct classes
                            // (e.g., `New York` Place inside `New York Times` Org):
                            // NEVER merged or suppressed!
                            genuine_nested_pair_count += 1;
                            dependencies.push(EvidenceDependency::StructuralContainmentIndependent {
                                relation: rel,
                            });
                        }
                    }
                }
            }
        }

        // Partition hypotheses by Union-Find root into deterministic `PhysicalOccurrenceGroup`s
        let mut by_root: BTreeMap<usize, Vec<CandidateHypothesis>> = BTreeMap::new();
        for (i, h) in hypotheses.iter().enumerate() {
            let r = uf.find(i);
            by_root.entry(r).or_default().push(h.clone());
        }

        let mut groups = Vec::with_capacity(by_root.len());
        let mut groups_exceeding_unit_raw_weight = 0usize;
        let mut corr = IndependentCorroborationCount::default();
        let mut hyp_map: BTreeMap<BindingHypothesis, IdentityHypothesis> = BTreeMap::new();

        for (gid, members) in by_root.into_values().enumerate() {
            let mut min_sb = u32::MAX;
            let mut max_eb = 0u32;
            let mut raw_class_weights = [0.0f64; 4];
            let mut raw_ooo_weight = 0.0f64;
            let mut max_member_weight = 0.0f64;

            for mem in &members {
                min_sb = min_sb.min(mem.mention.start_byte);
                max_eb = max_eb.max(mem.mention.end_byte);
                if mem.raw_weight > max_member_weight {
                    max_member_weight = mem.raw_weight;
                }
                match mem.disposition {
                    RecognitionDisposition::EntityTyped(cls) if cls.index() < 4 => {
                        let idx = cls.index();
                        // Within one physical group, same-class duplicate proposals collapse to max
                        if mem.raw_weight > raw_class_weights[idx] {
                            raw_class_weights[idx] = mem.raw_weight;
                        }
                    }
                    RecognitionDisposition::EntityOutOfOntology => {
                        if mem.raw_weight > raw_ooo_weight {
                            raw_ooo_weight = mem.raw_weight;
                        }
                    }
                    _ => {}
                }
            }

            let raw_total_weight: f64 = raw_class_weights.iter().sum::<f64>() + raw_ooo_weight;
            if raw_total_weight > 1.0 + 1e-12 {
                groups_exceeding_unit_raw_weight += 1;
            }

            let distinct_typed = raw_class_weights.iter().filter(|&&w| w > 0.0).count();
            let distinct_class_hypotheses = distinct_typed + usize::from(raw_ooo_weight > 0.0);
            let has_cross_class_competition = distinct_class_hypotheses >= 2;

            // Binding Refinement 4 normalization:
            // Total vote weight contributed by one physical occurrence group across ALL classes
            // combined is strictly bounded by `max_member_weight <= 1.0`!
            // - When uncontested (1 class): `effective_class_weights[k] == raw_class_weights[k]`
            //   and `fractional_class_corroboration[k] == 1.0` (exact parity with Phase B!).
            // - When contested (>= 2 classes): `max_member_weight` is split proportionally to
            //   `raw_class_weights[k] / raw_total_weight`, preserving exact relative ratios for
            //   conflict detection while guaranteeing `sum_k effective_w <= max_member_w <= 1.0`
            //   and `sum_k fractional_corroboration == 1.0`!
            let mut effective_class_weights = [0.0f64; 4];
            let mut effective_ooo_weight = 0.0f64;
            let mut fractional_class_corroboration = [0.0f64; 4];
            let mut fractional_ooo_corroboration = 0.0f64;

            let target_cap = max_member_weight.clamp(0.0, 1.0);
            if raw_total_weight > 0.0 {
                for k in 0..4 {
                    if raw_class_weights[k] > 0.0 {
                        let frac = raw_class_weights[k] / raw_total_weight;
                        fractional_class_corroboration[k] = frac;
                        effective_class_weights[k] = target_cap * frac;
                        corr.by_class[k] += frac;
                        if !has_cross_class_competition {
                            corr.uncontested_groups_by_class[k] += 1;
                        }
                    }
                }
                if raw_ooo_weight > 0.0 {
                    let frac = raw_ooo_weight / raw_total_weight;
                    fractional_ooo_corroboration = frac;
                    effective_ooo_weight = target_cap * frac;
                    corr.ooo += frac;
                }
            }
            let effective_total_weight: f64 =
                effective_class_weights.iter().sum::<f64>() + effective_ooo_weight;

            corr.total_physical_groups += 1;
            if has_cross_class_competition {
                corr.contested_cross_class_groups += 1;
            }

            // Update `IdentityHypothesis` summary
            for k in 0..4 {
                if effective_class_weights[k] > 0.0 {
                    let cls = EntityClass::from_index(k);
                    let binding = BindingHypothesis::Typed(cls);
                    let max_cw_in_grp = members
                        .iter()
                        .filter(|m| m.disposition == RecognitionDisposition::EntityTyped(cls))
                        .map(|m| m.reliability_cw)
                        .fold(0.0f64, f64::max);
                    let has_ea_in_grp = members.iter().any(|m| {
                        m.disposition == RecognitionDisposition::EntityTyped(cls)
                            && matches!(
                                m.provenance.rel_rule,
                                AcquisitionRule::Aq0ExactSurface
                                    | AcquisitionRule::Aq1CaseNormalized
                                    | AcquisitionRule::Aq2ExplicitAlias
                            )
                    });
                    let slot = hyp_map.entry(binding).or_insert_with(|| IdentityHypothesis {
                        binding,
                        normalized_weight: 0.0,
                        independent_corroboration: 0.0,
                        contributing_group_ids: Vec::new(),
                        max_cw: 0.0,
                        has_exact_or_alias: false,
                    });
                    slot.normalized_weight += effective_class_weights[k];
                    slot.independent_corroboration += fractional_class_corroboration[k];
                    slot.contributing_group_ids.push(gid);
                    slot.max_cw = slot.max_cw.max(max_cw_in_grp);
                    slot.has_exact_or_alias |= has_ea_in_grp;
                }
            }
            if effective_ooo_weight > 0.0 {
                let binding = BindingHypothesis::OutOfOntology;
                let max_cw_in_grp = members
                    .iter()
                    .filter(|m| m.disposition == RecognitionDisposition::EntityOutOfOntology)
                    .map(|m| m.reliability_cw)
                    .fold(0.0f64, f64::max);
                let slot = hyp_map.entry(binding).or_insert_with(|| IdentityHypothesis {
                    binding,
                    normalized_weight: 0.0,
                    independent_corroboration: 0.0,
                    contributing_group_ids: Vec::new(),
                    max_cw: 0.0,
                    has_exact_or_alias: false,
                });
                slot.normalized_weight += effective_ooo_weight;
                slot.independent_corroboration += fractional_ooo_corroboration;
                slot.contributing_group_ids.push(gid);
                slot.max_cw = slot.max_cw.max(max_cw_in_grp);
            }

            let grp = PhysicalOccurrenceGroup {
                group_id: gid,
                envelope_span: (min_sb, max_eb),
                members,
                raw_class_weights,
                raw_ooo_weight,
                raw_total_weight,
                effective_class_weights,
                effective_ooo_weight,
                effective_total_weight,
                fractional_class_corroboration,
                fractional_ooo_corroboration,
                max_member_weight,
                distinct_class_hypotheses,
                has_cross_class_competition,
            };
            debug_assert!(grp.satisfies_unit_weight_invariant());
            groups.push(grp);
        }

        let mut identity_hypotheses: Vec<IdentityHypothesis> = hyp_map.into_values().collect();
        identity_hypotheses
            .sort_by(|a, b| b.normalized_weight.total_cmp(&a.normalized_weight));

        Self {
            hypotheses,
            dependencies,
            containment_relations,
            groups,
            identity_hypotheses,
            corroboration: corr,
            duplicate_pair_count,
            partial_overlap_pair_count,
            title_alias_pair_count,
            same_class_containment_pair_count,
            genuine_nested_pair_count,
            cross_class_overlap_pair_count,
            groups_exceeding_unit_raw_weight,
        }
    }
}

/// Analyze strict nested entity containment relations across admitted candidates of an
/// `OperationalDocument` (`IE03`: e.g., `New York` inside `New York Times`).
pub fn analyze_document_containment(doc: &OperationalDocument) -> Vec<ContainmentRelation> {
    let admitted: Vec<&OperationalCandidate> = doc
        .candidates
        .iter()
        .filter(|c| c.admitted_post_bc1)
        .collect();
    let mut out = Vec::new();
    for i in 0..admitted.len() {
        let a = admitted[i];
        for j in (i + 1)..admitted.len() {
            let b = admitted[j];
            if b.start_byte >= a.end_byte && a.start_byte >= b.end_byte {
                continue;
            }
            if let SpanGeometryRelation::StrictContainment { outer_is_first } =
                classify_span_geometry((a.start_byte, a.end_byte), (b.start_byte, b.end_byte))
            {
                let (outer, inner) = if outer_is_first { (a, b) } else { (b, a) };
                let is_title = is_title_prefix_alias(&outer.surface, &inner.surface);
                out.push(ContainmentRelation {
                    outer_cand_idx: outer.cand_idx,
                    inner_cand_idx: inner.cand_idx,
                    outer_span: (outer.start_byte, outer.end_byte),
                    inner_span: (inner.start_byte, inner.end_byte),
                    outer_surface: outer.surface.clone(),
                    inner_surface: inner.surface.clone(),
                    outer_disposition: outer.frozen_disposition,
                    inner_disposition: inner.frozen_disposition,
                    is_title_prefix_alias: is_title,
                });
            }
        }
    }
    out
}

/// Output of `compute_candidate_delta_with_provenance`.
#[derive(Clone, Debug)]
pub struct ProvenanceDeltaOutput {
    pub delta: CandidateCorrectionDelta,
    pub graph: EvidenceDependencyGraph,
    pub scope_attenuated_witnesses: usize,
    pub cross_class_group_conflict: bool,
}

/// Stage C2 integrity-upgraded situational eligibility evaluator implementing Binding Refinement 4.
///
/// Preserves exact Phase B `compute_candidate_delta` semantics whenever no cross-class overlapping
/// physical occurrences and no scope attenuation occur, while strictly bounding every
/// `PhysicalOccurrenceGroup` to `<= 1.0` combined vote weight across all classes and preserving
/// competing hypotheses inside each group for conflict detection.
pub fn compute_candidate_delta_with_provenance(
    target: &OperationalCandidate,
    bundle: &WitnessReadBundle,
    cfg: &EligibilityConfig,
    regime: &RegimeModulation,
    scope_policy: ScopeRetentionPolicy,
) -> ProvenanceDeltaOutput {
    let read_cnt = bundle.witnesses.len();
    if cfg.policy == SelectivePolicy::Sp0None {
        return ProvenanceDeltaOutput {
            delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph: EvidenceDependencyGraph::default(),
            scope_attenuated_witnesses: 0,
            cross_class_group_conflict: false,
        };
    }

    // Empty bundle: delegate cleanly to Phase B (handles DR2 OOF doc stats identically)
    if bundle.witnesses.is_empty() {
        return ProvenanceDeltaOutput {
            delta: compute_candidate_delta(target, bundle, cfg, regime),
            graph: EvidenceDependencyGraph::default(),
            scope_attenuated_witnesses: 0,
            cross_class_group_conflict: false,
        };
    }

    // Preserve OOO unless explicitly allowed
    if target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
        && !cfg.allow_ooo_override
    {
        let (graph, att) = EvidenceDependencyGraph::from_witness_bundle(target, bundle, scope_policy);
        return ProvenanceDeltaOutput {
            delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph,
            scope_attenuated_witnesses: att,
            cross_class_group_conflict: false,
        };
    }

    let can_rescue_admission = !target.admitted_post_bc1
        && cfg.enable_admission_rescue
        && !target.bc1_suppressed
        && target.q >= cfg.rescue_q_min;
    if !target.admitted_post_bc1 && !can_rescue_admission {
        let (graph, att) = EvidenceDependencyGraph::from_witness_bundle(target, bundle, scope_policy);
        return ProvenanceDeltaOutput {
            delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph,
            scope_attenuated_witnesses: att,
            cross_class_group_conflict: false,
        };
    }

    let (graph, scope_attenuated) =
        EvidenceDependencyGraph::from_witness_bundle(target, bundle, scope_policy);

    let mut class_support = [0.0f64; 4];
    let mut indep_counts = [0.0f64; 4];
    let mut class_max_cw = [0.0f64; 4];
    let mut class_has_exact_or_alias = [false; 4];
    let mut ooo_witness_weight = 0.0f64;

    for grp in &graph.groups {
        for k in 0..4 {
            class_support[k] += grp.effective_class_weights[k];
            indep_counts[k] += grp.fractional_class_corroboration[k];
        }
        ooo_witness_weight += grp.effective_ooo_weight;
    }
    for ih in &graph.identity_hypotheses {
        if let BindingHypothesis::Typed(cls) = ih.binding {
            let idx = cls.index();
            if idx < 4 {
                class_max_cw[idx] = ih.max_cw;
                class_has_exact_or_alias[idx] = ih.has_exact_or_alias;
            }
        }
    }

    if class_support.iter().all(|&s| s <= 0.0) {
        return ProvenanceDeltaOutput {
            delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph,
            scope_attenuated_witnesses: scope_attenuated,
            cross_class_group_conflict: false,
        };
    }

    // SP1: Naive nearest eligible witness (respecting scope filter if GlobalResetOnSection)
    if cfg.policy == SelectivePolicy::Sp1NaiveNearest {
        let first_typed = bundle.witnesses.iter().find(|rw| {
            let w_scope = ScopeCoordinate {
                sentence_id: rw.witness.sentence_id,
                paragraph_id: rw.witness.paragraph_id,
                section_id: rw.witness.section_id,
            };
            let t_scope = ScopeCoordinate {
                sentence_id: target.sentence_id,
                paragraph_id: target.paragraph_id,
                section_id: target.section_id,
            };
            scope_policy.scope_weight(t_scope, w_scope) > 0.0
                && matches!(
                    rw.witness.frozen_disposition,
                    RecognitionDisposition::EntityTyped(cls) if cls.index() < 4
                )
        });
        if let Some(rw) = first_typed {
            let RecognitionDisposition::EntityTyped(cls) = rw.witness.frozen_disposition else {
                unreachable!()
            };
            let c_w = rw.witness.reliability_cw.clamp(0.0, 1.0);
            let r_tw = (rw.rel_strength_rtw * rw.recency_weight).clamp(0.0, 1.0);
            let g = (c_w * r_tw * regime.gain_scale).clamp(0.0, 1.0);
            if g <= 0.0 {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict: false,
                };
            }
            let mut dz_t = [0.0; 4];
            for k in 0..4 {
                dz_t[k] = if k == cls.index() {
                    cfg.alpha_type * g
                } else {
                    -0.33 * cfg.alpha_type * g
                };
            }
            let dz_e = if can_rescue_admission {
                cfg.alpha_exist * g
            } else {
                0.0
            };
            return ProvenanceDeltaOutput {
                delta: CandidateCorrectionDelta {
                    cand_idx: target.cand_idx,
                    g_entity: g,
                    delta_z_e: dz_e,
                    delta_z_t: dz_t,
                    delta_z_u: 0.0,
                    witness_count_read: read_cnt,
                    witness_count_used: 1,
                    abstained_conflict: false,
                    preserved_frozen: false,
                    factor_summary: Some(WitnessFactorScores {
                        c_w,
                        r_tw,
                        i_tw: 1.0,
                        a_tw: 0.85,
                    }),
                    dominant_witness_class: Some(cls),
                },
                graph,
                scope_attenuated_witnesses: scope_attenuated,
                cross_class_group_conflict: false,
            };
        }
        return ProvenanceDeltaOutput {
            delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph,
            scope_attenuated_witnesses: scope_attenuated,
            cross_class_group_conflict: false,
        };
    }

    // Best and runner-up class across normalized `PhysicalOccurrenceGroup` weights
    let mut best_k = 0usize;
    let mut second_k = 1usize;
    if class_support[1] > class_support[0] {
        best_k = 1;
        second_k = 0;
    }
    for k in 2..4 {
        if class_support[k] > class_support[best_k] {
            second_k = best_k;
            best_k = k;
        } else if class_support[k] > class_support[second_k] {
            second_k = k;
        }
    }
    let best_sup = class_support[best_k];
    let second_sup = class_support[second_k];
    let total_sup: f64 = class_support.iter().sum::<f64>() + ooo_witness_weight;
    let best_cls = EntityClass::from_index(best_k);
    let best_share = if total_sup > 0.0 {
        best_sup / total_sup
    } else {
        0.0
    };

    // Detect cross-class competition inside any physical occurrence group supporting `best_k`
    let cross_class_group_conflict = graph.groups.iter().any(|grp| {
        if !grp.has_cross_class_competition || grp.effective_class_weights[best_k] <= 0.0 {
            return false;
        }
        let best_in_grp = grp.effective_class_weights[best_k];
        let other_max = (0..4)
            .filter(|&k| k != best_k)
            .map(|k| grp.effective_class_weights[k])
            .fold(grp.effective_ooo_weight, f64::max);
        other_max >= cfg.conflict_ratio * best_in_grp
    });

    // Under `ScopeConditionedRetention`, check if same-section witnesses unanimously agree with
    // strong support while the conflict comes solely from an older section.
    let same_section_overrides_cross_conflict =
        if scope_policy == ScopeRetentionPolicy::ScopeConditionedRetention {
            let mut same_sec_by_class = [0.0f64; 4];
            let mut same_sec_ooo = 0.0f64;
            for grp in &graph.groups {
                if grp
                    .members
                    .iter()
                    .any(|m| m.mention.scope.section_id == target.section_id)
                {
                    for k in 0..4 {
                        same_sec_by_class[k] += grp.effective_class_weights[k];
                    }
                    same_sec_ooo += grp.effective_ooo_weight;
                }
            }
            let same_best = same_sec_by_class[best_k];
            let same_other = (0..4)
                .filter(|&k| k != best_k)
                .map(|k| same_sec_by_class[k])
                .fold(same_sec_ooo, f64::max);
            same_best >= cfg.single_reliable_floor && same_other == 0.0
        } else {
            false
        };

    // Bucket-level competing hypotheses check (from `DR6`/`DR7`)
    let mut hyp_sums: Vec<(BindingHypothesis, f64, f64)> = bundle
        .competing_hypotheses
        .iter()
        .filter(|h| h.max_cw >= 0.45)
        .map(|h| (h.hypothesis, h.sum_cw, h.max_cw))
        .collect();
    hyp_sums.sort_by(|a, b| b.1.total_cmp(&a.1));
    let bucket_competing_conflict = scope_policy != ScopeRetentionPolicy::GlobalResetOnSection
        && !same_section_overrides_cross_conflict
        && hyp_sums.len() > 1
        && hyp_sums[1].1 >= cfg.conflict_ratio * hyp_sums[0].1
        && hyp_sums[1].2 >= 0.55;
    let strict_aq7_conflict = bundle.has_aq7_conflict
        && !same_section_overrides_cross_conflict
        && (second_sup > 0.0 || (hyp_sums.len() > 1 && hyp_sums[1].1 >= 0.30 * hyp_sums[0].1));

    let has_local_conflict = (!same_section_overrides_cross_conflict
        && ((second_sup > 0.0 && second_sup >= cfg.conflict_ratio * best_sup)
            || (ooo_witness_weight >= cfg.conflict_ratio * best_sup)
            || cross_class_group_conflict))
        || bucket_competing_conflict
        || (cfg.policy == SelectivePolicy::Sp4CompetingAbstention && strict_aq7_conflict);

    // SP2: Strongest single hypothesis
    if cfg.policy == SelectivePolicy::Sp2Strongest {
        let best_h = graph
            .hypotheses
            .iter()
            .filter(|h| matches!(h.disposition, RecognitionDisposition::EntityTyped(c) if c.index() < 4))
            .max_by(|a, b| a.raw_weight.total_cmp(&b.raw_weight));
        let Some(bh) = best_h else {
            return ProvenanceDeltaOutput {
                delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
                graph,
                scope_attenuated_witnesses: scope_attenuated,
                cross_class_group_conflict,
            };
        };
        if bh.raw_weight < cfg.theta_strong {
            return ProvenanceDeltaOutput {
                delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
                graph,
                scope_attenuated_witnesses: scope_attenuated,
                cross_class_group_conflict,
            };
        }
        let RecognitionDisposition::EntityTyped(cls) = bh.disposition else {
            unreachable!()
        };
        let need = if target.frozen_disposition == RecognitionDisposition::EntityTypeUnknown {
            1.0
        } else {
            0.5
        };
        let g = (bh.raw_weight * need * regime.gain_scale).clamp(0.0, 1.0);
        if g <= 0.0 {
            return ProvenanceDeltaOutput {
                delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
                graph,
                scope_attenuated_witnesses: scope_attenuated,
                cross_class_group_conflict,
            };
        }
        let mut dz_t = [0.0; 4];
        for k in 0..4 {
            dz_t[k] = if k == cls.index() {
                cfg.alpha_type * g
            } else {
                -0.33 * cfg.alpha_type * g
            };
        }
        let dz_e = if can_rescue_admission {
            cfg.alpha_exist * g
        } else {
            0.0
        };
        return ProvenanceDeltaOutput {
            delta: CandidateCorrectionDelta {
                cand_idx: target.cand_idx,
                g_entity: g,
                delta_z_e: dz_e,
                delta_z_t: dz_t,
                delta_z_u: 0.0,
                witness_count_read: read_cnt,
                witness_count_used: 1,
                abstained_conflict: false,
                preserved_frozen: false,
                factor_summary: Some(WitnessFactorScores {
                    c_w: bh.reliability_cw,
                    r_tw: bh.rel_strength_rtw * bh.recency_weight,
                    i_tw: need,
                    a_tw: 0.85,
                }),
                dominant_witness_class: Some(cls),
            },
            graph,
            scope_attenuated_witnesses: scope_attenuated,
            cross_class_group_conflict,
        };
    }

    let is_deferred = target.frozen_disposition == RecognitionDisposition::EntityTypeUnknown;
    let is_frozen_typed = matches!(target.frozen_disposition, RecognitionDisposition::EntityTyped(_));
    let is_frozen_confident = is_frozen_typed
        && (target.best_type_prob >= (cfg.preserve_tp_floor + regime.preserve_floor_shift)
            || target.type_margin() >= cfg.preserve_margin_floor);

    let indep_best = indep_counts[best_k];
    let multi_ok = indep_best >= (cfg.min_agree_witnesses as f64 - 1e-9);
    let single_uncontested_exact_ok = indep_best >= 1.0 - 1e-9
        && class_has_exact_or_alias[best_k]
        && class_max_cw[best_k] >= cfg.single_reliable_floor;

    match cfg.policy {
        SelectivePolicy::Sp3ConfidenceWeighted => {
            if best_sup < cfg.theta_strong * 0.75 {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict,
                };
            }
        }
        SelectivePolicy::Sp4CompetingAbstention => {
            if has_local_conflict {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, true, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict,
                };
            }
            if is_frozen_confident {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict,
                };
            }
        }
        SelectivePolicy::Sp5MultiWitnessAgreement => {
            if has_local_conflict {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, true, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict,
                };
            }
            if !multi_ok && !single_uncontested_exact_ok {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict,
                };
            }
            if is_frozen_confident {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict,
                };
            }
        }
        SelectivePolicy::Sp6ContradictoryCorrection => {
            if has_local_conflict {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, true, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict,
                };
            }
            if !is_deferred && !can_rescue_admission {
                if target.best_type == best_cls
                    || target.best_type_prob >= cfg.override_tp_cap
                    || best_share < 0.80
                    || class_max_cw[best_k] < 0.65
                {
                    return ProvenanceDeltaOutput {
                        delta: CandidateCorrectionDelta::zero(
                            target.cand_idx,
                            read_cnt,
                            false,
                            true,
                        ),
                        graph,
                        scope_attenuated_witnesses: scope_attenuated,
                        cross_class_group_conflict,
                    };
                }
            }
        }
        SelectivePolicy::Sp7SelectivePreservation => {
            if has_local_conflict {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, true, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict,
                };
            }
            let corroboration_ok = if regime.require_strict_corroboration {
                multi_ok || single_uncontested_exact_ok
            } else {
                multi_ok
                    || (indep_best >= 1.0 - 1e-9
                        && class_has_exact_or_alias[best_k]
                        && class_max_cw[best_k] >= 0.58)
                    || (best_sup >= cfg.theta_strong)
            };
            if !corroboration_ok {
                return ProvenanceDeltaOutput {
                    delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
                    graph,
                    scope_attenuated_witnesses: scope_attenuated,
                    cross_class_group_conflict,
                };
            }
            if is_frozen_confident {
                let can_contradictory_override = cfg.enable_contradictory_override
                    && target.best_type != best_cls
                    && target.best_type_prob < cfg.override_tp_cap
                    && indep_best >= 2.0 - 1e-9
                    && best_share >= 0.85
                    && class_max_cw[best_k] >= 0.70;
                if !can_contradictory_override {
                    return ProvenanceDeltaOutput {
                        delta: CandidateCorrectionDelta::zero(
                            target.cand_idx,
                            read_cnt,
                            false,
                            true,
                        ),
                        graph,
                        scope_attenuated_witnesses: scope_attenuated,
                        cross_class_group_conflict,
                    };
                }
            }
        }
        SelectivePolicy::Sp0None | SelectivePolicy::Sp1NaiveNearest | SelectivePolicy::Sp2Strongest => {
            unreachable!()
        }
    }

    let eff_count_denom = indep_best.max(1.0);
    let mean_cw = class_support[best_k] / eff_count_denom;
    let need = if is_deferred || can_rescue_admission {
        1.0
    } else if target.best_type != best_cls {
        (1.0 - target.best_type_prob * 0.65).clamp(0.35, 1.0)
    } else {
        0.5
    };
    let multi_boost = (1.0 + 0.15 * (indep_best - 1.0).max(0.0)).min(1.35);
    let g_entity = (mean_cw * best_share * need * multi_boost * regime.gain_scale).clamp(0.0, 1.0);
    if g_entity <= 1e-12 {
        return ProvenanceDeltaOutput {
            delta: CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph,
            scope_attenuated_witnesses: scope_attenuated,
            cross_class_group_conflict,
        };
    }

    let mut dz_t = [0.0; 4];
    for k in 0..4 {
        let p_mem_k = if total_sup > 0.0 {
            class_support[k] / total_sup
        } else {
            0.25
        };
        dz_t[k] = cfg.alpha_type * g_entity * (p_mem_k - 0.25);
    }
    let dz_e = if can_rescue_admission
        && class_has_exact_or_alias[best_k]
        && class_max_cw[best_k] >= 0.68
    {
        cfg.alpha_exist * g_entity
    } else {
        0.0
    };

    let used_groups = indep_best.round().max(1.0) as usize;
    ProvenanceDeltaOutput {
        delta: CandidateCorrectionDelta {
            cand_idx: target.cand_idx,
            g_entity,
            delta_z_e: dz_e,
            delta_z_t: dz_t,
            delta_z_u: 0.0,
            witness_count_read: read_cnt,
            witness_count_used: used_groups,
            abstained_conflict: false,
            preserved_frozen: false,
            factor_summary: Some(WitnessFactorScores {
                c_w: class_max_cw[best_k],
                r_tw: best_share,
                i_tw: need,
                a_tw: if is_deferred || target.best_type == best_cls {
                    1.0
                } else {
                    -0.6
                },
            }),
            dominant_witness_class: Some(best_cls),
        },
        graph,
        scope_attenuated_witnesses: scope_attenuated,
        cross_class_group_conflict,
    }
}

/// Deterministic SHA-256 hash over the entire observable state of `ExactWitnessRegister`.
/// Used in `IE13` to verify bitwise read-only invariance across repeated `&self` reads.
pub fn register_state_sha256(reg: &ExactWitnessRegister) -> String {
    let mut buf = Vec::with_capacity(4096);
    buf.extend_from_slice(&reg.next_write_seq.to_le_bytes());
    buf.extend_from_slice(&(reg.eviction_count as u64).to_le_bytes());
    buf.extend_from_slice(&(reg.heap_alloc_count as u64).to_le_bytes());
    buf.extend_from_slice(&(reg.realloc_count as u64).to_le_bytes());
    buf.extend_from_slice(&(reg.peak_allocated_bytes as u64).to_le_bytes());

    buf.extend_from_slice(&(reg.buckets.len() as u64).to_le_bytes());
    for (k, b) in &reg.buckets {
        buf.extend_from_slice(&(k.len() as u64).to_le_bytes());
        buf.extend_from_slice(k.as_bytes());
        buf.extend_from_slice(&(b.total_written as u64).to_le_bytes());
        buf.extend_from_slice(&(b.total_evicted as u64).to_le_bytes());
        buf.extend_from_slice(&(b.witnesses.len() as u64).to_le_bytes());
        for w in &b.witnesses {
            buf.extend_from_slice(&(w.cand_idx as u64).to_le_bytes());
            buf.extend_from_slice(&w.start_byte.to_le_bytes());
            buf.extend_from_slice(&w.end_byte.to_le_bytes());
            buf.extend_from_slice(&w.sentence_id.to_le_bytes());
            buf.extend_from_slice(&w.paragraph_id.to_le_bytes());
            buf.extend_from_slice(&w.section_id.to_le_bytes());
            buf.extend_from_slice(&w.frozen_q.to_bits().to_le_bytes());
            buf.extend_from_slice(&w.reliability_cw.to_bits().to_le_bytes());
            buf.extend_from_slice(&w.write_seq.to_le_bytes());
            let dtag: u8 = match w.frozen_disposition {
                RecognitionDisposition::NonEntity => 0,
                RecognitionDisposition::EntityAdmissionUnresolved => 1,
                RecognitionDisposition::EntityOutOfOntology => 2,
                RecognitionDisposition::EntityTypeUnknown => 3,
                RecognitionDisposition::EntityTypeUnsupported => 4,
                RecognitionDisposition::EntityTyped(c) => 10 + (c.index() as u8),
            };
            buf.push(dtag);
        }
        buf.extend_from_slice(&(b.hypotheses.len() as u64).to_le_bytes());
        for h in &b.hypotheses {
            buf.extend_from_slice(&(h.count as u64).to_le_bytes());
            buf.extend_from_slice(&h.max_cw.to_bits().to_le_bytes());
            buf.extend_from_slice(&h.sum_cw.to_bits().to_le_bytes());
            buf.extend_from_slice(&h.latest_sentence_id.to_le_bytes());
        }
    }

    buf.extend_from_slice(&(reg.by_cand_idx.len() as u64).to_le_bytes());
    for (&ci, w) in &reg.by_cand_idx {
        buf.extend_from_slice(&(ci as u64).to_le_bytes());
        buf.extend_from_slice(&w.write_seq.to_le_bytes());
    }

    buf.extend_from_slice(&(reg.doc_stats.total_admitted as u64).to_le_bytes());
    for cnt in reg.doc_stats.class_counts {
        buf.extend_from_slice(&(cnt as u64).to_le_bytes());
    }
    let acc = reg.memory_accounting();
    buf.extend_from_slice(&(acc.total_allocated_bytes as u64).to_le_bytes());
    buf.extend_from_slice(&(acc.active_keys as u64).to_le_bytes());
    buf.extend_from_slice(&(acc.active_witnesses as u64).to_le_bytes());

    sha256::digest_hex(&buf)
}

/// Per-document integrity telemetry emitted by `execute_document_with_integrity`.
#[derive(Clone, Debug, Default)]
pub struct IntegrityDocTelemetry {
    pub total_nonempty_bundles: usize,
    pub bundles_with_any_overlap: usize,
    pub bundles_with_same_class_overlap: usize,
    pub bundles_with_cross_class_overlap: usize,
    pub identical_span_cross_class_pairs: usize,
    pub partial_crossing_cross_class_pairs: usize,
    pub title_alias_cross_class_pairs: usize,
    pub same_class_containment_pairs: usize,
    pub genuine_nested_containment_pairs: usize,
    pub groups_exceeding_unit_raw_weight: usize,
    pub doc_containment_relations_count: usize,
    pub doc_genuine_nested_entities_count: usize,
    pub section_resets_performed: usize,
    pub scope_attenuated_witnesses: usize,
    pub provenance_abstained_conflict_count: usize,
    pub cross_class_group_conflict_count: usize,
    pub phase_b_vs_c_decision_diffs: usize,
    pub zero_evidence_ok: bool,
    pub unit_weight_invariant_ok: bool,
    pub causal_violations: usize,
    pub self_overlap_violations: usize,
    pub peak_accounting: RegisterMemoryAccounting,
    pub post_release_accounting: RegisterMemoryAccounting,
    pub regime_telemetry: ObservableRegimeTelemetry,
    pub regime_modulation: RegimeModulation,
}

/// Complete document output from Stage C2 integrity execution.
#[derive(Clone, Debug)]
pub struct IntegrityDocumentOutput {
    pub doc_id: String,
    pub post_candidates: Vec<PostCorrectionCandidate>,
    pub telemetry: IntegrityDocTelemetry,
}

/// Execute a single `OperationalDocument` through the Stage C2 integrity-upgraded pipeline
/// (`PhysicalOccurrenceGroup` + `ScopeRetentionPolicy` + strict generation binding + zero-leakage release).
#[allow(clippy::too_many_arguments)]
pub fn execute_document_with_integrity(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    use_deferral: bool,
    reg_cfg: RegisterConfig,
    sel_cfg: EligibilityConfig,
    regime_policy: RegimePolicy,
    scope_policy: ScopeRetentionPolicy,
    expected_gen_id: &str,
    expected_gen_sha256: &str,
    use_provenance_grouping: bool,
    compare_against_phase_b: bool,
) -> Result<IntegrityDocumentOutput, LifecycleViolation> {
    if doc.generation_id != expected_gen_id || doc.generation_sha256 != expected_gen_sha256 {
        return Err(LifecycleViolation::GenerationMismatch {
            expected_id: expected_gen_id.to_string(),
            actual_id: doc.generation_id.clone(),
            expected_sha256: expected_gen_sha256.to_string(),
            actual_sha256: doc.generation_sha256.clone(),
        });
    }

    let (regime_telemetry, regime_modulation) = evaluate_regime_hook(regime_policy, doc);
    let (rels, _) = acquire_witness_relationships_fast(
        doc,
        &reg_cfg.acq_cfg,
        reg_cfg.min_witness_q,
        sel_cfg.enable_admission_rescue,
    );

    let mut reg = ExactWitnessRegister::new(reg_cfg);
    reg.load_relationships_move(rels);

    let mut tel = IntegrityDocTelemetry {
        zero_evidence_ok: true,
        unit_weight_invariant_ok: true,
        regime_telemetry,
        regime_modulation,
        ..Default::default()
    };

    let doc_containments = analyze_document_containment(doc);
    tel.doc_containment_relations_count = doc_containments.len();
    tel.doc_genuine_nested_entities_count = doc_containments
        .iter()
        .filter(|r| !r.is_title_prefix_alias)
        .count();

    let n = doc.candidates.len();
    let mut deltas = Vec::with_capacity(n);
    let mut phase_b_deltas: Vec<CandidateCorrectionDelta> = if compare_against_phase_b {
        Vec::with_capacity(n)
    } else {
        Vec::new()
    };

    let evaluate_candidate =
        |cand: &OperationalCandidate,
         reg_ref: &ExactWitnessRegister,
         tel_ref: &mut IntegrityDocTelemetry,
         deltas_out: &mut Vec<CandidateCorrectionDelta>,
         pb_out: &mut Vec<CandidateCorrectionDelta>|
         -> Result<(), LifecycleViolation> {
            if !cand.admitted_post_bc1 && !sel_cfg.enable_admission_rescue {
                let z = CandidateCorrectionDelta::zero(cand.cand_idx, 0, false, false);
                deltas_out.push(z.clone());
                if compare_against_phase_b {
                    pb_out.push(z);
                }
                return Ok(());
            }

            let bundle = reg_ref.read_eligible_witnesses(cand);
            for rw in &bundle.witnesses {
                if rw.witness.cand_idx == cand.cand_idx
                    || rw.witness.overlaps_span(cand.start_byte, cand.end_byte)
                {
                    tel_ref.self_overlap_violations += 1;
                    return Err(LifecycleViolation::SelfOrOverlapWitnessLeak {
                        target_cand_idx: cand.cand_idx,
                        witness_cand_idx: rw.witness.cand_idx,
                    });
                }
                if reg_cfg.mode == ExecutionMode::CausalPrefixOnly
                    && rw.witness.end_byte > cand.start_byte
                {
                    tel_ref.causal_violations += 1;
                    return Err(LifecycleViolation::CausalOrderingViolation {
                        target_cand_idx: cand.cand_idx,
                        witness_cand_idx: rw.witness.cand_idx,
                    });
                }
            }

            let prov = compute_candidate_delta_with_provenance(
                cand,
                &bundle,
                &sel_cfg,
                &regime_modulation,
                scope_policy,
            );
            if !bundle.witnesses.is_empty() {
                tel_ref.total_nonempty_bundles += 1;
                let g = &prov.graph;
                let any_ov = g.duplicate_pair_count
                    + g.partial_overlap_pair_count
                    + g.title_alias_pair_count
                    + g.same_class_containment_pair_count
                    + g.genuine_nested_pair_count
                    > 0;
                if any_ov {
                    tel_ref.bundles_with_any_overlap += 1;
                }
                if g.same_class_containment_pair_count > 0
                    || (g.duplicate_pair_count + g.partial_overlap_pair_count + g.title_alias_pair_count
                        > g.cross_class_overlap_pair_count)
                {
                    tel_ref.bundles_with_same_class_overlap += 1;
                }
                if g.cross_class_overlap_pair_count > 0 {
                    tel_ref.bundles_with_cross_class_overlap += 1;
                }
                for dep in &g.dependencies {
                    match dep {
                        EvidenceDependency::DuplicateProposal { a_cand_idx, b_cand_idx } => {
                            let da = g.hypotheses.iter().find(|h| h.cand_idx == *a_cand_idx).map(|h| h.disposition);
                            let db = g.hypotheses.iter().find(|h| h.cand_idx == *b_cand_idx).map(|h| h.disposition);
                            if da != db {
                                tel_ref.identical_span_cross_class_pairs += 1;
                            }
                        }
                        EvidenceDependency::PartialOverlapDependence { a_cand_idx, b_cand_idx } => {
                            let da = g.hypotheses.iter().find(|h| h.cand_idx == *a_cand_idx).map(|h| h.disposition);
                            let db = g.hypotheses.iter().find(|h| h.cand_idx == *b_cand_idx).map(|h| h.disposition);
                            if da != db {
                                tel_ref.partial_crossing_cross_class_pairs += 1;
                            }
                        }
                        EvidenceDependency::TitleAliasOverlapDependence { outer_cand_idx, inner_cand_idx } => {
                            let da = g.hypotheses.iter().find(|h| h.cand_idx == *outer_cand_idx).map(|h| h.disposition);
                            let db = g.hypotheses.iter().find(|h| h.cand_idx == *inner_cand_idx).map(|h| h.disposition);
                            if da != db {
                                tel_ref.title_alias_cross_class_pairs += 1;
                            }
                        }
                        EvidenceDependency::SameClassContainmentDependence { .. } => {
                            tel_ref.same_class_containment_pairs += 1;
                        }
                        EvidenceDependency::StructuralContainmentIndependent { .. } => {
                            tel_ref.genuine_nested_containment_pairs += 1;
                        }
                    }
                }
                tel_ref.groups_exceeding_unit_raw_weight += g.groups_exceeding_unit_raw_weight;
                if !g.groups.iter().all(|grp| grp.satisfies_unit_weight_invariant()) {
                    tel_ref.unit_weight_invariant_ok = false;
                }
            }
            tel_ref.scope_attenuated_witnesses += prov.scope_attenuated_witnesses;
            if prov.cross_class_group_conflict {
                tel_ref.cross_class_group_conflict_count += 1;
            }
            if prov.delta.abstained_conflict {
                tel_ref.provenance_abstained_conflict_count += 1;
            }

            let pb_delta = if !use_provenance_grouping || compare_against_phase_b {
                Some(compute_candidate_delta(cand, &bundle, &sel_cfg, &regime_modulation))
            } else {
                None
            };

            let chosen = if use_provenance_grouping {
                prov.delta
            } else {
                pb_delta.clone().unwrap()
            };
            if !chosen.satisfies_zero_evidence_invariant() {
                tel_ref.zero_evidence_ok = false;
                return Err(LifecycleViolation::ZeroEvidenceInvariantViolated {
                    cand_idx: cand.cand_idx,
                });
            }
            deltas_out.push(chosen);
            if compare_against_phase_b {
                pb_out.push(pb_delta.unwrap());
            }
            Ok(())
        };

    match reg_cfg.mode {
        ExecutionMode::CausalPrefixOnly => {
            let mut cur_section: Option<u32> = None;
            for cand in &doc.candidates {
                if scope_policy == ScopeRetentionPolicy::GlobalResetOnSection {
                    if let Some(prev_sec) = cur_section {
                        if cand.section_id != prev_sec {
                            // Hard-reset witnesses on section transition while keeping rels index
                            reg.buckets.clear();
                            reg.by_cand_idx.clear();
                            reg.doc_stats = Default::default();
                            tel.section_resets_performed += 1;
                        }
                    }
                    cur_section = Some(cand.section_id);
                }
                evaluate_candidate(cand, &reg, &mut tel, &mut deltas, &mut phase_b_deltas)?;
                // Strictly write frozen Pass-1 candidate AFTER evaluating target (IE16)
                reg.write_frozen_witness(cand);
            }
        }
        ExecutionMode::OfflineSymmetric => {
            for cand in &doc.candidates {
                reg.write_frozen_witness(cand);
            }
            let mut prev_sec: Option<u32> = None;
            for cand in &doc.candidates {
                if scope_policy == ScopeRetentionPolicy::GlobalResetOnSection {
                    if let Some(ps) = prev_sec {
                        if cand.section_id != ps {
                            tel.section_resets_performed += 1;
                        }
                    }
                    prev_sec = Some(cand.section_id);
                }
                evaluate_candidate(cand, &reg, &mut tel, &mut deltas, &mut phase_b_deltas)?;
            }
        }
    }

    let post_candidates = finalize_post_correction_decisions(&doc.candidates, &deltas, cap, use_deferral);
    if compare_against_phase_b {
        let pb_post = finalize_post_correction_decisions(&doc.candidates, &phase_b_deltas, cap, use_deferral);
        for (a, b) in post_candidates.iter().zip(pb_post.iter()) {
            if a.post_disposition != b.post_disposition {
                tel.phase_b_vs_c_decision_diffs += 1;
            }
        }
    }

    tel.peak_accounting = reg.memory_accounting();
    reg.clear();
    tel.post_release_accounting = reg.memory_accounting();
    if tel.post_release_accounting.active_keys != 0
        || tel.post_release_accounting.active_witnesses != 0
    {
        return Err(LifecycleViolation::CrossDocumentLeakageOnRelease {
            remaining_keys: tel.post_release_accounting.active_keys,
            remaining_witnesses: tel.post_release_accounting.active_witnesses,
        });
    }

    Ok(IntegrityDocumentOutput {
        doc_id: doc.doc_id.clone(),
        post_candidates,
        telemetry: tel,
    })
}

// =================================================================================================
// SECTION 12.3: BOUNDED CONTROLLED CORRUPTION INJECTION HARNESS (6 CHANNELS x 5 RATES)
// =================================================================================================

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum CorruptionChannel {
    IncorrectValues,
    IncorrectRelationships,
    DuplicatedEvidence,
    MisleadingConfidence,
    IncorrectScopeAssignment,
    ObservationOrderPermutation,
}

impl CorruptionChannel {
    pub const ALL: [Self; 6] = [
        Self::IncorrectValues,
        Self::IncorrectRelationships,
        Self::DuplicatedEvidence,
        Self::MisleadingConfidence,
        Self::IncorrectScopeAssignment,
        Self::ObservationOrderPermutation,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::IncorrectValues => "INCORRECT_VALUES",
            Self::IncorrectRelationships => "INCORRECT_RELATIONSHIPS",
            Self::DuplicatedEvidence => "DUPLICATED_EVIDENCE",
            Self::MisleadingConfidence => "MISLEADING_CONFIDENCE",
            Self::IncorrectScopeAssignment => "INCORRECT_SCOPE_ASSIGNMENT",
            Self::ObservationOrderPermutation => "OBSERVATION_ORDER_PERMUTATION",
        }
    }
}

pub const CORRUPTION_RATES_PCT: [u32; 5] = [0, 5, 10, 20, 35];

#[derive(Clone, Copy, Debug)]
pub struct CorruptionConfig {
    pub channel: CorruptionChannel,
    /// Corruption rate in `[0.0, 1.0]` (e.g., `0.00`, `0.05`, `0.10`, `0.20`, `0.35`).
    pub rate: f64,
    pub seed: u64,
}

#[inline]
fn splitmix64(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

#[inline]
fn next_unit_f64(state: &mut u64) -> f64 {
    ((splitmix64(state) >> 11) as f64) * (1.0 / ((1u64 << 53) as f64))
}

/// Evaluate a document under a bounded controlled corruption channel on memory witness
/// acquisition/storage/reading while keeping each target's own frozen Pass-1 scores untouched!
///
/// This cleanly separates:
/// - `E_init`: initial frozen `DVRVGEN2` recognition error (unmodified baseline)
/// - `D_prop`: memory-induced propagation damage caused by the corrupted experience channel.
#[allow(clippy::too_many_arguments)]
pub fn execute_document_under_corruption(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    use_deferral: bool,
    reg_cfg: RegisterConfig,
    sel_cfg: EligibilityConfig,
    regime_policy: RegimePolicy,
    scope_policy: ScopeRetentionPolicy,
    use_provenance_grouping: bool,
    corr: CorruptionConfig,
) -> Vec<PostCorrectionCandidate> {
    let (_, regime_modulation) = evaluate_regime_hook(regime_policy, doc);
    let mut rng = corr.seed
        ^ ((corr.channel as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15))
        ^ ((corr.rate.to_bits()).wrapping_mul(0xBF58_476D_1CE4_E5B9));

    // Build corrupted witness view (strictly separate from the clean target `doc.candidates`)
    let mut witness_cands: Vec<OperationalCandidate> = doc.candidates.clone();
    if corr.rate > 0.0 {
        match corr.channel {
            CorruptionChannel::IncorrectValues => {
                for wc in &mut witness_cands {
                    if let RecognitionDisposition::EntityTyped(cls) = wc.frozen_disposition {
                        if cls.index() < 4 && next_unit_f64(&mut rng) < corr.rate {
                            let wrong = EntityClass::from_index((cls.index() + 1) % 4);
                            wc.best_type = wrong;
                            wc.frozen_disposition = RecognitionDisposition::EntityTyped(wrong);
                        }
                    }
                }
            }
            CorruptionChannel::MisleadingConfidence => {
                for wc in &mut witness_cands {
                    if wc.admitted_post_bc1 && next_unit_f64(&mut rng) < corr.rate {
                        // Inflate low-reliability or mistyped witness confidence to misleadingly high 0.96
                        if let RecognitionDisposition::EntityTyped(cls) = wc.frozen_disposition {
                            if cls.index() < 4 {
                                let wrong = EntityClass::from_index((cls.index() + 2) % 4);
                                wc.best_type = wrong;
                                wc.frozen_disposition = RecognitionDisposition::EntityTyped(wrong);
                                wc.q = 0.96;
                                wc.best_type_prob = 0.96;
                                wc.second_type_prob = 0.02;
                            }
                        }
                    }
                }
            }
            CorruptionChannel::IncorrectScopeAssignment => {
                let max_sec = doc
                    .candidates
                    .iter()
                    .map(|c| c.section_id)
                    .max()
                    .unwrap_or(0)
                    .max(2);
                let max_sent = doc
                    .candidates
                    .iter()
                    .map(|c| c.sentence_id)
                    .max()
                    .unwrap_or(0)
                    .max(5);
                for wc in &mut witness_cands {
                    if wc.admitted_post_bc1 && next_unit_f64(&mut rng) < corr.rate {
                        wc.section_id = (wc.section_id + 1) % (max_sec + 1);
                        wc.paragraph_id = wc.paragraph_id.wrapping_add(3);
                        wc.sentence_id = (splitmix64(&mut rng) as u32) % (max_sent + 1);
                    }
                }
            }
            _ => {}
        }
    }

    let (mut rels, _) = acquire_witness_relationships_fast(
        doc,
        &reg_cfg.acq_cfg,
        reg_cfg.min_witness_q,
        sel_cfg.enable_admission_rescue,
    );

    // Channel 2: IncorrectRelationships — inject spurious cross-entity edges
    if corr.channel == CorruptionChannel::IncorrectRelationships && corr.rate > 0.0 {
        let valid_srcs: Vec<usize> = witness_cands
            .iter()
            .filter(|c| {
                c.admitted_post_bc1
                    && c.q >= reg_cfg.min_witness_q
                    && matches!(c.frozen_disposition, RecognitionDisposition::EntityTyped(_))
            })
            .map(|c| c.cand_idx)
            .collect();
        if valid_srcs.len() >= 2 {
            let mut next_rel_id = rels.len() as u64 + 100_000;
            for tgt in &doc.candidates {
                if !tgt.admitted_post_bc1 {
                    continue;
                }
                if next_unit_f64(&mut rng) < corr.rate {
                    let pick = valid_srcs[(splitmix64(&mut rng) as usize) % valid_srcs.len()];
                    let sc = &witness_cands[pick];
                    if pick != tgt.cand_idx
                        && !sc.overlaps(tgt)
                        && (reg_cfg.mode != ExecutionMode::CausalPrefixOnly
                            || sc.end_byte <= tgt.start_byte)
                    {
                        rels.push(OperationalRelationship {
                            rel_id: next_rel_id,
                            source_cand_idx: pick,
                            target_cand_idx: tgt.cand_idx,
                            rule: AcquisitionRule::Aq2ExplicitAlias,
                            origin: RelationshipOrigin::SurnameSuffixPattern,
                            authority_class: OperationalAuthorityClass::DeterministicPatternAlias,
                            derivation_rule: "CORRUPTED_SPURIOUS_REL",
                            strength: 0.85,
                            sentence_distance: (sc.sentence_id as isize - tgt.sentence_id as isize)
                                .unsigned_abs(),
                            paragraph_distance: (sc.paragraph_id as isize
                                - tgt.paragraph_id as isize)
                                .unsigned_abs(),
                            causal_for_target: sc.end_byte <= tgt.start_byte,
                            binding_key: format!("corrupt_rel:{}", canonical_surface_key(&sc.surface)),
                        });
                        next_rel_id += 1;
                    }
                }
            }
        }
    }

    let mut reg = ExactWitnessRegister::new(reg_cfg);
    reg.load_relationships_move(rels);

    // Build write order (permuted for Channel 6 `ObservationOrderPermutation`)
    let mut write_order: Vec<usize> = (0..witness_cands.len()).collect();
    if corr.channel == CorruptionChannel::ObservationOrderPermutation && corr.rate > 0.0 {
        let m = write_order.len();
        let swaps = ((m as f64) * corr.rate).ceil() as usize;
        for _ in 0..swaps {
            if m >= 2 {
                let i = (splitmix64(&mut rng) as usize) % m;
                let j = (splitmix64(&mut rng) as usize) % m;
                write_order.swap(i, j);
            }
        }
    }

    let mut deltas = vec![CandidateCorrectionDelta::zero(0, 0, false, false); doc.candidates.len()];

    let mut eval_one = |cand: &OperationalCandidate, reg_ref: &ExactWitnessRegister| {
        if !cand.admitted_post_bc1 && !sel_cfg.enable_admission_rescue {
            return CandidateCorrectionDelta::zero(cand.cand_idx, 0, false, false);
        }
        let mut bundle = reg_ref.read_eligible_witnesses(cand);

        // Channel 3: DuplicatedEvidence — inject duplicate/cross-class overlapping witness copies
        if corr.channel == CorruptionChannel::DuplicatedEvidence
            && corr.rate > 0.0
            && !bundle.witnesses.is_empty()
        {
            let mut extra = Vec::new();
            for rw in &bundle.witnesses {
                if next_unit_f64(&mut rng) < corr.rate {
                    // Duplicate proposal at exact same span (plus competing class on half to test cross-class overlap)
                    let mut dup = rw.clone();
                    dup.witness.cand_idx = dup.witness.cand_idx.wrapping_add(1_000_000);
                    extra.push(dup.clone());
                    if let RecognitionDisposition::EntityTyped(cls) = dup.witness.frozen_disposition {
                        if cls.index() < 4 && (splitmix64(&mut rng) & 1) == 0 {
                            let mut cross_dup = rw.clone();
                            cross_dup.witness.cand_idx =
                                cross_dup.witness.cand_idx.wrapping_add(2_000_000);
                            let alt = EntityClass::from_index((cls.index() + 1) % 4);
                            cross_dup.witness.frozen_best_type = alt;
                            cross_dup.witness.frozen_disposition =
                                RecognitionDisposition::EntityTyped(alt);
                            extra.push(cross_dup);
                        }
                    }
                }
            }
            bundle.witnesses.extend(extra);
        }

        if use_provenance_grouping {
            compute_candidate_delta_with_provenance(
                cand,
                &bundle,
                &sel_cfg,
                &regime_modulation,
                scope_policy,
            )
            .delta
        } else {
            compute_candidate_delta(cand, &bundle, &sel_cfg, &regime_modulation)
        }
    };

    match reg_cfg.mode {
        ExecutionMode::CausalPrefixOnly => {
            for &idx in &write_order {
                let cand = &doc.candidates[idx];
                deltas[idx] = eval_one(cand, &reg);
                reg.write_frozen_witness(&witness_cands[idx]);
            }
        }
        ExecutionMode::OfflineSymmetric => {
            for &idx in &write_order {
                reg.write_frozen_witness(&witness_cands[idx]);
            }
            for cand in &doc.candidates {
                deltas[cand.cand_idx] = eval_one(cand, &reg);
            }
        }
    }

    finalize_post_correction_decisions(&doc.candidates, &deltas, cap, use_deferral)
}

/// Helper to build a synthetic `RetrievedWitness` cleanly for unit tests & controlled fixtures.
pub fn make_retrieved_witness(
    cand_idx: usize,
    start_byte: u32,
    end_byte: u32,
    sentence_id: u32,
    section_id: u32,
    surface: &str,
    disp: RecognitionDisposition,
    cw: f64,
    rel_rule: AcquisitionRule,
    rtw: f64,
) -> RetrievedWitness {
    let bt = match disp {
        RecognitionDisposition::EntityTyped(c) => c,
        _ => EntityClass::Person,
    };
    RetrievedWitness {
        witness: WitnessEntry {
            cand_idx,
            start_byte,
            end_byte,
            sentence_id,
            paragraph_id: section_id,
            section_id,
            surface_key: surface.to_string(),
            frozen_q: cw,
            frozen_u: 0.92,
            frozen_r_probs: [cw, (1.0 - cw) / 3.0, (1.0 - cw) / 3.0, (1.0 - cw) / 3.0],
            frozen_best_type: bt,
            frozen_best_tp: cw,
            frozen_second_tp: (1.0 - cw) / 3.0,
            frozen_disposition: disp,
            reliability_cw: cw,
            write_seq: (cand_idx + 1) as u64,
        },
        rel_rule,
        rel_origin: match rel_rule {
            AcquisitionRule::Aq0ExactSurface => RelationshipOrigin::ExactSurfaceMatch,
            AcquisitionRule::Aq2ExplicitAlias => RelationshipOrigin::SurnameSuffixPattern,
            _ => RelationshipOrigin::CaseFoldedSurfaceMatch,
        },
        derivation_rule: "INTEGRITY_SYNTH_WITNESS",
        rel_strength_rtw: rtw,
        sentence_distance: 1,
        paragraph_distance: 0,
        key_competing_hypotheses: 1,
        recency_weight: 1.0,
    }
}

/// Expose relationship acquisition helper for integrity callers/tests.
pub fn acquire_all_for_integrity(
    doc: &OperationalDocument,
    cfg: &crate::acquisition::AcquisitionConfig,
) -> Vec<OperationalRelationship> {
    acquire_operational_relationships(doc, cfg).0
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeSet;
    use crate::exact_register::{EvictionPolicy, ReadCardinality, RegisterComparator, RetainedCapacity};
    use crate::head_abi::HeadSpecificConfig;
    use crate::lifecycle::{
        DocumentMemorySession, PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
    };

    fn test_cap() -> ComposedCapsule {
        ComposedCapsule {
            name: "TEST_C2".to_string(),
            cfg: HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
            dim_base: 1,
            dim_adm: 1,
            dim_typ: 1,
            dim_onto: 1,
            w_e: vec![0.0],
            b_e: 0.0,
            w_t: vec![[0.0; 4]],
            b_t: [0.0; 4],
            w_u: vec![0.0],
            b_u: 0.0,
            cal_scale: 1.0,
            cal_shift: 0.0,
            tau_exist: 0.24,
            tau_u: 0.50,
            tau_defer: 0.40,
        }
    }

    fn mk_cand(
        idx: usize,
        sb: u32,
        eb: u32,
        sent: u32,
        sec: u32,
        surf: &str,
        disp: RecognitionDisposition,
        q: f64,
        tp: f64,
    ) -> OperationalCandidate {
        let bt = match disp {
            RecognitionDisposition::EntityTyped(c) => c,
            _ => EntityClass::Person,
        };
        let mut r_probs = [(1.0 - tp) / 3.0; 4];
        if bt.index() < 4 {
            r_probs[bt.index()] = tp;
        }
        let mut z_t = [-0.2; 4];
        if bt.index() < 4 {
            z_t[bt.index()] = if tp > 0.5 { 1.4 } else { 0.1 };
        }
        let tok_len = surf.split_whitespace().count().max(1) as u32;
        OperationalCandidate {
            cand_idx: idx,
            start_byte: sb,
            end_byte: eb,
            tok_start: idx as u32 * 4,
            tok_end: idx as u32 * 4 + tok_len,
            sentence_id: sent,
            paragraph_id: sec,
            section_id: sec,
            surface: surf.to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 1.5,
            q,
            z_t,
            r_probs,
            z_u: 2.0,
            u: 0.90,
            best_type: bt,
            best_type_prob: tp,
            second_type_prob: (1.0 - tp) / 3.0,
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: disp,
            feature_digest_u64: idx as u64 + 7,
            base_feat_count: 8,
            rf3_feat_count: 2,
            rf1_feat_count: 2,
        }
    }

    #[test]
    fn ie01_duplicate_witness_does_not_inflate_corroboration() {
        let target = mk_cand(
            10,
            80,
            85,
            3,
            0,
            "Vance",
            RecognitionDisposition::EntityTypeUnknown,
            0.80,
            0.34,
        );
        // 4 duplicate proposals of the EXACT same span [0..5]
        let w_dup: Vec<RetrievedWitness> = (0..4)
            .map(|k| {
                make_retrieved_witness(
                    k,
                    0,
                    5,
                    0,
                    0,
                    "Vance",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.62,
                    AcquisitionRule::Aq0ExactSurface,
                    0.85,
                )
            })
            .collect();
        let bundle = WitnessReadBundle {
            witnesses: w_dup,
            ..Default::default()
        };
        let mut cfg = EligibilityConfig::default_for(SelectivePolicy::Sp5MultiWitnessAgreement);
        cfg.min_agree_witnesses = 2;
        cfg.single_reliable_floor = 0.85; // forces >=2 independent witnesses!
        let regime = RegimeModulation::default();

        let out = compute_candidate_delta_with_provenance(
            &target,
            &bundle,
            &cfg,
            &regime,
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        assert_eq!(out.graph.groups.len(), 1);
        assert!(out.graph.groups[0].satisfies_unit_weight_invariant());
        assert!((out.graph.corroboration.by_class[EntityClass::Person.index()] - 1.0).abs() < 1e-9);
        assert_eq!(out.delta.g_entity, 0.0, "4 duplicate copies must NOT satisfy min_agree=2");

        // Positive control: 2 genuinely disjoint mentions DO satisfy min_agree=2!
        let bundle_2 = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(
                    0,
                    0,
                    5,
                    0,
                    0,
                    "Vance",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.62,
                    AcquisitionRule::Aq0ExactSurface,
                    0.85,
                ),
                make_retrieved_witness(
                    1,
                    30,
                    35,
                    1,
                    0,
                    "Vance",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.62,
                    AcquisitionRule::Aq0ExactSurface,
                    0.85,
                ),
            ],
            ..Default::default()
        };
        let out_2 = compute_candidate_delta_with_provenance(
            &target,
            &bundle_2,
            &cfg,
            &regime,
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        assert_eq!(out_2.graph.groups.len(), 2);
        assert!((out_2.graph.corroboration.by_class[EntityClass::Person.index()] - 2.0).abs() < 1e-9);
        assert!(out_2.delta.g_entity > 0.0, "2 independent mentions MUST rescue target");
    }

    #[test]
    fn ie02_cross_class_overlap_bounded_by_unit_weight_and_abstains() {
        let target = mk_cand(
            10,
            60,
            66,
            2,
            0,
            "Jordan",
            RecognitionDisposition::EntityTypeUnknown,
            0.80,
            0.34,
        );
        // Subcase A: Title-prefix overlap ("Dr. Jordan" [0..10] Person vs "Jordan" [4..10] Place)
        let bundle_title = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(
                    0,
                    0,
                    10,
                    0,
                    0,
                    "Dr. Jordan",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.85,
                    AcquisitionRule::Aq2ExplicitAlias,
                    0.95,
                ),
                make_retrieved_witness(
                    1,
                    4,
                    10,
                    0,
                    0,
                    "Jordan",
                    RecognitionDisposition::EntityTyped(EntityClass::Place),
                    0.80,
                    AcquisitionRule::Aq0ExactSurface,
                    0.95,
                ),
            ],
            ..Default::default()
        };
        let cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
        let out = compute_candidate_delta_with_provenance(
            &target,
            &bundle_title,
            &cfg,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        assert_eq!(out.graph.groups.len(), 1, "Dr. Jordan vs Jordan must form 1 PhysicalOccurrenceGroup");
        let grp = &out.graph.groups[0];
        assert!(grp.raw_total_weight > 1.0, "raw sum exceeded 1.0 before provenance normalization");
        assert!(grp.effective_total_weight <= 1.0, "normalized group total weight must be <= 1.0");
        assert!(grp.satisfies_unit_weight_invariant());
        assert!(grp.has_cross_class_competition);
        assert!(out.cross_class_group_conflict);
        assert!(out.delta.abstained_conflict);
        assert_eq!(out.delta.g_entity, 0.0);

        // Subcase B: Partial crossing overlap ([0..10] Person vs [4..14] Org)
        let bundle_partial = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(
                    0,
                    0,
                    10,
                    0,
                    0,
                    "North York",
                    RecognitionDisposition::EntityTyped(EntityClass::Place),
                    0.82,
                    AcquisitionRule::Aq5SuperEntityRelation,
                    0.90,
                ),
                make_retrieved_witness(
                    1,
                    6,
                    16,
                    0,
                    0,
                    "York Times",
                    RecognitionDisposition::EntityTyped(EntityClass::Org),
                    0.78,
                    AcquisitionRule::Aq5SuperEntityRelation,
                    0.90,
                ),
            ],
            ..Default::default()
        };
        let out_p = compute_candidate_delta_with_provenance(
            &target,
            &bundle_partial,
            &cfg,
            &RegimeModulation::default(),
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        assert_eq!(out_p.graph.groups.len(), 1);
        assert_eq!(out_p.graph.partial_overlap_pair_count, 1);
        assert!(out_p.graph.groups[0].effective_total_weight <= 1.0);
        assert!(out_p.delta.abstained_conflict);
    }

    #[test]
    fn ie03_genuine_nested_entities_never_merged_or_suppressed() {
        assert_eq!(
            classify_span_geometry((4, 18), (4, 12)),
            SpanGeometryRelation::StrictContainment { outer_is_first: true }
        );
        assert!(!is_title_prefix_alias("New York Times", "New York"));
        assert!(is_title_prefix_alias("Dr. Jordan", "Jordan"));

        let text = "The New York Times reported from New York. Later, New York Times cited New York.";
        let c0 = mk_cand(
            0,
            4,
            18,
            0,
            0,
            "New York Times",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.90,
            0.88,
        );
        let c1 = mk_cand(
            1,
            4,
            12,
            0,
            0,
            "New York",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.92,
            0.89,
        );
        let c2 = mk_cand(
            2,
            50,
            64,
            1,
            0,
            "New York Times",
            RecognitionDisposition::EntityTypeUnknown,
            0.85,
            0.34,
        );
        let c3 = mk_cand(
            3,
            71,
            79,
            1,
            0,
            "New York",
            RecognitionDisposition::EntityTypeUnknown,
            0.85,
            0.34,
        );
        let doc = OperationalDocument {
            doc_id: "ie03_nested".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 42), (43, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2, c3],
        };

        let containments = analyze_document_containment(&doc);
        assert_eq!(containments.len(), 1);
        assert!(!containments[0].is_title_prefix_alias);
        assert_eq!(containments[0].outer_surface, "New York Times");
        assert_eq!(containments[0].inner_surface, "New York");

        let out = execute_document_with_integrity(
            &doc,
            &test_cap(),
            true,
            RegisterConfig::for_comparator(
                RegisterComparator::Dr7BoundedMultiWitness,
                ExecutionMode::CausalPrefixOnly,
            ),
            EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .expect("IE03 succeeds");

        // Both nested entities preserved intact, AND recurring targets resolved to their respective classes!
        assert_eq!(
            out.post_candidates[0].post_disposition,
            RecognitionDisposition::EntityTyped(EntityClass::Org)
        );
        assert_eq!(
            out.post_candidates[1].post_disposition,
            RecognitionDisposition::EntityTyped(EntityClass::Place)
        );
        assert_eq!(
            out.post_candidates[2].post_disposition,
            RecognitionDisposition::EntityTyped(EntityClass::Org)
        );
        assert_eq!(
            out.post_candidates[3].post_disposition,
            RecognitionDisposition::EntityTyped(EntityClass::Place)
        );

        // Also check witness-bundle level: genuine nested pair is NOT merged into 1 group!
        let bundle = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(
                    0,
                    4,
                    18,
                    0,
                    0,
                    "New York Times",
                    RecognitionDisposition::EntityTyped(EntityClass::Org),
                    0.85,
                    AcquisitionRule::Aq0ExactSurface,
                    0.95,
                ),
                make_retrieved_witness(
                    1,
                    4,
                    12,
                    0,
                    0,
                    "New York",
                    RecognitionDisposition::EntityTyped(EntityClass::Place),
                    0.85,
                    AcquisitionRule::Aq5SuperEntityRelation,
                    0.65,
                ),
            ],
            ..Default::default()
        };
        let (graph, _) = EvidenceDependencyGraph::from_witness_bundle(
            &doc.candidates[2],
            &bundle,
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        assert_eq!(graph.groups.len(), 2, "Genuine nested entities must stay 2 separate groups");
        assert_eq!(graph.genuine_nested_pair_count, 1);
        assert_eq!(graph.containment_relations.len(), 1);
    }

    #[test]
    fn ie13_ie14_ie15_read_invariance_reset_and_generation_invalidation() {
        let text = "Dr. Vance arrived. Vance spoke.";
        let c0 = mk_cand(
            0,
            0,
            9,
            0,
            0,
            "Dr. Vance",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.90,
            0.86,
        );
        let c1 = mk_cand(
            1,
            19,
            24,
            1,
            0,
            "Vance",
            RecognitionDisposition::EntityTypeUnknown,
            0.80,
            0.34,
        );
        let doc = OperationalDocument {
            doc_id: "doc_a".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 18), (19, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0.clone(), c1.clone()],
        };
        let rels = acquire_all_for_integrity(&doc, &crate::acquisition::AcquisitionConfig::ALL);
        let cfg = RegisterConfig::for_comparator(
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::CausalPrefixOnly,
        );
        let mut reg = ExactWitnessRegister::new(cfg);
        reg.load_relationships(&rels);
        assert!(reg.write_frozen_witness(&c0));

        // IE13: 50 consecutive reads -> bitwise identical SHA-256 & accounting
        let h_before = register_state_sha256(&reg);
        let acc_before = reg.memory_accounting();
        for _ in 0..50 {
            let b = reg.read_eligible_witnesses(&c1);
            assert_eq!(b.witnesses.len(), 1);
        }
        assert_eq!(h_before, register_state_sha256(&reg));
        assert_eq!(acc_before, reg.memory_accounting());

        // IE14: Reset & reuse -> zero cross-doc leakage
        reg.clear();
        let acc_cleared = reg.memory_accounting();
        assert_eq!(acc_cleared.active_keys, 0);
        assert_eq!(acc_cleared.active_witnesses, 0);
        assert_eq!(reg.read_eligible_witnesses(&c1).witnesses.len(), 0);

        // IE15: Generation change fails closed
        let mut bad_doc = doc.clone();
        bad_doc.generation_id = "DVRVGEN_OLD".to_string();
        assert!(matches!(
            DocumentMemorySession::create_document_state(
                &bad_doc,
                cfg,
                PINNED_DVRVGEN2_GENERATION_ID,
                PINNED_DVRVGEN2_SHA256
            ),
            Err(LifecycleViolation::GenerationMismatch { .. })
        ));
    }

    #[test]
    fn ie12_eviction_determinism_under_r2_and_r4() {
        for r_cap in [RetainedCapacity::Two, RetainedCapacity::Four] {
            let mut cfg = RegisterConfig::for_comparator(
                RegisterComparator::Dr7BoundedMultiWitness,
                ExecutionMode::CausalPrefixOnly,
            );
            cfg.retain_r = r_cap;
            cfg.read_k = ReadCardinality::Four;
            cfg.eviction = EvictionPolicy::CompetingPreserving;

            let classes = [
                EntityClass::Org,
                EntityClass::Org,
                EntityClass::Place,
                EntityClass::Org,
                EntityClass::NamedArtifact,
                EntityClass::Org,
                EntityClass::Place,
                EntityClass::Org,
            ];
            let run_once = || {
                let mut reg = ExactWitnessRegister::new(cfg);
                for (i, &cls) in classes.iter().enumerate() {
                    let c = mk_cand(
                        i,
                        (i as u32) * 10,
                        (i as u32) * 10 + 7,
                        i as u32,
                        0,
                        "Mercury",
                        RecognitionDisposition::EntityTyped(cls),
                        0.85,
                        0.72 + (i as f64) * 0.02,
                    );
                    reg.write_frozen_witness(&c);
                    assert!(reg.buckets["mercury"].witnesses.len() <= r_cap.limit());
                }
                (
                    register_state_sha256(&reg),
                    reg.eviction_count,
                    reg.buckets["mercury"].witnesses.len(),
                    reg.buckets["mercury"]
                        .witnesses
                        .iter()
                        .map(|w| w.frozen_best_type)
                        .collect::<BTreeSet<_>>()
                        .len(),
                )
            };
            let (h1, ev1, len1, distinct1) = run_once();
            let (h2, ev2, len2, distinct2) = run_once();
            assert_eq!(h1, h2, "eviction must be bitwise deterministic");
            assert_eq!(ev1, ev2);
            assert_eq!(ev1, 8 - r_cap.limit());
            assert_eq!(len1, r_cap.limit());
            assert_eq!(len1, len2);
            assert!(distinct1 >= 2, "CompetingPreserving must retain minority classes");
            assert_eq!(distinct1, distinct2);
        }
    }

    #[test]
    fn ie04_ie05_ie06_incorrect_anchors_and_competing_abstention() {
        let confident_target = mk_cand(
            10,
            100,
            108,
            4,
            0,
            "Meridian",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.88,
            0.84,
        );
        let wrong_anchor = make_retrieved_witness(
            0,
            0,
            8,
            0,
            0,
            "Meridian",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.90,
            AcquisitionRule::Aq0ExactSurface,
            1.0,
        );
        let bundle = WitnessReadBundle {
            witnesses: vec![wrong_anchor.clone()],
            ..Default::default()
        };
        let sp1 = EligibilityConfig::default_for(SelectivePolicy::Sp1NaiveNearest);
        let sp7 = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
        let reg_mod = RegimeModulation::default();

        // IE04: SP1 overwrites confident target; SP7 preserves it!
        let d_sp1 = compute_candidate_delta_with_provenance(
            &confident_target,
            &bundle,
            &sp1,
            &reg_mod,
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        let d_sp7 = compute_candidate_delta_with_provenance(
            &confident_target,
            &bundle,
            &sp7,
            &reg_mod,
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        assert!(d_sp1.delta.g_entity > 0.0);
        assert_eq!(d_sp7.delta.g_entity, 0.0);
        assert!(d_sp7.delta.preserved_frozen);

        // IE06: Competing same-surface identities abstain cleanly
        let deferred_target = mk_cand(
            11,
            120,
            126,
            5,
            0,
            "Jordan",
            RecognitionDisposition::EntityTypeUnknown,
            0.82,
            0.34,
        );
        let bundle_conflict = WitnessReadBundle {
            witnesses: vec![
                make_retrieved_witness(
                    0,
                    0,
                    6,
                    0,
                    0,
                    "Jordan",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.86,
                    AcquisitionRule::Aq0ExactSurface,
                    1.0,
                ),
                make_retrieved_witness(
                    1,
                    20,
                    26,
                    1,
                    0,
                    "Jordan",
                    RecognitionDisposition::EntityTyped(EntityClass::Place),
                    0.84,
                    AcquisitionRule::Aq0ExactSurface,
                    1.0,
                ),
            ],
            ..Default::default()
        };
        let d_conf = compute_candidate_delta_with_provenance(
            &deferred_target,
            &bundle_conflict,
            &sp7,
            &reg_mod,
            ScopeRetentionPolicy::CompetingBindingRetention,
        );
        assert!(d_conf.delta.abstained_conflict);
        assert_eq!(d_conf.delta.g_entity, 0.0);
    }

    #[test]
    fn ie09_ie10_ie11_scope_change_vs_identity_change() {
        let cap = test_cap();
        let text = "Aurora Laboratories opened.\n\nSection Two.\n\nAurora Laboratories expanded.";
        let c0 = mk_cand(
            0,
            0,
            19,
            0,
            0,
            "Aurora Laboratories",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.90,
            0.88,
        );
        let c1 = mk_cand(
            1,
            43,
            62,
            2,
            2,
            "Aurora Laboratories",
            RecognitionDisposition::EntityTypeUnknown,
            0.84,
            0.34,
        );
        let doc = OperationalDocument {
            doc_id: "ie10_scope".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 27), (29, 41), (43, text.len() as u32)],
            paragraph_spans: vec![(0, 27), (29, 41), (43, text.len() as u32)],
            section_markers: vec![0, 1, 2],
            tokens: Vec::new(),
            candidates: vec![c0, c1],
        };
        let reg_cfg = RegisterConfig::for_comparator(
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::CausalPrefixOnly,
        );
        let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);

        // IE10: Persistent exact & ScopeConditioned rescue across section break; GlobalReset misses!
        let out_pers = execute_document_with_integrity(
            &doc,
            &cap,
            true,
            reg_cfg,
            sel_cfg,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::PersistentExact,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        let out_reset = execute_document_with_integrity(
            &doc,
            &cap,
            true,
            reg_cfg,
            sel_cfg,
            RegimePolicy::Rg3ContinuousRegimeModulated,
            ScopeRetentionPolicy::GlobalResetOnSection,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        assert_eq!(
            out_pers.post_candidates[1].post_disposition,
            RecognitionDisposition::EntityTyped(EntityClass::Org)
        );
        assert_eq!(
            out_reset.post_candidates[1].post_disposition,
            RecognitionDisposition::EntityTypeUnknown
        );
        assert!(out_reset.telemetry.section_resets_performed >= 1);
    }

    #[test]
    fn ie16_corrected_outputs_never_reenter_witness_register() {
        let text = "Kestrel began. Kestrel grew. Kestrel scaled.";
        let c0 = mk_cand(
            0,
            0,
            7,
            0,
            0,
            "Kestrel",
            RecognitionDisposition::EntityTypeUnknown,
            0.80,
            0.34,
        );
        let c1 = mk_cand(
            1,
            15,
            22,
            1,
            0,
            "Kestrel",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.84,
            0.76,
        );
        let c2 = mk_cand(
            2,
            29,
            36,
            2,
            0,
            "Kestrel",
            RecognitionDisposition::EntityTypeUnknown,
            0.80,
            0.34,
        );
        let doc = OperationalDocument {
            doc_id: "ie16_no_feedback".to_string(),
            generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 14), (15, 28), (29, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0, c1, c2],
        };
        let reg_cfg = RegisterConfig::for_comparator(
            RegisterComparator::Dr7BoundedMultiWitness,
            ExecutionMode::OfflineSymmetric,
        );
        let mut sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp5MultiWitnessAgreement);
        sel_cfg.min_agree_witnesses = 2;
        sel_cfg.single_reliable_floor = 0.95; // 1 frozen witness c1 alone cannot pass!

        let out = execute_document_with_integrity(
            &doc,
            &test_cap(),
            true,
            reg_cfg,
            sel_cfg,
            RegimePolicy::Rg0Unconditioned,
            ScopeRetentionPolicy::CompetingBindingRetention,
            PINNED_DVRVGEN2_GENERATION_ID,
            PINNED_DVRVGEN2_SHA256,
            true,
            false,
        )
        .unwrap();
        // Neither c0 nor c2 can see a Pass-2 corrected version of the other!
        assert_eq!(out.post_candidates[0].delta.witness_count_read, 1);
        assert_eq!(out.post_candidates[2].delta.witness_count_read, 1);
        assert_eq!(out.post_candidates[2].delta.g_entity, 0.0);
    }
}
