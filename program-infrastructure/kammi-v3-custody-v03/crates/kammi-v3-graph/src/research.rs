//! V03 create-only research registration (Worker write route).
//!
//! - Run records `research:run:<campaign>:<slug>:aNNN` are create-only. The server assigns the
//!   attempt number, so a retry can never replace an earlier attempt. The one permitted change
//!   is a forward status transition by the writer that created the run.
//! - Artifact records `research:artifact:sha256:<hash>` are content-addressed and hashed by the
//!   server from an allowlisted path. They store metadata only (hash, bytes, media type, class,
//!   location); file contents are never copied or retained.
//! - Every write is attributed to the authenticated writer (`written_by`, stamped server-side)
//!   and returns a durable write receipt (storage + graph checkpoint completed before reply).

use crate::{
    edge_label_to_kind, GraphStoreError, KammiGraphStore, LinkInput, UpsertNodeInput, WriteMode,
};
use kammi_v3_core::{
    now_ms, sha256_hex, validate_sha256_hex, AuthorityStatus, EdgeKind, KammiEdge, KammiNode,
    Namespace, NodeKind, PrincipalRole, RESEARCH_ARTIFACT_KEY_PREFIX, RESEARCH_RUN_KEY_PREFIX,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::path::{Component, Path};
use zeroize::Zeroizing;

pub const RUN_SCHEMA: &str = "kammi.v3.research-run/1";
pub const ARTIFACT_SCHEMA: &str = "kammi.v3.research-artifact/1";
pub const WRITE_RECEIPT_SCHEMA: &str = "kammi.v3.write-receipt/1";
pub const MAX_EXTERNAL_ARTIFACT_BYTES: usize = 256 * 1024;

// ---------------------------------------------------------------------------------------------
// Artifact path exclusions (built in, non-removable; operators may only add more).
// ---------------------------------------------------------------------------------------------

/// Any path component containing one of these (case-insensitive) is excluded:
/// sealed / held-out evaluation material, custody-only locations, and credential stores.
pub const DENY_COMPONENT_SUBSTRINGS: &[&str] = &[
    "seal",
    "holdout",
    "held-out",
    "held_out",
    "heldout",
    "quarantin",
    "custody",
    "secret",
    "credential",
    "password",
    "passwd",
    "private-key",
    "private_key",
];
/// Path components excluded on exact (case-insensitive) match.
pub const DENY_COMPONENT_EXACT: &[&str] = &[
    ".git",
    ".ssh",
    ".gnupg",
    ".aws",
    ".azure",
    ".kammi",
    "kammiv3",
    "kammilinkv01",
];
/// File-name suffixes that indicate key or token material.
pub const DENY_FILE_SUFFIXES: &[&str] = &[
    ".token",
    ".key",
    ".pem",
    ".pfx",
    ".p12",
    ".kdbx",
    ".keystore",
    ".jks",
    ".ppk",
    ".gpg",
];
/// Exact file names that hold credentials or custody-only key material.
pub const DENY_FILE_NAMES: &[&str] = &[
    "tokens.json",
    "id_rsa",
    "id_ed25519",
    "id_ecdsa",
    "credentials",
    "cookies",
    "cookies.sqlite",
    "owner-pubkey.txt",
    "owner-hello-public.json",
];
/// File-name prefixes (dotenv files).
pub const DENY_FILE_PREFIXES: &[&str] = &[".env"];

/// Returns `Some(reason)` when the allowlist-relative path is excluded from hashing.
pub fn artifact_path_denied(rel: &Path, extra_substrings: &[String]) -> Option<String> {
    let comps: Vec<String> = rel
        .components()
        .filter_map(|c| match c {
            Component::Normal(s) => Some(s.to_string_lossy().to_ascii_lowercase()),
            _ => None,
        })
        .collect();
    for (i, comp) in comps.iter().enumerate() {
        if DENY_COMPONENT_EXACT.contains(&comp.as_str()) {
            return Some(format!("component '{comp}' is an excluded location"));
        }
        if let Some(hit) = DENY_COMPONENT_SUBSTRINGS.iter().find(|s| comp.contains(*s)) {
            return Some(format!("component '{comp}' matches excluded class '{hit}'"));
        }
        if let Some(hit) = extra_substrings.iter().find(|s| comp.contains(s.as_str())) {
            return Some(format!(
                "component '{comp}' matches operator exclusion '{hit}'"
            ));
        }
        if i + 1 == comps.len() {
            if DENY_FILE_NAMES.contains(&comp.as_str()) {
                return Some(format!("file '{comp}' is a credential/custody file name"));
            }
            if let Some(hit) = DENY_FILE_SUFFIXES.iter().find(|s| comp.ends_with(*s)) {
                return Some(format!("file '{comp}' has credential suffix '{hit}'"));
            }
            if let Some(hit) = DENY_FILE_PREFIXES.iter().find(|s| comp.starts_with(*s)) {
                return Some(format!("file '{comp}' has credential prefix '{hit}'"));
            }
        }
    }
    None
}

// ---------------------------------------------------------------------------------------------
// Input / output types
// ---------------------------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RunStatus {
    Planned,
    Running,
    Succeeded,
    Failed,
    Null,
    Aborted,
}

