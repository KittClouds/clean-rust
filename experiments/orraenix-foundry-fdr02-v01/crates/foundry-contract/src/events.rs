use serde::{Deserialize, Serialize};

use crate::identities::{ContentId, Digest, FileId, GenerationId, RepositoryId, RevisionId, WorktreeId};

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum FoundryEvent {
    SourceAdded {
        generation: GenerationId,
        worktree: WorktreeId,
        file_id: FileId,
        path: String,
        content_id: ContentId,
    },
    ContentChanged {
        generation: GenerationId,
        worktree: WorktreeId,
        file_id: FileId,
        path: String,
        previous_content: Option<Digest>,
        new_content: ContentId,
    },
    SourceMoved {
        generation: GenerationId,
        worktree: WorktreeId,
        file_id: FileId,
        from_path: String,
        to_path: String,
        content_id: ContentId,
    },
    SourceDeleted {
        generation: GenerationId,
        worktree: WorktreeId,
        file_id: FileId,
        path: String,
    },
    WorktreeChanged {
        generation: GenerationId,
        repository: RepositoryId,
        worktree: WorktreeId,
        revision: RevisionId,
        branch: Option<String>,
        head_commit: Option<String>,
        offline: bool,
    },
    RevisionPublished {
        generation: GenerationId,
        repository: RepositoryId,
        worktree: WorktreeId,
        revision: RevisionId,
        changed_bindings: usize,
    },
    AccessRevoked {
        generation: GenerationId,
        principal_id: String,
        scope_id: String,
    },
    GenerationRetired {
        generation: GenerationId,
        reclaimed_contents: usize,
    },
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ConsumerWatermark {
    pub consumer_id: String,
    pub last_generation: GenerationId,
    pub last_event_seq: u64,
    pub updated_at_unix_ms: u64,
}
