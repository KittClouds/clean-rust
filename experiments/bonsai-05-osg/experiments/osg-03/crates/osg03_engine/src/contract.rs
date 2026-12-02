use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PublicationClass {
    ProvisionalObservation,
    VerifiedDocumentaryEvidence,
    GoverningAuthority,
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

/// Canonical 14-field Authentic Observation Record (`OSG-03-OBSERVATION-CONTRACT-SPEC.json`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AuthenticObservationRecord {
    // 1. Source identity and revision
    pub source_identity_and_revision: SourceIdentityRevision,
    // 2. Exact documentary spans
    pub exact_documentary_spans: Vec<SpanRef>,
    // 3. Query and obligation identity
    pub query_and_obligation_identity: String,
    // 4. Provider and mechanism revision
    pub provider_and_mechanism_revision: String,
    // 5. Menu visibility
    pub menu_visibility: MenuVisibilityInfo,
    // 6. Observation and proposal identity
    pub observation_and_proposal_identity: String,
    // 7. Assertion polarity
    pub assertion_polarity: String,
    // 8. Epistemic status
    pub epistemic_status: String,
    // 9. Lifecycle status
    pub lifecycle_status: String,
    // 10. Temporal applicability
    pub temporal_applicability: String,
    // 11. Abstention
    pub abstention: bool,
    // 12. Acquisition resources
    pub acquisition_resources: AcquisitionResourceInfo,
    // 13. Computational lineage
    pub computational_lineage: String,
    // 14. Independent review outcomes
    pub independent_review_outcomes: IndependentReviewSummary,
    // Authority boundary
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

/// Deterministic binary BLAKE3 Merkle root over sorted leaf digests.
pub fn compute_merkle_root(leaves: &[String]) -> String {
    if leaves.is_empty() {
        return blake3::hash(b"osg03:empty_merkle_tree").to_hex().to_string();
    }
    let mut layer: Vec<[u8; 32]> = leaves
        .iter()
        .map(|h| *blake3::hash(format!("osg03:leaf:{}", h).as_bytes()).as_bytes())
        .collect();
    while layer.len() > 1 {
        let mut next = Vec::with_capacity(layer.len().div_ceil(2));
        for pair in layer.chunks(2) {
            let mut hasher = blake3::Hasher::new();
            hasher.update(b"osg03:node:");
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

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PublicObligationSlot {
    pub slot_id: String,
    pub kind: String,
    pub anchor_keywords: Vec<String>,
    pub satisfied_by_admitted_spans: bool,
}

/// Public-only Operational Coverage Contract (NEVER reads gold spans or hidden conflict labels!).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OperationalCoverageContract {
    pub case_id: String,
    pub budget_slice: String,
    pub requested_observation_family: String,
    pub source_coverage_ratio: f64,
    pub visible_tokens: usize,
    pub combined_source_tokens: usize,
    pub budget_saturation: f64,
    pub is_budget_saturated: bool,
    pub public_obligation_slots: Vec<PublicObligationSlot>,
    pub explicitly_unresolved_obligations: Vec<String>,
    pub known_abstention: bool,
    pub unknown_completeness: bool,
    pub absence_classified_as_negation: bool,
    pub independent_observation_triggers: Vec<String>,
    pub gold_labels_exposed: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum OperationalDisposition {
    Supported,
    Conflicting,
    Unresolved,
    VerificationRequired,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdapterRegistration {
    pub adapter_id: String,
    pub component_family: String,
    pub status: String,
    pub contract_scope: String,
    pub mapped_record_count: usize,
    pub merkle_root_blake3: Option<String>,
    pub publication_class: PublicationClass,
    pub qualification_rescued: bool,
    pub notes: String,
}
