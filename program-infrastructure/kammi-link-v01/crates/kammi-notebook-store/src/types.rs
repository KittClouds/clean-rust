use kammi_link_core::{
    AgentRole, AuthenticatedCaller, SCOPE_FOXGLOVE_READ, SCOPE_FOXGLOVE_SEALED,
    SCOPE_FOXGLOVE_WRITE, SCOPE_NOTEBOOK_ADMIN, SCOPE_NOTEBOOK_READ, SCOPE_NOTEBOOK_WRITE,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use thiserror::Error;

pub const DEFAULT_SCIENTIFIC_DOMAIN: &str = "kinetic_kammi";
pub const MAX_NOTE_BODY_BYTES: usize = 64 * 1024;
pub const MAX_RESPONSE_JSON_BYTES: usize = 16 * 1024;

#[derive(Debug, Error)]
pub enum NotebookError {
    #[error("sqlite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("invalid input: {0}")]
    InvalidInput(String),
    #[error("forbidden: {0}")]
    Forbidden(String),
    #[error("not found: {0}")]
    NotFound(String),
    #[error("revision conflict on '{record_id}': expected {expected}, actual {actual}")]
    Conflict {
        record_id: String,
        expected: u64,
        actual: u64,
    },
}

/// Logical knowledge domain enforced structurally across storage and retrieval.
#[derive(Clone, Debug, Eq, PartialEq, Hash, Serialize, Deserialize)]
pub enum MansionDomain {
    Scientific,
    Foxglove(String),
}

impl MansionDomain {
    pub fn parse(raw: Option<&str>) -> Result<Self, NotebookError> {
        let trimmed = raw.unwrap_or(DEFAULT_SCIENTIFIC_DOMAIN).trim();
        if trimmed.is_empty() || trimmed == DEFAULT_SCIENTIFIC_DOMAIN {
            return Ok(Self::Scientific);
        }
        let world = trimmed
            .strip_prefix("foxglove:")
            .ok_or_else(|| {
                NotebookError::InvalidInput(format!(
                    "unsupported domain '{trimmed}': expected 'kinetic_kammi' or 'foxglove:<world_id>'"
                ))
            })?
            .trim()
            .to_ascii_lowercase();
        if world.is_empty()
            || world.len() > 48
            || !world
                .bytes()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'_' | b'-'))
        {
            return Err(NotebookError::InvalidInput(
                "foxglove world_id must be 1..=48 chars of [a-z0-9_-]".into(),
            ));
        }
        Ok(Self::Foxglove(world))
    }

    pub fn canonical_key(&self) -> String {
        match self {
            Self::Scientific => DEFAULT_SCIENTIFIC_DOMAIN.to_string(),
            Self::Foxglove(w) => format!("foxglove:{w}"),
        }
    }

    pub fn db_filename(&self) -> String {
        match self {
            Self::Scientific => "notebook.sqlite".to_string(),
            Self::Foxglove(w) => format!("foxglove_{w}.sqlite"),
        }
    }

    pub fn is_foxglove(&self) -> bool {
        matches!(self, Self::Foxglove(_))
    }
}

/// Authenticated caller security context bound from server tokens (never caller-supplied names).
#[derive(Clone, Debug)]
pub struct DomainAccessContext {
    pub caller: AuthenticatedCaller,
    pub include_sealed: bool,
}

impl DomainAccessContext {
    pub fn new(caller: AuthenticatedCaller, include_sealed: bool) -> Self {
        Self {
            caller,
            include_sealed,
        }
    }

    pub fn agent_id(&self) -> &str {
        &self.caller.agent_id
    }

    pub fn connection_id(&self) -> &str {
        &self.caller.connection_id
    }

    pub fn is_owner(&self) -> bool {
        self.caller.role == AgentRole::Owner || self.caller.has_scope(SCOPE_NOTEBOOK_ADMIN)
    }

