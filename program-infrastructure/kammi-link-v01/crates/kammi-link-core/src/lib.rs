//! Shared domain types, MCP protocol definitions, and OAuth 2.1 PKCE helpers for `kammi-link-v01`.

use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;
use url::Url;

pub const SERVER_NAME: &str = "kammi-link-l0";
pub const SERVER_VERSION: &str = env!("CARGO_PKG_VERSION");
pub const DEFAULT_PROTOCOL_VERSION: &str = "2025-11-25";
pub const SUPPORTED_PROTOCOL_VERSIONS: &[&str] = &["2025-11-25", "2025-03-26", "2024-11-05"];

pub const SCOPE_BOARD_READ: &str = "board:read";
pub const SCOPE_BOARD_WRITE: &str = "board:write";
pub const SCOPE_BOARD_ADMIN: &str = "board:admin";
pub const SCOPE_NOTEBOOK_READ: &str = "notebook:read";
pub const SCOPE_NOTEBOOK_WRITE: &str = "notebook:write";
pub const SCOPE_NOTEBOOK_ADMIN: &str = "notebook:admin";
pub const SCOPE_FOXGLOVE_READ: &str = "foxglove:read";
pub const SCOPE_FOXGLOVE_WRITE: &str = "foxglove:write";
pub const SCOPE_FOXGLOVE_SEALED: &str = "foxglove:sealed";
pub const SCOPE_PAGER_REQUEST: &str = "pager:request";
pub const SCOPE_PAGER_READ: &str = "pager:read";
pub const SCOPE_PAGER_CANCEL: &str = "pager:cancel";
pub const SCOPE_PAGER_WORKER: &str = "pager:worker";

/// Coarse organizational role assigned exclusively by server-side credentials.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AgentRole {
    Scientist,
    Engineer,
    Coordinator,
    Owner,
    ReaderProbe,
}

impl AgentRole {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Scientist => "scientist",
            Self::Engineer => "engineer",
            Self::Coordinator => "coordinator",
            Self::Owner => "owner",
            Self::ReaderProbe => "reader_probe",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, String> {
        match raw.trim() {
            "scientist" => Ok(Self::Scientist),
            "engineer" => Ok(Self::Engineer),
            "coordinator" => Ok(Self::Coordinator),
            "owner" => Ok(Self::Owner),
            "reader_probe" => Ok(Self::ReaderProbe),
            other => Err(format!("unknown agent role '{other}'")),
        }
    }
}

/// Client surface / platform family authenticated at the connector gateway.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ProviderSurface {
    ChatGpt,
    GeminiApp,
    Codex,
    Antigravity,
    KammiCoordinator,
    OwnerControl,
    LoopbackTest,
}

impl ProviderSurface {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ChatGpt => "chatgpt",
            Self::GeminiApp => "gemini_app",
            Self::Codex => "codex",
            Self::Antigravity => "antigravity",
            Self::KammiCoordinator => "kammi_coordinator",
            Self::OwnerControl => "owner_control",
            Self::LoopbackTest => "loopback_test",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, String> {
        match raw.trim() {
            "chatgpt" => Ok(Self::ChatGpt),
            "gemini_app" => Ok(Self::GeminiApp),
            "codex" => Ok(Self::Codex),
            "antigravity" => Ok(Self::Antigravity),
            "kammi_coordinator" => Ok(Self::KammiCoordinator),
            "owner_control" => Ok(Self::OwnerControl),
            "loopback_test" => Ok(Self::LoopbackTest),
            other => Err(format!("unknown provider surface '{other}'")),
        }
    }
}

/// Registered agent identity derived on the server from OAuth or scoped local credential.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct AgentProfile {
    pub agent_id: String,
    pub display_name: String,
    pub role: AgentRole,
    pub provider: ProviderSurface,
    pub allowed_scopes: Vec<String>,
    pub model_identity: String,
    pub disabled: bool,
}

/// Resolved request identity attached to every authenticated MCP or REST call.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct AuthenticatedCaller {
    pub connection_id: String,
    pub agent_id: String,
    pub display_name: String,
    pub role: AgentRole,
    pub provider: ProviderSurface,
    pub scopes: Vec<String>,
    pub model_identity: String,
    pub transport: String,
}

