//! Core types, namespaces, SHA-256 content pinning, authority status, capability roles, and
//! Phoenix graph projection models for Kammi V3.

use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::time::{SystemTime, UNIX_EPOCH};
use thiserror::Error;

pub const KAMMI_V3_SCHEMA: &str = "kammi.v3/1";

#[derive(Debug, Error, Eq, PartialEq)]
pub enum CoreError {
    #[error("invalid namespace '{0}': expected one of research, agent, phoenix, custody")]
    InvalidNamespace(String),
    #[error("capability denied: role '{role:?}' cannot invoke tool '{tool}'")]
    CapabilityDenied { role: PrincipalRole, tool: String },
    #[error("invalid identifier: {0}")]
    InvalidId(String),
    #[error("invalid evidence sha256 '{0}': expected 64 hexadecimal characters")]
    InvalidEvidenceHash(String),
}

/// Top-level graph namespace firewall.
/// - `Research`: experiments, hypotheses, artifacts, seals, receipts (JEV, E012, QPS)
/// - `Agent`: cross-agent working memory, tasks, plans, pain signals
/// - `Phoenix`: read-only projection imported from a running Phoenix Native workspace
/// - `Custody`: sealed grants, adjudication receipts, authority metadata (custody role writes only)
#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Namespace {
    Research,
    Agent,
    Phoenix,
    Custody,
}

impl Namespace {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Research => "research",
            Self::Agent => "agent",
            Self::Phoenix => "phoenix",
            Self::Custody => "custody",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, CoreError> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "research" => Ok(Self::Research),
            "agent" => Ok(Self::Agent),
            "phoenix" => Ok(Self::Phoenix),
            "custody" => Ok(Self::Custody),
            other => Err(CoreError::InvalidNamespace(other.to_string())),
        }
    }
}

/// Claim/node authority tier.
///
/// All claims start as `Proposed`. Contradiction and supersession edges are graph records,
/// never automatic proofs of authority. Only `PrincipalRole::Custody` can promote a node to
/// `Verified` or `Governing` (and doing so requires a bound 64-hex `evidence_sha256`).
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AuthorityStatus {
    #[default]
    Proposed,
    Verified,
    Governing,
}

impl AuthorityStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Proposed => "proposed",
            Self::Verified => "verified",
            Self::Governing => "governing",
        }
    }

    pub fn is_elevated(self) -> bool {
        matches!(self, Self::Verified | Self::Governing)
    }
}

/// Scoped MCP client role enforced by `kammid` on every request.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PrincipalRole {
    /// Read-only graph + read-only Phoenix bridge queries.
    Reader,
    /// Graph read/write in `research` and `agent` namespaces (proposed claims only), pain signals, read-only Phoenix.
    Worker,
    /// Independent reviewer: read-only + can commit adjudication/review `Receipt` or `Note` nodes without touching custody keys.
    Reviewer,
    /// Authoritative custody / Chief role: full access including `custody` namespace, claim promotion, & grant issuance.
    Custody,
}

impl PrincipalRole {
    /// Whether this role can directly write/upsert nodes in `ns`.
    /// Note: `Namespace::Phoenix` is reserved for read-only workspace sync (`phoenix_sync_workspace`)
    /// or `Custody`; `Worker` and `Reviewer` cannot forge `phoenix:*` nodes via `graph_upsert_node`.
    pub fn can_write_namespace(self, ns: Namespace) -> bool {
        match (self, ns) {
            (Self::Custody, _) => true,
            (Self::Worker, Namespace::Research | Namespace::Agent) => true,
            (Self::Reviewer, Namespace::Research | Namespace::Agent) => true,
            _ => false,
        }
    }

    pub fn can_promote_authority(self) -> bool {
        matches!(self, Self::Custody)
    }

