use serde::{Deserialize, Serialize};

use crate::records::{AccessTier, Lifecycle, RecordKey, RecordRef};

pub const CAPSULE_SCHEMA_ID: &str = "orraea/capsule-v1";
pub const CAPSULE_FORMAT_ID: &str = "application/vnd.orraea.capsule+json";

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CapsuleStatus {
    Active,
    Forked,
    Merged,
    Archived,
}

impl CapsuleStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Active => "active",
            Self::Forked => "forked",
            Self::Merged => "merged",
            Self::Archived => "archived",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw {
            "active" => Some(Self::Active),
            "forked" => Some(Self::Forked),
            "merged" => Some(Self::Merged),
            "archived" => Some(Self::Archived),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ContinuityItemCategory {
    AccumulatedKnowledge,
    ActiveHypothesis,
    Disagreement,
    Decision,
    NegativeResult,
    OpenQuestion,
    Obligation,
    ExecutionState,
    NextAction,
    CollaborationHistory,
    SourceReference,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ContinuityEpistemicStatus {
    ObservedFact,
    Hypothesis,
    Speculation,
    PersonalInterpretation,
}

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RetentionClass {
    Core,
    Active,
    Reference,
    Transient,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SessionBindingState {
    Active,
    Detached,
    AbruptlyTerminated,
}

impl SessionBindingState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Active => "active",
            Self::Detached => "detached",
            Self::AbruptlyTerminated => "abruptly_terminated",
        }
    }
}