impl AuthenticatedCaller {
    pub fn has_scope(&self, scope: &str) -> bool {
        self.scopes.iter().any(|s| s == scope)
    }

    pub fn with_transport(mut self, transport: impl Into<String>) -> Self {
        self.transport = transport.into();
        self
    }
}

/// Canonical synthetic test message persisted during Milestone L0.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct TestMessageRecord {
    pub message_id: String,
    pub sequence: i64,
    pub sender_connection_id: String,
    pub sender_agent_id: String,
    pub sender_role: AgentRole,
    pub sender_provider: ProviderSurface,
    pub recipient_agent_id: Option<String>,
    pub channel: String,
    pub body: String,
    pub idempotency_key: Option<String>,
    pub content_sha256: String,
    pub receipt_sha256: String,
    pub created_at_utc: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PostTestMessageInput {
    pub body: String,
    #[serde(default)]
    pub recipient_agent_id: Option<String>,
    #[serde(default)]
    pub channel: Option<String>,
    #[serde(default)]
    pub idempotency_key: Option<String>,
    /// Explicitly ignored/rejected for authority; server rejects spoofing attempts if provided.
    #[serde(default)]
    pub sender_agent_id: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PostTestMessageResult {
    pub message: TestMessageRecord,
    pub idempotent_replay: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AuditReceiptRecord {
    pub receipt_id: String,
    pub event_kind: String,
    pub connection_id: String,
    pub agent_id: String,
    pub provider: ProviderSurface,
    pub allowed: bool,
    pub detail: String,
    pub receipt_sha256: String,
    pub created_at_utc: String,
}

#[derive(Clone, Debug, Deserialize)]
pub struct JsonRpcRequest {
    pub jsonrpc: String,
    #[serde(default)]
    pub id: Option<Value>,
    pub method: String,
    #[serde(default)]
    pub params: Value,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct JsonRpcResponse {
    pub jsonrpc: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub id: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub result: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<JsonRpcError>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct JsonRpcError {
    pub code: i64,
    pub message: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub data: Option<Value>,
}

impl JsonRpcResponse {
    pub fn ok(id: Option<Value>, result: Value) -> Self {
        Self {
            jsonrpc: "2.0".into(),
            id,
            result: Some(result),
            error: None,
        }
    }

    pub fn err(id: Option<Value>, code: i64, message: impl Into<String>) -> Self {
        Self {
            jsonrpc: "2.0".into(),
            id,
            result: None,
            error: Some(JsonRpcError {
                code,
                message: message.into(),
                data: None,
            }),
        }
    }
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    let digest = h.finalize();
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

pub fn constant_time_eq(a: &str, b: &str) -> bool {
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    ab.len() == bb.len() && bool::from(ab.ct_eq(bb))
}

/// Validates RFC 7636 PKCE S256: `BASE64URL-ENCODE(SHA256(ASCII(code_verifier))) == code_challenge`.
pub fn verify_pkce_s256(code_verifier: &str, expected_challenge: &str) -> Result<(), String> {
    if !(43..=128).contains(&code_verifier.len()) {
        return Err("code_verifier length must be between 43 and 128 characters".into());
    }
    let valid_chars = code_verifier
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~'));
    if !valid_chars {
        return Err("code_verifier contains invalid RFC 7636 characters".into());
    }
    let digest = Sha256::digest(code_verifier.as_bytes());
    let computed = URL_SAFE_NO_PAD.encode(digest);
    if !constant_time_eq(&computed, expected_challenge.trim()) {
        return Err("PKCE S256 code_verifier mismatch".into());
    }
    Ok(())
}

/// Validates that an OAuth redirect URI is HTTPS or loopback HTTP without fragments.
pub fn validate_redirect_uri(raw: &str) -> Result<String, String> {
    let parsed =
        Url::parse(raw.trim()).map_err(|e| format!("invalid redirect_uri '{raw}': {e}"))?;
    if parsed.fragment().is_some() {
        return Err("redirect_uri cannot contain a URL fragment".into());
    }
    match parsed.scheme() {
        "https" => Ok(parsed.to_string()),
        "http" => {
            let Some(host) = parsed.host_str() else {
                return Err("redirect_uri missing host".into());
            };
            if host.eq_ignore_ascii_case("localhost") || host == "127.0.0.1" || host == "[::1]" {
                Ok(parsed.to_string())
            } else {
                Err("plain http redirect_uri is only permitted for loopback hosts".into())
            }
        }
        other => Err(format!("unsupported redirect_uri scheme '{other}'")),
    }
}

/// Live Library administration. Local-only: never issued through OAuth.
pub const SCOPE_LIBRARY_ADMIN: &str = "library:admin";

/// Scopes that exist only on gateway-bootstrapped loopback credentials and must never be
/// granted by the OAuth authorization flow.
pub fn is_local_only_scope(scope: &str) -> bool {
    scope.starts_with("library:")
}

pub fn parse_scopes(raw: &str) -> Vec<String> {
    let mut scopes = Vec::new();
    for part in raw.split_whitespace() {
        let s = part.trim();
        if !s.is_empty() && !scopes.iter().any(|existing| existing == s) {
            scopes.push(s.to_string());
        }
    }
    scopes
}

/// Flat, static L0 MCP tool definitions compliant with Gemini Connected Apps & ChatGPT MCP schemas.
pub fn l0_tool_definitions() -> Vec<Value> {
    vec![
        json!({
            "name": "connector_whoami",
            "description": "Return the server-authenticated connector identity, role, provider surface, and permitted scopes for Milestone L0.",
            "inputSchema": {
                "type": "object",
                "properties": {},
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "board_ping",
            "description": "Verify MCP connectivity, protocol negotiation, and board watermark without mutating state.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "note": {
                        "type": "string",
                        "description": "Optional short diagnostic note echoed in the ping response."
                    }
                },
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "board_post_test_message",
            "description": "Post a synthetic Milestone L0 test message to the durable connector message board (requires board:write scope).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "body": {
                        "type": "string",
                        "description": "Synthetic test message text (1 to 4000 chars). Do not place production secrets or sealed data here."
                    },
                    "recipient_agent_id": {
                        "type": "string",
                        "description": "Optional intended recipient agent_id (e.g. scientist_1_chatgpt, scientist_2_gemini, codex, antigravity)."
                    },
                    "channel": {
                        "type": "string",
                        "description": "Optional synthetic test channel (defaults to 'l0-smoke')."
                    },
                    "idempotency_key": {
                        "type": "string",
                        "description": "Optional retry deduplication key for safe retries."
                    }
                },
                "required": ["body"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": false, "destructiveHint": false, "openWorldHint": false }
        }),
        json!({
            "name": "board_read_test_messages",
            "description": "Read synthetic Milestone L0 test messages from the durable connector message board (requires board:read scope).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "channel": {
                        "type": "string",
                        "description": "Optional channel filter (for example 'l0-smoke')."
                    },
                    "after_sequence": {
                        "type": "integer",
                        "description": "Only return messages strictly after this sequence number."
                    },
                    "limit": {
                        "type": "integer",
                        "description": "Maximum number of messages to return (1 to 100, default 25)."
                    }
                },
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
    ]
}

/// Read-only Kinetic Kammi Lab Library MCP tool schemas (flat JSON Schema for ChatGPT, Gemini, Codex, Antigravity).
pub fn library_tool_definitions() -> Vec<Value> {
    vec![
        json!({
            "name": "library_search",
            "description": "Search across the Kinetic Kammi lab library: both registered Kammi V3 research records and full-text experiment artifacts/results (credentials and sealed holdouts excluded).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "query": {
                        "type": "string",
                        "description": "Search terms (e.g. 'bank-07-p0', 'Gate C', 'FAS-S13', 'blackbox theory', 'QPS')."
                    },
                    "source": {
                        "type": "string",
                        "enum": ["all", "v3", "artifacts", "phoenix"],
                        "description": "Which source to search: 'all' (default), 'v3' (registered Kammi V3 research nodes), 'artifacts' (full-text lab & opted-in files), or 'phoenix' (opted-in Phoenix Research folders only)."
                    },
                    "campaign": {
                        "type": "string",
                        "description": "Optional campaign substring filter for artifact hits (e.g. 'bank-07-p0', 's15-frizz', 'phoenix-qps')."
                    },
                    "kind": {
                        "type": "string",
                        "description": "Optional Kammi V3 node kind filter (experiment, receipt, artifact, note, fact, hypothesis)."
                    },
                    "limit": {
                        "type": "integer",
                        "description": "Maximum hits per source (1 to 50, default 10)."
                    }
                },
                "required": ["query"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "library_get_record",
            "description": "Fetch a registered Kammi V3 research-namespace record (experiment, receipt, note, artifact, fact, or hypothesis) with its authority status, evidence SHA-256, and linked artifact_id. Custody records are excluded.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "key": {
                        "type": "string",
                        "description": "Exact Kammi V3 research key starting with 'research:' (e.g. 'research:phoenix-qps-revc-owner-closeout')."
                    }
                },
                "required": ["key"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "library_read_artifact",
            "description": "Read a bounded UTF-8 slice (up to 32 KiB) of a secret-screened lab experiment artifact or report by opaque artifact_id returned from library_search or library_get_record.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "artifact_id": {
                        "type": "string",
                        "description": "Opaque artifact identifier starting with 'art_'."
                    },
                    "offset": {
                        "type": "integer",
                        "description": "Byte offset to start reading from (default 0)."
                    },
                    "length": {
                        "type": "integer",
                        "description": "Maximum bytes to return (256 to 32768, default 12288)."
                    }
                },
                "required": ["artifact_id"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "library_list_campaigns",
            "description": "List indexed lab experiment campaigns and documentation collections with file counts and sizes.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "filter": {
                        "type": "string",
                        "description": "Optional case-insensitive substring filter on campaign or root name."
                    },
                    "limit": {
                        "type": "integer",
                        "description": "Maximum campaigns to return (1 to 200, default 50)."
                    }
                },
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "library_find_pain_signals",
            "description": "Query registered Kammi V3 scientific and engineering pain signals (known failure modes, proxy divergences, and guardrails).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "query": {
                        "type": "string",
                        "description": "Optional substring filter over pain signals."
                    },
                    "limit": {
                        "type": "integer",
                        "description": "Maximum pain signals to return (1 to 50, default 20)."
                    }
                },
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "library_trace_lineage",
            "description": "Traverse registered Kammi V3 research-namespace lineage around a research record (strictly excluding custody nodes).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "key": {
                        "type": "string",
                        "description": "Starting Kammi V3 research key ('research:...')."
                    },
                    "max_depth": {
                        "type": "integer",
                        "description": "Traversal depth (1 to 3, default 2)."
                    }
                },
                "required": ["key"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "library_search_hybrid_exp",
            "description": "Experimental opt-in 3-way RRF hybrid search (QPS L0 + EmbeddingGemma/TQ4-64 + WILD-02) over authorized Lab Library spans. Returns explicit disabled status (and optional SQLite FTS5 fallback labeled clearly) when --enable-hybrid-runtime-exp is off.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "query": {
                        "type": "string",
                        "description": "Search query text."
                    },
                    "limit": {
                        "type": "integer",
                        "description": "Maximum admitted evidence spans to return (1 to 20, default 10)."
                    },
                    "backend": {
                        "type": "string",
                        "enum": [
                            "hybrid_rrf_3way_tq4_rerank64",
                            "hybrid_rrf_3way_exact",
                            "hybrid_rrf_3way_tq4_rerank64_ordpack",
                            "hybrid_rrf_3way_exact_ordpack"
                        ],
                        "description": "Hybrid dense acquisition & packing variant (default 'hybrid_rrf_3way_tq4_rerank64' using C2 revised packing)."
                    },
                    "packing_mode": {
                        "type": "string",
                        "enum": ["revised", "ordinary"],
                        "description": "Evidence packing variant: 'revised' (default C2_ctrl_r2a_i0_revpack) or 'ordinary' (lightweight C2_r2a_conc_i0)."
                    },
                    "fallback_fts5": {
                        "type": "boolean",
                        "description": "If true (default) and hybrid runtime is disabled or unavailable, execute explicit labeled sqlite_fts5_reference fallback instead of returning empty."
                    }
                },
                "required": ["query"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
    ]
}

