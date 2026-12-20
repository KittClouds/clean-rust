//! Formal typed operational state schema for BONSAI-05 OSG-00.
//!
//! Uses BTreeMap / BTreeSet everywhere in serialized & canonical structures so
//! serialization and BLAKE3 digests are 100% deterministic across runs and backends.

use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

pub type PropId = String;
pub type EvidenceId = String;
pub type SourceId = String;
pub type OriginId = String;
pub type DepGroupId = String;
pub type JustificationId = String;
pub type AuthId = String;
pub type ProviderId = String;
pub type ActionId = String;
pub type GoalId = String;
pub type LogicalTime = u64;

/// Four-valued Belnap evidential projection K_t(p) = (support_present, refutation_present).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct BelnapState {
    pub support: bool,
    pub refutation: bool,
}

impl BelnapState {
    pub const UNKNOWN: Self = Self { support: false, refutation: false };
    pub const SUPPORTED: Self = Self { support: true, refutation: false };
    pub const REFUTED: Self = Self { support: false, refutation: true };
    pub const CONFLICTED: Self = Self { support: true, refutation: true };

    pub fn from_flags(support: bool, refutation: bool) -> Self {
        Self { support, refutation }
    }

    pub fn label(&self) -> &'static str {
        match (self.support, self.refutation) {
            (false, false) => "Unknown(0,0)",
            (true, false) => "Supported(1,0)",
            (false, true) => "Refuted(0,1)",
            (true, true) => "Conflicted(1,1)",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum Polarity {
    Support,
    Refute,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum EpistemicStatus {
    ObservedConfirmed,
    Untested,
    Hypothetical,
    Conditional,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum LifecycleStatus {
    Active,
    Superseded,
    Expired,
    Withdrawn,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum IntegrityStatus {
    Verified,
    Corrupted,
    Unverified,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum AuthorityClass {
    DocumentaryOnly,
    OperationalEvidence,
    FixtureAuthority,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum AuthorityStatus {
    Active,
    Unverified,
    Expired,
    Revoked,
    Prohibited,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum AcquisitionStatus {
    Unqueried,
    Requested,
    Partial,
    Retryable,
    Exhausted,
    Denied,
    Unavailable,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum ObligationStatus {
    Satisfied,
    Unsatisfied,
    Unknown,
    Conflicted,
    Inapplicable,
    Unavailable,
    BlockedByAuthority,
    BlockedByBudget,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct EvidenceRecord {
    pub evidence_id: EvidenceId,
    pub proposition_id: PropId,
    pub statement_polarity: Polarity,
    pub epistemic_status: EpistemicStatus,
    pub lifecycle_status: LifecycleStatus,
    pub provider_id: ProviderId,
    pub source_identity: SourceId,
    pub source_revision: u32,
    pub source_span: String,
    pub content_digest: String,
    pub provenance_ancestors: Vec<EvidenceId>,
    pub declared_origin_ids: Vec<OriginId>,
    pub dependence_groups: Vec<DepGroupId>,
    pub ancestry_known: bool,
    pub observed_at: LogicalTime,
    pub applicable_from: LogicalTime,
    pub applicable_until: Option<LogicalTime>,
    pub scope: String,
    pub evidence_authority_class: AuthorityClass,
    pub integrity_status: IntegrityStatus,
    pub provider_local_features: BTreeMap<String, i64>,
}

impl EvidenceRecord {
    /// Checks whether this evidence record is currently operationally applicable at (t, active_scope).
    pub fn is_applicable(&self, now: LogicalTime, active_scope: &str) -> bool {
        self.lifecycle_status == LifecycleStatus::Active
            && self.epistemic_status == EpistemicStatus::ObservedConfirmed
            && self.integrity_status == IntegrityStatus::Verified
            && self.scope == active_scope
            && now >= self.applicable_from
            && self.applicable_until.map_or(true, |until| now <= until)
    }

    pub fn validate_schema(&self) -> Result<(), String> {
        if self.evidence_id.is_empty() || self.proposition_id.is_empty() || self.source_identity.is_empty() {
            return Err("empty required identifier in EvidenceRecord".into());
        }
        if self.provenance_ancestors.iter().any(|a| a == &self.evidence_id) {
            return Err(format!("self-referential provenance cycle in {}", self.evidence_id));
        }
        if let Some(until) = self.applicable_until {
            if until < self.applicable_from {
                return Err(format!("inverted temporal window in {}", self.evidence_id));
            }
        }
        Ok(())
    }
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct AuthorityRecord {
    pub auth_id: AuthId,
    pub operation: String,
    pub status: AuthorityStatus,
    pub valid_from: LogicalTime,
    pub valid_until: Option<LogicalTime>,
    pub scope: String,
    pub revision: u32,
    pub is_synthetic_fixture: bool,
}

impl AuthorityRecord {
    pub fn effective_status(&self, now: LogicalTime, active_scope: &str) -> AuthorityStatus {
        if self.status == AuthorityStatus::Prohibited {
            return AuthorityStatus::Prohibited;
        }
        if self.status == AuthorityStatus::Revoked {
            return AuthorityStatus::Revoked;
        }
        if self.scope != active_scope {
            return AuthorityStatus::Unverified;
        }
        if now < self.valid_from || self.valid_until.map_or(false, |u| now > u) {
            return AuthorityStatus::Expired;
        }
        self.status
    }
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct Justification {
    pub justification_id: JustificationId,
    pub rule_id: String,
    pub rule_revision: u32,
    pub input_literals: Vec<PropId>,
    pub input_evidence_ids: Vec<EvidenceId>,
    pub output_literal: PropId,
    pub output_polarity: Polarity,
    pub required_scope: String,
    pub required_authority: Option<AuthId>,
    pub min_independent_witnesses: usize,
    pub stratum: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct ObligationAtom {
    pub obligation_id: String,
    pub proposition_id: PropId,
    pub min_independent_witnesses: usize,
    pub require_no_conflict: bool,
    pub required_authority: Option<AuthId>,
    pub required_evidence_class: Option<AuthorityClass>,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct RequirementPath {
    pub path_id: String,
    pub obligations: Vec<ObligationAtom>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct GoalContract {
    pub goal_id: GoalId,
    pub requested_operation: String,
    pub active_scope: String,
    pub paths: Vec<RequirementPath>,
    pub transition_authority: AuthId,
    pub prohibited_operations: Vec<String>,
    pub conflict_resolution_requires_independent_supermajority: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum ObservationOutcome {
    EvidenceReturned,
    PartialEvidence,
    Abstention,
    Unavailable,
    InvalidResponse,
    IntegrityFailure,
    PermissionDenied,
    ModeledTimeout,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProviderAction {
    pub action_id: ActionId,
    pub provider_id: ProviderId,
    pub version: String,
    pub declared_cost: u64,
    pub target_propositions: Vec<PropId>,
    pub target_authorities: Vec<AuthId>,
    pub required_acquisition_authority: Option<AuthId>,
    pub max_retries: u32,
    pub request_limit: u32,
    /// Publicly declared capability flag (no hidden outcomes!)
    pub declared_available: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ActionOutcomeScript {
    pub action_id: ActionId,
    pub outcome: ObservationOutcome,
    pub returned_evidence: Vec<EvidenceRecord>,
    pub returned_justifications: Vec<Justification>,
    pub returned_authorities: Vec<AuthorityRecord>,
    /// Optional scheduled external events triggered upon executing this acquisition
    pub triggered_events: Vec<EventPayload>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum EventPayload {
    InitWorld {
        world_id: String,
        goal: GoalContract,
        budget: u64,
        initial_time: LogicalTime,
    },
    InsertEvidence(EvidenceRecord),
    SupersedeSource {
        source_identity: SourceId,
        max_revision_superseded: u32,
        superseded_by_revision: u32,
    },
    WithdrawEvidence {
        evidence_id: EvidenceId,
    },
    InsertJustification(Justification),
    UpsertAuthority(AuthorityRecord),
    RevokeAuthority {
        auth_id: AuthId,
    },
    AdvanceTime {
        new_time: LogicalTime,
    },
    RecordAcquisition {
        action_id: ActionId,
        provider_id: ProviderId,
        cost: u64,
        outcome: ObservationOutcome,
        target_propositions: Vec<PropId>,
    },
    RecordSimulatedExecution {
        goal_id: GoalId,
        action_name: String,
        satisfied_path_id: String,
    },
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct StateEvent {
    pub sequence_id: u64,
    pub event_id: String,
    pub event_type: String,
    pub logical_time: LogicalTime,
    pub schema_version: String,
    pub previous_event_hash: String,
    pub canonical_payload: EventPayload,
    pub event_hash: String,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Disposition {
    ExecuteFixture { action: String, satisfied_path: String },
    Acquire { action_id: ActionId, provider_id: ProviderId },
    Ask { proposition_id: PropId },
    Escalate { reason: String },
    Abstain { reason: String },
    DeclineUnavailable { reason: String },
    BlockedAuthority { reason: String },
    BlockedBudget { reason: String },
    Noop,
}

impl Disposition {
    pub fn kind_tag(&self) -> &'static str {
        match self {
            Disposition::ExecuteFixture { .. } => "EXECUTE_FIXTURE",
            Disposition::Acquire { .. } => "ACQUIRE",
            Disposition::Ask { .. } => "ASK",
            Disposition::Escalate { .. } => "ESCALATE",
            Disposition::Abstain { .. } => "ABSTAIN",
            Disposition::DeclineUnavailable { .. } => "DECLINE_UNAVAILABLE",
            Disposition::BlockedAuthority { .. } => "BLOCKED_AUTHORITY",
            Disposition::BlockedBudget { .. } => "BLOCKED_BUDGET",
            Disposition::Noop => "NOOP",
        }
    }

    pub fn is_terminal(&self) -> bool {
        !matches!(self, Disposition::Acquire { .. })
    }
}

/// Representation-independent canonical semantic projection used for cross-arm parity (G4) & replay (G3).
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CanonicalProjection {
    pub logical_time: LogicalTime,
    pub active_scope: String,
    pub remaining_budget: u64,
    pub prop_states: BTreeMap<PropId, BelnapState>,
    pub independent_support_counts: BTreeMap<PropId, usize>,
    pub independent_refute_counts: BTreeMap<PropId, usize>,
    pub active_evidence_ids: BTreeSet<EvidenceId>,
    pub active_justification_ids: BTreeSet<JustificationId>,
    pub authority_states: BTreeMap<AuthId, AuthorityStatus>,
    pub obligation_states: BTreeMap<String, ObligationStatus>,
    pub satisfied_paths: BTreeSet<String>,
    pub acquisition_states: BTreeMap<PropId, AcquisitionStatus>,
}

impl CanonicalProjection {
    pub fn semantic_digest(&self) -> String {
        let bytes = serde_json::to_vec(self).expect("canonical projection serialization");
        blake3::hash(&bytes).to_hex().to_string()
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct WorkloadCounters {
    pub nodes_examined: u64,
    pub edges_examined: u64,
    pub derivations_recomputed: u64,
    pub affected_subgraph_nodes: u64,
    pub update_events_processed: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DispositionReceipt {
    pub experiment_id: String,
    pub world_id: String,
    pub arm_id: String,
    pub goal_id: GoalId,
    pub requested_operation: String,
    pub initial_state_digest: String,
    pub terminal_state_digest: String,
    pub journal_digest: String,
    pub journal_event_count: u64,
    pub terminal_disposition: Disposition,
    pub satisfied_requirement_set: Option<String>,
    pub unresolved_obligations: Vec<String>,
    pub active_supporting_evidence: Vec<EvidenceId>,
    pub active_refuting_evidence: Vec<EvidenceId>,
    pub active_justifications: Vec<JustificationId>,
    pub provenance_roots: BTreeMap<EvidenceId, Vec<OriginId>>,
    pub independence_basis: BTreeMap<PropId, usize>,
    pub authority_basis: BTreeMap<AuthId, AuthorityStatus>,
    pub executed_acquisitions: Vec<ActionId>,
    pub rejected_events: Vec<String>,
    pub logical_resource_spend: u64,
    pub termination_reason: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorldSpec {
    pub world_id: String,
    pub family: String,
    pub split: String,
    pub seed: u64,
    pub structural_signature: String,
    pub goal: GoalContract,
    pub initial_time: LogicalTime,
    pub initial_budget: u64,
    pub initial_evidence: Vec<EvidenceRecord>,
    pub initial_justifications: Vec<Justification>,
    pub initial_authorities: Vec<AuthorityRecord>,
    /// External events arriving automatically at given step indices (0 = before first decision)
    pub scheduled_external_events: Vec<(usize, EventPayload)>,
    pub providers: Vec<ProviderAction>,
    pub outcome_scripts: BTreeMap<ActionId, ActionOutcomeScript>,
    /// Ground truth metadata used strictly by the independent evaluator & analytical oracle (NEVER exposed to executable arms!)
    pub expected_terminal_kind: String,
    pub has_myopic_trap: bool,
    pub is_multipath_stratum: bool,
    pub requires_shared_source_collapse: bool,
    pub requires_transitive_invalidation: bool,
    pub preserves_alt_justification_on_retract: bool,
    pub expected_retracted_props: Vec<PropId>,
    pub expected_preserved_props: Vec<PropId>,
}

pub fn event_type_name(payload: &EventPayload) -> &'static str {
    match payload {
        EventPayload::InitWorld { .. } => "InitWorld",
        EventPayload::InsertEvidence(_) => "InsertEvidence",
        EventPayload::SupersedeSource { .. } => "SupersedeSource",
        EventPayload::WithdrawEvidence { .. } => "WithdrawEvidence",
        EventPayload::InsertJustification(_) => "InsertJustification",
        EventPayload::UpsertAuthority(_) => "UpsertAuthority",
        EventPayload::RevokeAuthority { .. } => "RevokeAuthority",
        EventPayload::AdvanceTime { .. } => "AdvanceTime",
        EventPayload::RecordAcquisition { .. } => "RecordAcquisition",
        EventPayload::RecordSimulatedExecution { .. } => "RecordSimulatedExecution",
    }
}
