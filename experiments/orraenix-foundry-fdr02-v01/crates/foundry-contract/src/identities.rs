use std::fmt;

use serde::{Deserialize, Serialize};

/// 32-byte digest formatted as lowercase hex for external JSON interchange.
#[derive(Clone, Copy, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
pub struct Digest(pub [u8; 32]);

impl Digest {
    pub const ZERO: Self = Self([0u8; 32]);

    pub fn from_blake3(bytes: &[u8]) -> Self {
        Self(*blake3::hash(bytes).as_bytes())
    }

    pub fn to_hex(self) -> String {
        let mut s = String::with_capacity(64);
        for b in self.0 {
            use std::fmt::Write;
            let _ = write!(&mut s, "{b:02x}");
        }
        s
    }

    pub fn short_hex(self) -> String {
        self.to_hex()[..16].to_owned()
    }
}

impl fmt::Debug for Digest {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "Digest({})", self.short_hex())
    }
}

impl fmt::Display for Digest {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.to_hex())
    }
}

/// Persistent identity of a logical repository (Git common-dir derived or explicit standalone project).
#[derive(Clone, Eq, Hash, Ord, PartialEq, PartialOrd, Debug, Serialize, Deserialize)]
pub struct RepositoryId(pub String);

/// Independent checkout or working directory (distinct even when sharing Git common objects).
#[derive(Clone, Eq, Hash, Ord, PartialEq, PartialOrd, Debug, Serialize, Deserialize)]
pub struct WorktreeId(pub String);

/// Immutable observed source state (combination of Git HEAD/index and working tree state).
#[derive(Clone, Eq, Hash, Ord, PartialEq, PartialOrd, Debug, Serialize, Deserialize)]
pub struct RevisionId(pub String);

/// Logical file lineage (survives renames/moves within a worktree or repository).
#[derive(Clone, Copy, Eq, Hash, Ord, PartialEq, PartialOrd, Debug, Serialize, Deserialize)]
pub struct FileId(pub u64);

/// Content-addressed identity of exact file bytes (BLAKE3 primary + SHA-256 compatibility).
#[derive(Clone, Copy, Eq, Hash, Ord, PartialEq, PartialOrd, Debug, Serialize, Deserialize)]
pub struct ContentId {
    pub blake3: Digest,
    pub sha256: Digest,
    pub byte_len: u64,
}

/// Exact UTF-8 byte & line span within a content revision.
#[derive(Clone, Copy, Eq, Hash, Ord, PartialEq, PartialOrd, Debug, Serialize, Deserialize)]
pub struct SpanId {
    pub content_id: Digest,
    pub byte_start: u64,
    pub byte_end: u64,
    pub line_start: u32,
    pub line_end: u32,
}

/// Monotonically increasing coherently published catalog generation.
#[derive(Clone, Copy, Eq, Hash, Ord, PartialEq, PartialOrd, Debug, Serialize, Deserialize)]
pub struct GenerationId(pub u64);

/// Raw Git SHA-1 (20B zero-padded or SHA-256 32B) object ID.
#[derive(Clone, Eq, Hash, Ord, PartialEq, PartialOrd, Debug, Serialize, Deserialize)]
pub struct GitOid(pub String);

#[derive(Clone, Copy, Eq, Hash, PartialEq, Debug, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum WorkingState {
    Committed,
    Modified,
    Staged,
    Untracked,
    Deleted,
    Renamed,
    OfflineUnavailable,
}

impl WorkingState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Committed => "committed",
            Self::Modified => "modified",
            Self::Staged => "staged",
            Self::Untracked => "untracked",
            Self::Deleted => "deleted",
            Self::Renamed => "renamed",
            Self::OfflineUnavailable => "offline_unavailable",
        }
    }

    pub fn from_str(s: &str) -> Option<Self> {
        match s {
            "committed" => Some(Self::Committed),
            "modified" => Some(Self::Modified),
            "staged" => Some(Self::Staged),
            "untracked" => Some(Self::Untracked),
            "deleted" => Some(Self::Deleted),
            "renamed" => Some(Self::Renamed),
            "offline_unavailable" => Some(Self::OfflineUnavailable),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SourceRevision {
    pub revision_id: RevisionId,
    pub repository: RepositoryId,
    pub worktree: WorktreeId,
    pub branch: Option<String>,
    pub detached_head: bool,
    pub head_commit: Option<GitOid>,
    pub index_digest: Option<Digest>,
    pub working_tree_digest: Digest,
    pub parent: Option<RevisionId>,
    pub generation: GenerationId,
    pub observed_at: u64,
}

/// Deterministic identity derivation constructors preserving strict domain separation:
/// identical bytes NEVER collapse RepositoryId, WorktreeId, RevisionId, or FileId.
pub fn derive_repository_id(kind_tag: &str, canonical_anchor: &str) -> RepositoryId {
    let mut h = blake3::Hasher::new();
    h.update(b"orraenix.foundry.repo/v1\0");
    h.update(kind_tag.as_bytes());
    h.update(b"\0");
    h.update(canonical_anchor.as_bytes());
    let d = Digest(*h.finalize().as_bytes());
    RepositoryId(format!("repo:{}", d.short_hex()))
}

pub fn derive_worktree_id(
    repository: &RepositoryId,
    volume_identity: &str,
    canonical_root: &str,
) -> WorktreeId {
    let mut h = blake3::Hasher::new();
    h.update(b"orraenix.foundry.worktree/v1\0");
    h.update(repository.0.as_bytes());
    h.update(b"\0");
    h.update(volume_identity.as_bytes());
    h.update(b"\0");
    h.update(canonical_root.as_bytes());
    let d = Digest(*h.finalize().as_bytes());
    WorktreeId(format!("wt:{}", d.short_hex()))
}

pub fn derive_revision_id(
    worktree: &WorktreeId,
    head_commit: Option<&GitOid>,
    index_digest: Option<Digest>,
    working_tree_digest: Digest,
    generation: GenerationId,
) -> RevisionId {
    let mut h = blake3::Hasher::new();
    h.update(b"orraenix.foundry.revision/v1\0");
    h.update(worktree.0.as_bytes());
    h.update(b"\0");
    if let Some(oid) = head_commit {
        h.update(oid.0.as_bytes());
    }
    h.update(b"\0");
    if let Some(idx) = index_digest {
        h.update(&idx.0);
    }
    h.update(b"\0");
    h.update(&working_tree_digest.0);
    h.update(&generation.0.to_le_bytes());
    let d = Digest(*h.finalize().as_bytes());
    RevisionId(format!("rev:g{}-{}", generation.0, d.short_hex()))
}
