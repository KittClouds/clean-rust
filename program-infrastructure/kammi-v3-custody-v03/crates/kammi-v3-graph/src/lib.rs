//! Kammi V3 durable knowledge & agent graph backed by `mentedb-storage 0.48.1` and
//! `mentedb-graph 0.48.1` (zero heavy embedding models required; pluggable later).
//!
//! Concurrency: `StorageEngine::open` holds an exclusive `LOCK` file on `<data_dir>/storage`.
//! `kammid` owns the single `KammiGraphStore` instance and serves concurrent MCP clients cleanly.

use kammi_v3_core::{
    canonical_node_key, compute_promotion_digest, is_reserved_research_key, now_ms, sha256_hex,
    validate_sha256_hex, AuthorityStatus, CoreError, EdgeKind, KammiEdge, KammiNode, Namespace,
    NodeKind, PhoenixEdgeVisual, PhoenixGraphSnapshot, PhoenixNodeLabel, PhoenixNodeVisual,
    PrincipalRole, SCORING_RECEIPT_KEY_PREFIX,
};
use mentedb_core::edge::{EdgeType, MemoryEdge};
use mentedb_core::memory::MemoryType;
use mentedb_core::types::{AgentId, MemoryId};
use mentedb_core::MemoryNode;
use mentedb_graph::{
    bfs, bfs_filtered, detect_cycles, find_superseded, shortest_path, GraphManager,
};
use mentedb_storage::{PageId, StorageEngine};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::{HashMap, HashSet, VecDeque};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, RwLock};
use thiserror::Error;

pub mod custody;
pub mod research;
pub use custody::{
    HashedArtifactReport, PanelLifecycleStage, PendingPromotionEntry, PromotionRequestRecord,
    ScorerReceiptInput, ScorerReceiptResult, SignedGrantExecutionReceipt,
};
pub use research::{
    ArtifactClass, ArtifactRegistration, ExternalArtifactRegistration, LinkWriteReceipt,
    RegisterArtifactInput, RegisterExternalArtifactInput, RegisterRunInput, ResearchLinkInput,
    ResearchLinkRegistration, RetentionClass, ReviewKind, ReviewLabel, RunArtifactRef,
    RunRegistration, RunStatus, RunView, SetRunStatusInput, WriteReceipt,
};