    pub fn require_read(&self, domain: &MansionDomain) -> Result<(), NotebookError> {
        if self.is_owner() {
            return Ok(());
        }
        let ok = match domain {
            MansionDomain::Scientific => self.caller.has_scope(SCOPE_NOTEBOOK_READ),
            MansionDomain::Foxglove(_) => self.caller.has_scope(SCOPE_FOXGLOVE_READ),
        };
        if !ok {
            return Err(NotebookError::Forbidden(format!(
                "caller '{}' lacks read scope for domain '{}'",
                self.caller.agent_id,
                domain.canonical_key()
            )));
        }
        Ok(())
    }

    pub fn require_write(&self, domain: &MansionDomain) -> Result<(), NotebookError> {
        if self.is_owner() {
            return Ok(());
        }
        let ok = match domain {
            MansionDomain::Scientific => self.caller.has_scope(SCOPE_NOTEBOOK_WRITE),
            MansionDomain::Foxglove(_) => self.caller.has_scope(SCOPE_FOXGLOVE_WRITE),
        };
        if !ok {
            return Err(NotebookError::Forbidden(format!(
                "caller '{}' lacks write scope for domain '{}'",
                self.caller.agent_id,
                domain.canonical_key()
            )));
        }
        Ok(())
    }

    pub fn has_sealed_clearance(&self, domain: &MansionDomain) -> bool {
        if !domain.is_foxglove() {
            return false;
        }
        self.is_owner() || self.caller.has_scope(SCOPE_FOXGLOVE_SEALED)
    }

    pub fn can_read_sealed(&self, domain: &MansionDomain) -> bool {
        self.include_sealed && self.has_sealed_clearance(domain)
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AccessTier {
    AuthorSealed,
    AuthorPrivate,
    DomainShared,
}

impl AccessTier {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::AuthorSealed => "author_sealed",
            Self::AuthorPrivate => "author_private",
            Self::DomainShared => "domain_shared",
        }
    }

    pub fn parse(raw: Option<&str>, domain: &MansionDomain) -> Result<Self, NotebookError> {
        Self::parse_for_note_type(raw, domain, "")
    }