/// Preserved working personality, communication style, intellectual dispositions, and role.
/// This reconstructs a working collaborator persona and explicitly never asserts model instance continuity.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct PersonaProfile {
    pub communication_style: String,
    pub intellectual_dispositions: Vec<String>,
    pub agent_role: String,
    pub responsibilities: Vec<String>,
    pub working_identity: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ExecutionState {
    pub current_focus: String,
    pub active_branch: Option<String>,
    pub open_questions: Vec<String>,
    pub next_actions: Vec<String>,
    pub latest_checkpoint_id: Option<String>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleSession {
    pub session_id: String,
    pub principal_id: String,
    pub conversation_label: String,
    pub state: SessionBindingState,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleLineageRef {
    pub capsule: RecordRef,
    pub relation_kind: String,
    pub rationale: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ContinuityItem {
    pub item_id: String,
    pub category: ContinuityItemCategory,
    pub epistemic_status: ContinuityEpistemicStatus,
    pub retention_class: RetentionClass,
    pub summary: String,
    pub detail: Option<String>,
    pub rationale: Option<String>,
    /// Protects unresolved obligations and core continuity records from accidental pruning.
    pub protected: bool,
    pub retired: bool,
    pub retirement_rationale: Option<String>,
    pub inherited_from: Option<RecordRef>,
    pub references: Vec<RecordRef>,
    pub external_reference_ids: Vec<String>,
    pub supersedes_item_id: Option<String>,
}

impl ContinuityItem {
    pub fn is_protected_from_drop(&self) -> bool {
        self.protected
            || self.retention_class == RetentionClass::Core
            || (self.category == ContinuityItemCategory::Obligation && !self.retired)
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleCheckpointRecord {
    pub checkpoint_id: String,
    pub revision_id: String,
    pub commit_id: String,
    pub label: String,
    pub summary: String,
    pub session_id: Option<String>,
    pub unsaved_state_note: Option<String>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleRetentionPolicy {
    pub protect_unresolved_obligations: bool,
    pub protect_core_items: bool,
    pub default_resume_budget_bytes: Option<usize>,
}

impl Default for CapsuleRetentionPolicy {
    fn default() -> Self {
        Self {
            protect_unresolved_obligations: true,
            protect_core_items: true,
            default_resume_budget_bytes: Some(16_384),
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleDocument {
    pub schema_version: u32,
    pub capsule_id: String,
    pub project_id: String,
    pub curator_principal_id: String,
    pub collaborator_principals: Vec<String>,
    pub status: CapsuleStatus,
    pub archive_rationale: Option<String>,
    pub persona_profile: PersonaProfile,
    pub project_orientation: String,
    pub execution_state: ExecutionState,
    pub attached_sessions: Vec<CapsuleSession>,
    pub forked_from: Option<CapsuleLineageRef>,
    pub merged_from: Vec<CapsuleLineageRef>,
    pub retention_policy: CapsuleRetentionPolicy,
    pub items: Vec<ContinuityItem>,
    pub checkpoints: Vec<CapsuleCheckpointRecord>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CapsuleCreateRequest {
    pub key: RecordKey,
    pub revision_id: String,
    pub access_tier: AccessTier,
    pub title: String,
    pub document: CapsuleDocument,
    pub initial_session: Option<CapsuleSession>,
    pub commit_id: String,
    pub idempotency_key: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleListRequest {
    pub domain_id: String,
    pub project_id: Option<String>,
    pub status: Option<CapsuleStatus>,
    pub limit: usize,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleSummary {
    pub key: RecordKey,
    pub revision_id: String,
    pub project_id: String,
    pub curator_principal_id: String,
    pub status: CapsuleStatus,
    pub access_tier: AccessTier,
    pub title: String,
    pub item_count: usize,
    pub checkpoint_count: usize,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct StoredCapsule {
    pub key: RecordKey,
    pub revision_id: String,
    pub lifecycle: Lifecycle,
    pub access_tier: AccessTier,
    pub title: String,
    pub document: CapsuleDocument,
    pub created_commit_id: String,
    pub created_unix_ms: u64,
    pub payload_digest: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleWriteReceipt {
    pub key: RecordKey,
    pub revision_id: String,
    pub commit_id: String,
    pub replayed: bool,
    pub item_count: usize,
    pub checkpoint_count: usize,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CapsuleUpdateRequest {
    pub key: RecordKey,
    pub expected_current_revision_id: String,
    pub revision_id: String,
    pub title: Option<String>,
    pub access_tier: Option<AccessTier>,
    pub persona_profile: Option<PersonaProfile>,
    pub project_orientation: Option<String>,
    pub execution_state: Option<ExecutionState>,
    pub add_collaborators: Vec<String>,
    pub remove_collaborators: Vec<String>,
    pub upsert_items: Vec<ContinuityItem>,
    pub session_updates: Vec<CapsuleSession>,
    pub commit_id: String,
    pub idempotency_key: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CapsuleCheckpointRequest {
    pub key: RecordKey,
    pub expected_current_revision_id: String,
    pub revision_id: String,
    pub checkpoint_id: String,
    pub label: String,
    pub summary: String,
    pub session: Option<CapsuleSession>,
    pub execution_state: Option<ExecutionState>,
    pub unsaved_state_note: Option<String>,
    pub commit_id: String,
    pub idempotency_key: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CondenseRule {
    pub item_id: String,
    pub condensed_summary: String,
    pub preserve_references: Vec<RecordRef>,
    pub rationale: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct RetireItemRule {
    pub item_id: String,
    pub rationale: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsulePruneRequest {
    pub key: RecordKey,
    pub expected_current_revision_id: String,
    pub revision_id: String,
    pub condense_items: Vec<CondenseRule>,
    pub retire_items: Vec<RetireItemRule>,
    /// Dropping without replacement is permitted only for non-protected Transient items.
    pub drop_transient_ids: Vec<String>,
    pub commit_id: String,
    pub idempotency_key: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleResumeRequest {
    pub capsule: RecordRef,
    pub max_bytes: Option<usize>,
    pub expand_item_ids: Vec<String>,
    pub expand_references: bool,
    pub reference_excerpt_bytes: usize,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ResolvedRefStatus {
    CurrentAuthorized,
    StaleRevision,
    SupersededOrWithdrawn,
    /// Covers revoked grants, private/sealed access denial, or nonexistent targets without leaking protected metadata.
    Unavailable,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ResolvedRefView {
    pub referenced: RecordRef,
    pub status: ResolvedRefStatus,
    pub current_revision_id: Option<String>,
    pub title: Option<String>,
    pub lifecycle: Option<Lifecycle>,
    pub expanded_excerpt: Option<String>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ResumeItemView {
    pub item_id: String,
    pub category: ContinuityItemCategory,
    pub epistemic_status: ContinuityEpistemicStatus,
    pub retention_class: RetentionClass,
    pub summary: String,
    pub detail_included: Option<String>,
    pub detail_omitted: bool,
    pub rationale: Option<String>,
    pub protected: bool,
    pub retired: bool,
    pub retirement_rationale: Option<String>,
    pub inherited_from: Option<RecordRef>,
    pub references: Vec<ResolvedRefView>,
    pub external_reference_ids: Vec<String>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct OmittedContinuityItem {
    pub item_id: String,
    pub category: ContinuityItemCategory,
    pub retention_class: RetentionClass,
    pub epistemic_status: ContinuityEpistemicStatus,
    pub reason: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ResumePackage {
    pub capsule: RecordRef,
    pub project_id: String,
    pub curator_principal_id: String,
    pub status: CapsuleStatus,
    pub persona_profile: PersonaProfile,
    pub project_orientation: String,
    pub execution_state: ExecutionState,
    pub latest_checkpoint: Option<CapsuleCheckpointRecord>,
    pub attached_sessions: Vec<CapsuleSession>,
    pub items: Vec<ResumeItemView>,
    pub omitted_items: Vec<OmittedContinuityItem>,
    pub warnings: Vec<String>,
    pub estimated_bytes: usize,
    pub max_bytes: Option<usize>,
    pub budget_respected: bool,
    pub authority_disposition: String,
    pub model_instance_continuity_asserted: bool,
    pub can_grant_permissions: bool,
    pub can_override_host_instructions: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CapsuleForkRequest {
    pub source: RecordRef,
    pub target_key: RecordKey,
    pub target_revision_id: String,
    pub title: Option<String>,
    pub curator_principal_id: Option<String>,
    pub rationale: String,
    pub initial_session: Option<CapsuleSession>,
    pub commit_id: String,
    pub idempotency_key: String,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MergeResolutionChoice {
    KeepTarget,
    TakeSource,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct MergeConflictResolution {
    pub item_id: String,
    pub choice: MergeResolutionChoice,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CapsuleMergeRequest {
    pub target_key: RecordKey,
    pub expected_target_revision_id: String,
    pub new_target_revision_id: String,
    pub source_capsule: RecordRef,
    pub include_item_ids: Option<Vec<String>>,
    pub conflict_resolutions: Vec<MergeConflictResolution>,
    pub rationale: String,
    pub commit_id: String,
    pub idempotency_key: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CapsuleArchiveRequest {
    pub key: RecordKey,
    pub expected_current_revision_id: String,
    pub revision_id: String,
    pub rationale: String,
    pub commit_id: String,
    pub idempotency_key: String,
}
