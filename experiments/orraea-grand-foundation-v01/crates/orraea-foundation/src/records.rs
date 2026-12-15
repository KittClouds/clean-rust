use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DomainKind {
    ScientificLibrary,
    ScientistNotebook,
    Foxglove,
    AgentMemory,
    Generic,
}

impl DomainKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ScientificLibrary => "scientific_library",
            Self::ScientistNotebook => "scientist_notebook",
            Self::Foxglove => "foxglove",
            Self::AgentMemory => "agent_memory",
            Self::Generic => "generic",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum IsolationMode {
    SharedDatabase,
    DedicatedDatabase,
}

impl IsolationMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::SharedDatabase => "shared_database",
            Self::DedicatedDatabase => "dedicated_database",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PrincipalKind {
    Human,
    Agent,
    Service,
    Custodian,
}

impl PrincipalKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Human => "human",
            Self::Agent => "agent",
            Self::Service => "service",
            Self::Custodian => "custodian",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MemberRole {
    Owner,
    Custodian,
    Editor,
    Reader,
    Agent,
}

impl MemberRole {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Owner => "owner",
            Self::Custodian => "custodian",
            Self::Editor => "editor",
            Self::Reader => "reader",
            Self::Agent => "agent",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AccessTier {
    Private,
    DomainShared,
    Sealed,
}

impl AccessTier {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Private => "private",
            Self::DomainShared => "domain_shared",
            Self::Sealed => "sealed",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Lifecycle {
    Working,
    Proposed,
    Verified,
    Governing,
    Withdrawn,
    Superseded,
    Rejected,
}

impl Lifecycle {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Working => "working",
            Self::Proposed => "proposed",
            Self::Verified => "verified",
            Self::Governing => "governing",
            Self::Withdrawn => "withdrawn",
            Self::Superseded => "superseded",
            Self::Rejected => "rejected",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Family {
    Governance,
    Source,
    Identity,
    Observation,
    Epistemic,
    Evidential,
    Temporal,
    Experiential,
    Functional,
    Organizational,
    Computational,
    Operational,
    Scientific,
    Collaborative,
    Narrative,
    Spatial,
    Custodial,
    Continuity,
}

impl Family {
    pub const ALL: [Self; 18] = [
        Self::Governance,
        Self::Source,
        Self::Identity,
        Self::Observation,
        Self::Epistemic,
        Self::Evidential,
        Self::Temporal,
        Self::Experiential,
        Self::Functional,
        Self::Organizational,
        Self::Computational,
        Self::Operational,
        Self::Scientific,
        Self::Collaborative,
        Self::Narrative,
        Self::Spatial,
        Self::Custodial,
        Self::Continuity,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Governance => "governance",
            Self::Source => "source",
            Self::Identity => "identity",
            Self::Observation => "observation",
            Self::Epistemic => "epistemic",
            Self::Evidential => "evidential",
            Self::Temporal => "temporal",
            Self::Experiential => "experiential",
            Self::Functional => "functional",
            Self::Organizational => "organizational",
            Self::Computational => "computational",
            Self::Operational => "operational",
            Self::Scientific => "scientific",
            Self::Collaborative => "collaborative",
            Self::Narrative => "narrative",
            Self::Spatial => "spatial",
            Self::Custodial => "custodial",
            Self::Continuity => "continuity",
        }
    }
}

#[derive(Clone, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
pub struct RecordKey {
    pub domain_id: String,
    pub local_id: String,
}

impl RecordKey {
    pub fn new(domain_id: impl Into<String>, local_id: impl Into<String>) -> Self {
        Self {
            domain_id: domain_id.into(),
            local_id: local_id.into(),
        }
    }