/// Consolidated 7-tool MCP schema surface for Kammi Mansion Notebooks (Scientific + Foxglove Wing) & Temporal Observatory.
/// Flat JSON Schemas with bounded responses and explicit server-side domain/authority/custody firewalls.
pub fn notebook_tool_definitions() -> Vec<Value> {
    vec![
        json!({
            "name": "notebook_write",
            "description": "Create, append, revise (CAS expected_revision), change status, archive, stage a canon/research proposal, or checkpoint working state in an authorized notebook domain ('kinetic_kammi' or 'foxglove:<world_id>'). Working notes never auto-promote authority.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "action": {
                        "type": "string",
                        "enum": ["create", "append", "revise", "set_status", "archive", "checkpoint", "propose_canon", "share", "unshare"]
                    },
                    "domain": { "type": "string", "description": "'kinetic_kammi' (default) or 'foxglove:<world_id>'." },
                    "branch_id": { "type": "string", "description": "Branch identifier (default 'main')." },
                    "note_id": { "type": "string", "description": "Required for append/revise/set_status/archive/propose_canon/share/unshare." },
                    "expected_revision": { "type": "integer", "description": "Current head revision for Compare-And-Swap updates." },
                    "idempotency_key": { "type": "string", "description": "Client retry dedup key." },
                    "note_type": { "type": "string", "description": "Scientific: observation, hypothesis, speculation, connection, question, decision, critique, lesson, checkpoint, scratchpad, design_doc, protocol, charter, seam_audit. Foxglove: story_seed, character_concept, worldbuilding_proposal, mythological_connection, scene_fragment, dialogue_fragment, plot_possibility, abandoned_concept, continuity_concern, reader_promise, unresolved_thread, literary_observation, writer_reflection, speculative_lore, world_bible, outline_spec, checkpoint." },
                    "title": { "type": "string" },
                    "body": { "type": "string" },
                    "status": { "type": "string" },
                    "access_tier": { "type": "string", "enum": ["domain_shared", "author_private", "author_sealed"] },
                    "authority": { "type": "string" },
                    "confidence": { "type": "string" },
                    "tags": { "type": "array", "items": { "type": "string" } },
                    "pinned_campaign": { "type": "string" },
                    "edit_reason": { "type": "string" },
                    "observed_at_utc": { "type": "string" },
                    "valid_from_utc": { "type": "string" },
                    "valid_until_utc": { "type": "string" }
                },
                "required": ["action"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": false, "openWorldHint": false }
        }),
        json!({
            "name": "notebook_link",
            "description": "Link ideas/evidence ('link'), annotate peer shared notes without mutating them ('annotate'), record recall quality feedback ('feedback'), revoke a note ('revoke'), or create explicit dual-authorized Connecting Gallery cross-domain links ('connect_gallery'). Custody boundaries are blocked.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "action": {
                        "type": "string",
                        "enum": ["link", "annotate", "feedback", "revoke", "connect_gallery"]
                    },
                    "domain": { "type": "string" },
                    "target_domain": { "type": "string", "description": "For 'connect_gallery': target domain ('foxglove:<world_id>' or 'kinetic_kammi')." },
                    "source_ref": { "type": "string" },
                    "target_ref": { "type": "string" },
                    "target_revision": { "type": "integer" },
                    "relation": { "type": "string", "description": "supports, challenges, inspired_by, extends, depends_on, analogous_to, motivates, resolves, supersedes, tested_by, corroborates, derived_from, specifies, audits, implements." },
                    "body": { "type": "string" },
                    "verdict": { "type": "string", "enum": ["useful", "outdated", "misleading", "redundant", "missing_context", "unexpectedly_valuable"] },
                    "context_query": { "type": "string" }
                },
                "required": ["action"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": false, "openWorldHint": false }
        }),
        json!({
            "name": "notebook_search",
            "description": "Search authorized notes, open obligations/promises, or checkpoints inside a single isolated domain (scientific and foxglove domains never mix).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "domain": { "type": "string" },
                    "branch_id": { "type": "string" },
                    "query": { "type": "string" },
                    "scope_filter": { "type": "string", "enum": ["mine", "shared", "peer_shared", "all_authorized"], "description": "Defaults to 'mine' in 'kinetic_kammi' (strictly caller partition), 'all_authorized' in 'foxglove:*'. Use 'shared' or 'peer_shared' to browse peer findings." },
                    "note_type": { "type": "string" },
                    "status": { "type": "string" },
                    "author_id": { "type": "string" },
                    "tag": { "type": "string" },
                    "open_only": { "type": "boolean" },
                    "include_archived": { "type": "boolean" },
                    "include_sealed": { "type": "boolean" },
                    "limit": { "type": "integer" }
                },
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "notebook_read",
            "description": "Read an exact notebook entry ('entry'), revision log ('history'), typed neighbors ('neighbors'), compact checkpoint resume pack ('resume'), verbatim byte-range manuscript source ('exact_source'), or read-only revision comparison ('compare_revisions').",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "view": {
                        "type": "string",
                        "enum": ["entry", "history", "neighbors", "resume", "exact_source", "compare_revisions"]
                    },
                    "domain": { "type": "string" },
                    "branch_id": { "type": "string" },
                    "note_id": { "type": "string" },
                    "revision": { "type": "integer" },
                    "entry_id": { "type": "integer" },
                    "left_revision": { "type": "integer" },
                    "right_revision": { "type": "integer" },
                    "source_ref": { "type": "string" },
                    "include_sealed": { "type": "boolean" }
                },
                "required": ["view"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "temporal_write",
            "description": "Record or complete timeline milestones, planned horizon obligations, narrative chronicle events, or epistemic assertions (world_truth, holder_knowledge, holder_belief, reader_disclosed) cleanly separating event time, knowledge time, and narrative disclosure.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "action": { "type": "string", "enum": ["upsert_event", "complete_event", "record_epistemic"] },
                    "domain": { "type": "string" },
                    "branch_id": { "type": "string" },
                    "event_id": { "type": "string" },
                    "expected_revision": { "type": "integer" },
                    "lane": { "type": "string" },
                    "title": { "type": "string" },
                    "body": { "type": "string" },
                    "event_kind": { "type": "string" },
                    "event_state": { "type": "string" },
                    "access_tier": { "type": "string", "enum": ["domain_shared", "author_private", "author_sealed"] },
                    "authority": { "type": "string" },
                    "calendar_system": { "type": "string" },
                    "date_precision": { "type": "string" },
                    "date_label": { "type": "string" },
                    "observed_at_utc": { "type": "string" },
                    "valid_from_utc": { "type": "string" },
                    "valid_until_utc": { "type": "string" },
                    "scheduled_at_utc": { "type": "string" },
                    "completed_at_utc": { "type": "string" },
                    "depends_on_event_id": { "type": "string" },
                    "temporal_relation": { "type": "string" },
                    "linked_note_id": { "type": "string" },
                    "chapter_ordinal": { "type": "integer" },
                    "subject_ref": { "type": "string" },
                    "epistemic_layer": { "type": "string", "enum": ["world_truth", "holder_knowledge", "holder_belief", "reader_disclosed", "external_source"] },
                    "knowledge_holder_ref": { "type": "string" },
                    "epistemic_stance": { "type": "string", "enum": ["knows", "believes", "suspects", "measured", "observed", "mistaken", "undisclosed"] },
                    "objectively_true_in_branch": { "type": "boolean" },
                    "disclosed_to_reader_chapter": { "type": "integer" },
                    "provenance_ref": { "type": "string" }
                },
                "required": ["action"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": false, "openWorldHint": false }
        }),
        json!({
            "name": "temporal_query",
            "description": "Query parallel timeline lanes ('timeline'), planned calendar ('calendar'), chronicle ('chronicle'), dependency-readiness horizon ('horizon'), or strict non-leaking bitemporal/chapter/perspective state reconstruction ('state_as_of').",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "view": { "type": "string", "enum": ["timeline", "calendar", "chronicle", "horizon", "state_as_of"] },
                    "domain": { "type": "string" },
                    "branch_id": { "type": "string" },
                    "lane": { "type": "string" },
                    "knowledge_at_utc": { "type": "string" },
                    "event_at_utc": { "type": "string" },
                    "as_of_chapter": { "type": "integer" },
                    "perspective": { "type": "string", "description": "'author', 'reader', or 'holder:<entity_id>'." },
                    "subject_ref": { "type": "string" },
                    "include_sealed": { "type": "boolean" },
                    "limit": { "type": "integer" }
                },
                "required": ["view"],
                "additionalProperties": false
            },
            "annotations": { "readOnlyHint": true, "openWorldHint": false }
        }),
        json!({
            "name": "domain_project",
            "description": "Foxglove Wing specialized rooms over shared storage: Portrait Gallery ('entity_profile', 'entity_upsert', 'asset_register', 'asset_approve'), Cartographer's Room ('spatial_upsert', 'spatial_query'), and Mythographer's Library ('mythography_add', 'mythography_search').",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "action": {
                        "type": "string",
                        "enum": ["entity_profile", "entity_upsert", "asset_register", "asset_approve", "spatial_query", "spatial_upsert", "mythography_add", "mythography_search"]
                    },
                    "domain": { "type": "string" },
                    "branch_id": { "type": "string" },
                    "entity_id": { "type": "string" },
                    "query": { "type": "string" },
                    "as_of_chapter": { "type": "integer" },
                    "perspective": { "type": "string" },
                    "include_sealed": { "type": "boolean" },
                    "payload": { "type": "object" }
                },
                "required": ["action"],
                "additionalProperties": false
            },
            "annotations": { "openWorldHint": false }
        }),
        json!({
            "name": "lab_board",
            "description": "Integrated threaded lab messageboard & peer-review channel inside Kammi Scientist Notebook (post messages or peer-review requests with attached notebook/library refs, read inbox/threads, search history, and ack read cursors).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "action": {
                        "type": "string",
                        "enum": ["post", "inbox", "thread", "ack", "search"]
                    },
                    "channel": { "type": "string", "description": "Channel such as 'general', 'peer-review', 'design-review', 'handoff', or campaign id." },
                    "thread_id": { "type": "string" },
                    "parent_message_id": { "type": "string" },
                    "recipient_agent_id": { "type": "string", "description": "Optional target peer ('scientist_1_chatgpt', 'scientist_2_gemini', 'owner') or omitted for channel broadcast." },
                    "message_kind": { "type": "string", "enum": ["discussion", "review_request", "review_response", "finding_share", "handoff", "question"] },
                    "review_verdict": { "type": "string", "enum": ["concur", "challenge", "needs_evidence", "defer_to_owner"] },
                    "subject": { "type": "string" },
                    "body": { "type": "string" },
                    "attached_refs": { "type": "array", "items": { "type": "string" }, "description": "Optional attached note_*[@rev], research:*, or art_* references." },
                    "share_attached_notes": { "type": "boolean", "description": "If true, atomically promotes your attached author_private note_* entries to domain_shared so peers can read them." },
                    "idempotency_key": { "type": "string" },
                    "after_sequence": { "type": "integer" },
                    "up_to_sequence": { "type": "integer" },
                    "unread_only": { "type": "boolean" },
                    "query": { "type": "string" },
                    "sender_agent_id": { "type": "string", "description": "Optional sender filter for search. Posts always use the authenticated caller as sender; a different supplied sender is rejected." },
                    "limit": { "type": "integer" }
                },
                "required": ["action"],
                "additionalProperties": false
            },
            "annotations": { "openWorldHint": false }
        }),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pkce_s256_accepts_exact_and_rejects_mismatch() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk";
        let digest = Sha256::digest(verifier.as_bytes());
        let challenge = URL_SAFE_NO_PAD.encode(digest);
        assert!(verify_pkce_s256(verifier, &challenge).is_ok());
        assert!(verify_pkce_s256(
            "wrong-verifier-with-sufficient-length-0123456789",
            &challenge
        )
        .is_err());
        assert!(verify_pkce_s256("too-short", &challenge).is_err());
    }

    #[test]
    fn redirect_uri_enforces_https_or_loopback() {
        assert!(validate_redirect_uri("https://gemini.google.com/callback").is_ok());
        assert!(validate_redirect_uri("http://127.0.0.1:41999/cb").is_ok());
        assert!(validate_redirect_uri("http://localhost:8080/cb").is_ok());
        assert!(validate_redirect_uri("http://evil.example.com/cb").is_err());
        assert!(validate_redirect_uri("https://chatgpt.com/cb#frag").is_err());
    }
}