    pub fn parse_for_note_type(
        raw: Option<&str>,
        domain: &MansionDomain,
        note_type: &str,
    ) -> Result<Self, NotebookError> {
        let Some(s) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
            return Ok(Self::default_for(domain, note_type));
        };
        match s.to_ascii_lowercase().as_str() {
            "author_sealed" | "sealed" => {
                if !domain.is_foxglove() {
                    return Err(NotebookError::InvalidInput(
                        "author_sealed access_tier is only valid in foxglove:* domains".into(),
                    ));
                }
                Ok(Self::AuthorSealed)
            }
            "author_private" | "private" => Ok(Self::AuthorPrivate),
            "domain_shared" | "lab_shared" | "shared" => Ok(Self::DomainShared),
            other => Err(NotebookError::InvalidInput(format!(
                "invalid access_tier '{other}'"
            ))),
        }
    }

    pub fn default_for(domain: &MansionDomain, note_type: &str) -> Self {
        if domain.is_foxglove()
            || matches!(
                note_type,
                "charter" | "design_doc" | "protocol" | "seam_audit"
            )
        {
            Self::DomainShared
        } else {
            Self::AuthorPrivate
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum WorkingAuthority {
    WorkingNote,
    ProposalStaged,
    Proposed,
    WorkingInterpretation,
    DraftEstablished,
    AuthorApprovedCanon,
    Disputed,
    Superseded,
    Rejected,
    AlternateBranchCanon,
}

impl WorkingAuthority {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::WorkingNote => "working_note",
            Self::ProposalStaged => "proposal_staged",
            Self::Proposed => "proposed",
            Self::WorkingInterpretation => "working_interpretation",
            Self::DraftEstablished => "draft_established",
            Self::AuthorApprovedCanon => "author_approved_canon",
            Self::Disputed => "disputed",
            Self::Superseded => "superseded",
            Self::Rejected => "rejected",
            Self::AlternateBranchCanon => "alternate_branch_canon",
        }
    }

    pub fn parse_for_domain(
        raw: Option<&str>,
        domain: &MansionDomain,
    ) -> Result<Self, NotebookError> {
        let Some(s) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
            return Ok(match domain {
                MansionDomain::Scientific => Self::WorkingNote,
                MansionDomain::Foxglove(_) => Self::Proposed,
            });
        };
        let parsed = match s.to_ascii_lowercase().as_str() {
            "working_note" => Self::WorkingNote,
            "proposal_staged" => Self::ProposalStaged,
            "proposed" => Self::Proposed,
            "working_interpretation" => Self::WorkingInterpretation,
            "draft_established" => Self::DraftEstablished,
            "author_approved_canon" => Self::AuthorApprovedCanon,
            "disputed" => Self::Disputed,
            "superseded" => Self::Superseded,
            "rejected" => Self::Rejected,
            "alternate_branch_canon" => Self::AlternateBranchCanon,
            other => {
                return Err(NotebookError::InvalidInput(format!(
                    "invalid authority '{other}' (scientific verified/governing authority is reserved for Custody V02)"
                )));
            }
        };
        if !domain.is_foxglove()
            && !matches!(parsed, Self::WorkingNote | Self::ProposalStaged | Self::Superseded | Self::Rejected)
        {
            return Err(NotebookError::Forbidden(format!(
                "creative authority '{}' is not allowed inside scientific domain",
                parsed.as_str()
            )));
        }
        Ok(parsed)
    }

    pub fn is_owner_only(self) -> bool {
        matches!(self, Self::AuthorApprovedCanon)
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EpistemicLayer {
    WorldTruth,
    HolderKnowledge,
    HolderBelief,
    ReaderDisclosed,
    ExternalSource,
}

impl EpistemicLayer {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::WorldTruth => "world_truth",
            Self::HolderKnowledge => "holder_knowledge",
            Self::HolderBelief => "holder_belief",
            Self::ReaderDisclosed => "reader_disclosed",
            Self::ExternalSource => "external_source",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, NotebookError> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "world_truth" => Ok(Self::WorldTruth),
            "holder_knowledge" => Ok(Self::HolderKnowledge),
            "holder_belief" => Ok(Self::HolderBelief),
            "reader_disclosed" => Ok(Self::ReaderDisclosed),
            "external_source" => Ok(Self::ExternalSource),
            other => Err(NotebookError::InvalidInput(format!(
                "invalid epistemic_layer '{other}'"
            ))),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EpistemicStance {
    Knows,
    Believes,
    Suspects,
    Measured,
    Observed,
    Mistaken,
    Undisclosed,
}

impl EpistemicStance {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Knows => "knows",
            Self::Believes => "believes",
            Self::Suspects => "suspects",
            Self::Measured => "measured",
            Self::Observed => "observed",
            Self::Mistaken => "mistaken",
            Self::Undisclosed => "undisclosed",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, NotebookError> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "knows" => Ok(Self::Knows),
            "believes" => Ok(Self::Believes),
            "suspects" => Ok(Self::Suspects),
            "measured" => Ok(Self::Measured),
            "observed" => Ok(Self::Observed),
            "mistaken" => Ok(Self::Mistaken),
            "undisclosed" => Ok(Self::Undisclosed),
            other => Err(NotebookError::InvalidInput(format!(
                "invalid epistemic_stance '{other}'"
            ))),
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct NotebookWriteInput {
    pub action: String,
    #[serde(default)]
    pub domain: Option<String>,
    #[serde(default)]
    pub branch_id: Option<String>,
    #[serde(default)]
    pub note_id: Option<String>,
    #[serde(default)]
    pub expected_revision: Option<u64>,
    #[serde(default)]
    pub idempotency_key: Option<String>,
    #[serde(default)]
    pub note_type: Option<String>,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub body: Option<String>,
    #[serde(default)]
    pub status: Option<String>,
    #[serde(default)]
    pub access_tier: Option<String>,
    #[serde(default)]
    pub authority: Option<String>,
    #[serde(default)]
    pub confidence: Option<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub pinned_campaign: Option<String>,
    #[serde(default)]
    pub checkpoint: Option<Value>,
    #[serde(default)]
    pub edit_reason: Option<String>,
    #[serde(default)]
    pub observed_at_utc: Option<String>,
    #[serde(default)]
    pub valid_from_utc: Option<String>,
    #[serde(default)]
    pub valid_until_utc: Option<String>,
    /// Server must reject non-empty caller-supplied author_id mismatches.
    #[serde(default)]
    pub author_id: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct NotebookEntryRecord {
    pub note_id: String,
    pub domain: String,
    pub branch_id: String,
    pub author_id: String,
    pub revision: u64,
    pub note_type: String,
    pub title: String,
    pub body: String,
    pub status: String,
    pub access_tier: String,
    pub authority: String,
    pub confidence: Option<String>,
    pub tags: Vec<String>,
    pub pinned_campaign: Option<String>,
    pub checkpoint: Option<Value>,
    pub edit_reason: Option<String>,
    pub observed_at_utc: Option<String>,
    pub valid_from_utc: Option<String>,
    pub valid_until_utc: Option<String>,
    pub recorded_at_utc: String,
    pub content_sha256: String,
    pub created_at_utc: String,
    pub updated_at_utc: String,
    pub archived_at_utc: Option<String>,
    pub idempotent_replay: bool,
    pub text_is_untrusted_source_material: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct NotebookSearchInput {
    #[serde(default)]
    pub domain: Option<String>,
    #[serde(default)]
    pub branch_id: Option<String>,
    #[serde(default)]
    pub query: Option<String>,
    #[serde(default)]
    pub scope_filter: Option<String>,
    #[serde(default)]
    pub note_type: Option<String>,
    #[serde(default)]
    pub status: Option<String>,
    #[serde(default)]
    pub author_id: Option<String>,
    #[serde(default)]
    pub tag: Option<String>,
    #[serde(default)]
    pub open_only: bool,
    #[serde(default)]
    pub include_archived: bool,
    #[serde(default)]
    pub include_sealed: bool,
    #[serde(default)]
    pub limit: Option<usize>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct NotebookSearchHit {
    pub note_id: String,
    pub domain: String,
    pub branch_id: String,
    pub author_id: String,
    pub revision: u64,
    pub note_type: String,
    pub title: String,
    pub status: String,
    pub access_tier: String,
    pub authority: String,
    pub tags: Vec<String>,
    pub snippet: String,
    pub content_sha256: String,
    pub updated_at_utc: String,
    pub index_tier: String,
    pub partition: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LabBoardInput {
    pub action: String,
    #[serde(default)]
    pub domain: Option<String>,
    #[serde(default)]
    pub channel: Option<String>,
    #[serde(default)]
    pub thread_id: Option<String>,
    #[serde(default)]
    pub parent_message_id: Option<String>,
    #[serde(default)]
    pub recipient_agent_id: Option<String>,
    #[serde(default)]
    pub message_kind: Option<String>,
    #[serde(default)]
    pub review_verdict: Option<String>,
    #[serde(default)]
    pub subject: Option<String>,
    #[serde(default)]
    pub body: Option<String>,
    #[serde(default)]
    pub attached_refs: Vec<String>,
    #[serde(default)]
    pub share_attached_notes: bool,
    #[serde(default)]
    pub idempotency_key: Option<String>,
    #[serde(default)]
    pub after_sequence: Option<i64>,
    #[serde(default)]
    pub up_to_sequence: Option<i64>,
    #[serde(default)]
    pub unread_only: bool,
    #[serde(default)]
    pub query: Option<String>,
    #[serde(default)]
    pub sender_agent_id: Option<String>,
    #[serde(default)]
    pub limit: Option<usize>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct NotebookLinkInput {
    pub action: String,
    #[serde(default)]
    pub domain: Option<String>,
    #[serde(default)]
    pub target_domain: Option<String>,
    #[serde(default)]
    pub source_ref: Option<String>,
    #[serde(default)]
    pub target_ref: Option<String>,
    #[serde(default)]
    pub target_revision: Option<u64>,
    #[serde(default)]
    pub relation: Option<String>,
    #[serde(default)]
    pub body: Option<String>,
    #[serde(default)]
    pub verdict: Option<String>,
    #[serde(default)]
    pub context_query: Option<String>,
    #[serde(default)]
    pub author_id: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TemporalWriteInput {
    pub action: String,
    #[serde(default)]
    pub domain: Option<String>,
    #[serde(default)]
    pub branch_id: Option<String>,
    #[serde(default)]
    pub event_id: Option<String>,
    #[serde(default)]
    pub expected_revision: Option<u64>,
    #[serde(default)]
    pub idempotency_key: Option<String>,
    #[serde(default)]
    pub lane: Option<String>,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub body: Option<String>,
    #[serde(default)]
    pub event_kind: Option<String>,
    #[serde(default)]
    pub event_state: Option<String>,
    #[serde(default)]
    pub access_tier: Option<String>,
    #[serde(default)]
    pub authority: Option<String>,
    #[serde(default)]
    pub calendar_system: Option<String>,
    #[serde(default)]
    pub date_precision: Option<String>,
    #[serde(default)]
    pub date_label: Option<String>,
    #[serde(default)]
    pub observed_at_utc: Option<String>,
    #[serde(default)]
    pub valid_from_utc: Option<String>,
    #[serde(default)]
    pub valid_until_utc: Option<String>,
    #[serde(default)]
    pub scheduled_at_utc: Option<String>,
    #[serde(default)]
    pub completed_at_utc: Option<String>,
    #[serde(default)]
    pub depends_on_event_id: Option<String>,
    #[serde(default)]
    pub temporal_relation: Option<String>,
    #[serde(default)]
    pub linked_note_id: Option<String>,
    #[serde(default)]
    pub chapter_ordinal: Option<i64>,
    #[serde(default)]
    pub subject_ref: Option<String>,
    #[serde(default)]
    pub epistemic_layer: Option<String>,
    #[serde(default)]
    pub knowledge_holder_ref: Option<String>,
    #[serde(default)]
    pub epistemic_stance: Option<String>,
    #[serde(default)]
    pub objectively_true_in_branch: Option<bool>,
    #[serde(default)]
    pub disclosed_to_reader_chapter: Option<i64>,
    #[serde(default)]
    pub provenance_ref: Option<String>,
    #[serde(default)]
    pub author_id: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TemporalQueryInput {
    pub view: String,
    #[serde(default)]
    pub domain: Option<String>,
    #[serde(default)]
    pub branch_id: Option<String>,
    #[serde(default)]
    pub lane: Option<String>,
    #[serde(default)]
    pub from_utc: Option<String>,
    #[serde(default)]
    pub to_utc: Option<String>,
    #[serde(default)]
    pub knowledge_at_utc: Option<String>,
    #[serde(default)]
    pub event_at_utc: Option<String>,
    #[serde(default)]
    pub as_of_chapter: Option<i64>,
    #[serde(default)]
    pub perspective: Option<String>,
    #[serde(default)]
    pub subject_ref: Option<String>,
    #[serde(default)]
    pub include_sealed: bool,
    #[serde(default)]
    pub limit: Option<usize>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DomainProjectInput {
    pub action: String,
    #[serde(default)]
    pub domain: Option<String>,
    #[serde(default)]
    pub branch_id: Option<String>,
    #[serde(default)]
    pub entity_id: Option<String>,
    #[serde(default)]
    pub query: Option<String>,
    #[serde(default)]
    pub as_of_chapter: Option<i64>,
    #[serde(default)]
    pub perspective: Option<String>,
    #[serde(default)]
    pub include_sealed: bool,
    #[serde(default)]
    pub payload: Option<Value>,
}

#[derive(Clone, Debug)]
pub struct LegacyBoardImportRow {
    pub message_id: String,
    pub sender_connection_id: String,
    pub sender_agent_id: String,
    pub recipient_agent_id: Option<String>,
    pub channel: String,
    pub body: String,
    pub content_sha256: String,
    pub created_at_utc: String,
}