    pub fn can_invoke_tool(self, tool: &str) -> bool {
        if tool.starts_with("custody_") {
            return matches!(self, Self::Custody);
        }
        if matches!(
            tool,
            "graph_checkpoint" | "graph_record_pain" | "phoenix_sync_workspace"
        ) {
            return matches!(self, Self::Worker | Self::Custody);
        }
        if matches!(tool, "graph_upsert_node" | "graph_link" | "graph_supersede") {
            return matches!(self, Self::Worker | Self::Reviewer | Self::Custody);
        }
        // All read / traverse / query / consistency / phoenix read-only tools are permitted for any authenticated role
        true
    }
}

/// Semantic node category stored in `mentedb-storage` and indexed in `mentedb-graph`.
#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NodeKind {
    Entity,
    Fact,
    Hypothesis,
    Experiment,
    Artifact,
    Receipt,
    PainSignal,
    Note,
    AgentSession,
    Grant,
}

impl NodeKind {
    /// Numeric visual kind ID compatible with Phoenix Native `graph-model::NodeVisual.kind`.
    pub fn visual_kind_id(self) -> u16 {
        match self {
            Self::Entity => 1,
            Self::Fact => 2,
            Self::Hypothesis => 3,
            Self::Experiment => 4,
            Self::Artifact => 5,
            Self::Receipt => 6,
            Self::PainSignal => 7,
            Self::Note => 8,
            Self::AgentSession => 9,
            Self::Grant => 10,
        }
    }

    pub fn visual_color(self) -> [f32; 4] {
        match self {
            Self::Entity => [0.24, 0.78, 0.56, 1.0],
            Self::Fact => [0.35, 0.65, 0.96, 1.0],
            Self::Hypothesis => [0.74, 0.52, 0.96, 1.0],
            Self::Experiment => [0.96, 0.72, 0.28, 1.0],
            Self::Artifact => [0.55, 0.80, 0.88, 1.0],
            Self::Receipt => [0.42, 0.88, 0.48, 1.0],
            Self::PainSignal => [0.95, 0.30, 0.34, 1.0],
            Self::Note => [0.85, 0.88, 0.92, 1.0],
            Self::AgentSession => [0.92, 0.56, 0.76, 1.0],
            Self::Grant => [0.98, 0.86, 0.36, 1.0],
        }
    }
}

/// Semantic directed edge relation indexed in `mentedb-graph`.
#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EdgeKind {
    RelatesTo,
    DerivedFrom,
    Supersedes,
    Contradicts,
    VerifiedBy,
    Produced,
    BlockedBy,
    Mentions,
    PainFor,
    PartOf,
}

impl EdgeKind {
    pub fn visual_kind_id(self) -> u16 {
        match self {
            Self::RelatesTo => 1,
            Self::DerivedFrom => 2,
            Self::Supersedes => 3,
            Self::Contradicts => 4,
            Self::VerifiedBy => 5,
            Self::Produced => 6,
            Self::BlockedBy => 7,
            Self::Mentions => 8,
            Self::PainFor => 9,
            Self::PartOf => 10,
        }
    }

    pub fn visual_color(self) -> [f32; 4] {
        match self {
            Self::Contradicts | Self::BlockedBy | Self::PainFor => [0.95, 0.32, 0.36, 0.9],
            Self::Supersedes => [0.96, 0.72, 0.28, 0.85],
            Self::VerifiedBy => [0.35, 0.86, 0.52, 0.85],
            _ => [0.55, 0.68, 0.78, 0.65],
        }
    }
}

/// Durable graph node record persisted in `mentedb-storage`.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct KammiNode {
    pub key: String,
    pub graph_id: u64,
    pub namespace: Namespace,
    pub kind: NodeKind,
    pub title: String,
    pub summary: String,
    pub tags: Vec<String>,
    pub content_sha256: String,
    #[serde(default)]
    pub evidence_sha256: Option<String>,
    #[serde(default)]
    pub authority_status: AuthorityStatus,
    pub source_uri: Option<String>,
    pub metadata: Value,
    pub active: bool,
    pub superseded_by: Option<String>,
    pub created_ms: u64,
    pub updated_ms: u64,
}

