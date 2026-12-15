use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PublicationClass {
    ProvisionalObservation,
    VerifiedDocumentaryEvidence,
    GoverningAuthority,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum OperationalDisposition {
    Supported,
    Conflicting,
    Superseded,
    Unresolved,
    VerificationRequired,
    VerificationUnavailable,
}

/// 8-class Semantic Adjudication Taxonomy (OSG-03-G9 Section 08).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SemanticAdjudicationClass {
    SupportedCurrentAssertion,
    ContradictedCurrentAssertion,
    HistoricallyValidAssertion,
    SupersededAssertion,
    ConditionalOrProspectiveAssertion,
    UnresolvedIdentity,
    InsufficientEvidence,
    UnavailableVerification,
}

/// 12 Required Documentary Strata (OSG-03-G9 Section 05).
#[allow(non_camel_case_types)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum DocumentaryStratum {
    A_GroundedNonConflict,
    B_LexicallyReachableConflict,
    C_SemanticIdentityBindingConflict,
    D_ExplicitSupersession,
    E_LegitimateHistoricalSuccession,
    F_DifferentOpsSimilarNames,
    G_ConditionalOrProspective,
    H_TightBudgetStarvation,
    I_LongDocumentConstraint,
    J_SharedLineage,
    K_SilentOmissionNoPublicCue,
    L_UnavailableOrInconclusiveVerification,
}

impl DocumentaryStratum {
    pub fn code(&self) -> &'static str {
        match self {
            Self::A_GroundedNonConflict => "A",
            Self::B_LexicallyReachableConflict => "B",
            Self::C_SemanticIdentityBindingConflict => "C",
            Self::D_ExplicitSupersession => "D",
            Self::E_LegitimateHistoricalSuccession => "E",
            Self::F_DifferentOpsSimilarNames => "F",
            Self::G_ConditionalOrProspective => "G",
            Self::H_TightBudgetStarvation => "H",
            Self::I_LongDocumentConstraint => "I",
            Self::J_SharedLineage => "J",
            Self::K_SilentOmissionNoPublicCue => "K",
            Self::L_UnavailableOrInconclusiveVerification => "L",
        }
    }
}

/// Registered Legal Action Catalog (OSG-03-G9 Section 03 & Section 06).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum LegalActionKind {
    InspectPublicContract,
    RunTempLifecycleOpposition,
    TargetedPublicSpanRead,
    EscalateVerification,
    EmitOperationalDisposition,
    AbstainUnresolved,
    AbstainVerificationUnavailable,
}

/// Complete per-action deterministic information boundary & resource log (AMD-02 & AMD-03).
/// Nondeterministic wall-clock telemetry is kept separate from deterministic semantic hashes (AMD-06).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct InformationBoundaryRecord {
    pub action: LegalActionKind,
    pub permitted_inputs: Vec<String>,
    pub gold_spans_accessed: bool,
    pub hidden_labels_accessed: bool,
    pub bytes_inspected: usize,
    pub tokens_inspected: usize,
    pub tokens_charged: usize,
    pub verification_units_charged: f64,
    pub output_blake3: String,
}

/// Complete deterministic multi-component resource accounting per arm case-slice (AMD-03).
/// Pricing schedule (frozen pre-exposure in AMD-03):
///   total_cost_tokens_equiv =
///       1.00 * provider_invocation_tokens
///     + 1.00 * unique_evidence_tokens_returned
///     + 0.05 * raw_source_tokens_inspected
///     + 0.02 * (index_construction_tokens + candidate_selection_ops)
///     + 0.25 * repeated_acquisition_tokens
///     + 80.0 * verification_units
///     + 2.00 * prg_maintenance_ops
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct DetailedResourceAccounting {
    pub raw_source_bytes_inspected: usize,
    pub raw_source_tokens_inspected: usize,
    pub index_construction_tokens: usize,
    pub candidate_selection_ops: usize,
    pub unique_evidence_tokens_returned: usize,
    pub repeated_acquisition_tokens: usize,
    pub provider_invocation_tokens: usize,
    pub verification_units: f64,
    pub prg_maintenance_ops: usize,
    pub total_cost_tokens_equiv: f64,
}