    pub fn physical_id(&self) -> String {
        format!("{}::{}", self.domain_id, self.local_id)
    }
}

#[derive(Clone, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
pub struct RecordRef {
    pub key: RecordKey,
    pub revision_id: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct DomainDefinition {
    pub domain_id: String,
    pub kind: DomainKind,
    pub display_name: String,
    pub isolation: IsolationMode,
    pub policy_version: u32,
    pub owner_principal_id: String,
    pub owner_kind: PrincipalKind,
    pub idempotency_key: String,
    pub commit_id: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct MembershipChange {
    pub event_id: String,
    pub domain_id: String,
    pub principal_id: String,
    pub principal_kind: PrincipalKind,
    pub role: MemberRole,
    pub scopes: Vec<String>,
    pub active: bool,
    pub idempotency_key: String,
    pub commit_id: String,
}

/// Principal identity is resolved by the host authentication boundary; the database
/// independently checks the resulting principal's domain membership on every operation.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct RequestActor {
    pub principal_id: String,
    /// Authenticated request origin. Cross-domain reads require an explicit grant from
    /// this domain to the target domain; it is never inferred from a link or digest.
    pub domain_id: String,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum GovernanceKind {
    Domain,
    Principal,
    Scope,
    Policy,
    Authority,
    Grant,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SourceKind {
    Document,
    Session,
    Message,
    Attachment,
    Revision,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum IdentityKind {
    Actor,
    Entity,
    Alias,
    Occurrence,
    Binding,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ObservationKind {
    Witness,
    Measurement,
    Event,
    Episode,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EpistemicKind {
    Claim,
    Hypothesis,
    Conflict,
    Uncertainty,
    Belief,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EvidenceKind {
    EvidenceBinding,
    Justification,
    Dependency,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TemporalKind {
    ValidInterval,
    RecordedTime,
    Supersession,
    Calendar,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExperienceKind {
    Action,
    ToolInvocation,
    Outcome,
    Feedback,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FunctionalKind {
    Capability,
    Procedure,
    OperationContract,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OrganizationalKind {
    KnowledgeView,
    MaintainedPage,
    Collection,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ComputationalKind {
    IndexGeneration,
    GraphGeneration,
    DerivedArtifact,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OperationalKind {
    MaintenanceJob,
    Watermark,
    Checkpoint,
    Receipt,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ScientificKind {
    Campaign,
    Experiment,
    Run,
    Attempt,
    Qualification,
    NegativeResult,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CollaborativeKind {
    NotebookEntry,
    Annotation,
    Proposal,
    Review,
    Obligation,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NarrativeKind {
    World,
    Branch,
    Canon,
    Manuscript,
    Scene,
    CharacterPerspective,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SpatialKind {
    Place,
    Geometry,
    Containment,
    Route,
    CoordinateSystem,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CustodialKind {
    Authorization,
    Signature,
    Promotion,
    Revocation,
    AuditRecord,
}
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ContinuityKind {
    ChatCapsule,
    PersonaProfile,
    WorkingIdentity,
    ContinuityItem,
    SessionBinding,
    Checkpoint,
    ResumePackage,
    Handoff,
    CapsuleFork,
    CapsuleMerge,
    RetentionPolicy,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "family", content = "record", rename_all = "snake_case")]
pub enum FamilyData {
    Governance {
        kind: GovernanceKind,
        subject_id: Option<String>,
        policy_id: Option<String>,
        scope: Option<String>,
        permissions: Vec<String>,
        rationale: String,
    },
    Source {
        kind: SourceKind,
        media_type: String,
        external_key: Option<String>,
        source_uri: Option<String>,
        source_digest: Option<String>,
        parent: Option<RecordRef>,
    },
    Identity {
        kind: IdentityKind,
        canonical_label: String,
        namespace: String,
        aliases: Vec<String>,
        target: Option<RecordRef>,
        occurrence_id: Option<String>,
    },
    Observation {
        kind: ObservationKind,
        subject: Option<RecordRef>,
        witness: Option<RecordRef>,
        value: Option<String>,
        unit: Option<String>,
        measurement_method: Option<String>,
    },
    Epistemic {
        kind: EpistemicKind,
        proposition: String,
        polarity: String,
        layer: String,
        holder: Option<String>,
        confidence_millionths: Option<u32>,
        disclosure_ordinal: Option<u64>,
    },
    Evidential {
        kind: EvidenceKind,
        evidence: RecordRef,
        proposition: Option<RecordRef>,
        role: String,
        rationale: String,
    },
    Temporal {
        kind: TemporalKind,
        axis: String,
        calendar_id: String,
        precision: String,
        label: Option<String>,
        unknown_reason: Option<String>,
        branch_id: Option<String>,
    },
    Experiential {
        kind: ExperienceKind,
        actor: String,
        action_id: Option<String>,
        tool: Option<String>,
        outcome: Option<String>,
        feedback: Option<RecordRef>,
    },
    Functional {
        kind: FunctionalKind,
        operation_id: String,
        implementation_id: String,
        version: String,
        input_contract: String,
        output_contract: String,
        dependencies: Vec<String>,
        authorization_policy: String,
        resource_requirements: String,
    },
    Organizational {
        kind: OrganizationalKind,
        collection_id: Option<String>,
        title: String,
        view_contract: Option<String>,
        members: Vec<RecordRef>,
        maintained_by: Option<String>,
    },
    Computational {
        kind: ComputationalKind,
        generation_id: String,
        producer_id: String,
        configuration_digest: String,
        population_revision: Option<RecordRef>,
        supported_operations: Vec<String>,
        input_revisions: Vec<RecordRef>,
    },
    Operational {
        kind: OperationalKind,
        job_id: String,
        state: String,
        watermark: Option<String>,
        checkpoint: Option<RecordRef>,
        receipt: Option<RecordRef>,
        cursor: Option<String>,
    },
    Scientific {
        kind: ScientificKind,
        canonical_key: Option<String>,
        program_id: Option<String>,
        campaign_id: Option<String>,
        experiment_id: Option<String>,
        attempt_id: Option<String>,
        status: String,
        source_manifest_digest: Option<String>,
        configuration_digest: Option<String>,
        result_digest: Option<String>,
        negative_reason: Option<String>,
    },
    Collaborative {
        kind: CollaborativeKind,
        author_id: String,
        target: Option<RecordRef>,
        review_state: Option<String>,
        checkpoint: Option<String>,
        obligation_state: Option<String>,
        due_coordinate: Option<String>,
    },
    Narrative {
        kind: NarrativeKind,
        world_id: String,
        branch_id: String,
        epistemic_layer: String,
        holder_id: Option<String>,
        disclosure_chapter: Option<u64>,
        story_coordinate: Option<String>,
        alternate_of: Option<RecordRef>,
    },
    Spatial {
        kind: SpatialKind,
        coordinate_system: String,
        geometry_format: Option<String>,
        geometry_bytes: Vec<u8>,
        parent_place: Option<RecordRef>,
        route_from: Option<RecordRef>,
        route_to: Option<RecordRef>,
    },
    Custodial {
        kind: CustodialKind,
        target: Option<RecordRef>,
        actor_id: String,
        authority_reference: String,
        evidence_reference: Option<RecordRef>,
        effective_from: Option<i64>,
        effective_until: Option<i64>,
        revokes: Option<String>,
    },
    Continuity {
        kind: ContinuityKind,
        project_id: String,
        capsule_id: String,
        curator_principal_id: String,
        session_id: Option<String>,
        checkpoint_id: Option<String>,
        parent_capsule: Option<RecordRef>,
        status: String,
        summary: String,
    },
}

impl FamilyData {
    pub fn family(&self) -> Family {
        match self {
            Self::Governance { .. } => Family::Governance,
            Self::Source { .. } => Family::Source,
            Self::Identity { .. } => Family::Identity,
            Self::Observation { .. } => Family::Observation,
            Self::Epistemic { .. } => Family::Epistemic,
            Self::Evidential { .. } => Family::Evidential,
            Self::Temporal { .. } => Family::Temporal,
            Self::Experiential { .. } => Family::Experiential,
            Self::Functional { .. } => Family::Functional,
            Self::Organizational { .. } => Family::Organizational,
            Self::Computational { .. } => Family::Computational,
            Self::Operational { .. } => Family::Operational,
            Self::Scientific { .. } => Family::Scientific,
            Self::Collaborative { .. } => Family::Collaborative,
            Self::Narrative { .. } => Family::Narrative,
            Self::Spatial { .. } => Family::Spatial,
            Self::Custodial { .. } => Family::Custodial,
            Self::Continuity { .. } => Family::Continuity,
        }
    }

    pub fn kind_label(&self) -> String {
        let serialized = serde_json::to_value(self).expect("typed family serializes");
        serialized
            .get("record")
            .and_then(|v| v.get("kind"))
            .and_then(|v| v.as_str())
            .unwrap_or("unknown")
            .to_owned()
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RecordEnvelope {
    pub schema_version: u32,
    pub lifecycle: Lifecycle,
    pub access_tier: AccessTier,
    pub owner_principal_id: String,
    pub branch_id: Option<String>,
    pub title: String,
    pub family_data: FamilyData,
    /// Optional evidence record explaining an explicit authority-state change.
    pub authority_evidence: Option<RecordRef>,
    pub authority_rationale: Option<String>,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TemporalAxis {
    EventValid,
    Observation,
    Recorded,
    Disclosure,
}

impl TemporalAxis {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::EventValid => "event_valid",
            Self::Observation => "observation",
            Self::Recorded => "recorded",
            Self::Disclosure => "disclosure",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TemporalPrecision {
    Unknown,
    Year,
    Month,
    Day,
    Second,
    Millisecond,
    Chapter,
    Ordinal,
    Interval,
    Custom,
}

impl TemporalPrecision {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Unknown => "unknown",
            Self::Year => "year",
            Self::Month => "month",
            Self::Day => "day",
            Self::Second => "second",
            Self::Millisecond => "millisecond",
            Self::Chapter => "chapter",
            Self::Ordinal => "ordinal",
            Self::Interval => "interval",
            Self::Custom => "custom",
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct TemporalCoordinate {
    pub coordinate_id: String,
    pub axis: TemporalAxis,
    pub calendar_id: String,
    pub precision: TemporalPrecision,
    pub lower_bound: Option<i64>,
    pub upper_bound: Option<i64>,
    pub value_label: Option<String>,
    pub unknown_reason: Option<String>,
    pub branch_id: Option<String>,
    pub disclosure_ordinal: Option<u64>,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SourceCoordinateKind {
    BinaryBytes,
    Utf8Bytes,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct SourceBinding {
    pub binding_id: String,
    pub occurrence_id: String,
    pub source: RecordRef,
    pub byte_start: u64,
    pub byte_end: u64,
    pub coordinate_kind: SourceCoordinateKind,
    pub evidence_role: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct MemoryRelationInput {
    pub relation_id: String,
    pub relation_kind: String,
    pub from: RecordRef,
    pub to: RecordRef,
    pub rationale: String,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CrossDomainPermission {
    ReadReference,
    ReadContent,
    WriteReference,
}

impl CrossDomainPermission {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ReadReference => "read_reference",
            Self::ReadContent => "read_content",
            Self::WriteReference => "write_reference",
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct CrossDomainGrantChange {
    pub grant_id: String,
    pub source_domain_id: String,
    pub target_domain_id: String,
    pub principal_id: String,
    pub permission: CrossDomainPermission,
    pub active: bool,
    pub event_id: String,
}

/// Opaque reference to a resource held in another database instance.
/// The host authenticates the cited grant; this record only binds its receipt.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExternalReferenceState {
    Authorized,
    Unresolved,
    Unavailable,
    Revoked,
}

impl ExternalReferenceState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Authorized => "authorized",
            Self::Unresolved => "unresolved",
            Self::Unavailable => "unavailable",
            Self::Revoked => "revoked",
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ExternalReferenceInput {
    pub reference_id: String,
    pub event_id: String,
    pub from: RecordRef,
    pub target: RecordRef,
    pub permission: CrossDomainPermission,
    pub authorization_receipt: RecordRef,
    pub authorization_digest: String,
    pub resolver_id: String,
    pub state: ExternalReferenceState,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct StoredExternalReference {
    pub reference_id: String,
    pub event_id: String,
    pub target: RecordRef,
    pub permission: CrossDomainPermission,
    pub authorization_receipt: RecordRef,
    pub authorization_digest: String,
    pub resolver_id: String,
    pub state: ExternalReferenceState,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RecordMutation {
    pub key: RecordKey,
    pub revision_id: String,
    pub expected_current_revision_id: Option<String>,
    pub format_id: String,
    pub schema_id: String,
    pub payload: Vec<u8>,
    pub envelope: RecordEnvelope,
    pub source_bindings: Vec<SourceBinding>,
    pub temporal_coordinates: Vec<TemporalCoordinate>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TypedChangeSet {
    pub commit_id: String,
    pub idempotency_key: String,
    pub records: Vec<RecordMutation>,
    pub relations: Vec<MemoryRelationInput>,
    pub cross_domain_grants: Vec<CrossDomainGrantChange>,
    pub external_references: Vec<ExternalReferenceInput>,
    pub legacy_mappings: Vec<LegacyMapping>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct StoredRecord {
    pub key: RecordKey,
    pub revision_id: String,
    pub payload_digest: String,
    pub payload: Vec<u8>,
    pub format_id: String,
    pub schema_id: String,
    pub envelope: RecordEnvelope,
    pub created_commit_id: String,
    pub created_unix_ms: u64,
    pub temporal_coordinates: Vec<TemporalCoordinate>,
    pub source_bindings: Vec<SourceBinding>,
    pub external_references: Vec<StoredExternalReference>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct LegacyMapping {
    pub source_system: String,
    pub source_key: String,
    pub target: RecordKey,
    pub status: String,
    pub rationale: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct RecordSummary {
    pub key: RecordKey,
    pub revision_id: String,
    pub family: Family,
    pub lifecycle: Lifecycle,
    pub access_tier: AccessTier,
    pub title: String,
    pub branch_id: Option<String>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct StoredMemoryRelation {
    pub relation_id: String,
    pub relation_kind: String,
    pub from: RecordRef,
    pub to: RecordRef,
    pub rationale: String,
    pub created_commit_id: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct AuthorityEvent {
    pub event_id: String,
    pub revision_id: String,
    pub prior_state: Option<String>,
    pub next_state: String,
    pub actor_principal_id: String,
    pub evidence: Option<RecordRef>,
    pub rationale: String,
    pub created_commit_id: String,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct FoxglovePerspectiveQuery<'a> {
    pub domain_id: &'a str,
    pub branch_id: &'a str,
    pub holder_id: Option<&'a str>,
    pub include_world_truth: bool,
    pub max_chapter: Option<u64>,
    pub limit: usize,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RecordInspection {
    pub key: RecordKey,
    pub revision_id: String,
    pub current_revision_id: String,
    pub is_current: bool,
    pub family: Family,
    pub record_kind: String,
    pub lifecycle: Lifecycle,
    pub access_tier: AccessTier,
    pub owner_principal_id: String,
    pub branch_id: Option<String>,
    pub title: String,
    pub payload_digest: String,
    pub payload_length: u64,
    pub created_commit_id: String,
    pub created_unix_ms: u64,
    pub temporal_coordinates: Vec<TemporalCoordinate>,
    pub authority_history: Vec<AuthorityEvent>,
    pub outgoing_relation_count: usize,
    pub external_reference_count: usize,
}
