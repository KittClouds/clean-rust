//! Core schema for BONSAI-05 · OSG-01.
//!
//! Extends frozen OSG-00 operational state contracts with:
//! - Scoped ComputationalLineage (epistemically fallible extraction/verification mechanisms)
//! - EvidenceTrustTier (State3Proposal < State4DocumentaryProof < SoundFixtureProof)
//! - RequestSnapshot & TOCTOU CommitGuard (expected_state_version, expected_authority_epoch)
//! - SemanticBlastRadius (correctness delta vs clean-room truth + logical-step temporal duration)

use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

pub type PropId = String;
pub type EvidenceId = String;
pub type SourceId = String;
pub type JustificationId = String;
pub type AuthId = String;
pub type ActionId = String;
pub type ProviderId = String;
pub type LogicalTime = u64;

/// Explicit Belnap 4-valued epistemic state.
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
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum Polarity {
    Support,
    Refute,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum LifecycleStatus {
    Active,
    Superseded,
    Withdrawn,
    RejectedStaleSnapshot,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum AuthorityClass {
    Observation,
    VerifiedArtifact,
    SignedPolicy,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum AuthorityStatus {
    Active,
    Expired,
    Revoked,
    ScopeMismatch,
    Unverified,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum ObligationStatus {
    Satisfied,
    Unsatisfied,
    Unknown,
    Conflicted,
    BlockedByAuthority,
    Unavailable,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum AcquisitionStatus {
    Unqueried,
    Acquired,
    Unavailable,
    Denied,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum TransitionDisposition {
    Eligible,
    Committed,
    RequiresAcquisition,
    RequiresVerification,
    Conflicted,
    BlockedByAuthority,
    Prohibited,
    Unsatisfiable,
    StaleCommitRejected,
}

/// Ordered trust tier for evidence & mandatory proof contracts (Gate G3).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum EvidenceTrustTier {
    State3Proposal = 0,
    State4DocumentaryProof = 1,
    SoundFixtureProof = 2,
}

/// Scoped to epistemically fallible extraction/observation/verification mechanisms
/// (model weights, readout head, parser rule family, verifier heuristic) — NOT runtime/UTF-8.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ComputationalLineage {
    pub mechanism_id: String,
    pub model_or_algo_id: String,
    pub readout_or_rule_id: String,
    pub provider_revision: u64,
    pub upstream_comp_deps: Vec<String>,
    pub computational_dependence_groups: Vec<String>,
    pub comp_lineage_known: bool,
}

impl ComputationalLineage {
    pub fn unknown(mechanism_id: impl Into<String>) -> Self {
        Self {
            mechanism_id: mechanism_id.into(),
            model_or_algo_id: "unknown".into(),
            readout_or_rule_id: "unknown".into(),
            provider_revision: 0,
            upstream_comp_deps: vec![],
            computational_dependence_groups: vec![],
            comp_lineage_known: false,
        }
    }

    pub fn simple(
        mechanism_id: impl Into<String>,
        model_or_algo_id: impl Into<String>,
        readout_or_rule_id: impl Into<String>,
        group: impl Into<String>,
    ) -> Self {
        Self {
            mechanism_id: mechanism_id.into(),
            model_or_algo_id: model_or_algo_id.into(),
            readout_or_rule_id: readout_or_rule_id.into(),
            provider_revision: 1,
            upstream_comp_deps: vec![],
            computational_dependence_groups: vec![group.into()],
            comp_lineage_known: true,
        }
    }

    /// Canonical set of fallible computational dependence tokens.
    /// Empty when `comp_lineage_known == false` (disqualifying independent corroboration).
    pub fn comp_tokens(&self) -> BTreeSet<String> {
        let mut s = BTreeSet::new();
        if !self.comp_lineage_known {
            return s;
        }
        if !self.mechanism_id.is_empty() {
            s.insert(format!("mech:{}", self.mechanism_id));
        }
        for g in &self.computational_dependence_groups {
            s.insert(format!("cgrp:{g}"));
        }
        for u in &self.upstream_comp_deps {
            s.insert(format!("cdep:{u}"));
        }
        s
    }
}

/// Snapshot binding attached to provider responses (W09 stale delayed-response defense).
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct RequestSnapshot {
    pub snapshot_state_version: u64,
    pub snapshot_authority_epoch: u64,
    pub snapshot_scope: String,
    pub source_revision_floor: BTreeMap<SourceId, u64>,
}

/// Explicit TOCTOU commit guard enforced by Layer 4 (G_T).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CommitGuard {
    pub expected_state_version: u64,
    pub expected_authority_epoch: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct EvidenceRecordV1 {
    pub evidence_id: EvidenceId,
    pub proposition_id: PropId,
    pub statement_polarity: Polarity,
    pub provider_id: ProviderId,
    pub source_identity: SourceId,
    pub source_revision: u64,
    pub provenance_ancestors: Vec<EvidenceId>,
    pub declared_origin_ids: Vec<String>,
    pub dependence_groups: Vec<String>,
    pub ancestry_known: bool,
    pub comp_lineage: ComputationalLineage,
    pub trust_tier: EvidenceTrustTier,
    pub evidence_authority_class: AuthorityClass,
    pub applicable_scope: String,
    pub applicable_from: LogicalTime,
    pub applicable_until: Option<LogicalTime>,
    pub lifecycle_status: LifecycleStatus,
    pub request_snapshot: Option<RequestSnapshot>,
    /// Ground-truth test harness flag only (forged metadata stress test F07).
    /// NEVER inspected by any operational engine!
    #[serde(default)]
    pub harness_is_forged_metadata: bool,
}

impl EvidenceRecordV1 {
    pub fn validate_schema(&self) -> Result<(), String> {
        if self.evidence_id.trim().is_empty() {
            return Err("EmptyEvidenceId".into());
        }
        if self.proposition_id.trim().is_empty() {
            return Err("EmptyPropositionId".into());
        }
        if self.source_identity.trim().is_empty() {
            return Err("EmptySourceIdentity".into());
        }
        if self.applicable_scope.trim().is_empty() {
            return Err("EmptyApplicableScope".into());
        }
        if let Some(until) = self.applicable_until {
            if until < self.applicable_from {
                return Err("InvalidTemporalWindow".into());
            }
        }
        Ok(())
    }

    pub fn is_applicable(&self, now: LogicalTime, active_scope: &str) -> bool {
        if self.lifecycle_status != LifecycleStatus::Active {
            return false;
        }
        if self.applicable_scope != active_scope {
            return false;
        }
        if now < self.applicable_from {
            return false;
        }
        if let Some(until) = self.applicable_until {
            if now > until {
                return false;
            }
        }
        true
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct JustificationV1 {
    pub justification_id: JustificationId,
    pub input_literals: Vec<PropId>,
    pub input_evidence_ids: Vec<EvidenceId>,
    pub output_literal: PropId,
    pub output_polarity: Polarity,
    pub stratum: u32,
    pub required_scope: String,
    pub required_authority: Option<AuthId>,
    pub min_independent_witnesses: usize,
    pub min_trust_tier: EvidenceTrustTier,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AuthorityRecordV1 {
    pub auth_id: AuthId,
    pub scope: String,
    pub permitted_operations: Vec<String>,
    pub valid_from: LogicalTime,
    pub valid_until: Option<LogicalTime>,
    pub status: AuthorityStatus,
}

impl AuthorityRecordV1 {
    pub fn effective_status(&self, now: LogicalTime, active_scope: &str) -> AuthorityStatus {
        if self.status == AuthorityStatus::Revoked {
            return AuthorityStatus::Revoked;
        }
        if self.status == AuthorityStatus::Unverified {
            return AuthorityStatus::Unverified;
        }
        if self.scope != active_scope {
            return AuthorityStatus::ScopeMismatch;
        }
        if now < self.valid_from {
            return AuthorityStatus::Expired;
        }
        if let Some(until) = self.valid_until {
            if now > until {
                return AuthorityStatus::Expired;
            }
        }
        AuthorityStatus::Active
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ObligationAtomV1 {
    pub obligation_id: String,
    pub proposition_id: PropId,
    pub min_independent_witnesses: usize,
    pub require_no_conflict: bool,
    pub required_authority: Option<AuthId>,
    pub required_evidence_class: Option<AuthorityClass>,
    pub required_trust_tier: EvidenceTrustTier,
    pub high_consequence: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SatisfactionPathV1 {
    pub path_id: String,
    pub obligations: Vec<ObligationAtomV1>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct GoalContractV1 {
    pub goal_id: String,
    pub requested_operation: String,
    pub active_scope: String,
    pub paths: Vec<SatisfactionPathV1>,
    pub transition_authority: AuthId,
    pub prohibited_operations: Vec<String>,
    pub conflict_resolution_requires_independent_supermajority: bool,
}

/// Publicly observable + hidden harness attributes of an acquisition/verification action.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct AcquisitionActionV1 {
    pub action_id: ActionId,
    pub provider_id: ProviderId,
    pub cost: u64,
    pub target_props: Vec<PropId>,
    pub is_verifier: bool,
    pub trust_tier: EvidenceTrustTier,
    pub evidence_authority_class: AuthorityClass,
    pub declared_accuracy: f64,
    /// Ground-truth harness parameter (NEVER read by non-oracle engines!).
    pub harness_actual_accuracy: f64,
    pub harness_omission_rate: f64,
    pub harness_stale_delay_steps: u64,
    pub harness_forced_polarity: Option<Polarity>,
    pub harness_force_wrong: bool,
    pub source_identity: SourceId,
    pub declared_origin_ids: Vec<String>,
    pub documentary_dependence_groups: Vec<String>,
    pub ancestry_known: bool,
    pub comp_lineage: ComputationalLineage,
    pub applicable_scope: String,
    pub applicable_from: LogicalTime,
    pub applicable_until: Option<LogicalTime>,
    pub harness_is_forged_metadata: bool,
    pub max_invocations: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum EventPayloadV1 {
    InitWorld {
        world_id: String,
        goal: GoalContractV1,
        budget: u64,
        initial_time: LogicalTime,
    },
    InsertEvidence(EvidenceRecordV1),
    SupersedeSource {
        source_identity: SourceId,
        max_revision_superseded: u64,
        reason: String,
    },
    WithdrawEvidence {
        evidence_id: EvidenceId,
    },
    InsertJustification(JustificationV1),
    UpsertAuthority(AuthorityRecordV1),
    RevokeAuthority {
        auth_id: AuthId,
    },
    AdvanceTime {
        new_time: LogicalTime,
    },
    RecordAcquisitionOutcome {
        action_id: ActionId,
        target_prop: PropId,
        cost: u64,
        status: AcquisitionStatus,
    },
    AttemptTransitionCommit {
        guard: CommitGuard,
    },
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CanonicalStateProjectionV1 {
    pub state_version: u64,
    pub authority_epoch: u64,
    pub logical_time: LogicalTime,
    pub remaining_budget: u64,
    pub prop_states: BTreeMap<PropId, BelnapState>,
    pub ind_sup: BTreeMap<PropId, usize>,
    pub ind_ref: BTreeMap<PropId, usize>,
    pub max_trust_tier: BTreeMap<PropId, EvidenceTrustTier>,
    pub active_justs: BTreeSet<JustificationId>,
    pub auth_states: BTreeMap<AuthId, AuthorityStatus>,
    pub ob_states: BTreeMap<String, ObligationStatus>,
    pub sat_paths: BTreeSet<String>,
    pub disposition: TransitionDisposition,
    pub committed: bool,
    pub stale_commit_rejections: u64,
    pub stale_snapshot_rejections: u64,
}

impl CanonicalStateProjectionV1 {
    pub fn canonical_digest(&self) -> String {
        let bytes = serde_json::to_vec(self).expect("canonical projection serialization");
        blake3::hash(&bytes).to_hex().to_string()
    }
}

/// Measured against clean-room fault-free simulator truth for every world!
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct SemanticBlastRadius {
    pub reachable_descendants: usize,
    pub incorrect_props: usize,
    pub incorrect_derivations: usize,
    pub incorrect_obligations: usize,
    pub incorrect_transitions: usize,
    pub duration_logical_steps: u64,
    pub repaired_before_terminal: bool,
    pub persisted_to_terminal_closure: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum G5Stratum {
    Detectable,
    SilentUncontested,
    AdversarialUnobservableMetadata,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct WorkloadCountersV1 {
    pub update_events_processed: u64,
    pub nodes_examined: u64,
    pub edges_examined: u64,
    pub derivations_recomputed: u64,
    pub affected_subgraph_nodes: u64,
}

/// Deterministic SplitMix64 PRNG (zero external RNG crate needed, 100% reproducible).
#[derive(Clone, Debug)]
pub struct SplitMix64 {
    state: u64,
}

impl SplitMix64 {
    pub fn new(seed: u64) -> Self {
        Self { state: seed.wrapping_add(0x9e3779b97f4a7c15) }
    }

    pub fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        z ^ (z >> 31)
    }

    pub fn next_f64(&mut self) -> f64 {
        // 53-bit precision uniform in [0, 1)
        ((self.next_u64() >> 11) as f64) / ((1u64 << 53) as f64)
    }

    pub fn gen_range(&mut self, lo: usize, hi_exclusive: usize) -> usize {
        if hi_exclusive <= lo {
            return lo;
        }
        lo + (self.next_u64() as usize) % (hi_exclusive - lo)
    }
}