/// Durable typed edge record persisted in `mentedb-storage` & mirrored in `mentedb-graph` CSR/CSC.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct KammiEdge {
    pub id: String,
    pub source_key: String,
    pub target_key: String,
    pub source_graph_id: u64,
    pub target_graph_id: u64,
    pub kind: EdgeKind,
    pub weight: f32,
    pub rationale: String,
    pub created_ms: u64,
}

/// Phoenix Native `graph-model::GraphSnapshot` compatible JSON projection for `graph-render-wgpu`.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PhoenixNodeVisual {
    pub id: u64,
    pub position: [f32; 3],
    pub radius: f32,
    pub color: [f32; 4],
    pub kind: u16,
    pub flags: u16,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PhoenixEdgeVisual {
    pub id: u64,
    pub source: u64,
    pub target: u64,
    pub width: f32,
    pub color: [f32; 4],
    pub kind: u16,
    pub flags: u16,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PhoenixGraphSnapshot {
    pub revision: u64,
    pub nodes: Vec<PhoenixNodeVisual>,
    pub edges: Vec<PhoenixEdgeVisual>,
    pub labels: Vec<PhoenixNodeLabel>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PhoenixNodeLabel {
    pub id: u64,
    pub key: String,
    pub namespace: Namespace,
    pub kind: NodeKind,
    pub title: String,
    pub active: bool,
}

/// Future pluggable embedding hook (zero heavy models required at startup).
pub trait EmbeddingProvider: Send + Sync {
    fn model_id(&self) -> &str;
    fn dimension(&self) -> usize;
    fn embed(&self, text: &str) -> Result<Vec<f32>, String>;
}

pub fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    let out = h.finalize();
    let mut s = String::with_capacity(64);
    for b in out {
        use std::fmt::Write as _;
        let _ = write!(s, "{b:02x}");
    }
    s
}

/// Validates a 64-character hexadecimal SHA-256 string and normalizes it to lowercase.
pub fn validate_sha256_hex(raw: &str) -> Result<String, CoreError> {
    let trimmed = raw.trim();
    if trimmed.len() != 64 || !trimmed.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(CoreError::InvalidEvidenceHash(raw.to_string()));
    }
    Ok(trimmed.to_ascii_lowercase())
}

pub fn canonical_node_key(namespace: Namespace, raw_id: &str) -> Result<String, CoreError> {
    let trimmed = raw_id.trim();
    if trimmed.is_empty() || trimmed.len() > 200 {
        return Err(CoreError::InvalidId("node id must be 1..=200 chars".into()));
    }
    if trimmed.chars().any(|c| c.is_control() || c == '\0') {
        return Err(CoreError::InvalidId(
            "node id cannot contain control characters".into(),
        ));
    }
    let prefix = format!("{}:", namespace.as_str());
    let body = if let Some(rest) = trimmed.strip_prefix(&prefix) {
        rest
    } else if let Some((other_ns, _)) = trimmed.split_once(':') {
        if Namespace::parse(other_ns).is_ok() {
            return Err(CoreError::InvalidId(format!(
                "node id '{trimmed}' specifies conflicting namespace prefix '{other_ns}:' for namespace '{}'",
                namespace.as_str()
            )));
        }
        trimmed
    } else {
        trimmed
    };
    if body.trim().is_empty() {
        return Err(CoreError::InvalidId("node id body cannot be empty".into()));
    }
    Ok(format!("{prefix}{}", body.trim()))
}

pub fn parse_node_namespace(key: &str) -> Result<Namespace, CoreError> {
    let Some((ns_raw, rest)) = key.trim().split_once(':') else {
        return Err(CoreError::InvalidId(format!(
            "key '{key}' is missing '<namespace>:' prefix"
        )));
    };
    if rest.trim().is_empty() {
        return Err(CoreError::InvalidId(format!(
            "key '{key}' has empty identifier after namespace prefix"
        )));
    }
    Namespace::parse(ns_raw)
}