#[derive(Debug, Error)]
pub enum GraphStoreError {
    #[error("core error: {0}")]
    Core(#[from] CoreError),
    #[error("mentedb error: {0}")]
    Mente(#[from] mentedb_core::MenteError),
    #[error("serialization error: {0}")]
    Serde(#[from] serde_json::Error),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("node not found: {0}")]
    NodeNotFound(String),
    #[error("authority boundary violation: {0}")]
    AuthorityViolation(String),
    #[error("evidence hash mismatch on '{key}': bound to '{expected}', attempted '{actual}'")]
    EvidenceHashMismatch {
        key: String,
        expected: String,
        actual: String,
    },
    #[error("supersession cycle detected involving '{0}' -> '{1}'")]
    SupersessionCycle(String, String),
    #[error("artifact allowlist violation: {0}")]
    ArtifactAllowlistDenied(String),
    #[error("signed grant nonce '{0}' has already been consumed")]
    NonceAlreadyConsumed(String),
    #[error("sealed panel '{0}' has already been consumed/retired")]
    PanelAlreadyConsumed(String),
    #[error(
        "promotion digest mismatch on '{key}': expected '{expected}', live digest is '{actual}'"
    )]
    PromotionDigestMismatch {
        key: String,
        expected: String,
        actual: String,
    },
    #[error("simulated power loss crash injected at '{0}'")]
    SimulatedCrash(String),
    #[error("record already exists and is create-only: {0}")]
    AlreadyExists(String),
    #[error("invalid research registration: {0}")]
    InvalidResearchInput(String),
}

impl GraphStoreError {
    /// Whether this error is an authority/permission refusal (reported as `ACCESS_DENIED`),
    /// as opposed to malformed input, missing nodes, or storage failures.
    pub fn is_access_denied(&self) -> bool {
        matches!(
            self,
            Self::AuthorityViolation(_)
                | Self::ArtifactAllowlistDenied(_)
                | Self::Core(CoreError::CapabilityDenied { .. })
        )
    }
}

/// How `upsert_node_core` treats an existing key.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum WriteMode {
    /// Generic upsert: may update an existing node (subject to authority/attribution guards);
    /// refuses reserved create-only research keys for non-Custody roles.
    Upsert,
    /// Create-only: fails with `AlreadyExists` if the key is present.
    CreateOnly,
    /// Internal research-module update of a reserved key (run status transition).
    ResearchInternal,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct UpsertNodeInput {
    pub namespace: Namespace,
    pub id: String,
    pub kind: NodeKind,
    pub title: String,
    pub summary: String,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub evidence_sha256: Option<String>,
    #[serde(default)]
    pub authority_status: Option<AuthorityStatus>,
    #[serde(default)]
    pub source_uri: Option<String>,
    #[serde(default)]
    pub metadata: Value,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LinkInput {
    pub source_key: String,
    pub target_key: String,
    pub kind: EdgeKind,
    #[serde(default = "default_weight")]
    pub weight: f32,
    #[serde(default)]
    pub rationale: String,
}

fn default_weight() -> f32 {
    1.0
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RecordPainInput {
    pub id: String,
    pub title: String,
    pub lesson: String,
    #[serde(default)]
    pub targets: Vec<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub metadata: Value,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TraverseHit {
    pub depth: usize,
    pub node: KammiNode,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ContradictionPair {
    pub source_key: String,
    pub target_key: String,
    pub edge_type: String,
    pub weight: f32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GraphStats {
    pub data_dir: String,
    pub node_count: usize,
    pub active_node_count: usize,
    pub edge_count: usize,
    pub pain_signal_count: usize,
    pub contradiction_edge_count: usize,
    pub supersedes_edge_count: usize,
    pub revision: u64,
    pub identity_sha256: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct GraphConsistencyReport {
    pub consistent: bool,
    pub storage_record_count: usize,
    pub index_node_count: usize,
    pub graph_node_count: usize,
    pub edge_count: usize,
    pub orphan_graph_nodes: usize,
    pub dangling_edges: usize,
    pub supersession_cycles: usize,
    pub identity_sha256: String,
}

#[derive(Default)]
struct MemoryIndex {
    key_to_entry: HashMap<String, (MemoryId, PageId, KammiNode)>,
    id_to_key: HashMap<MemoryId, String>,
    next_visual_id: u64,
    revision: u64,
}

pub struct KammiGraphStore {
    data_dir: PathBuf,
    graph_dir: PathBuf,
    storage: StorageEngine,
    graph: GraphManager,
    agent_id: AgentId,
    index: RwLock<MemoryIndex>,
    pub(crate) custody_wal: Mutex<custody::CustodyWalState>,
    pub(crate) artifact_allowlist_roots: RwLock<Vec<PathBuf>>,
    /// Additional (operator-configured) deny substrings on top of the built-in exclusions.
    pub(crate) artifact_deny_extra: RwLock<Vec<String>>,
    /// Serializes research run/artifact registration so attempt numbering is atomic.
    pub(crate) research_lock: Mutex<()>,
}

fn map_node_kind_to_memory_type(kind: NodeKind) -> MemoryType {
    match kind {
        NodeKind::PainSignal => MemoryType::AntiPattern,
        NodeKind::Hypothesis | NodeKind::Experiment => MemoryType::Reasoning,
        NodeKind::Note | NodeKind::AgentSession => MemoryType::Episodic,
        _ => MemoryType::Semantic,
    }
}

fn map_edge_kind_to_mente(kind: EdgeKind) -> EdgeType {
    match kind {
        EdgeKind::DerivedFrom => EdgeType::Derived,
        EdgeKind::Supersedes => EdgeType::Supersedes,
        EdgeKind::Contradicts => EdgeType::Contradicts,
        EdgeKind::VerifiedBy => EdgeType::Supports,
        EdgeKind::Produced | EdgeKind::BlockedBy | EdgeKind::PainFor => EdgeType::Caused,
        EdgeKind::PartOf => EdgeType::PartOf,
        EdgeKind::RelatesTo | EdgeKind::Mentions => EdgeType::Related,
    }
}

fn edge_label_to_kind(label: Option<&str>, etype: EdgeType) -> EdgeKind {
    if let Some(raw) = label {
        let prefix = raw.split('|').next().unwrap_or(raw);
        if let Ok(parsed) = serde_json::from_str::<EdgeKind>(&format!("\"{prefix}\"")) {
            return parsed;
        }
    }
    match etype {
        EdgeType::Derived => EdgeKind::DerivedFrom,
        EdgeType::Supersedes => EdgeKind::Supersedes,
        EdgeType::Contradicts => EdgeKind::Contradicts,
        EdgeType::Supports => EdgeKind::VerifiedBy,
        EdgeType::Caused => EdgeKind::Produced,
        EdgeType::PartOf => EdgeKind::PartOf,
        EdgeType::Before | EdgeType::Related => EdgeKind::RelatesTo,
    }
}

fn check_no_smuggled_authority_in_metadata(
    role: PrincipalRole,
    metadata: &Value,
) -> Result<(), GraphStoreError> {
    if role.can_promote_authority() {
        return Ok(());
    }
    if let Some(obj) = metadata.as_object() {
        for forbidden_key in ["authority_status", "governing", "verified_by_custody"] {
            if let Some(val) = obj.get(forbidden_key) {
                let s = val.as_str().unwrap_or("").to_ascii_lowercase();
                if val.as_bool() == Some(true)
                    || matches!(s.as_str(), "verified" | "governing" | "true")
                {
                    return Err(GraphStoreError::AuthorityViolation(format!(
                        "role '{role:?}' cannot smuggle authority promotion via metadata field '{forbidden_key}'"
                    )));
                }
            }
        }
    }
    Ok(())
}

impl KammiGraphStore {
    /// Open (or create) a single-owner MenteDB storage + graph directory.
    /// Holds an exclusive `LOCK` file on `<data_dir>/storage` for the process lifetime.
    /// Reconciles storage WAL and graph `edges.jsonl` WAL on open so any interrupted mutation
    /// recovers to a 100% consistent node/edge state.
    pub fn open(data_dir: &Path) -> Result<Self, GraphStoreError> {
        std::fs::create_dir_all(data_dir)?;
        let storage_dir = data_dir.join("storage");
        let graph_dir = data_dir.join("graph");
        std::fs::create_dir_all(&storage_dir)?;
        std::fs::create_dir_all(&graph_dir)?;

        let storage = StorageEngine::open(&storage_dir)?;
        let graph = GraphManager::open(&graph_dir)?;
        let custody_wal = custody::CustodyWalState::open(data_dir)?;

        let mut idx = MemoryIndex {
            next_visual_id: 1,
            revision: 1,
            ..Default::default()
        };

        for mapped in storage.memory_map()? {
            if let Ok(mem) = storage.load_memory(mapped.page) {
                if let Ok(mut node) = serde_json::from_str::<KammiNode>(&mem.content) {
                    if node.promotion_digest.is_none() {
                        node.promotion_digest = Some(node.canonical_promotion_digest());
                    }
                    if node.graph_id >= idx.next_visual_id {
                        idx.next_visual_id = node.graph_id + 1;
                    }
                    graph.add_memory(mem.id);
                    idx.id_to_key.insert(mem.id, node.key.clone());
                    idx.key_to_entry
                        .insert(node.key.clone(), (mem.id, mapped.page, node));
                }
            }
        }

        // Reconcile any orphan graph nodes left if a crash occurred between graph log and storage WAL.
        let orphan_ids: Vec<MemoryId> = {
            let g = graph.read_graph();
            g.node_ids()
                .iter()
                .copied()
                .filter(|id| g.contains_node(*id) && !idx.id_to_key.contains_key(id))
                .collect()
        };
        for orphan_id in orphan_ids {
            graph.remove_memory(orphan_id);
        }

        idx.revision = (idx.key_to_entry.len() as u64) + 1;

        let store = Self {
            data_dir: data_dir.to_path_buf(),
            graph_dir,
            storage,
            graph,
            agent_id: AgentId::nil(),
            index: RwLock::new(idx),
            custody_wal: Mutex::new(custody_wal),
            artifact_allowlist_roots: RwLock::new(Vec::new()),
            artifact_deny_extra: RwLock::new(Vec::new()),
            research_lock: Mutex::new(()),
        };
        store.recover_uncommitted_custody_wal()?;
        Ok(store)
    }

    pub fn upsert_node(&self, input: UpsertNodeInput) -> Result<KammiNode, GraphStoreError> {
        self.upsert_node_as(PrincipalRole::Worker, input)
    }

    /// Upsert a node under explicit role and namespace authority enforcement.
    pub fn upsert_node_as(
        &self,
        role: PrincipalRole,
        input: UpsertNodeInput,
    ) -> Result<KammiNode, GraphStoreError> {
        self.upsert_node_inner(role, input, false, false)
    }

    /// Internal entry point used exclusively by `phoenix_sync_workspace` to project read-only
    /// Phoenix workspace entries into `Namespace::Phoenix`.
    pub fn sync_phoenix_node(
        &self,
        role: PrincipalRole,
        mut input: UpsertNodeInput,
    ) -> Result<KammiNode, GraphStoreError> {
        if role != PrincipalRole::Custody {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' cannot sync Phoenix workspace projection (V03: phoenix:* writes are Custody-only)"
            )));
        }
        input.namespace = Namespace::Phoenix;
        input.authority_status = Some(AuthorityStatus::Proposed);
        self.upsert_node_inner(role, input, true, false)
    }

    pub(crate) fn upsert_node_inner(
        &self,
        role: PrincipalRole,
        input: UpsertNodeInput,
        allow_phoenix_sync: bool,
        internal_authorized_scorer: bool,
    ) -> Result<KammiNode, GraphStoreError> {
        self.upsert_node_core(
            role,
            input,
            allow_phoenix_sync,
            internal_authorized_scorer,
            WriteMode::Upsert,
        )
    }

    pub(crate) fn upsert_node_core(
        &self,
        role: PrincipalRole,
        input: UpsertNodeInput,
        allow_phoenix_sync: bool,
        internal_authorized_scorer: bool,
        mode: WriteMode,
    ) -> Result<KammiNode, GraphStoreError> {
        if role == PrincipalRole::Scorer && !internal_authorized_scorer {
            return Err(GraphStoreError::AuthorityViolation(
                "role 'Scorer' cannot call upsert_node directly; use scorer_record_sealed_receipt tied to an Owner ScoreSealed grant".into(),
            ));
        }

        if !(role.can_write_namespace(input.namespace)
            || (allow_phoenix_sync && input.namespace == Namespace::Phoenix)
            || (role == PrincipalRole::Scorer
                && internal_authorized_scorer
                && input.namespace == Namespace::Custody))
        {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' cannot write to namespace '{}'",
                input.namespace.as_str()
            )));
        }

        if input.kind == NodeKind::Grant && input.namespace != Namespace::Custody {
            return Err(GraphStoreError::AuthorityViolation(
                "Grant nodes may only be created in the 'custody' namespace".into(),
            ));
        }

        if role == PrincipalRole::Reviewer
            && !matches!(input.kind, NodeKind::Receipt | NodeKind::Note)
        {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role 'Reviewer' may only write Receipt or Note nodes, not '{:?}'",
                input.kind
            )));
        }

        check_no_smuggled_authority_in_metadata(role, &input.metadata)?;

        let requested_authority = input.authority_status.unwrap_or(AuthorityStatus::Proposed);
        let validated_evidence = match &input.evidence_sha256 {
            Some(raw) => Some(validate_sha256_hex(raw)?),
            None => None,
        };
        let key = canonical_node_key(input.namespace, &input.id)?;

        if mode == WriteMode::Upsert
            && is_reserved_research_key(&key)
            && role != PrincipalRole::Custody
        {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "key '{key}' is reserved for create-only research registration (research_register_run / research_register_artifact); generic upsert cannot create or modify it"
            )));
        }

        let is_valid_scorer_write = role == PrincipalRole::Scorer
            && internal_authorized_scorer
            && input.namespace == Namespace::Custody
            && input.kind == NodeKind::Receipt
            && key.starts_with(SCORING_RECEIPT_KEY_PREFIX)
            && requested_authority == AuthorityStatus::Verified
            && validated_evidence.is_some()
            && input
                .metadata
                .get("panel_id")
                .and_then(Value::as_str)
                .is_some_and(|s| !s.trim().is_empty());

        if role == PrincipalRole::Scorer && !is_valid_scorer_write {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role 'Scorer' may only write Verified Receipt nodes under '{SCORING_RECEIPT_KEY_PREFIX}*' with evidence_sha256 and metadata.panel_id (attempted '{key}', kind '{:?}', status '{}')",
                input.kind,
                requested_authority.as_str()
            )));
        }

        if requested_authority.is_elevated()
            && !role.can_promote_authority()
            && !is_valid_scorer_write
        {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' cannot promote node to '{}' authority status",
                requested_authority.as_str()
            )));
        }

        if requested_authority.is_elevated() && validated_evidence.is_none() {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "authority status '{}' requires a valid 64-hex evidence_sha256",
                requested_authority.as_str()
            )));
        }

        if input.kind == NodeKind::Grant && validated_evidence.is_none() {
            return Err(GraphStoreError::AuthorityViolation(
                "Grant nodes in custody namespace require a bound 64-hex evidence_sha256".into(),
            ));
        }

        let ts = now_ms();
        let meta_val = if input.metadata.is_null() {
            serde_json::json!({})
        } else {
            input.metadata
        };

        let mut idx = self.index.write().expect("index lock");
        if let Some((mem_id, page_id, existing)) = idx.key_to_entry.get(&key).cloned() {
            if mode == WriteMode::CreateOnly {
                return Err(GraphStoreError::AlreadyExists(key));
            }
            // Writer attribution: a non-Custody writer may only modify a node it wrote itself.
            if role != PrincipalRole::Custody {
                let prior = existing.metadata.get("written_by").and_then(Value::as_str);
                let incoming = meta_val.get("written_by").and_then(Value::as_str);
                if let Some(prior) = prior {
                    if Some(prior) != incoming {
                        return Err(GraphStoreError::AuthorityViolation(format!(
                            "node '{key}' was written by '{prior}'; writer '{}' cannot modify it (record a new node and link or supersede instead)",
                            incoming.unwrap_or("unattributed")
                        )));
                    }
                }
            }
            if role == PrincipalRole::Scorer {
                let same_panel = existing.metadata.get("panel_id").and_then(Value::as_str)
                    == meta_val.get("panel_id").and_then(Value::as_str);
                if existing.kind != NodeKind::Receipt
                    || !existing.key.starts_with(SCORING_RECEIPT_KEY_PREFIX)
                    || !same_panel
                {
                    return Err(GraphStoreError::AuthorityViolation(format!(
                        "role 'Scorer' cannot overwrite node '{key}' or reassign its panel_id"
                    )));
                }
            } else if existing.authority_status.is_elevated() && !role.can_promote_authority() {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "role '{role:?}' cannot mutate existing '{}' node '{key}'",
                    existing.authority_status.as_str()
                )));
            }

            if role == PrincipalRole::Reviewer
                && !matches!(existing.kind, NodeKind::Receipt | NodeKind::Note)
            {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "role 'Reviewer' cannot overwrite existing '{:?}' node '{key}'",
                    existing.kind
                )));
            }

            // Evidence-hash immutability binding: once bound, evidence_sha256 cannot be mutated in-place.
            let merged_evidence = match (&existing.evidence_sha256, &validated_evidence) {
                (Some(bound), Some(incoming)) if bound != incoming => {
                    return Err(GraphStoreError::EvidenceHashMismatch {
                        key: key.clone(),
                        expected: bound.clone(),
                        actual: incoming.clone(),
                    });
                }
                (Some(bound), None) => Some(bound.clone()),
                (_, Some(incoming)) => Some(incoming.clone()),
                (None, None) => None,
            };

            let merged_authority = if input.authority_status.is_some() {
                requested_authority
            } else {
                existing.authority_status
            };

            let content_sha = sha256_hex(
                format!(
                    "{}|{}|{}|{}|{}",
                    key,
                    input.title,
                    input.summary,
                    merged_evidence.as_deref().unwrap_or(""),
                    serde_json::to_string(&meta_val)?
                )
                .as_bytes(),
            );
            let promo_digest = compute_promotion_digest(
                &key,
                existing.namespace,
                input.kind,
                &input.title,
                &input.summary,
                &input.tags,
                merged_evidence.as_deref(),
                input.source_uri.as_deref(),
                &meta_val,
            );

            let mut updated = existing;
            updated.kind = input.kind;
            updated.title = input.title;
            updated.summary = input.summary;
            updated.tags = input.tags;
            updated.evidence_sha256 = merged_evidence;
            updated.authority_status = merged_authority;
            updated.source_uri = input.source_uri;
            updated.metadata = meta_val;
            updated.content_sha256 = content_sha;
            updated.promotion_digest = Some(promo_digest);
            updated.updated_ms = ts;

            let mut mem = self.storage.load_memory(page_id)?;
            mem.memory_type = map_node_kind_to_memory_type(updated.kind);
            mem.content = serde_json::to_string(&updated)?;
            mem.tags = updated.tags.clone();
            self.storage.update_memory(page_id, &mem)?;

            idx.revision += 1;
            idx.key_to_entry
                .insert(key, (mem_id, page_id, updated.clone()));
            Ok(updated)
        } else {
            let content_sha = sha256_hex(
                format!(
                    "{}|{}|{}|{}|{}",
                    key,
                    input.title,
                    input.summary,
                    validated_evidence.as_deref().unwrap_or(""),
                    serde_json::to_string(&meta_val)?
                )
                .as_bytes(),
            );
            let promo_digest = compute_promotion_digest(
                &key,
                input.namespace,
                input.kind,
                &input.title,
                &input.summary,
                &input.tags,
                validated_evidence.as_deref(),
                input.source_uri.as_deref(),
                &meta_val,
            );
            let visual_id = idx.next_visual_id;
            idx.next_visual_id += 1;
            let node = KammiNode {
                key: key.clone(),
                graph_id: visual_id,
                namespace: input.namespace,
                kind: input.kind,
                title: input.title,
                summary: input.summary,
                tags: input.tags.clone(),
                content_sha256: content_sha,
                promotion_digest: Some(promo_digest),
                evidence_sha256: validated_evidence,
                authority_status: requested_authority,
                source_uri: input.source_uri,
                metadata: meta_val,
                active: true,
                superseded_by: None,
                created_ms: ts,
                updated_ms: ts,
            };
            let mut mem = MemoryNode::new(
                self.agent_id,
                map_node_kind_to_memory_type(node.kind),
                serde_json::to_string(&node)?,
                Vec::new(), // zero heavy embedding models required at startup
            );
            mem.tags = input.tags;
            let mem_id = mem.id;
            let page_id = self.storage.store_memory(&mem)?;
            self.graph.add_memory(mem_id);

            idx.revision += 1;
            idx.id_to_key.insert(mem_id, key.clone());
            idx.key_to_entry
                .insert(key, (mem_id, page_id, node.clone()));
            Ok(node)
        }
    }

    pub fn link_nodes(&self, input: LinkInput) -> Result<KammiEdge, GraphStoreError> {
        self.link_nodes_as(PrincipalRole::Worker, input)
    }

    /// Create a directed edge while enforcing cross-namespace permissions, evidence-hash binding
    /// on `VerifiedBy` targets, and supersession cycle prevention.
    /// Contradiction and supersession edges are stored strictly as graph records and never
    /// automatically elevate node `authority_status`.
    pub fn link_nodes_as(
        &self,
        role: PrincipalRole,
        input: LinkInput,
    ) -> Result<KammiEdge, GraphStoreError> {
        if role == PrincipalRole::Reader {
            return Err(GraphStoreError::AuthorityViolation(
                "role 'Reader' cannot create graph edges".into(),
            ));
        }

        let (src_id, src_node, tgt_id, tgt_node) = {
            let idx = self.index.read().expect("index lock");
            let (s_id, _, s_node) = idx
                .key_to_entry
                .get(&input.source_key)
                .ok_or_else(|| GraphStoreError::NodeNotFound(input.source_key.clone()))?;
            let (t_id, _, t_node) = idx
                .key_to_entry
                .get(&input.target_key)
                .ok_or_else(|| GraphStoreError::NodeNotFound(input.target_key.clone()))?;
            (*s_id, s_node.clone(), *t_id, t_node.clone())
        };

        let is_valid_scorer_verified_by = role == PrincipalRole::Scorer
            && input.kind == EdgeKind::VerifiedBy
            && src_node.namespace == Namespace::Research
            && tgt_node.namespace == Namespace::Custody
            && tgt_node.kind == NodeKind::Receipt
            && tgt_node.key.starts_with(SCORING_RECEIPT_KEY_PREFIX);

        if role == PrincipalRole::Scorer {
            if !is_valid_scorer_verified_by {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "role 'Scorer' may only link VerifiedBy edges from research:* claims to '{SCORING_RECEIPT_KEY_PREFIX}*' nodes"
                )));
            }
            let panel_id = tgt_node
                .metadata
                .get("panel_id")
                .and_then(Value::as_str)
                .ok_or_else(|| {
                    GraphStoreError::AuthorityViolation(
                        "Scorer target receipt is missing metadata.panel_id".into(),
                    )
                })?;
            self.verify_scorer_claim_link_authorized(panel_id, &tgt_node.key, &src_node.key)?;
        }

        // 1. Source namespace check: non-Custody cannot originate edges from `custody:*` or `phoenix:*`
        if src_node.namespace == Namespace::Custody && role != PrincipalRole::Custody {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' cannot originate edges from custody node '{}'",
                src_node.key
            )));
        }
        if src_node.namespace == Namespace::Phoenix && role != PrincipalRole::Custody {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' cannot originate edges from read-only phoenix projection node '{}'",
                src_node.key
            )));
        }

        // 2. Target namespace check for authority/conflict edges into `custody:*` or `phoenix:*`
        if tgt_node.namespace == Namespace::Custody
            && matches!(
                input.kind,
                EdgeKind::Supersedes | EdgeKind::Contradicts | EdgeKind::VerifiedBy
            )
            && role != PrincipalRole::Custody
            && !is_valid_scorer_verified_by
        {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' cannot assert '{:?}' edge targeting custody node '{}'",
                input.kind, tgt_node.key
            )));
        }

        // 3. Edge-specific authority rules
        match input.kind {
            EdgeKind::Supersedes => {
                if src_node.key == tgt_node.key {
                    return Err(GraphStoreError::SupersessionCycle(
                        src_node.key.clone(),
                        tgt_node.key.clone(),
                    ));
                }
                if src_node.namespace != tgt_node.namespace {
                    return Err(GraphStoreError::AuthorityViolation(format!(
                        "cross-namespace supersession is forbidden ('{}' -> '{}')",
                        src_node.key, tgt_node.key
                    )));
                }
                if !role.can_write_namespace(src_node.namespace) {
                    return Err(GraphStoreError::AuthorityViolation(format!(
                        "role '{role:?}' cannot record supersession in namespace '{}'",
                        src_node.namespace.as_str()
                    )));
                }
                if tgt_node.authority_status.is_elevated() && role != PrincipalRole::Custody {
                    return Err(GraphStoreError::AuthorityViolation(format!(
                        "role '{role:?}' cannot supersede '{}' node '{}' without custody authority",
                        tgt_node.authority_status.as_str(),
                        tgt_node.key
                    )));
                }
                // Check for transitive supersession cycle: if target already supersedes source
                let creates_cycle = {
                    let g = self.graph.read_graph();
                    find_superseded(&g, tgt_id).contains(&src_id)
                };
                if creates_cycle {
                    return Err(GraphStoreError::SupersessionCycle(
                        src_node.key.clone(),
                        tgt_node.key.clone(),
                    ));
                }
            }
            EdgeKind::Contradicts => {
                if src_node.key == tgt_node.key {
                    return Err(GraphStoreError::AuthorityViolation(
                        "a node cannot contradict itself".into(),
                    ));
                }
                if src_node.namespace != tgt_node.namespace && role != PrincipalRole::Custody {
                    return Err(GraphStoreError::AuthorityViolation(format!(
                        "cross-namespace contradiction ('{}' -> '{}') requires custody authority",
                        src_node.key, tgt_node.key
                    )));
                }
            }
            EdgeKind::VerifiedBy => {
                if !tgt_node.active
                    || !matches!(tgt_node.kind, NodeKind::Receipt | NodeKind::Grant)
                    || tgt_node.evidence_sha256.is_none()
                {
                    return Err(GraphStoreError::AuthorityViolation(format!(
                        "VerifiedBy target '{}' must be an active Receipt or Grant with a bound 64-hex evidence_sha256",
                        tgt_node.key
                    )));
                }
            }
            EdgeKind::PainFor if src_node.kind != NodeKind::PainSignal => {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "PainFor edge must originate from a PainSignal node, not '{:?}'",
                    src_node.kind
                )));
            }
            _ => {}
        }

        let ts = now_ms();
        let kind_label = serde_json::to_string(&input.kind)?
            .trim_matches('"')
            .to_string();
        let edge_label = if input.rationale.trim().is_empty() {
            Some(kind_label.clone())
        } else {
            Some(format!("{}|{}", kind_label, input.rationale.trim()))
        };

        let mente_edge = MemoryEdge {
            source: src_id,
            target: tgt_id,
            edge_type: map_edge_kind_to_mente(input.kind),
            weight: input.weight.clamp(0.0, 1.0),
            created_at: ts * 1000,
            valid_from: None,
            valid_until: None,
            label: edge_label,
        };
        self.graph.add_relationship(&mente_edge)?;
        self.index.write().expect("index lock").revision += 1;

        let edge_id = sha256_hex(
            format!(
                "{}|{}|{}|{}",
                input.source_key, input.target_key, kind_label, ts
            )
            .as_bytes(),
        )[..16]
            .to_string();

        Ok(KammiEdge {
            id: edge_id,
            source_key: input.source_key,
            target_key: input.target_key,
            source_graph_id: src_node.graph_id,
            target_graph_id: tgt_node.graph_id,
            kind: input.kind,
            weight: mente_edge.weight,
            rationale: input.rationale,
            created_ms: ts,
        })
    }

    pub fn supersede_node(
        &self,
        old_key: &str,
        new_key: &str,
        rationale: &str,
    ) -> Result<(KammiNode, KammiEdge), GraphStoreError> {
        self.supersede_node_as(PrincipalRole::Worker, old_key, new_key, rationale)
    }

    /// Supersede `old_key` with `new_key` under role, namespace, cycle, and authority guards.
    /// Does not automatically promote `new_key` to `Verified` or `Governing`.
    pub fn supersede_node_as(
        &self,
        role: PrincipalRole,
        old_key: &str,
        new_key: &str,
        rationale: &str,
    ) -> Result<(KammiNode, KammiEdge), GraphStoreError> {
        if old_key.trim() == new_key.trim() {
            return Err(GraphStoreError::SupersessionCycle(
                new_key.to_string(),
                old_key.to_string(),
            ));
        }

        // First validate & link the Supersedes edge (which checks namespace match, role permissions,
        // elevated-authority protection on `old_key`, and transitive supersession cycles!).
        let edge = self.link_nodes_as(
            role,
            LinkInput {
                source_key: new_key.to_string(),
                target_key: old_key.to_string(),
                kind: EdgeKind::Supersedes,
                weight: 1.0,
                rationale: rationale.to_string(),
            },
        )?;

        let updated_old = {
            let mut idx = self.index.write().expect("index lock");
            let (mem_id, page_id, mut old_node) = idx
                .key_to_entry
                .get(old_key)
                .cloned()
                .ok_or_else(|| GraphStoreError::NodeNotFound(old_key.to_string()))?;
            old_node.active = false;
            old_node.superseded_by = Some(new_key.to_string());
            old_node.updated_ms = now_ms();

            let mut mem = self.storage.load_memory(page_id)?;
            mem.content = serde_json::to_string(&old_node)?;
            mem.valid_until = Some(old_node.updated_ms * 1000);
            self.storage.update_memory(page_id, &mem)?;

            idx.revision += 1;
            idx.key_to_entry
                .insert(old_key.to_string(), (mem_id, page_id, old_node.clone()));
            old_node
        };

        Ok((updated_old, edge))
    }

    /// Custody-only promotion of a node's `authority_status` (`Verified` or `Governing`),
    /// requiring a valid 64-hex `evidence_sha256` and an optional supporting `Receipt` or `Grant`.
    pub fn promote_claim_authority(
        &self,
        role: PrincipalRole,
        key: &str,
        new_status: AuthorityStatus,
        evidence_sha256: &str,
        supporting_receipt_key: Option<&str>,
    ) -> Result<KammiNode, GraphStoreError> {
        if !role.can_promote_authority() {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' is not authorized to promote claim authority to '{}'",
                new_status.as_str()
            )));
        }
        let validated_hash = validate_sha256_hex(evidence_sha256)?;

        if let Some(rkey) = supporting_receipt_key {
            let receipt = self
                .get_node(rkey)
                .ok_or_else(|| GraphStoreError::NodeNotFound(rkey.to_string()))?;
            if !receipt.active
                || !matches!(receipt.kind, NodeKind::Receipt | NodeKind::Grant)
                || receipt.evidence_sha256.is_none()
            {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "supporting node '{rkey}' must be an active Receipt or Grant with bound evidence_sha256"
                )));
            }
        } else if new_status == AuthorityStatus::Governing {
            return Err(GraphStoreError::AuthorityViolation(
                "promoting a claim to 'governing' requires a supporting_receipt_key (active Receipt or Grant)".into(),
            ));
        }

        let updated = {
            let mut idx = self.index.write().expect("index lock");
            let (mem_id, page_id, mut node) = idx
                .key_to_entry
                .get(key)
                .cloned()
                .ok_or_else(|| GraphStoreError::NodeNotFound(key.to_string()))?;

            if !node.active {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "cannot promote inactive/superseded node '{key}'"
                )));
            }
            if let Some(existing_hash) = &node.evidence_sha256 {
                if existing_hash != &validated_hash {
                    return Err(GraphStoreError::EvidenceHashMismatch {
                        key: key.to_string(),
                        expected: existing_hash.clone(),
                        actual: validated_hash,
                    });
                }
            }
            node.evidence_sha256 = Some(validated_hash);
            node.authority_status = new_status;
            node.updated_ms = now_ms();

            let mut mem = self.storage.load_memory(page_id)?;
            mem.content = serde_json::to_string(&node)?;
            self.storage.update_memory(page_id, &mem)?;

            idx.revision += 1;
            idx.key_to_entry
                .insert(key.to_string(), (mem_id, page_id, node.clone()));
            node
        };

        if let Some(rkey) = supporting_receipt_key {
            let _ = self.link_nodes_as(
                role,
                LinkInput {
                    source_key: key.to_string(),
                    target_key: rkey.to_string(),
                    kind: EdgeKind::VerifiedBy,
                    weight: 1.0,
                    rationale: format!("promoted_to_{}", new_status.as_str()),
                },
            )?;
        }

        Ok(updated)
    }

    /// Idempotent crash-recovery variant of `promote_claim_authority`: skips rewriting `storage`
    /// if the target node is already at `new_status` and avoids duplicating `VerifiedBy` edges.
    pub(crate) fn promote_claim_authority_idempotent(
        &self,
        role: PrincipalRole,
        key: &str,
        new_status: AuthorityStatus,
        evidence_sha256: &str,
        supporting_receipt_key: Option<&str>,
    ) -> Result<KammiNode, GraphStoreError> {
        let existing = self
            .get_node(key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(key.to_string()))?;
        let updated = if existing.authority_status == new_status
            && existing.evidence_sha256.as_deref() == Some(evidence_sha256)
        {
            existing
        } else {
            self.promote_claim_authority(role, key, new_status, evidence_sha256, None)?
        };

        if let Some(rkey) = supporting_receipt_key {
            let _ = self.link_verified_by_idempotent(
                role,
                key,
                rkey,
                &format!("promoted_to_{}", new_status.as_str()),
            )?;
        }
        Ok(updated)
    }

    pub(crate) fn link_verified_by_idempotent(
        &self,
        role: PrincipalRole,
        source_key: &str,
        target_key: &str,
        rationale: &str,
    ) -> Result<KammiEdge, GraphStoreError> {
        {
            let idx = self.index.read().expect("index lock");
            if let (Some((src_id, _, src_node)), Some((tgt_id, _, tgt_node))) = (
                idx.key_to_entry.get(source_key),
                idx.key_to_entry.get(target_key),
            ) {
                let g = self.graph.read_graph();
                if let Some((_, stored)) = g.outgoing(*src_id).into_iter().find(|(tid, e)| {
                    *tid == *tgt_id
                        && edge_label_to_kind(e.label.as_deref(), e.edge_type)
                            == EdgeKind::VerifiedBy
                }) {
                    return Ok(KammiEdge {
                        id: sha256_hex(
                            format!("{source_key}|{target_key}|verified_by|existing").as_bytes(),
                        )[..16]
                            .to_string(),
                        source_key: source_key.to_string(),
                        target_key: target_key.to_string(),
                        source_graph_id: src_node.graph_id,
                        target_graph_id: tgt_node.graph_id,
                        kind: EdgeKind::VerifiedBy,
                        weight: stored.weight,
                        rationale: rationale.to_string(),
                        created_ms: tgt_node.created_ms,
                    });
                }
            }
        }
        self.link_nodes_as(
            role,
            LinkInput {
                source_key: source_key.to_string(),
                target_key: target_key.to_string(),
                kind: EdgeKind::VerifiedBy,
                weight: 1.0,
                rationale: rationale.to_string(),
            },
        )
    }

    pub fn record_pain_signal(
        &self,
        input: RecordPainInput,
    ) -> Result<(KammiNode, Vec<KammiEdge>), GraphStoreError> {
        self.record_pain_signal_as(PrincipalRole::Worker, input)
    }

    pub fn record_pain_signal_as(
        &self,
        role: PrincipalRole,
        input: RecordPainInput,
    ) -> Result<(KammiNode, Vec<KammiEdge>), GraphStoreError> {
        if !matches!(role, PrincipalRole::Worker | PrincipalRole::Custody) {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' cannot record pain signals"
            )));
        }
        let mut tags = input.tags;
        if !tags.iter().any(|t| t == "pain_signal") {
            tags.push("pain_signal".to_string());
        }
        let pain_node = self.upsert_node_as(
            role,
            UpsertNodeInput {
                namespace: Namespace::Agent,
                id: format!("pain:{}", input.id.trim_start_matches("pain:")),
                kind: NodeKind::PainSignal,
                title: input.title,
                summary: input.lesson,
                tags,
                evidence_sha256: None,
                authority_status: Some(AuthorityStatus::Proposed),
                source_uri: None,
                metadata: input.metadata,
            },
        )?;

        let mut edges = Vec::new();
        for target_key in input.targets {
            if self.get_node(&target_key).is_some() {
                edges.push(self.link_nodes_as(
                    role,
                    LinkInput {
                        source_key: pain_node.key.clone(),
                        target_key,
                        kind: EdgeKind::PainFor,
                        weight: 1.0,
                        rationale: "pain_signal".to_string(),
                    },
                )?);
            }
        }
        Ok((pain_node, edges))
    }

    pub fn query_pain_signals(
        &self,
        target_key: Option<&str>,
        query: Option<&str>,
        limit: usize,
    ) -> Vec<KammiNode> {
        let idx = self.index.read().expect("index lock");
        let mut matched_keys: HashSet<String> = HashSet::new();
        let mut out: Vec<KammiNode> = Vec::new();

        if let Some(tkey) = target_key {
            if let Some((tid, _, _)) = idx.key_to_entry.get(tkey) {
                let g = self.graph.read_graph();
                for (src_id, _edge) in g.incoming(*tid) {
                    if let Some(src_key) = idx.id_to_key.get(&src_id) {
                        if let Some((_, _, node)) = idx.key_to_entry.get(src_key) {
                            if node.kind == NodeKind::PainSignal
                                && node.active
                                && matched_keys.insert(node.key.clone())
                            {
                                out.push(node.clone());
                            }
                        }
                    }
                }
            }
        }

        let q_lower = query.map(|s| s.to_ascii_lowercase());
        for (_, _, node) in idx.key_to_entry.values() {
            if node.kind != NodeKind::PainSignal || !node.active {
                continue;
            }
            if matched_keys.contains(&node.key) {
                continue;
            }
            let text_match = match &q_lower {
                None => target_key.is_none(),
                Some(q) => {
                    node.title.to_ascii_lowercase().contains(q)
                        || node.summary.to_ascii_lowercase().contains(q)
                        || node.key.to_ascii_lowercase().contains(q)
                        || node.tags.iter().any(|t| t.to_ascii_lowercase().contains(q))
                }
            };
            if text_match && matched_keys.insert(node.key.clone()) {
                out.push(node.clone());
            }
        }

        out.sort_by(|a, b| b.updated_ms.cmp(&a.updated_ms).then(a.key.cmp(&b.key)));
        out.truncate(limit.max(1));
        out
    }

    pub fn get_node(&self, key: &str) -> Option<KammiNode> {
        self.index
            .read()
            .expect("index lock")
            .key_to_entry
            .get(key)
            .map(|(_, _, n)| n.clone())
    }

    pub fn search_nodes(
        &self,
        namespace: Option<Namespace>,
        kind: Option<NodeKind>,
        tag: Option<&str>,
        query: Option<&str>,
        active_only: bool,
        limit: usize,
    ) -> Vec<KammiNode> {
        let idx = self.index.read().expect("index lock");
        let q_lower = query.map(|s| s.to_ascii_lowercase());
        let tag_lower = tag.map(|s| s.to_ascii_lowercase());

        let mut results: Vec<KammiNode> = idx
            .key_to_entry
            .values()
            .map(|(_, _, n)| n)
            .filter(|n| !active_only || n.active)
            .filter(|n| namespace.is_none_or(|ns| n.namespace == ns))
            .filter(|n| kind.is_none_or(|k| n.kind == k))
            .filter(|n| {
                tag_lower
                    .as_ref()
                    .is_none_or(|tl| n.tags.iter().any(|t| t.to_ascii_lowercase() == *tl))
            })
            .filter(|n| {
                q_lower.as_ref().is_none_or(|ql| {
                    n.key.to_ascii_lowercase().contains(ql)
                        || n.title.to_ascii_lowercase().contains(ql)
                        || n.summary.to_ascii_lowercase().contains(ql)
                })
            })
            .cloned()
            .collect();

        results.sort_by(|a, b| b.updated_ms.cmp(&a.updated_ms).then(a.key.cmp(&b.key)));
        results.truncate(limit.max(1));
        results
    }

    pub fn traverse(
        &self,
        start_key: &str,
        max_depth: usize,
        edge_filter: Option<&[EdgeKind]>,
    ) -> Result<Vec<TraverseHit>, GraphStoreError> {
        let idx = self.index.read().expect("index lock");
        let (start_id, _, _) = idx
            .key_to_entry
            .get(start_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(start_key.to_string()))?;

        let g = self.graph.read_graph();
        let pairs = match edge_filter {
            Some(kinds) if !kinds.is_empty() => {
                let mapped: Vec<EdgeType> =
                    kinds.iter().copied().map(map_edge_kind_to_mente).collect();
                bfs_filtered(&g, *start_id, max_depth, &mapped)
            }
            _ => bfs(&g, *start_id, max_depth),
        };

        let mut hits = Vec::with_capacity(pairs.len());
        for (mem_id, depth) in pairs {
            if let Some(key) = idx.id_to_key.get(&mem_id) {
                if let Some((_, _, node)) = idx.key_to_entry.get(key) {
                    hits.push(TraverseHit {
                        depth,
                        node: node.clone(),
                    });
                }
            }
        }
        Ok(hits)
    }

    /// Traverse only the research-induced subgraph. Local workstation readers use this so a
    /// research path cannot cross a custody/phoenix/agent node and reveal records beyond scope.
    pub fn traverse_research(
        &self,
        start_key: &str,
        max_depth: usize,
        edge_filter: Option<&[EdgeKind]>,
    ) -> Result<Vec<TraverseHit>, GraphStoreError> {
        const MAX_DEPTH: usize = 8;
        const MAX_HITS: usize = 1_000;

        let idx = self.index.read().expect("index lock");
        let (start_id, _, start_node) = idx
            .key_to_entry
            .get(start_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(start_key.to_string()))?;
        if start_node.namespace != Namespace::Research {
            return Err(GraphStoreError::AuthorityViolation(
                "local lineage traversal is limited to research records".into(),
            ));
        }

        let allowed_edges = edge_filter.map(|kinds| {
            kinds
                .iter()
                .copied()
                .map(map_edge_kind_to_mente)
                .collect::<HashSet<_>>()
        });
        let depth_limit = max_depth.min(MAX_DEPTH);
        let graph = self.graph.read_graph();
        let mut queue = VecDeque::with_capacity(64);
        let mut visited = HashSet::with_capacity(128);
        let mut hits = Vec::with_capacity(128);
        queue.push_back((*start_id, 0usize));
        visited.insert(*start_id);

        while let Some((current_id, depth)) = queue.pop_front() {
            let Some(key) = idx.id_to_key.get(&current_id) else {
                continue;
            };
            let Some((_, _, node)) = idx.key_to_entry.get(key) else {
                continue;
            };
            hits.push(TraverseHit {
                depth,
                node: node.clone(),
            });
            if depth >= depth_limit || hits.len() >= MAX_HITS {
                continue;
            }
            for (target_id, edge) in graph.outgoing(current_id) {
                if allowed_edges.as_ref().is_some_and(|allowed| {
                    !allowed.is_empty() && !allowed.contains(&edge.edge_type)
                }) {
                    continue;
                }
                let Some(target_key) = idx.id_to_key.get(&target_id) else {
                    continue;
                };
                let Some((_, _, target)) = idx.key_to_entry.get(target_key) else {
                    continue;
                };
                if target.namespace == Namespace::Research && visited.insert(target_id) {
                    queue.push_back((target_id, depth + 1));
                }
            }
        }
        Ok(hits)
    }

    pub fn shortest_path_keys(
        &self,
        from_key: &str,
        to_key: &str,
    ) -> Result<Option<Vec<String>>, GraphStoreError> {
        let idx = self.index.read().expect("index lock");
        let (from_id, _, _) = idx
            .key_to_entry
            .get(from_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(from_key.to_string()))?;
        let (to_id, _, _) = idx
            .key_to_entry
            .get(to_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(to_key.to_string()))?;

        let g = self.graph.read_graph();
        let path = shortest_path(&g, *from_id, *to_id).map(|ids| {
            ids.into_iter()
                .filter_map(|id| idx.id_to_key.get(&id).cloned())
                .collect::<Vec<_>>()
        });
        Ok(path)
    }

    pub fn contradictions(
        &self,
        key: Option<&str>,
    ) -> Result<Vec<ContradictionPair>, GraphStoreError> {
        let idx = self.index.read().expect("index lock");
        if let Some(k) = key {
            let (id, _, _) = idx
                .key_to_entry
                .get(k)
                .ok_or_else(|| GraphStoreError::NodeNotFound(k.to_string()))?;
            let others = self.graph.find_all_contradictions(*id);
            Ok(others
                .into_iter()
                .filter_map(|oid| {
                    idx.id_to_key.get(&oid).map(|ok| ContradictionPair {
                        source_key: k.to_string(),
                        target_key: ok.clone(),
                        edge_type: "contradicts".to_string(),
                        weight: 1.0,
                    })
                })
                .collect())
        } else {
            let pairs = self.graph.conflict_edges();
            Ok(pairs
                .into_iter()
                .filter_map(|(s, t, et, w)| {
                    Some(ContradictionPair {
                        source_key: idx.id_to_key.get(&s)?.clone(),
                        target_key: idx.id_to_key.get(&t)?.clone(),
                        edge_type: format!("{et:?}").to_ascii_lowercase(),
                        weight: w,
                    })
                })
                .collect())
        }
    }

    /// Export a subgraph (or filtered namespace view) into a Phoenix Native `graph-model::GraphSnapshot`
    /// compatible JSON payload ready for `graph-render-wgpu`.
    pub fn export_phoenix_snapshot(
        &self,
        center_key: Option<&str>,
        depth: usize,
        namespace_filter: Option<Namespace>,
        max_nodes: usize,
    ) -> Result<PhoenixGraphSnapshot, GraphStoreError> {
        let idx = self.index.read().expect("index lock");
        let revision = idx.revision;

        let selected_ids: Vec<MemoryId> = if let Some(ck) = center_key {
            let (cid, _, _) = idx
                .key_to_entry
                .get(ck)
                .ok_or_else(|| GraphStoreError::NodeNotFound(ck.to_string()))?;
            let (ids, _edges) = self.graph.get_context_subgraph(*cid, depth);
            ids.into_iter().take(max_nodes.max(1)).collect()
        } else {
            idx.key_to_entry
                .values()
                .filter(|(_, _, n)| namespace_filter.is_none_or(|ns| n.namespace == ns))
                .map(|(id, _, _)| *id)
                .take(max_nodes.max(1))
                .collect()
        };

        let selected_set: HashSet<MemoryId> = selected_ids.iter().copied().collect();
        let count = selected_ids.len().max(1) as f32;

        let mut nodes = Vec::with_capacity(selected_ids.len());
        let mut labels = Vec::with_capacity(selected_ids.len());
        let mut mem_to_visual: HashMap<MemoryId, u64> = HashMap::new();

        for (i, mem_id) in selected_ids.iter().enumerate() {
            if let Some(key) = idx.id_to_key.get(mem_id) {
                if let Some((_, _, n)) = idx.key_to_entry.get(key) {
                    let angle = (i as f32) * 2.3999632;
                    let radius_ring = 2.0 + ((i as f32) / count).sqrt() * 8.0;
                    let z_layer = match n.namespace {
                        Namespace::Research => 1.5,
                        Namespace::Agent => 0.0,
                        Namespace::Phoenix => -1.5,
                        Namespace::Custody => 3.0,
                    };
                    let pos = [
                        radius_ring * angle.cos(),
                        radius_ring * angle.sin(),
                        z_layer,
                    ];
                    let flags = if n.active { 0 } else { 1 };
                    let color = if n.active {
                        n.kind.visual_color()
                    } else {
                        [0.45, 0.45, 0.48, 0.55]
                    };
                    mem_to_visual.insert(*mem_id, n.graph_id);
                    nodes.push(PhoenixNodeVisual {
                        id: n.graph_id,
                        position: pos,
                        radius: if n.kind == NodeKind::PainSignal {
                            0.45
                        } else {
                            0.35
                        },
                        color,
                        kind: n.kind.visual_kind_id(),
                        flags,
                    });
                    labels.push(PhoenixNodeLabel {
                        id: n.graph_id,
                        key: n.key.clone(),
                        namespace: n.namespace,
                        kind: n.kind,
                        title: n.title.clone(),
                        active: n.active,
                    });
                }
            }
        }

        let mut edges = Vec::new();
        let g = self.graph.read_graph();
        let mut next_edge_id = 1u64;
        for src_id in &selected_ids {
            if let Some(&src_vis) = mem_to_visual.get(src_id) {
                for (tgt_id, stored) in g.outgoing(*src_id) {
                    if selected_set.contains(&tgt_id) {
                        if let Some(&tgt_vis) = mem_to_visual.get(&tgt_id) {
                            let raw_label = stored
                                .label
                                .as_deref()
                                .map(|s| s.split('|').next().unwrap_or(s));
                            let ek = edge_label_to_kind(raw_label, stored.edge_type);
                            edges.push(PhoenixEdgeVisual {
                                id: next_edge_id,
                                source: src_vis,
                                target: tgt_vis,
                                width: 0.04 + stored.weight.clamp(0.0, 1.0) * 0.08,
                                color: ek.visual_color(),
                                kind: ek.visual_kind_id(),
                                flags: 0,
                            });
                            next_edge_id += 1;
                        }
                    }
                }
            }
        }

        Ok(PhoenixGraphSnapshot {
            revision,
            nodes,
            edges,
            labels,
        })
    }

    /// Compute a canonical cryptographic SHA-256 identity over all persisted nodes and edges
    /// and verify storage/graph structural consistency.
    pub fn verify_consistency(&self) -> Result<GraphConsistencyReport, GraphStoreError> {
        let storage_records = self.storage.memory_map()?.len();
        let idx = self.index.read().expect("index lock");
        let g = self.graph.read_graph();

        let live_graph_node_ids: Vec<MemoryId> = g
            .node_ids()
            .iter()
            .copied()
            .filter(|id| g.contains_node(*id))
            .collect();
        let mut orphan_graph_nodes = 0usize;
        for id in &live_graph_node_ids {
            if !idx.id_to_key.contains_key(id) {
                orphan_graph_nodes += 1;
            }
        }

        let mut node_records: Vec<String> = idx
            .key_to_entry
            .values()
            .map(|(_, _, n)| {
                format!(
                    "N|{}|{}|{:?}|{}|{}|{}|{}|{}",
                    n.key,
                    n.namespace.as_str(),
                    n.kind,
                    n.content_sha256,
                    n.evidence_sha256.as_deref().unwrap_or(""),
                    n.authority_status.as_str(),
                    n.active,
                    n.superseded_by.as_deref().unwrap_or("")
                )
            })
            .collect();
        node_records.sort();

        let mut edge_records: Vec<String> = Vec::new();
        let mut dangling_edges = 0usize;
        for (src_id, src_key) in &idx.id_to_key {
            for (tgt_id, stored) in g.outgoing(*src_id) {
                if let Some(tgt_key) = idx.id_to_key.get(&tgt_id) {
                    let ek = edge_label_to_kind(stored.label.as_deref(), stored.edge_type);
                    edge_records.push(format!(
                        "E|{}|{}|{:?}|{:.4}|{}",
                        src_key,
                        tgt_key,
                        ek,
                        stored.weight,
                        stored.label.as_deref().unwrap_or("")
                    ));
                } else {
                    dangling_edges += 1;
                }
            }
        }
        edge_records.sort();

        let supersession_cycles = detect_cycles(&g, &[EdgeType::Supersedes]).len();

        let mut canonical_blob = String::new();
        for n in &node_records {
            canonical_blob.push_str(n);
            canonical_blob.push('\n');
        }
        for e in &edge_records {
            canonical_blob.push_str(e);
            canonical_blob.push('\n');
        }
        let identity_sha256 = sha256_hex(canonical_blob.as_bytes());

        let index_node_count = idx.key_to_entry.len();
        let graph_node_count = live_graph_node_ids.len();
        let consistent = storage_records == index_node_count
            && graph_node_count == index_node_count
            && orphan_graph_nodes == 0
            && dangling_edges == 0
            && supersession_cycles == 0;

        Ok(GraphConsistencyReport {
            consistent,
            storage_record_count: storage_records,
            index_node_count,
            graph_node_count,
            edge_count: edge_records.len(),
            orphan_graph_nodes,
            dangling_edges,
            supersession_cycles,
            identity_sha256,
        })
    }

    pub fn stats(&self) -> GraphStats {
        let report = self.verify_consistency().ok();
        let idx = self.index.read().expect("index lock");
        let (contradictions, supersedes) = self.graph.conflict_edge_counts();
        let active_count = idx
            .key_to_entry
            .values()
            .filter(|(_, _, n)| n.active)
            .count();
        let pain_count = idx
            .key_to_entry
            .values()
            .filter(|(_, _, n)| n.kind == NodeKind::PainSignal && n.active)
            .count();
        GraphStats {
            data_dir: self.data_dir.display().to_string(),
            node_count: idx.key_to_entry.len(),
            active_node_count: active_count,
            edge_count: report.as_ref().map(|r| r.edge_count).unwrap_or(0),
            pain_signal_count: pain_count,
            contradiction_edge_count: contradictions,
            supersedes_edge_count: supersedes,
            revision: idx.revision,
            identity_sha256: report
                .map(|r| r.identity_sha256)
                .unwrap_or_else(|| "unavailable".into()),
        }
    }

    pub fn checkpoint(&self) -> Result<(), GraphStoreError> {
        self.storage.checkpoint()?;
        self.graph.compact();
        self.graph.save(&self.graph_dir)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    #[test]
    fn local_research_traversal_never_crosses_non_research_nodes() {
        let dir = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();
        let research_a = store
            .upsert_node_as(
                PrincipalRole::Custody,
                UpsertNodeInput {
                    namespace: Namespace::Research,
                    id: "local-scope-a".into(),
                    kind: NodeKind::Experiment,
                    title: "Research A".into(),
                    summary: "Synthetic traversal fixture".into(),
                    tags: vec![],
                    evidence_sha256: None,
                    authority_status: None,
                    source_uri: None,
                    metadata: serde_json::json!({}),
                },
            )
            .unwrap();
        let custody = store
            .upsert_node_as(
                PrincipalRole::Custody,
                UpsertNodeInput {
                    namespace: Namespace::Custody,
                    id: "local-scope-hidden".into(),
                    kind: NodeKind::Receipt,
                    title: "Hidden custody node".into(),
                    summary: "Must not be visible or traversable".into(),
                    tags: vec![],
                    evidence_sha256: None,
                    authority_status: None,
                    source_uri: None,
                    metadata: serde_json::json!({}),
                },
            )
            .unwrap();
        let research_b = store
            .upsert_node_as(
                PrincipalRole::Custody,
                UpsertNodeInput {
                    namespace: Namespace::Research,
                    id: "local-scope-b".into(),
                    kind: NodeKind::Experiment,
                    title: "Research B".into(),
                    summary: "Reachable only through hidden node".into(),
                    tags: vec![],
                    evidence_sha256: None,
                    authority_status: None,
                    source_uri: None,
                    metadata: serde_json::json!({}),
                },
            )
            .unwrap();
        for (source, target) in [
            (&research_a.key, &custody.key),
            (&custody.key, &research_b.key),
        ] {
            store
                .link_nodes_as(
                    PrincipalRole::Custody,
                    LinkInput {
                        source_key: source.clone(),
                        target_key: target.clone(),
                        kind: EdgeKind::RelatesTo,
                        weight: 1.0,
                        rationale: "synthetic scope test".into(),
                    },
                )
                .unwrap();
        }

        let hits = store.traverse_research(&research_a.key, 8, None).unwrap();
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].node.key, research_a.key);
        assert!(matches!(
            store.traverse_research(&custody.key, 2, None),
            Err(GraphStoreError::AuthorityViolation(_))
        ));
    }

    #[test]
    fn persists_nodes_edges_supersession_contradictions_and_pain_signals_across_reopen() {
        let dir = TempDir::new().unwrap();
        let before_identity = {
            let store = KammiGraphStore::open(dir.path()).unwrap();
            let v1 = store
                .upsert_node(UpsertNodeInput {
                    namespace: Namespace::Research,
                    id: "stage-b-launcher-v1".into(),
                    kind: NodeKind::Artifact,
                    title: "Stage B Launcher v1".into(),
                    summary: "Initial native launcher".into(),
                    tags: vec!["jev".into(), "stage-b".into()],
                    evidence_sha256: Some("a".repeat(64)),
                    authority_status: None,
                    source_uri: Some("Run-StageBNative-v01.ps1".into()),
                    metadata: serde_json::json!({"sha256": "aaa"}),
                })
                .unwrap();
            let v2 = store
                .upsert_node(UpsertNodeInput {
                    namespace: Namespace::Research,
                    id: "stage-b-launcher-v2".into(),
                    kind: NodeKind::Artifact,
                    title: "Stage B Launcher v2".into(),
                    summary: "Aggregate Job Object launcher".into(),
                    tags: vec!["jev".into(), "stage-b".into()],
                    evidence_sha256: Some("b".repeat(64)),
                    authority_status: None,
                    source_uri: Some("Run-StageBNative-v02.ps1".into()),
                    metadata: serde_json::json!({"sha256": "bbb"}),
                })
                .unwrap();

            let (old_after, sup_edge) = store
                .supersede_node(&v1.key, &v2.key, "Aggregate multi-phase limits")
                .unwrap();
            assert!(!old_after.active);
            assert_eq!(old_after.superseded_by.as_deref(), Some(v2.key.as_str()));
            assert_eq!(sup_edge.kind, EdgeKind::Supersedes);

            let (pain, pain_edges) = store
                .record_pain_signal(RecordPainInput {
                    id: "head-state-key".into(),
                    title: "R3 checkpoints use head_state, not head_state_dict".into(),
                    lesson: "Validate frozen jev-r3-head-snapshot-v01 schema strictly.".into(),
                    targets: vec![v2.key.clone()],
                    tags: vec!["checkpoint".into()],
                    metadata: serde_json::json!({}),
                })
                .unwrap();
            assert_eq!(pain.kind, NodeKind::PainSignal);
            assert_eq!(pain_edges.len(), 1);

            let report = store.verify_consistency().unwrap();
            assert!(report.consistent);
            store.checkpoint().unwrap();
            report.identity_sha256
        };

        let reopened = KammiGraphStore::open(dir.path()).unwrap();
        let after_report = reopened.verify_consistency().unwrap();
        assert!(after_report.consistent);
        assert_eq!(before_identity, after_report.identity_sha256);

        let v1 = reopened.get_node("research:stage-b-launcher-v1").unwrap();
        assert!(!v1.active);
        let pains = reopened.query_pain_signals(Some("research:stage-b-launcher-v2"), None, 10);
        assert_eq!(pains.len(), 1);
        assert!(pains[0].title.contains("head_state"));
    }

    #[test]
    fn enforces_single_writer_exclusive_lock() {
        let dir = TempDir::new().unwrap();
        let _first = KammiGraphStore::open(dir.path()).unwrap();
        let second = KammiGraphStore::open(dir.path());
        assert!(second.is_err(), "second concurrent open must fail on LOCK");
    }

    #[test]
    fn enforces_authority_boundaries_cycles_and_evidence_hash_binding() {
        let dir = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();

        // Worker cannot create Verified claim directly
        let unauthorized = store.upsert_node_as(
            PrincipalRole::Worker,
            UpsertNodeInput {
                namespace: Namespace::Research,
                id: "claim-1".into(),
                kind: NodeKind::Fact,
                title: "Claim 1".into(),
                summary: "Proposed claim".into(),
                tags: vec![],
                evidence_sha256: Some("c".repeat(64)),
                authority_status: Some(AuthorityStatus::Verified),
                source_uri: None,
                metadata: serde_json::json!({}),
            },
        );
        assert!(matches!(
            unauthorized,
            Err(GraphStoreError::AuthorityViolation(_))
        ));

        // Create proposed claim a and b
        let a = store
            .upsert_node(UpsertNodeInput {
                namespace: Namespace::Research,
                id: "claim-a".into(),
                kind: NodeKind::Hypothesis,
                title: "Claim A".into(),
                summary: "Initial".into(),
                tags: vec![],
                evidence_sha256: Some("1".repeat(64)),
                authority_status: None,
                source_uri: None,
                metadata: serde_json::json!({}),
            })
            .unwrap();
        let b = store
            .upsert_node(UpsertNodeInput {
                namespace: Namespace::Research,
                id: "claim-b".into(),
                kind: NodeKind::Hypothesis,
                title: "Claim B".into(),
                summary: "Revision".into(),
                tags: vec![],
                evidence_sha256: Some("2".repeat(64)),
                authority_status: None,
                source_uri: None,
                metadata: serde_json::json!({}),
            })
            .unwrap();

        // Tampering with bound evidence_sha256 in-place must be rejected
        let tampered = store.upsert_node(UpsertNodeInput {
            namespace: Namespace::Research,
            id: "claim-a".into(),
            kind: NodeKind::Hypothesis,
            title: "Claim A tampered".into(),
            summary: "Tampered".into(),
            tags: vec![],
            evidence_sha256: Some("9".repeat(64)),
            authority_status: None,
            source_uri: None,
            metadata: serde_json::json!({}),
        });
        assert!(matches!(
            tampered,
            Err(GraphStoreError::EvidenceHashMismatch { .. })
        ));

        // B supersedes A -> OK, and B remains Proposed (supersession is not proof of authority)
        store
            .supersede_node(&a.key, &b.key, "Refined hypothesis")
            .unwrap();
        assert_eq!(
            store.get_node(&b.key).unwrap().authority_status,
            AuthorityStatus::Proposed
        );

        // A cannot now supersede B (cycle!)
        let cycle = store.supersede_node(&b.key, &a.key, "Cycle attempt");
        assert!(matches!(
            cycle,
            Err(GraphStoreError::SupersessionCycle(_, _))
        ));
    }

    #[test]
    fn loads_legacy_v1_node_without_promotion_digest_and_populates_on_open() {
        let dir = TempDir::new().unwrap();
        let expected_digest;
        {
            let storage = StorageEngine::open(&dir.path().join("storage")).unwrap();
            let graph = GraphManager::open(&dir.path().join("graph")).unwrap();
            let mut legacy_node = KammiNode {
                key: "research:legacy-v1-anchor".into(),
                graph_id: 1,
                namespace: Namespace::Research,
                kind: NodeKind::Fact,
                title: "Legacy V1 Anchor".into(),
                summary: "Stored without v02 digest field".into(),
                tags: vec!["v1".into()],
                content_sha256: sha256_hex(b"legacy-v1"),
                promotion_digest: None,
                evidence_sha256: Some("a".repeat(64)),
                authority_status: AuthorityStatus::Verified,
                source_uri: Some("legacy://v1".into()),
                metadata: serde_json::json!({"legacy": true}),
                active: true,
                superseded_by: None,
                created_ms: 1000,
                updated_ms: 1000,
            };
            expected_digest = legacy_node.canonical_promotion_digest();
            let raw_v1_json = serde_json::to_string(&legacy_node).unwrap();
            assert!(!raw_v1_json.contains("promotion_digest"));
            let mem = MemoryNode::new(AgentId::nil(), MemoryType::Semantic, raw_v1_json, vec![]);
            let mem_id = mem.id;
            storage.store_memory(&mem).unwrap();
            graph.add_memory(mem_id);
            legacy_node.promotion_digest = Some(expected_digest.clone());
        }

        let reopened = KammiGraphStore::open(dir.path()).unwrap();
        let got = reopened.get_node("research:legacy-v1-anchor").unwrap();
        assert_eq!(
            got.promotion_digest.as_deref(),
            Some(expected_digest.as_str())
        );
        assert!(reopened.verify_consistency().unwrap().consistent);
    }
}
