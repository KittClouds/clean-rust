use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum DatabaseError {
    #[error("SQLite operation failed: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("invalid input: {0}")]
    InvalidInput(String),
    #[error("resource already exists: {0}")]
    ResourceAlreadyExists(String),
    #[error("resource does not exist: {0}")]
    ResourceNotFound(String),
    #[error("revision does not exist: {resource_id}/{revision_id}")]
    RevisionNotFound {
        resource_id: String,
        revision_id: String,
    },
    #[error("revision ID already exists: {0}")]
    RevisionAlreadyExists(String),
    #[error("expected revision belongs to another resource: {0}")]
    InvalidExpectedRevisionOwner(String),
    #[error("stale revision for {resource_id}: expected {expected:?}, current {actual:?}")]
    StaleRevision {
        resource_id: String,
        expected: Option<String>,
        actual: Option<String>,
    },
    #[error("read-set changed for {resource_id}: expected {expected:?}, current {actual:?}")]
    StaleReadSet {
        resource_id: String,
        expected: Option<String>,
        actual: Option<String>,
    },
    #[error("read-set repeats resource identity: {0}")]
    DuplicateReadSetResource(String),
    #[error("generation is not available: {resource_id}/{revision_id}")]
    GenerationUnavailable {
        resource_id: String,
        revision_id: String,
    },
    #[error("generation is not current: {0}")]
    GenerationNotCurrent(String),
    #[error("generation is invalid: {0}")]
    GenerationInvalid(String),
    #[error("coordinate names a different generation than the resolver request")]
    GenerationMismatch,
    #[error("generation ordinal is not present: {0}")]
    CoordinateNotFound(u32),
    #[error("idempotency key was reused with different request content: {0}")]
    IdempotencyConflict(String),
    #[error("payload digest collision or inconsistent stored content")]
    PayloadDigestCollision,
    #[error("relation ID already exists: {0}")]
    RelationAlreadyExists(String),
    #[error("relation with the same typed endpoints already exists")]
    DuplicateRelation,
    #[error("payload range is outside the stored payload")]
    RangeOutOfBounds,
    #[error("revision is not declared as UTF-8 text")]
    NotUtf8Text,
    #[error("requested text range splits a UTF-8 codepoint")]
    InvalidUtf8Boundary,
    #[error("stored text revision contains invalid UTF-8")]
    InvalidStoredUtf8,
    #[error("unsupported schema version {0}")]
    UnsupportedSchemaVersion(i64),
    #[error("backup destination already exists: {0}")]
    BackupDestinationExists(String),
    #[error("system clock is before Unix epoch")]
    ClockBeforeEpoch,
}

#[derive(Clone, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
pub struct RevisionRef {
    pub resource_id: String,
    pub revision_id: String,
}

impl RevisionRef {
    pub fn new(resource_id: impl Into<String>, revision_id: impl Into<String>) -> Self {
        Self {
            resource_id: resource_id.into(),
            revision_id: revision_id.into(),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RelationKind {
    Supersedes,
    DependsOn,
    Supports,
    Contradicts,
}

impl RelationKind {
    pub(crate) fn as_str(self) -> &'static str {
        match self {
            Self::Supersedes => "supersedes",
            Self::DependsOn => "depends_on",
            Self::Supports => "supports",
            Self::Contradicts => "contradicts",
        }
    }

    pub(crate) fn parse(value: &str) -> Option<Self> {
        match value {
            "supersedes" => Some(Self::Supersedes),
            "depends_on" => Some(Self::DependsOn),
            "supports" => Some(Self::Supports),
            "contradicts" => Some(Self::Contradicts),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct RelationInput {
    pub relation_id: String,
    pub kind: RelationKind,
    pub from: RevisionRef,
    pub to: RevisionRef,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Relation {
    pub relation_id: String,
    pub kind: RelationKind,
    pub from: RevisionRef,
    pub to: RevisionRef,
    pub created_commit_id: String,
}

impl Relation {
    pub(crate) fn from_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<Self> {
        let kind_text: String = row.get(1)?;
        let kind = RelationKind::parse(&kind_text).ok_or_else(|| {
            rusqlite::Error::FromSqlConversionFailure(
                1,
                rusqlite::types::Type::Text,
                std::io::Error::other(format!("unknown relation kind {kind_text}")).into(),
            )
        })?;
        Ok(Self {
            relation_id: row.get(0)?,
            kind,
            from: RevisionRef::new(row.get::<_, String>(2)?, row.get::<_, String>(3)?),
            to: RevisionRef::new(row.get::<_, String>(4)?, row.get::<_, String>(5)?),
            created_commit_id: row.get(6)?,
        })
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct RevisionInput {
    pub revision_id: String,
    pub format_id: String,
    pub schema_id: String,
    pub payload: Vec<u8>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ResourceMutation {
    pub resource_id: String,
    /// `None` creates a resource; `Some` performs a compare-and-swap update.
    pub expected_current: Option<RevisionRef>,
    pub revision: RevisionInput,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ChangeSet {
    pub commit_id: String,
    pub idempotency_key: String,
    pub resources: Vec<ResourceMutation>,
    pub relations: Vec<RelationInput>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ResourceHeadExpectation {
    pub resource_id: String,
    pub current_revision_id: Option<String>,
}

impl ResourceHeadExpectation {
    pub fn new(
        resource_id: impl Into<String>,
        current_revision_id: Option<impl Into<String>>,
    ) -> Self {
        Self {
            resource_id: resource_id.into(),
            current_revision_id: current_revision_id.map(Into::into),
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct CommitReceipt {
    pub commit_id: String,
    pub idempotency_key: String,
    pub committed_unix_ms: u64,
    pub resources_changed: usize,
    pub revisions_created: usize,
    pub relations_created: usize,
    pub replayed: bool,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct Resource {
    pub resource_id: String,
    pub current_revision_id: String,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Revision {
    pub reference: RevisionRef,
    pub payload_digest: [u8; 32],
    pub payload_length: u64,
    pub format_id: String,
    pub schema_id: String,
    pub created_commit_id: String,
    pub created_unix_ms: u64,
    pub payload: Vec<u8>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct RevisionMetadata {
    pub reference: RevisionRef,
    pub payload_digest: [u8; 32],
    pub payload_length: u64,
    pub format_id: String,
    pub schema_id: String,
    pub created_commit_id: String,
    pub created_unix_ms: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct PayloadRange {
    pub offset: u64,
    pub length: usize,
}