impl DetailedResourceAccounting {
    pub fn compute_total(&mut self) {
        let total = (self.provider_invocation_tokens as f64) * 1.00
            + (self.unique_evidence_tokens_returned as f64) * 1.00
            + (self.raw_source_tokens_inspected as f64) * 0.05
            + ((self.index_construction_tokens + self.candidate_selection_ops) as f64) * 0.02
            + (self.repeated_acquisition_tokens as f64) * 0.25
            + self.verification_units * 80.0
            + (self.prg_maintenance_ops as f64) * 2.0;
        self.total_cost_tokens_equiv = (total * 100.0).round() / 100.0;
    }
}

/// Non-deterministic runtime & memory telemetry (strictly excluded from semantic BLAKE3 digests per AMD-06).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct ResourceTelemetryRecord {
    pub targeted_read_wall_ms: f64,
    pub e2e_wall_ms: f64,
    pub targeted_read_peak_bytes: usize,
    pub full_system_peak_bytes: usize,
}

/// Seven-stage public visibility & pipeline state per case-slice (Section 06 + AMD-02).
/// Note: raw `source_present` belongs strictly to the evaluator; executable traces report ONLY
/// whether legal observations (`admitted_records` or `TargetedPublicSpanRead`) established visibility!
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SevenStageVisibilityTrace {
    pub legal_observation_visibility_established: bool,
    pub lexical_reachability_estimate: String,
    pub acquired_visibility_tokens: usize,
    pub admitted_visibility_tokens: usize,
    pub extracted_proposal_count: usize,
    pub interpreted_record_count: usize,
    pub operational_disposition: OperationalDisposition,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SpanRef {
    pub side: String,
    pub typed_role: String,
    pub byte_start: usize,
    pub byte_end: usize,
    pub text_blake3: String,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SourceIdentityRevision {
    pub repository_id: String,
    pub source_id: String,
    pub version_id: String,
    pub source_sha256: String,
    pub pair_kind: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MenuVisibilityInfo {
    pub budget_slice: String,
    pub enforced_token_cap: usize,
    pub arm_declared_token_charge: usize,
    pub unique_span_token_spend: usize,
    pub combined_source_tokens: usize,
    pub budget_coverage_ratio: f64,
    pub budget_saturated: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AcquisitionResourceInfo {
    pub menu_p50_ms: f64,
    pub proposer_p50_ms: f64,
    pub e2e_p50_ms: f64,
    pub peak_traced_bytes: usize,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct IndependentReviewSummary {
    pub r1_unsupported: Option<bool>,
    pub r2_unsupported: Option<bool>,
    pub r1_claim_axes: BTreeMap<String, BTreeMap<String, String>>,
    pub r2_claim_axes: BTreeMap<String, BTreeMap<String, String>>,
}

/// Canonical 14-field Authentic Observation Record (`OSG-03` & `OSG-03-G9`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AuthenticObservationRecord {
    pub source_identity_and_revision: SourceIdentityRevision,
    pub exact_documentary_spans: Vec<SpanRef>,
    pub query_and_obligation_identity: String,
    pub provider_and_mechanism_revision: String,
    pub menu_visibility: MenuVisibilityInfo,
    pub observation_and_proposal_identity: String,
    pub assertion_polarity: String,
    pub epistemic_status: String,
    pub lifecycle_status: String,
    pub temporal_applicability: String,
    pub abstention: bool,
    pub acquisition_resources: AcquisitionResourceInfo,
    pub computational_lineage: String,
    pub independent_review_outcomes: IndependentReviewSummary,
    pub publication_class: PublicationClass,
    pub proposition: String,
    pub role: String,
    pub obligations: Vec<String>,
}

impl AuthenticObservationRecord {
    pub fn canonical_leaf_digest(&self) -> String {
        let bytes = serde_json::to_vec(self).expect("canonical observation serialization");
        blake3::hash(&bytes).to_hex().to_string()
    }
}

/// Sealed raw document container: raw `before_text` / `after_text` are PRIVATE fields so
/// `public_obligations` and decision policies CANNOT read raw source text directly without going
/// through `acquisition::execute_legal_targeted_span_acquisition` (compile-time firewall, AMD-02).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SealedRawSources {
    pub(crate) before_text: String,
    pub(crate) after_text: String,
}

impl SealedRawSources {
    pub fn new(before_text: String, after_text: String) -> Self {
        Self {
            before_text,
            after_text,
        }
    }
}

/// Public-only case-slice payload crossing the Public-Information Firewall (Section 06).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PublicDocumentaryCaseSlice {
    pub case_id: String,
    pub family_id: String,
    pub repository_id: String,
    pub pair_kind: String,
    pub commit_before: String,
    pub commit_after: String,
    pub question: String,
    pub subject: String,
    pub scope: String,
    pub budget_slice: String,
    #[serde(flatten)]
    pub(crate) raw_sources: SealedRawSources,
    pub token_cap: usize,
    pub token_charge: usize,
    pub unique_spend: usize,
    pub combined_source_tokens: usize,
    pub verification_channel_available: bool,
    pub records: Vec<AuthenticObservationRecord>,
}

impl PublicDocumentaryCaseSlice {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        case_id: String,
        family_id: String,
        repository_id: String,
        pair_kind: String,
        commit_before: String,
        commit_after: String,
        question: String,
        subject: String,
        scope: String,
        budget_slice: String,
        before_text: String,
        after_text: String,
        token_cap: usize,
        token_charge: usize,
        unique_spend: usize,
        combined_source_tokens: usize,
        verification_channel_available: bool,
        records: Vec<AuthenticObservationRecord>,
    ) -> Self {
        Self {
            case_id,
            family_id,
            repository_id,
            pair_kind,
            commit_before,
            commit_after,
            question,
            subject,
            scope,
            budget_slice,
            raw_sources: SealedRawSources::new(before_text, after_text),
            token_cap,
            token_charge,
            unique_spend,
            combined_source_tokens,
            verification_channel_available,
            records,
        }
    }
}

/// Explicit provenance proof that every public obligation slot originated strictly from
/// task-visible `question` & `subject` before source inspection (AMD-02).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ObligationProvenance {
    pub derived_strictly_from: Vec<String>,
    pub gold_spans_consulted: bool,
    pub hidden_completeness_consulted: bool,
    pub unacquired_raw_source_consulted: bool,
    pub parser_version: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PublicObligationSlot {
    pub slot_id: String,
    pub kind: String,
    pub clause_text: String,
    pub anchor_keywords: Vec<String>,
    pub required_salient_terms: Vec<String>,
    pub matched_term_count: usize,
    pub satisfied_by_admitted_spans: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OperationalCoverageContract {
    pub case_id: String,
    pub family_id: String,
    pub budget_slice: String,
    pub provenance: ObligationProvenance,
    pub source_coverage_ratio: f64,
    pub visible_tokens: usize,
    pub combined_source_tokens: usize,
    pub budget_saturation: f64,
    pub is_budget_saturated: bool,
    pub public_obligation_slots: Vec<PublicObligationSlot>,
    pub explicitly_unresolved_obligations: Vec<String>,
    pub known_abstention: bool,
    pub unknown_completeness: bool,
    pub verification_channel_available: bool,
    pub absence_classified_as_negation: bool,
    pub independent_observation_triggers: Vec<String>,
    pub gold_labels_exposed: bool,
}

pub fn compute_merkle_root(leaves: &[String]) -> String {
    if leaves.is_empty() {
        return blake3::hash(b"osg03g9:empty_merkle_tree").to_hex().to_string();
    }
    let mut layer: Vec<[u8; 32]> = leaves
        .iter()
        .map(|h| *blake3::hash(format!("osg03g9:leaf:{h}").as_bytes()).as_bytes())
        .collect();
    while layer.len() > 1 {
        let mut next = Vec::with_capacity(layer.len().div_ceil(2));
        for pair in layer.chunks(2) {
            let mut hasher = blake3::Hasher::new();
            hasher.update(b"osg03g9:node:");
            hasher.update(&pair[0]);
            if pair.len() == 2 {
                hasher.update(&pair[1]);
            } else {
                hasher.update(&pair[0]);
            }
            next.push(*hasher.finalize().as_bytes());
        }
        layer = next;
    }
    blake3::Hash::from_bytes(layer[0]).to_hex().to_string()
}
