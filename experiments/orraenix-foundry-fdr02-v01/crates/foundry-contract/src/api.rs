use serde::{Deserialize, Serialize};

use crate::error::SourceError;
use crate::events::FoundryEvent;
use crate::identities::{
    ContentId, Digest, FileId, GenerationId, GitOid, RepositoryId, RevisionId, WorkingState,
    WorktreeId,
};
use crate::policy::ActorContext;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RevisionRequest {
    pub actor: ActorContext,
    pub worktree: WorktreeId,
    pub generation: Option<GenerationId>,
    pub git_commit: Option<GitOid>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RevisionHandle {
    pub repository: RepositoryId,
    pub worktree: WorktreeId,
    pub revision: RevisionId,
    pub generation: GenerationId,
    pub branch: Option<String>,
    pub head_commit: Option<GitOid>,
    pub offline: bool,
    pub completeness: ReceiptCompleteness,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FileQuery {
    pub actor: ActorContext,
    pub worktree: WorktreeId,
    pub generation: Option<GenerationId>,
    pub path_prefix: Option<String>,
    pub offset: usize,
    pub limit: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FileBindingSummary {
    pub file_id: FileId,
    pub path: String,
    pub content_id: ContentId,
    pub working_state: WorkingState,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FilePage {
    pub generation: GenerationId,
    pub revision: RevisionId,
    pub files: Vec<FileBindingSummary>,
    pub next_offset: Option<usize>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SpanRequest {
    pub actor: ActorContext,
    pub worktree: WorktreeId,
    pub generation: Option<GenerationId>,
    pub path: String,
    pub byte_start: Option<u64>,
    pub byte_end: Option<u64>,
    pub verify_content_integrity: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ReceiptCompleteness {
    Exact,
    UnavailableOffline,
    HistoricalUnavailable,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SourceReceipt {
    pub repository: String,
    pub worktree: String,
    pub revision: String,
    pub generation: u64,
    pub path: String,
    pub content_id: String,
    pub sha256: String,
    pub byte_start: u64,
    pub byte_end: u64,
    pub line_start: u32,
    pub line_end: u32,
    pub working_state: WorkingState,
    pub completeness: ReceiptCompleteness,
    pub text: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ChangeRequest {
    pub actor: ActorContext,
    pub since_generation: GenerationId,
    pub until_generation: Option<GenerationId>,
    pub worktree: Option<WorktreeId>,
    pub limit: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ChangePage {
    pub current_generation: GenerationId,
    pub events: Vec<(u64, FoundryEvent)>,
    pub truncated: bool,
}

pub trait SourceCatalog {
    fn resolve_revision(&self, request: RevisionRequest) -> Result<RevisionHandle, SourceError>;
    fn list_files(&self, request: FileQuery) -> Result<FilePage, SourceError>;
    fn read_span(&self, request: SpanRequest) -> Result<SourceReceipt, SourceError>;
    fn changes_since(&self, request: ChangeRequest) -> Result<ChangePage, SourceError>;
}

pub fn count_lines_in_span(full: &[u8], byte_start: u64, byte_end: u64) -> (u32, u32) {
    let end = (byte_end as usize).min(full.len());
    let start = (byte_start as usize).min(end);
    let prefix_lines = full[..start].iter().filter(|&&b| b == b'\n').count() as u32 + 1;
    let inner_newlines = full[start..end].iter().filter(|&&b| b == b'\n').count() as u32;
    (prefix_lines, prefix_lines + inner_newlines)
}

pub fn content_id_of(bytes: &[u8]) -> ContentId {
    ContentId {
        blake3: Digest(*blake3::hash(bytes).as_bytes()),
        sha256: Digest::ZERO, // populated cleanly in foundry-content when hashing streams
        byte_len: bytes.len() as u64,
    }
}