impl RunStatus {
    pub fn is_terminal(self) -> bool {
        matches!(
            self,
            Self::Succeeded | Self::Failed | Self::Null | Self::Aborted
        )
    }
    fn rank(self) -> u8 {
        match self {
            Self::Planned => 0,
            Self::Running => 1,
            _ => 2,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ReviewKind {
    AiOnly,
    SingleReviewer,
    HumanAdjudicated,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ReviewLabel {
    pub kind: ReviewKind,
    #[serde(default)]
    pub reviewers: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RegisterRunInput {
    pub campaign: String,
    pub run_slug: String,
    pub title: String,
    pub summary: String,
    pub status: RunStatus,
    #[serde(default)]
    pub config_sha256: BTreeMap<String, String>,
    #[serde(default)]
    pub source_sha256: BTreeMap<String, String>,
    #[serde(default)]
    pub started_ms: Option<u64>,
    #[serde(default)]
    pub finished_ms: Option<u64>,
    #[serde(default)]
    pub provenance: Value,
    pub review: ReviewLabel,
    #[serde(default)]
    pub retry_of: Option<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    /// Stable caller-generated id for retry-safe submission. The server binds it to normalized
    /// run input and rejects reuse with different content.
    #[serde(default)]
    pub request_id: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SetRunStatusInput {
    pub run_key: String,
    pub status: RunStatus,
    #[serde(default)]
    pub finished_ms: Option<u64>,
    #[serde(default)]
    pub summary: Option<String>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ArtifactClass {
    Receipt,
    Log,
    Design,
    Summary,
    Artifact,
}

impl ArtifactClass {
    fn as_str(self) -> &'static str {
        match self {
            Self::Receipt => "receipt",
            Self::Log => "log",
            Self::Design => "design",
            Self::Summary => "summary",
            Self::Artifact => "artifact",
        }
    }
}

/// Only `metadata_only` exists in V03: content retention needs its own ingestion operation.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RetentionClass {
    MetadataOnly,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RegisterArtifactInput {
    pub run_key: String,
    pub path: String,
    pub artifact_class: ArtifactClass,
    pub media_type: String,
    pub retention_class: RetentionClass,
    #[serde(default)]
    pub label: Option<String>,
}

/// Transient UTF-8 JSON submitted by a remote writer. The body is validated and hashed in memory;
/// only its digest, size, media type, class, and opaque source URI are persisted.
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RegisterExternalArtifactInput {
    pub run_key: String,
    pub content_json: String,
    pub expected_sha256: String,
    pub artifact_class: ArtifactClass,
    pub source_ref: String,
    #[serde(default)]
    pub label: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ResearchLinkInput {
    pub source_key: String,
    pub target_key: String,
    pub kind: EdgeKind,
    #[serde(default)]
    pub rationale: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct WriteReceipt {
    pub schema: String,
    pub operation: String,
    pub key: String,
    pub content_sha256: String,
    pub evidence_sha256: Option<String>,
    pub graph_revision: u64,
    pub identity_sha256: String,
    pub written_by: String,
    pub written_ms: u64,
    /// True once storage and graph checkpoints completed before the reply was produced.
    pub durable: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RunRegistration {
    pub run: KammiNode,
    pub retry_link: Option<KammiEdge>,
    pub write_receipt: WriteReceipt,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ArtifactRegistration {
    pub artifact: KammiNode,
    pub sha256: String,
    pub bytes: u64,
    pub canonical_path: String,
    /// True when these exact bytes were already registered (node reused, not rewritten).
    pub reused_existing_node: bool,
    /// True when this artifact was already linked to this run (no duplicate edge created).
    pub already_linked: bool,
    pub link: Option<KammiEdge>,
    pub write_receipt: WriteReceipt,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExternalArtifactRegistration {
    pub artifact: KammiNode,
    pub sha256: String,
    pub bytes: u64,
    pub source_uri: String,
    pub reused_existing_node: bool,
    pub already_linked: bool,
    pub link: Option<KammiEdge>,
    pub write_receipt: WriteReceipt,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LinkWriteReceipt {
    pub schema: String,
    pub operation: String,
    pub source_key: String,
    pub target_key: String,
    pub edge_sha256: String,
    pub graph_revision: u64,
    pub identity_sha256: String,
    pub written_by: String,
    pub written_ms: u64,
    pub durable: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ResearchLinkRegistration {
    pub edge: KammiEdge,
    pub write_receipt: LinkWriteReceipt,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RunArtifactRef {
    pub key: String,
    pub sha256: Option<String>,
    pub bytes: Option<u64>,
    pub media_type: Option<String>,
    pub artifact_class: Option<String>,
    pub canonical_path: Option<String>,
    pub source_uri: Option<String>,
    pub label: Option<String>,
    pub linked_by: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RunView {
    pub run: KammiNode,
    pub artifacts: Vec<RunArtifactRef>,
    /// Every attempt key in the same `<campaign>:<slug>` series, oldest first.
    pub attempts_in_series: Vec<String>,
    pub retry_of: Vec<String>,
    pub retried_by: Vec<String>,
    pub graph_revision: u64,
    pub identity_sha256: String,
}

// ---------------------------------------------------------------------------------------------
// Validation helpers
// ---------------------------------------------------------------------------------------------

fn bad(msg: impl Into<String>) -> GraphStoreError {
    GraphStoreError::InvalidResearchInput(msg.into())
}

/// Lowercase slug: `[a-z0-9][a-z0-9._-]{0,max-1}`.
pub fn validate_slug(label: &str, raw: &str, max: usize) -> Result<String, GraphStoreError> {
    let s = raw.trim();
    let ok = !s.is_empty()
        && s.len() <= max
        && s.as_bytes()[0].is_ascii_alphanumeric()
        && s.bytes().all(|b| {
            b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'.' | b'_' | b'-')
        });
    if !ok {
        return Err(bad(format!(
            "{label} '{raw}' must be 1..={max} chars of [a-z0-9._-], starting alphanumeric"
        )));
    }
    Ok(s.to_string())
}

pub fn validate_actor_id(raw: &str) -> Result<String, GraphStoreError> {
    validate_slug("actor id", raw, 64)
}

fn validate_hash_map(
    label: &str,
    map: &BTreeMap<String, String>,
) -> Result<BTreeMap<String, String>, GraphStoreError> {
    let mut out = BTreeMap::new();
    for (k, v) in map {
        let name = k.trim();
        if name.is_empty() || name.len() > 128 || name.chars().any(char::is_control) {
            return Err(bad(format!(
                "{label} entry name '{k}' must be 1..=128 printable chars"
            )));
        }
        let h = validate_sha256_hex(v).map_err(|_| {
            bad(format!(
                "{label}['{name}'] must be a 64-hex SHA-256, got '{v}'"
            ))
        })?;
        out.insert(name.to_string(), h);
    }
    Ok(out)
}

fn validate_media_type(raw: &str) -> Result<String, GraphStoreError> {
    let s = raw.trim().to_ascii_lowercase();
    let valid_part = |p: &str| {
        !p.is_empty()
            && p.bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'+' | b'-' | b'_'))
    };
    match s.split_once('/') {
        Some((t, st)) if valid_part(t) && valid_part(st) && s.len() <= 127 => Ok(s),
        _ => Err(bad(format!(
            "media_type '{raw}' must look like 'type/subtype'"
        ))),
    }
}

fn text_field(label: &str, raw: &str, max: usize) -> Result<String, GraphStoreError> {
    let s = raw.trim();
    if s.is_empty() || s.chars().count() > max {
        return Err(bad(format!("{label} must be 1..={max} characters")));
    }
    Ok(s.to_string())
}

fn run_series_prefix(campaign: &str, slug: &str) -> String {
    format!("{RESEARCH_RUN_KEY_PREFIX}{campaign}:{slug}:a")
}

fn parse_run_key(key: &str) -> Option<(String, String, u32)> {
    let rest = key.strip_prefix(RESEARCH_RUN_KEY_PREFIX)?;
    let mut parts = rest.split(':');
    let campaign = parts.next()?;
    let slug = parts.next()?;
    let attempt = parts.next()?.strip_prefix('a')?.parse::<u32>().ok()?;
    if parts.next().is_some() {
        return None;
    }
    Some((campaign.to_string(), slug.to_string(), attempt))
}

fn require_research_writer(role: PrincipalRole) -> Result<(), GraphStoreError> {
    if matches!(role, PrincipalRole::Worker | PrincipalRole::Custody) {
        Ok(())
    } else {
        Err(GraphStoreError::AuthorityViolation(format!(
            "role '{role:?}' cannot register research runs or artifacts"
        )))
    }
}

fn require_same_writer(
    role: PrincipalRole,
    node: &KammiNode,
    actor: &str,
) -> Result<(), GraphStoreError> {
    if role == PrincipalRole::Custody {
        return Ok(());
    }
    let owner = node.metadata.get("written_by").and_then(Value::as_str);
    if owner != Some(actor) {
        return Err(GraphStoreError::AuthorityViolation(format!(
            "run '{}' was written by '{}'; writer '{actor}' cannot change it or attach artifacts to it",
            node.key,
            owner.unwrap_or("unattributed")
        )));
    }
    Ok(())
}

fn rationale_payload(label: Option<&str>) -> Option<Value> {
    let raw = label?;
    let (_, rest) = raw.split_once('|')?;
    serde_json::from_str::<Value>(rest).ok()
}

// ---------------------------------------------------------------------------------------------
// Store operations
// ---------------------------------------------------------------------------------------------

impl KammiGraphStore {
    /// Checkpoint storage + graph, then describe the committed write.
    fn durable_receipt(
        &self,
        operation: &str,
        node: &KammiNode,
        actor: &str,
        written_ms: u64,
    ) -> Result<WriteReceipt, GraphStoreError> {
        self.checkpoint()?;
        let stats = self.stats();
        Ok(WriteReceipt {
            schema: WRITE_RECEIPT_SCHEMA.into(),
            operation: operation.into(),
            key: node.key.clone(),
            content_sha256: node.content_sha256.clone(),
            evidence_sha256: node.evidence_sha256.clone(),
            graph_revision: stats.revision,
            identity_sha256: stats.identity_sha256,
            written_by: actor.into(),
            written_ms,
            durable: true,
        })
    }

    /// Public form of the receipt for generic Worker writes made through the MCP layer.
    pub fn write_receipt_for(
        &self,
        operation: &str,
        node: &KammiNode,
        actor: &str,
    ) -> Result<WriteReceipt, GraphStoreError> {
        let written_ms = node
            .metadata
            .get("written_ms")
            .and_then(Value::as_u64)
            .unwrap_or(node.updated_ms);
        self.durable_receipt(operation, node, actor, written_ms)
    }

    pub fn register_research_run(
        &self,
        role: PrincipalRole,
        actor: &str,
        input: RegisterRunInput,
    ) -> Result<RunRegistration, GraphStoreError> {
        require_research_writer(role)?;
        let actor = validate_actor_id(actor)?;
        let campaign = validate_slug("campaign", &input.campaign, 64)?;
        let slug = validate_slug("run_slug", &input.run_slug, 96)?;
        let title = text_field("title", &input.title, 200)?;
        let summary = text_field("summary", &input.summary, 4000)?;
        let config = validate_hash_map("config_sha256", &input.config_sha256)?;
        let source = validate_hash_map("source_sha256", &input.source_sha256)?;
        if !(input.provenance.is_null() || input.provenance.is_object()) {
            return Err(bad("provenance must be a JSON object"));
        }
        if input.review.kind == ReviewKind::HumanAdjudicated
            && input.review.reviewers.iter().all(|r| r.trim().is_empty())
        {
            return Err(bad(
                "review.kind 'human_adjudicated' requires at least one named reviewer",
            ));
        }
        if let (Some(s), Some(f)) = (input.started_ms, input.finished_ms) {
            if f < s {
                return Err(bad("finished_ms precedes started_ms"));
            }
        }
        let request_id = input
            .request_id
            .as_deref()
            .map(validate_request_id)
            .transpose()?;
        let request_digest = request_id
            .as_ref()
            .map(|_| {
                run_request_digest(&input, &campaign, &slug, &title, &summary, &config, &source)
            })
            .transpose()?;
        if let Some(prev) = &input.retry_of {
            if parse_run_key(prev).is_none() {
                return Err(bad(format!("retry_of '{prev}' is not a research run key")));
            }
            if self.get_node(prev).is_none() {
                return Err(GraphStoreError::NodeNotFound(prev.clone()));
            }
        }

        let _guard = self.research_lock.lock().expect("research lock");
        if let (Some(request_id), Some(request_digest)) = (&request_id, &request_digest) {
            let existing = {
                let idx = self.index.read().expect("index lock");
                idx.key_to_entry
                    .values()
                    .map(|(_, _, node)| node)
                    .find(|node| {
                        node.metadata.get("written_by").and_then(Value::as_str)
                            == Some(actor.as_str())
                            && node
                                .metadata
                                .get("submission")
                                .and_then(|value| value.get("request_id"))
                                .and_then(Value::as_str)
                                == Some(request_id.as_str())
                    })
                    .cloned()
            };
            if let Some(existing) = existing {
                let saved_digest = existing
                    .metadata
                    .get("submission")
                    .and_then(|value| value.get("request_digest"))
                    .and_then(Value::as_str);
                if saved_digest != Some(request_digest.as_str()) {
                    return Err(GraphStoreError::AlreadyExists(format!(
                        "submission request_id '{request_id}' was already used with different normalized input"
                    )));
                }
                let write_receipt = self.durable_receipt(
                    "research_register_run_replay",
                    &existing,
                    &actor,
                    existing.updated_ms,
                )?;
                return Ok(RunRegistration {
                    run: existing,
                    retry_link: None,
                    write_receipt,
                });
            }
        }
        let prefix = run_series_prefix(&campaign, &slug);
        let next_attempt = {
            let idx = self.index.read().expect("index lock");
            idx.key_to_entry
                .keys()
                .filter(|k| k.starts_with(&prefix))
                .filter_map(|k| parse_run_key(k).map(|(_, _, a)| a))
                .max()
                .unwrap_or(0)
                + 1
        };
        if next_attempt > 999 {
            return Err(bad("attempt series is full (999 attempts)"));
        }
        let id = format!("run:{campaign}:{slug}:a{next_attempt:03}");
        let ts = now_ms();
        let mut tags = vec!["research_run".to_string(), campaign.clone()];
        for t in &input.tags {
            let t = t.trim();
            if !t.is_empty() && !tags.iter().any(|x| x == t) {
                tags.push(t.to_string());
            }
        }
        let metadata = json!({
            "schema": RUN_SCHEMA,
            "campaign": campaign,
            "run_slug": slug,
            "attempt": next_attempt,
            "status": input.status,
            "status_history": [{ "status": input.status, "at_ms": ts, "by": actor }],
            "config_sha256": config,
            "source_sha256": source,
            "started_ms": input.started_ms,
            "finished_ms": input.finished_ms,
            "provenance": if input.provenance.is_null() { json!({}) } else { input.provenance },
            "submission": match (&request_id, &request_digest) {
                (Some(request_id), Some(request_digest)) => json!({
                    "request_id": request_id,
                    "request_digest": request_digest
                }),
                _ => Value::Null,
            },
            "review": input.review,
            "retry_of": input.retry_of,
            "written_by": actor,
            "written_ms": ts,
        });
        let node = self.upsert_node_core(
            role,
            UpsertNodeInput {
                namespace: Namespace::Research,
                id,
                kind: NodeKind::Experiment,
                title,
                summary,
                tags,
                evidence_sha256: None,
                authority_status: Some(AuthorityStatus::Proposed),
                source_uri: None,
                metadata,
            },
            false,
            false,
            WriteMode::CreateOnly,
        )?;
        let retry_link = match &input.retry_of {
            Some(prev) => Some(self.link_nodes_as(
                role,
                LinkInput {
                    source_key: node.key.clone(),
                    target_key: prev.clone(),
                    kind: EdgeKind::DerivedFrom,
                    weight: 1.0,
                    rationale: json!({ "relation": "retry_of", "by": actor }).to_string(),
                },
            )?),
            None => None,
        };
        let write_receipt = self.durable_receipt("research_register_run", &node, &actor, ts)?;
        Ok(RunRegistration {
            run: node,
            retry_link,
            write_receipt,
        })
    }

    pub fn set_research_run_status(
        &self,
        role: PrincipalRole,
        actor: &str,
        input: SetRunStatusInput,
    ) -> Result<RunRegistration, GraphStoreError> {
        require_research_writer(role)?;
        let actor = validate_actor_id(actor)?;
        if parse_run_key(&input.run_key).is_none() {
            return Err(bad(format!(
                "'{}' is not a research run key",
                input.run_key
            )));
        }
        let _guard = self.research_lock.lock().expect("research lock");
        let node = self
            .get_node(&input.run_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(input.run_key.clone()))?;
        require_same_writer(role, &node, &actor)?;
        let current: RunStatus = node
            .metadata
            .get("status")
            .cloned()
            .and_then(|v| serde_json::from_value(v).ok())
            .ok_or_else(|| bad("run record has no readable status"))?;
        if current.is_terminal() {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "run '{}' is already terminal ({:?}); terminal runs are immutable — register a new attempt with retry_of",
                node.key, current
            )));
        }
        if input.status.rank() <= current.rank() {
            return Err(bad(format!(
                "status may only move forward (planned -> running -> terminal); {:?} -> {:?} refused",
                current, input.status
            )));
        }
        let ts = now_ms();
        let mut metadata = node.metadata.clone();
        let obj = metadata
            .as_object_mut()
            .ok_or_else(|| bad("run metadata is not an object"))?;
        obj.insert("status".into(), json!(input.status));
        if let Some(f) = input.finished_ms {
            obj.insert("finished_ms".into(), json!(f));
        } else if input.status.is_terminal() && obj.get("finished_ms").is_none_or(Value::is_null) {
            obj.insert("finished_ms".into(), json!(ts));
        }
        if let Some(Value::Array(hist)) = obj.get_mut("status_history") {
            hist.push(json!({ "status": input.status, "at_ms": ts, "by": actor }));
        }
        let summary = match &input.summary {
            Some(s) => text_field("summary", s, 4000)?,
            None => node.summary.clone(),
        };
        let updated = self.upsert_node_core(
            role,
            UpsertNodeInput {
                namespace: node.namespace,
                id: node.key.clone(),
                kind: node.kind,
                title: node.title.clone(),
                summary,
                tags: node.tags.clone(),
                evidence_sha256: node.evidence_sha256.clone(),
                authority_status: None,
                source_uri: node.source_uri.clone(),
                metadata,
            },
            false,
            false,
            WriteMode::ResearchInternal,
        )?;
        let write_receipt =
            self.durable_receipt("research_set_run_status", &updated, &actor, ts)?;
        Ok(RunRegistration {
            run: updated,
            retry_link: None,
            write_receipt,
        })
    }

    pub fn register_research_artifact(
        &self,
        role: PrincipalRole,
        actor: &str,
        input: RegisterArtifactInput,
    ) -> Result<ArtifactRegistration, GraphStoreError> {
        require_research_writer(role)?;
        let actor = validate_actor_id(actor)?;
        let media_type = validate_media_type(&input.media_type)?;
        let label = match input.label.as_deref() {
            Some(l) if !l.trim().is_empty() => Some(text_field("label", l, 200)?),
            _ => None,
        };
        if parse_run_key(&input.run_key).is_none() {
            return Err(bad(format!(
                "'{}' is not a research run key",
                input.run_key
            )));
        }
        let run = self
            .get_node(&input.run_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(input.run_key.clone()))?;
        require_same_writer(role, &run, &actor)?;

        // Server-side, race-resistant hash of the allowlisted file (exclusions enforced inside).
        let hashed = self.hash_allowlisted_artifact(&input.path)?;
        let class = input.artifact_class.as_str();

        let _guard = self.research_lock.lock().expect("research lock");
        let id = format!("artifact:sha256:{}", hashed.sha256);
        let key = format!("{RESEARCH_ARTIFACT_KEY_PREFIX}sha256:{}", hashed.sha256);
        let ts = now_ms();
        let (artifact, reused) = match self.get_node(&key) {
            Some(existing) => {
                if existing.kind != NodeKind::Artifact
                    || existing.evidence_sha256.as_deref() != Some(hashed.sha256.as_str())
                {
                    return Err(GraphStoreError::EvidenceHashMismatch {
                        key,
                        expected: existing.evidence_sha256.unwrap_or_default(),
                        actual: hashed.sha256.clone(),
                    });
                }
                (existing, true)
            }
            None => {
                let file_name = Path::new(&hashed.canonical_path)
                    .file_name()
                    .map(|s| s.to_string_lossy().to_string())
                    .unwrap_or_else(|| "artifact".into());
                let node = self.upsert_node_core(
                    role,
                    UpsertNodeInput {
                        namespace: Namespace::Research,
                        id,
                        kind: NodeKind::Artifact,
                        title: label.clone().unwrap_or(file_name),
                        summary: format!("{class} · {} bytes · {media_type}", hashed.bytes),
                        tags: vec!["research_artifact".into(), class.into()],
                        evidence_sha256: Some(hashed.sha256.clone()),
                        authority_status: Some(AuthorityStatus::Proposed),
                        source_uri: Some(hashed.canonical_path.clone()),
                        metadata: json!({
                            "schema": ARTIFACT_SCHEMA,
                            "sha256": hashed.sha256,
                            "bytes": hashed.bytes,
                            "media_type": media_type,
                            "artifact_class": class,
                            "retention_class": "metadata_only",
                            "first_canonical_path": hashed.canonical_path,
                            "written_by": actor,
                            "written_ms": ts,
                        }),
                    },
                    false,
                    false,
                    WriteMode::CreateOnly,
                )?;
                (node, false)
            }
        };

        let already_linked = self.run_links_artifact(&run.key, &artifact.key);
        let link = if already_linked {
            None
        } else {
            Some(
                self.link_nodes_as(
                    role,
                    LinkInput {
                        source_key: run.key.clone(),
                        target_key: artifact.key.clone(),
                        kind: EdgeKind::Produced,
                        weight: 1.0,
                        rationale: json!({
                            "artifact_class": class,
                            "media_type": media_type,
                            "canonical_path": hashed.canonical_path,
                            "label": label,
                            "retention_class": "metadata_only",
                            "by": actor,
                            "at_ms": ts,
                        })
                        .to_string(),
                    },
                )?,
            )
        };
        let write_receipt =
            self.durable_receipt("research_register_artifact", &artifact, &actor, ts)?;
        Ok(ArtifactRegistration {
            sha256: hashed.sha256,
            bytes: hashed.bytes,
            canonical_path: hashed.canonical_path,
            artifact,
            reused_existing_node: reused,
            already_linked,
            link,
            write_receipt,
        })
    }

    /// Register a bounded JSON receipt sent by the ChatGPT research gateway. The server
    /// recomputes the digest, checks it against the gateway digest, and drops the body after
    /// validation; only metadata and an opaque chatgpt:// source reference are retained.
    pub fn register_external_research_artifact(
        &self,
        role: PrincipalRole,
        actor: &str,
        input: RegisterExternalArtifactInput,
    ) -> Result<ExternalArtifactRegistration, GraphStoreError> {
        require_research_writer(role)?;
        let actor = validate_actor_id(actor)?;
        let content_json = Zeroizing::new(input.content_json);
        if content_json.len() > MAX_EXTERNAL_ARTIFACT_BYTES {
            return Err(bad(format!(
                "submitted artifact exceeds {MAX_EXTERNAL_ARTIFACT_BYTES} bytes"
            )));
        }
        let mut deserializer = serde_json::Deserializer::from_str(content_json.as_str());
        serde::de::IgnoredAny::deserialize(&mut deserializer)
            .map_err(|_| bad("submitted artifact must be valid JSON"))?;
        deserializer
            .end()
            .map_err(|_| bad("submitted artifact must contain one complete JSON value"))?;
        let expected = validate_sha256_hex(&input.expected_sha256)
            .map_err(|_| bad("expected_sha256 must be 64 hexadecimal characters"))?;
        let sha256 = sha256_hex(content_json.as_bytes());
        if expected != sha256 {
            return Err(GraphStoreError::EvidenceHashMismatch {
                key: format!("{RESEARCH_ARTIFACT_KEY_PREFIX}sha256:{expected}"),
                expected,
                actual: sha256,
            });
        }
        if parse_run_key(&input.run_key).is_none() {
            return Err(bad(format!(
                "'{}' is not a research run key",
                input.run_key
            )));
        }
        let run = self
            .get_node(&input.run_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(input.run_key.clone()))?;
        require_same_writer(role, &run, &actor)?;
        if input.source_ref.is_empty()
            || input.source_ref.len() > 80
            || !input
                .source_ref
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
        {
            return Err(bad(
                "source_ref must be an opaque ASCII id of 1..=80 characters",
            ));
        }
        let label = match input.label.as_deref() {
            Some(value) if !value.trim().is_empty() => Some(text_field("label", value, 160)?),
            _ => None,
        };

        let _guard = self.research_lock.lock().expect("research lock");
        let id = format!("artifact:sha256:{sha256}");
        let key = format!("{RESEARCH_ARTIFACT_KEY_PREFIX}sha256:{sha256}");
        let source_uri = format!("chatgpt://conversation/{}", input.source_ref);
        let bytes = content_json.len() as u64;
        let media_type = "application/json";
        let class = input.artifact_class.as_str();
        let ts = now_ms();
        let (artifact, reused) = match self.get_node(&key) {
            Some(existing) => {
                if existing.kind != NodeKind::Artifact
                    || existing.evidence_sha256.as_deref() != Some(sha256.as_str())
                {
                    return Err(GraphStoreError::EvidenceHashMismatch {
                        key,
                        expected: existing.evidence_sha256.unwrap_or_default(),
                        actual: sha256,
                    });
                }
                (existing, true)
            }
            None => {
                let node = self.upsert_node_core(
                    role,
                    UpsertNodeInput {
                        namespace: Namespace::Research,
                        id,
                        kind: NodeKind::Artifact,
                        title: label
                            .clone()
                            .unwrap_or_else(|| format!("ChatGPT submitted {class}")),
                        summary: format!("{class} · {bytes} bytes · {media_type} · metadata_only"),
                        tags: vec![
                            "research_artifact".into(),
                            class.into(),
                            "chatgpt_gateway".into(),
                        ],
                        evidence_sha256: Some(sha256.clone()),
                        authority_status: Some(AuthorityStatus::Proposed),
                        source_uri: Some(source_uri.clone()),
                        metadata: json!({
                            "schema": ARTIFACT_SCHEMA,
                            "sha256": sha256,
                            "bytes": bytes,
                            "media_type": media_type,
                            "artifact_class": class,
                            "retention_class": "metadata_only",
                            "hash_source": "gateway_computed_from_submitted_bytes",
                            "server_digest_verified": true,
                            "source_uri": source_uri,
                            "written_by": actor,
                            "written_ms": ts,
                        }),
                    },
                    false,
                    false,
                    WriteMode::CreateOnly,
                )?;
                (node, false)
            }
        };

        let already_linked = self.run_links_artifact(&run.key, &artifact.key);
        let link = if already_linked {
            None
        } else {
            Some(
                self.link_nodes_as(
                    role,
                    LinkInput {
                        source_key: run.key.clone(),
                        target_key: artifact.key.clone(),
                        kind: EdgeKind::Produced,
                        weight: 1.0,
                        rationale: json!({
                            "artifact_class": class,
                            "media_type": media_type,
                            "source_uri": source_uri,
                            "label": label,
                            "retention_class": "metadata_only",
                            "by": actor,
                            "at_ms": ts,
                        })
                        .to_string(),
                    },
                )?,
            )
        };
        let write_receipt =
            self.durable_receipt("research_register_external_artifact", &artifact, &actor, ts)?;
        Ok(ExternalArtifactRegistration {
            artifact,
            sha256,
            bytes,
            source_uri,
            reused_existing_node: reused,
            already_linked,
            link,
            write_receipt,
        })
    }

    /// Create a durable typed lineage edge only between research nodes written by this actor.
    /// Authority and conflict edges are intentionally unavailable on this route.
    pub fn link_owned_research_records(
        &self,
        role: PrincipalRole,
        actor: &str,
        input: ResearchLinkInput,
    ) -> Result<ResearchLinkRegistration, GraphStoreError> {
        require_research_writer(role)?;
        let actor = validate_actor_id(actor)?;
        if input.source_key == input.target_key {
            return Err(bad("source_key and target_key must differ"));
        }
        if !matches!(
            input.kind,
            EdgeKind::DerivedFrom | EdgeKind::PartOf | EdgeKind::RelatesTo
        ) {
            return Err(GraphStoreError::AuthorityViolation(
                "research writer links are limited to DerivedFrom, PartOf, and RelatesTo".into(),
            ));
        }
        let source = self
            .get_node(&input.source_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(input.source_key.clone()))?;
        let target = self
            .get_node(&input.target_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(input.target_key.clone()))?;
        for node in [&source, &target] {
            if node.namespace != Namespace::Research
                || node.metadata.get("written_by").and_then(Value::as_str) != Some(&actor)
            {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "research link endpoint '{}' is outside actor '{actor}' ownership",
                    node.key
                )));
            }
        }
        let writer_route = if actor == "local-owner" {
            "local_owner_pipe"
        } else {
            "chatgpt_research_gateway"
        };
        let rationale = json!({"by": actor, "writer_route": writer_route}).to_string();
        let edge = self.link_nodes_as(
            role,
            LinkInput {
                source_key: input.source_key,
                target_key: input.target_key,
                kind: input.kind,
                weight: 1.0,
                rationale,
            },
        )?;
        self.checkpoint()?;
        let stats = self.stats();
        let edge_bytes =
            serde_json::to_vec(&edge).map_err(|_| bad("failed to encode durable link receipt"))?;
        let write_receipt = LinkWriteReceipt {
            schema: WRITE_RECEIPT_SCHEMA.into(),
            operation: "research_link_owned_records".into(),
            source_key: edge.source_key.clone(),
            target_key: edge.target_key.clone(),
            edge_sha256: sha256_hex(&edge_bytes),
            graph_revision: stats.revision,
            identity_sha256: stats.identity_sha256,
            written_by: actor,
            written_ms: edge.created_ms,
            durable: true,
        };
        Ok(ResearchLinkRegistration {
            edge,
            write_receipt,
        })
    }

    fn run_links_artifact(&self, run_key: &str, artifact_key: &str) -> bool {
        let idx = self.index.read().expect("index lock");
        let (Some((run_id, _, _)), Some((art_id, _, _))) = (
            idx.key_to_entry.get(run_key),
            idx.key_to_entry.get(artifact_key),
        ) else {
            return false;
        };
        let g = self.graph.read_graph();
        g.outgoing(*run_id).into_iter().any(|(tid, e)| {
            tid == *art_id
                && edge_label_to_kind(e.label.as_deref(), e.edge_type) == EdgeKind::Produced
        })
    }

    pub fn get_research_run(&self, run_key: &str) -> Result<RunView, GraphStoreError> {
        let Some((campaign, slug, _)) = parse_run_key(run_key) else {
            return Err(bad(format!("'{run_key}' is not a research run key")));
        };
        let run = self
            .get_node(run_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(run_key.to_string()))?;
        let mut artifacts = Vec::new();
        let mut retry_of = Vec::new();
        let mut retried_by = Vec::new();
        let mut attempts: Vec<(u32, String)>;
        {
            let idx = self.index.read().expect("index lock");
            let prefix = run_series_prefix(&campaign, &slug);
            attempts = idx
                .key_to_entry
                .keys()
                .filter(|k| k.starts_with(&prefix))
                .filter_map(|k| parse_run_key(k).map(|(_, _, a)| (a, k.clone())))
                .collect();
            if let Some((run_id, _, _)) = idx.key_to_entry.get(run_key) {
                let g = self.graph.read_graph();
                for (tid, e) in g.outgoing(*run_id) {
                    let Some(tkey) = idx.id_to_key.get(&tid) else {
                        continue;
                    };
                    let kind = edge_label_to_kind(e.label.as_deref(), e.edge_type);
                    let payload = rationale_payload(e.label.as_deref());
                    match kind {
                        EdgeKind::Produced if tkey.starts_with(RESEARCH_ARTIFACT_KEY_PREFIX) => {
                            let node = idx.key_to_entry.get(tkey).map(|(_, _, n)| n.clone());
                            let p = payload.unwrap_or(Value::Null);
                            let meta = node
                                .as_ref()
                                .map(|n| n.metadata.clone())
                                .unwrap_or(Value::Null);
                            artifacts.push(RunArtifactRef {
                                key: tkey.clone(),
                                sha256: node.as_ref().and_then(|n| n.evidence_sha256.clone()),
                                bytes: meta.get("bytes").and_then(Value::as_u64),
                                media_type: p
                                    .get("media_type")
                                    .and_then(Value::as_str)
                                    .map(str::to_string),
                                artifact_class: p
                                    .get("artifact_class")
                                    .and_then(Value::as_str)
                                    .map(str::to_string),
                                canonical_path: p
                                    .get("canonical_path")
                                    .and_then(Value::as_str)
                                    .map(str::to_string),
                                source_uri: node
                                    .as_ref()
                                    .and_then(|n| n.source_uri.clone())
                                    .or_else(|| {
                                        p.get("source_uri")
                                            .and_then(Value::as_str)
                                            .map(str::to_string)
                                    }),
                                label: p.get("label").and_then(Value::as_str).map(str::to_string),
                                linked_by: p.get("by").and_then(Value::as_str).map(str::to_string),
                            });
                        }
                        EdgeKind::DerivedFrom
                            if payload
                                .as_ref()
                                .and_then(|p| p.get("relation"))
                                .and_then(Value::as_str)
                                == Some("retry_of") =>
                        {
                            retry_of.push(tkey.clone());
                        }
                        _ => {}
                    }
                }
                for (sid, e) in g.incoming(*run_id) {
                    let Some(skey) = idx.id_to_key.get(&sid) else {
                        continue;
                    };
                    let payload = rationale_payload(e.label.as_deref());
                    if edge_label_to_kind(e.label.as_deref(), e.edge_type) == EdgeKind::DerivedFrom
                        && payload
                            .as_ref()
                            .and_then(|p| p.get("relation"))
                            .and_then(Value::as_str)
                            == Some("retry_of")
                    {
                        retried_by.push(skey.clone());
                    }
                }
            }
        }
        attempts.sort();
        artifacts.sort_by(|a, b| a.key.cmp(&b.key));
        let stats = self.stats();
        Ok(RunView {
            run,
            artifacts,
            attempts_in_series: attempts.into_iter().map(|(_, k)| k).collect(),
            retry_of,
            retried_by,
            graph_revision: stats.revision,
            identity_sha256: stats.identity_sha256,
        })
    }

    /// Owner-scoped read for the remote ChatGPT Writer route. The general research reader stays
    /// unchanged; this method filters series, retry, and artifact references to this actor only.
    pub fn get_owned_research_run(
        &self,
        role: PrincipalRole,
        actor: &str,
        run_key: &str,
    ) -> Result<RunView, GraphStoreError> {
        require_research_writer(role)?;
        let actor = validate_actor_id(actor)?;
        let run = self
            .get_node(run_key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(run_key.to_string()))?;
        require_same_writer(role, &run, &actor)?;
        let mut view = self.get_research_run(run_key)?;
        view.attempts_in_series.retain(|key| {
            self.get_node(key).is_some_and(|node| {
                node.metadata.get("written_by").and_then(Value::as_str) == Some(actor.as_str())
            })
        });
        view.retry_of.retain(|key| {
            self.get_node(key).is_some_and(|node| {
                node.metadata.get("written_by").and_then(Value::as_str) == Some(actor.as_str())
            })
        });
        view.retried_by.retain(|key| {
            self.get_node(key).is_some_and(|node| {
                node.metadata.get("written_by").and_then(Value::as_str) == Some(actor.as_str())
            })
        });
        view.artifacts
            .retain(|artifact| artifact.linked_by.as_deref() == Some(actor.as_str()));
        Ok(view)
    }
}

fn validate_request_id(raw: &str) -> Result<String, GraphStoreError> {
    let value = raw.trim();
    if !(8..=128).contains(&value.len())
        || !value
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.'))
    {
        return Err(bad(
            "request_id must be 8..=128 ASCII letters, digits, '.', '_' or '-'",
        ));
    }
    Ok(value.to_string())
}

fn run_request_digest(
    input: &RegisterRunInput,
    campaign: &str,
    slug: &str,
    title: &str,
    summary: &str,
    config: &BTreeMap<String, String>,
    source: &BTreeMap<String, String>,
) -> Result<String, GraphStoreError> {
    let mut provenance = input.provenance.clone();
    if let Some(object) = provenance.as_object_mut() {
        object.remove("registered_by");
    }
    let canonical = json!({
        "campaign": campaign,
        "run_slug": slug,
        "title": title,
        "summary": summary,
        "status": input.status,
        "config_sha256": config,
        "source_sha256": source,
        "started_ms": input.started_ms,
        "finished_ms": input.finished_ms,
        "provenance": if provenance.is_null() { json!({}) } else { provenance },
        "review": input.review,
        "retry_of": input.retry_of,
        "tags": input.tags,
    });
    Ok(sha256_hex(&serde_json::to_vec(&canonical)?))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;
    use tempfile::TempDir;

    fn run_input(slug: &str, status: RunStatus, retry_of: Option<String>) -> RegisterRunInput {
        RegisterRunInput {
            campaign: "synthetic-acceptance".into(),
            run_slug: slug.into(),
            title: "Synthetic run".into(),
            summary: "Synthetic acceptance record".into(),
            status,
            config_sha256: BTreeMap::from([("config".to_string(), "a".repeat(64))]),
            source_sha256: BTreeMap::new(),
            started_ms: Some(1),
            finished_ms: None,
            provenance: json!({ "tool": "unit-test" }),
            review: ReviewLabel {
                kind: ReviewKind::AiOnly,
                reviewers: vec![],
            },
            retry_of,
            tags: vec![],
            request_id: None,
        }
    }

    #[test]
    fn submission_request_id_replays_identical_run_and_rejects_changed_input() {
        let dir = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();
        let mut input = run_input("idempotent", RunStatus::Succeeded, None);
        input.request_id = Some("smoke-request-0001".into());
        input.provenance = json!({
            "tool": "unit-test",
            "registered_by": { "connection_id": "volatile-connection-a" }
        });

        let first = store
            .register_research_run(PrincipalRole::Worker, "agent-a", input.clone())
            .unwrap();
        input.provenance["registered_by"]["connection_id"] = json!("volatile-connection-b");
        let replay = store
            .register_research_run(PrincipalRole::Worker, "agent-a", input.clone())
            .unwrap();
        assert_eq!(replay.run.key, first.run.key);
        assert_eq!(replay.run.content_sha256, first.run.content_sha256);
        assert!(replay.write_receipt.durable);

        input.summary = "Changed content under the same request id".into();
        let conflict = store.register_research_run(PrincipalRole::Worker, "agent-a", input);
        assert!(matches!(conflict, Err(GraphStoreError::AlreadyExists(_))));
        let view = store.get_research_run(&first.run.key).unwrap();
        assert_eq!(view.attempts_in_series.len(), 1);
    }

    #[test]
    fn attempts_are_create_only_and_server_numbered() {
        let dir = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();
        let a1 = store
            .register_research_run(
                PrincipalRole::Worker,
                "agent-a",
                run_input("r1", RunStatus::Succeeded, None),
            )
            .unwrap();
        assert_eq!(a1.run.key, "research:run:synthetic-acceptance:r1:a001");
        assert!(a1.write_receipt.durable);
        let before = a1.run.content_sha256.clone();

        let a2 = store
            .register_research_run(
                PrincipalRole::Worker,
                "agent-a",
                run_input("r1", RunStatus::Failed, Some(a1.run.key.clone())),
            )
            .unwrap();
        assert_eq!(a2.run.key, "research:run:synthetic-acceptance:r1:a002");
        assert!(a2.retry_link.is_some());
        // First attempt untouched.
        assert_eq!(store.get_node(&a1.run.key).unwrap().content_sha256, before);

        // Generic upsert can neither overwrite nor create reserved keys (Worker).
        let overwrite = store.upsert_node_as(
            PrincipalRole::Worker,
            UpsertNodeInput {
                namespace: Namespace::Research,
                id: "run:synthetic-acceptance:r1:a001".into(),
                kind: NodeKind::Experiment,
                title: "x".into(),
                summary: "x".into(),
                tags: vec![],
                evidence_sha256: None,
                authority_status: None,
                source_uri: None,
                metadata: json!({}),
            },
        );
        assert!(matches!(overwrite, Err(ref e) if e.is_access_denied()));

        let view = store.get_research_run(&a1.run.key).unwrap();
        assert_eq!(view.attempts_in_series.len(), 2);
        assert_eq!(view.retried_by, vec![a2.run.key.clone()]);
    }

    #[test]
    fn terminal_runs_are_immutable_and_writer_bound() {
        let dir = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();
        let r = store
            .register_research_run(
                PrincipalRole::Worker,
                "agent-a",
                run_input("r2", RunStatus::Running, None),
            )
            .unwrap();
        let other = store.set_research_run_status(
            PrincipalRole::Worker,
            "agent-b",
            SetRunStatusInput {
                run_key: r.run.key.clone(),
                status: RunStatus::Failed,
                finished_ms: None,
                summary: None,
            },
        );
        assert!(matches!(other, Err(ref e) if e.is_access_denied()));
        let done = store
            .set_research_run_status(
                PrincipalRole::Worker,
                "agent-a",
                SetRunStatusInput {
                    run_key: r.run.key.clone(),
                    status: RunStatus::Failed,
                    finished_ms: None,
                    summary: None,
                },
            )
            .unwrap();
        assert_eq!(done.run.metadata["status"], "failed");
        assert_eq!(
            done.run.metadata["status_history"]
                .as_array()
                .unwrap()
                .len(),
            2
        );
        let again = store.set_research_run_status(
            PrincipalRole::Worker,
            "agent-a",
            SetRunStatusInput {
                run_key: r.run.key.clone(),
                status: RunStatus::Succeeded,
                finished_ms: None,
                summary: None,
            },
        );
        assert!(matches!(again, Err(ref e) if e.is_access_denied()));
    }

    #[test]
    fn human_adjudicated_needs_reviewers_and_reader_cannot_register() {
        let dir = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();
        let mut input = run_input("r3", RunStatus::Succeeded, None);
        input.review = ReviewLabel {
            kind: ReviewKind::HumanAdjudicated,
            reviewers: vec![],
        };
        assert!(matches!(
            store.register_research_run(PrincipalRole::Worker, "agent-a", input),
            Err(GraphStoreError::InvalidResearchInput(_))
        ));
        let denied = store.register_research_run(
            PrincipalRole::Reader,
            "agent-a",
            run_input("r3", RunStatus::Succeeded, None),
        );
        assert!(matches!(denied, Err(ref e) if e.is_access_denied()));
    }

    #[test]
    fn artifacts_are_server_hashed_metadata_only_and_deduplicated() {
        let dir = TempDir::new().unwrap();
        let allow = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();
        store.set_artifact_allowlist_roots(vec![allow.path().to_path_buf()]);
        let receipt_dir = allow.path().join("receipts");
        std::fs::create_dir_all(&receipt_dir).unwrap();
        let file: PathBuf = receipt_dir.join("synthetic-receipt.json");
        std::fs::write(&file, br#"{"synthetic":true}"#).unwrap();
        let expected = kammi_v3_core::sha256_hex(br#"{"synthetic":true}"#);

        let run = store
            .register_research_run(
                PrincipalRole::Worker,
                "agent-a",
                run_input("r4", RunStatus::Succeeded, None),
            )
            .unwrap();
        let reg = store
            .register_research_artifact(
                PrincipalRole::Worker,
                "agent-a",
                RegisterArtifactInput {
                    run_key: run.run.key.clone(),
                    path: file.display().to_string(),
                    artifact_class: ArtifactClass::Receipt,
                    media_type: "application/json".into(),
                    retention_class: RetentionClass::MetadataOnly,
                    label: Some("synthetic receipt".into()),
                },
            )
            .unwrap();
        assert_eq!(reg.sha256, expected);
        assert_eq!(
            reg.artifact.evidence_sha256.as_deref(),
            Some(expected.as_str())
        );
        assert!(!reg.reused_existing_node);
        assert!(reg.link.is_some());
        // Metadata only: the stored node never contains the file bytes.
        assert!(!serde_json::to_string(&reg.artifact)
            .unwrap()
            .contains("\"synthetic\":true"));

        let again = store
            .register_research_artifact(
                PrincipalRole::Worker,
                "agent-a",
                RegisterArtifactInput {
                    run_key: run.run.key.clone(),
                    path: file.display().to_string(),
                    artifact_class: ArtifactClass::Receipt,
                    media_type: "application/json".into(),
                    retention_class: RetentionClass::MetadataOnly,
                    label: None,
                },
            )
            .unwrap();
        assert!(again.reused_existing_node && again.already_linked && again.link.is_none());

        let view = store.get_research_run(&run.run.key).unwrap();
        assert_eq!(view.artifacts.len(), 1);
        assert_eq!(view.artifacts[0].sha256.as_deref(), Some(expected.as_str()));
        assert_eq!(view.artifacts[0].linked_by.as_deref(), Some("agent-a"));

        // Another writer cannot attach artifacts to agent-a's run.
        let foreign = store.register_research_artifact(
            PrincipalRole::Worker,
            "agent-b",
            RegisterArtifactInput {
                run_key: run.run.key.clone(),
                path: file.display().to_string(),
                artifact_class: ArtifactClass::Receipt,
                media_type: "application/json".into(),
                retention_class: RetentionClass::MetadataOnly,
                label: None,
            },
        );
        assert!(matches!(foreign, Err(ref e) if e.is_access_denied()));
    }

    #[test]
    fn external_json_artifacts_are_hash_checked_metadata_only_and_owned() {
        let dir = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();
        let run = store
            .register_research_run(
                PrincipalRole::Worker,
                "chatgpt-research",
                run_input("external", RunStatus::Running, None),
            )
            .unwrap();
        let content = r#"{"synthetic":true,"status":"failed"}"#;
        let digest = sha256_hex(content.as_bytes());
        let input = RegisterExternalArtifactInput {
            run_key: run.run.key.clone(),
            content_json: content.into(),
            expected_sha256: digest.clone(),
            artifact_class: ArtifactClass::Receipt,
            source_ref: "conversation-opaque-01".into(),
            label: Some("synthetic gateway test".into()),
        };
        let registered = store
            .register_external_research_artifact(PrincipalRole::Worker, "chatgpt-research", input)
            .unwrap();
        assert_eq!(registered.sha256, digest);
        assert_eq!(registered.bytes, content.len() as u64);
        assert_eq!(
            registered.source_uri,
            "chatgpt://conversation/conversation-opaque-01"
        );
        assert_eq!(
            registered.artifact.metadata["retention_class"],
            "metadata_only"
        );
        assert_eq!(
            registered.artifact.metadata["hash_source"],
            "gateway_computed_from_submitted_bytes"
        );
        assert!(registered.artifact.metadata["server_digest_verified"]
            .as_bool()
            .unwrap());
        assert!(registered.write_receipt.durable);
        assert!(!serde_json::to_string(&registered.artifact)
            .unwrap()
            .contains("synthetic\""));

        let view = store.get_research_run(&run.run.key).unwrap();
        assert_eq!(view.artifacts.len(), 1);
        assert_eq!(view.artifacts[0].sha256.as_deref(), Some(digest.as_str()));
        assert_eq!(view.artifacts[0].canonical_path, None);
        assert_eq!(
            view.artifacts[0].linked_by.as_deref(),
            Some("chatgpt-research")
        );
        let owned_view = store
            .get_owned_research_run(PrincipalRole::Worker, "chatgpt-research", &run.run.key)
            .unwrap();
        assert_eq!(owned_view.artifacts.len(), 1);
        assert!(matches!(
            store.get_owned_research_run(PrincipalRole::Worker, "other-agent", &run.run.key),
            Err(ref error) if error.is_access_denied()
        ));

        let wrong_digest = RegisterExternalArtifactInput {
            run_key: run.run.key.clone(),
            content_json: content.into(),
            expected_sha256: "0".repeat(64),
            artifact_class: ArtifactClass::Receipt,
            source_ref: "conversation-opaque-02".into(),
            label: None,
        };
        assert!(matches!(
            store.register_external_research_artifact(
                PrincipalRole::Worker,
                "chatgpt-research",
                wrong_digest
            ),
            Err(GraphStoreError::EvidenceHashMismatch { .. })
        ));

        let invalid_json = RegisterExternalArtifactInput {
            run_key: run.run.key.clone(),
            content_json: "not json".into(),
            expected_sha256: sha256_hex(b"not json"),
            artifact_class: ArtifactClass::Receipt,
            source_ref: "conversation-opaque-03".into(),
            label: None,
        };
        assert!(matches!(
            store.register_external_research_artifact(
                PrincipalRole::Worker,
                "chatgpt-research",
                invalid_json
            ),
            Err(GraphStoreError::InvalidResearchInput(_))
        ));

        let foreign = RegisterExternalArtifactInput {
            run_key: run.run.key,
            content_json: content.into(),
            expected_sha256: digest,
            artifact_class: ArtifactClass::Receipt,
            source_ref: "conversation-opaque-04".into(),
            label: None,
        };
        assert!(matches!(
            store.register_external_research_artifact(PrincipalRole::Worker, "other-agent", foreign),
            Err(ref error) if error.is_access_denied()
        ));
    }

    #[test]
    fn owned_research_links_are_scoped_and_durable() {
        let dir = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();
        let first = store
            .register_research_run(
                PrincipalRole::Worker,
                "chatgpt-research",
                run_input("link-a", RunStatus::Succeeded, None),
            )
            .unwrap();
        let second = store
            .register_research_run(
                PrincipalRole::Worker,
                "chatgpt-research",
                run_input("link-b", RunStatus::Succeeded, None),
            )
            .unwrap();
        let linked = store
            .link_owned_research_records(
                PrincipalRole::Worker,
                "chatgpt-research",
                ResearchLinkInput {
                    source_key: first.run.key.clone(),
                    target_key: second.run.key.clone(),
                    kind: EdgeKind::RelatesTo,
                    rationale: String::new(),
                },
            )
            .unwrap();
        assert_eq!(linked.edge.kind, EdgeKind::RelatesTo);
        assert!(linked.write_receipt.durable);
        assert_eq!(linked.write_receipt.written_by, "chatgpt-research");

        let foreign = store.link_owned_research_records(
            PrincipalRole::Worker,
            "other-agent",
            ResearchLinkInput {
                source_key: first.run.key.clone(),
                target_key: second.run.key.clone(),
                kind: EdgeKind::PartOf,
                rationale: String::new(),
            },
        );
        assert!(matches!(foreign, Err(ref error) if error.is_access_denied()));
        let promotion_edge = store.link_owned_research_records(
            PrincipalRole::Worker,
            "chatgpt-research",
            ResearchLinkInput {
                source_key: first.run.key,
                target_key: second.run.key,
                kind: EdgeKind::Supersedes,
                rationale: String::new(),
            },
        );
        assert!(matches!(promotion_edge, Err(ref error) if error.is_access_denied()));
    }

    #[test]
    fn exclusions_block_credentials_sealed_and_custody_paths() {
        let deny = |p: &str| artifact_path_denied(Path::new(p), &[]);
        assert!(deny("x/receipts/run.json").is_none());
        assert!(deny("lane/forge-core/receipts/fic01.json").is_none());
        assert!(deny("bank/sealed/panel.jsonl").is_some());
        assert!(deny("fas/seals/manifest.json").is_some());
        assert!(deny("q07/holdout-states/a.npy").is_some());
        assert!(deny("lane/custody/grant.json").is_some());
        assert!(deny("lane/secrets/x.json").is_some());
        assert!(deny("lane/worker.token").is_some());
        assert!(deny("lane/.env.local").is_some());
        assert!(deny("lane/tokens.json").is_some());
        assert!(deny("lane/.git/config").is_some());
        assert!(deny("lane/key.pem").is_some());
        assert!(
            artifact_path_denied(Path::new("lane/enoch-raw/x.json"), &["enoch-raw".into()])
                .is_some()
        );
        // Tokenizer directories are not credential material.
        assert!(deny("fas/s01-2a-tokenizer-alignment-v01/receipt.json").is_none());

        let dir = TempDir::new().unwrap();
        let allow = TempDir::new().unwrap();
        let store = KammiGraphStore::open(dir.path()).unwrap();
        store.set_artifact_allowlist_roots(vec![allow.path().to_path_buf()]);
        let sealed = allow.path().join("sealed");
        std::fs::create_dir_all(&sealed).unwrap();
        let f = sealed.join("panel.json");
        std::fs::write(&f, b"{}").unwrap();
        let denied = store.hash_allowlisted_artifact(&f.display().to_string());
        assert!(matches!(
            denied,
            Err(GraphStoreError::ArtifactAllowlistDenied(_))
        ));
    }
}
