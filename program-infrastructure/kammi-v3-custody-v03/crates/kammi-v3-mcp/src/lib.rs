//! Kammi V3 MCP Server (JSON-RPC 2.0 / MCP 2025-03-26) over Streamable HTTP.
//!
//! Enforces loopback-only binding, `Host`/`Origin` DNS-rebinding & cross-origin protection,
//! per-client capability roles (`reader`, `worker`, `reviewer`, `custody`), strict JSON-RPC 2.0
//! framing (`-32700`, `-32600`, `-32601`, `-32602`, `-32001`, `-32003`, `-32004`), and dispatches
//! to the single-owner `KammiGraphStore` and optional read-only `PhoenixBridgeClient`.

use axum::body::Bytes;
use axum::extract::State;
use axum::http::{header, HeaderMap, HeaderValue, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use kammi_v3_core::grants::{OwnerVerifyingKey, SignedOwnerGrant};
use kammi_v3_core::{
    AuthorityStatus, EdgeKind, Namespace, NodeKind, PrincipalRole, ACCESS_DENIED, KAMMI_V3_SCHEMA,
    SERVER_STAMPED_METADATA_FIELDS,
};
use kammi_v3_graph::{
    GraphStoreError, KammiGraphStore, LinkInput, RecordPainInput, RegisterArtifactInput,
    RegisterExternalArtifactInput, RegisterRunInput, ResearchLinkInput, ScorerReceiptInput,
    SetRunStatusInput, UpsertNodeInput,
};
use kammi_v3_phoenix_bridge::PhoenixBridgeClient;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::ops::Deref;
use std::sync::Arc;
use zeroize::Zeroize;

pub const MCP_PROTOCOL_VERSION: &str = "2025-03-26";
pub const SUPPORTED_MCP_VERSIONS: &[&str] = &["2025-03-26", "2024-11-05"];
pub const SERVER_NAME: &str = "kammi-v3";
pub const SERVER_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Validates that a bind address resolves exclusively to a loopback interface (`127.0.0.0/8` or `::1`).
/// Rejects `0.0.0.0`, `[::]`, LAN IPs, and external interfaces.
pub fn validate_loopback_bind(bind_raw: &str) -> Result<SocketAddr, String> {
    let trimmed = bind_raw.trim();
    if let Some(port_str) = trimmed.strip_prefix("localhost:") {
        let port: u16 = port_str
            .parse()
            .map_err(|_| format!("invalid port in bind address '{trimmed}'"))?;
        return Ok(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port));
    }
    let addr: SocketAddr = trimmed
        .parse()
        .map_err(|e| format!("invalid socket bind address '{trimmed}': {e}"))?;
    if !addr.ip().is_loopback() {
        return Err(format!(
            "non-loopback bind address '{}' is forbidden; kammid must bind to 127.0.0.1 or [::1]",
            addr
        ));
    }
    Ok(addr)
}

fn is_loopback_host_authority(authority: &str) -> bool {
    let trimmed = authority.trim();
    if trimmed.is_empty() {
        return false;
    }
    let host_part = if let Some(rest) = trimmed.strip_prefix('[') {
        let Some((ipv6, after)) = rest.split_once(']') else {
            return false;
        };
        if !after.is_empty() && !after.starts_with(':') {
            return false;
        }
        ipv6
    } else if let Some((h, port)) = trimmed.rsplit_once(':') {
        if port.bytes().all(|b| b.is_ascii_digit()) {
            h
        } else {
            trimmed
        }
    } else {
        trimmed
    };
    host_part.eq_ignore_ascii_case("localhost") || host_part == "127.0.0.1" || host_part == "::1"
}

/// Validates `Host` and optional `Origin` headers to block DNS rebinding and cross-origin browser requests.
pub fn validate_loopback_headers(headers: &HeaderMap) -> Result<(), String> {
    let Some(host_val) = headers.get(header::HOST).and_then(|v| v.to_str().ok()) else {
        return Err("missing required HTTP Host header".into());
    };
    if !is_loopback_host_authority(host_val) {
        return Err(format!(
            "forbidden Host header '{host_val}': only loopback (127.0.0.1, localhost, [::1]) is permitted"
        ));
    }

    if let Some(origin_raw) = headers.get(header::ORIGIN) {
        let Ok(origin_str) = origin_raw.to_str() else {
            return Err("malformed HTTP Origin header".into());
        };
        let trimmed = origin_str.trim();
        let after_scheme = trimmed
            .strip_prefix("http://")
            .or_else(|| trimmed.strip_prefix("https://"))
            .ok_or_else(|| format!("forbidden Origin header '{trimmed}'"))?;
        let authority = after_scheme.split('/').next().unwrap_or("");
        if !is_loopback_host_authority(authority) {
            return Err(format!(
                "forbidden cross-origin header '{trimmed}': only loopback origins are permitted"
            ));
        }
    }
    Ok(())
}

/// Authenticated caller: capability role plus the attributable writer identity.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Principal {
    pub role: PrincipalRole,
    pub actor_id: String,
    /// Set only by the Windows named-pipe admission path; never accepted from client JSON/HTTP.
    pub local_pipe: bool,
}

impl Principal {
    /// Actor used when a token has no explicit actor binding (single shared role token).
    pub fn role_default(role: PrincipalRole) -> Self {
        let r = serde_json::to_value(role)
            .ok()
            .and_then(|v| v.as_str().map(str::to_string))
            .unwrap_or_else(|| "unknown".into());
        Self {
            role,
            actor_id: format!("{r}-default"),
            local_pipe: false,
        }
    }
}

#[derive(Clone)]
pub struct AuthConfig {
    /// Optional Bearer token -> role map. When non-empty (or when `require_auth` is true),
    /// unauthenticated requests are rejected with `401 Unauthorized`.
    pub tokens: HashMap<String, PrincipalRole>,
    /// Optional Bearer token -> actor id binding (per-writer attribution). Tokens without an
    /// entry resolve to `<role>-default`.
    pub actors: HashMap<String, String>,
    pub default_role: PrincipalRole,
    pub require_auth: bool,
}

impl Default for AuthConfig {
    fn default() -> Self {
        Self {
            tokens: HashMap::new(),
            actors: HashMap::new(),
            default_role: PrincipalRole::Worker,
            require_auth: false,
        }
    }
}

impl AuthConfig {
    pub fn resolve_principal(&self, headers: &HeaderMap) -> Result<Principal, String> {
        if self.tokens.is_empty() && !self.require_auth {
            return Ok(Principal::role_default(self.default_role));
        }
        let token = Self::bearer(headers)?;
        let role = self
            .tokens
            .get(token)
            .copied()
            .ok_or_else(|| "invalid bearer token".to_string())?;
        Ok(match self.actors.get(token) {
            Some(actor) => Principal {
                role,
                actor_id: actor.clone(),
                local_pipe: false,
            },
            None => Principal::role_default(role),
        })
    }

    fn bearer(headers: &HeaderMap) -> Result<&str, String> {
        let Some(auth) = headers
            .get(header::AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
        else {
            return Err("missing Authorization: Bearer <token> header".into());
        };
        let Some(token) = auth.strip_prefix("Bearer ").map(str::trim) else {
            return Err("Authorization header must use Bearer scheme".into());
        };
        if token.is_empty() {
            return Err("empty bearer token".into());
        }
        Ok(token)
    }

    pub fn resolve_role(&self, headers: &HeaderMap) -> Result<PrincipalRole, String> {
        if self.tokens.is_empty() && !self.require_auth {
            return Ok(self.default_role);
        }
        let Some(auth) = headers
            .get(header::AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
        else {
            return Err("missing Authorization: Bearer <token> header".into());
        };
        let Some(token) = auth.strip_prefix("Bearer ").map(str::trim) else {
            return Err("Authorization header must use Bearer scheme".into());
        };
        if token.is_empty() {
            return Err("empty bearer token".into());
        }
        self.tokens
            .get(token)
            .copied()
            .ok_or_else(|| "invalid bearer token".into())
    }
}

#[derive(Clone)]
pub struct AppState {
    pub graph: Arc<KammiGraphStore>,
    pub phoenix: Arc<PhoenixBridgeClient>,
    pub auth: Arc<AuthConfig>,
    pub owner_verifying_key: Option<OwnerVerifyingKey>,
    pub grant_max_ttl_ms: u64,
    pub allow_test_signer: bool,
}

#[derive(Debug, Clone, Deserialize)]
pub struct JsonRpcRequest {
    pub jsonrpc: String,
    #[serde(default)]
    pub id: Option<Value>,
    pub method: String,
    #[serde(default)]
    pub params: Value,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct JsonRpcResponse {
    pub jsonrpc: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub id: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub result: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<JsonRpcError>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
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

pub fn build_router(state: AppState) -> Router {
    Router::new()
        .route("/health", get(health_handler))
        .route(
            "/mcp",
            post(mcp_http_post_handler).get(mcp_http_get_handler),
        )
        .with_state(state)
}

async fn health_handler(
    State(state): State<AppState>,
    headers: HeaderMap,
) -> (StatusCode, Json<Value>) {
    if let Err(msg) = validate_loopback_headers(&headers) {
        return (
            StatusCode::FORBIDDEN,
            Json(json!({ "status": "forbidden", "error": msg })),
        );
    }
    let stats = state.graph.stats();
    let phx = state.phoenix.status().await;
    (
        StatusCode::OK,
        Json(json!({
            "schema": KAMMI_V3_SCHEMA,
            "server": SERVER_NAME,
            "version": SERVER_VERSION,
            "protocol_version": MCP_PROTOCOL_VERSION,
            "supported_protocol_versions": SUPPORTED_MCP_VERSIONS,
            "status": "ok",
            "graph": stats,
            "phoenix_bridge": {
                "configured": phx.configured,
                "online": phx.online,
                "read_only_mode": phx.read_only_mode
            }
        })),
    )
}

async fn mcp_http_get_handler(State(state): State<AppState>, headers: HeaderMap) -> Response {
    if let Err(msg) = validate_loopback_headers(&headers) {
        return (
            StatusCode::FORBIDDEN,
            Json(JsonRpcResponse::err(Some(Value::Null), -32004, msg)),
        )
            .into_response();
    }
    if let Err(msg) = state.auth.resolve_role(&headers) {
        return (
            StatusCode::UNAUTHORIZED,
            Json(JsonRpcResponse::err(Some(Value::Null), -32001, msg)),
        )
            .into_response();
    }
    let mut resp = (
        StatusCode::METHOD_NOT_ALLOWED,
        Json(JsonRpcResponse::err(
            Some(Value::Null),
            -32600,
            "GET /mcp server-pushed SSE stream is not enabled; send JSON-RPC 2.0 requests via POST /mcp",
        )),
    )
        .into_response();
    resp.headers_mut()
        .insert(header::ALLOW, HeaderValue::from_static("POST"));
    resp
}

type RpcParseErr = Box<(StatusCode, JsonRpcResponse)>;

struct SensitiveRequestBody(Bytes);

impl Deref for SensitiveRequestBody {
    type Target = [u8];

    fn deref(&self) -> &Self::Target {
        &self.0
    }
}

impl Drop for SensitiveRequestBody {
    fn drop(&mut self) {
        let bytes = std::mem::take(&mut self.0);
        if let Ok(mut unique) = bytes.try_into_mut() {
            unique.as_mut().zeroize();
        }
    }
}

fn bad_rpc_request(id: Option<Value>, code: i64, message: impl Into<String>) -> RpcParseErr {
    Box::new((
        StatusCode::BAD_REQUEST,
        JsonRpcResponse::err(id, code, message),
    ))
}

fn parse_raw_jsonrpc_request(bytes: &[u8]) -> Result<(JsonRpcRequest, bool), RpcParseErr> {
    let raw_val: Value = serde_json::from_slice(bytes)
        .map_err(|e| bad_rpc_request(Some(Value::Null), -32700, format!("Parse error: {e}")))?;

    let Some(obj) = raw_val.as_object() else {
        return Err(bad_rpc_request(
            Some(Value::Null),
            -32600,
            "Invalid Request: JSON-RPC payload must be an object",
        ));
    };

    let has_id_field = obj.contains_key("id");
    let id_val = obj.get("id").cloned();
    if let Some(ref id) = id_val {
        if !(id.is_string() || id.is_number() || id.is_null()) {
            return Err(bad_rpc_request(
                Some(Value::Null),
                -32600,
                "Invalid Request: 'id' must be a string, number, or null",
            ));
        }
    }

    let err_id = id_val.clone().or(Some(Value::Null));

    match obj.get("jsonrpc").and_then(Value::as_str) {
        Some("2.0") => {}
        _ => {
            return Err(bad_rpc_request(
                err_id,
                -32600,
                "Invalid Request: 'jsonrpc' must be '2.0'",
            ));
        }
    }

    let Some(method) = obj.get("method").and_then(Value::as_str) else {
        return Err(bad_rpc_request(
            err_id,
            -32600,
            "Invalid Request: missing or non-string 'method'",
        ));
    };
    if method.trim().is_empty() {
        return Err(bad_rpc_request(
            err_id,
            -32600,
            "Invalid Request: 'method' cannot be empty",
        ));
    }

    let params = obj.get("params").cloned().unwrap_or(Value::Null);
    if !params.is_null() && !params.is_object() && !params.is_array() {
        return Err(bad_rpc_request(
            err_id,
            -32600,
            "Invalid Request: 'params' must be an object or array if present",
        ));
    }

    let is_notification = !has_id_field;
    Ok((
        JsonRpcRequest {
            jsonrpc: "2.0".into(),
            id: id_val,
            method: method.to_string(),
            params,
        },
        is_notification,
    ))
}

async fn mcp_http_post_handler(
    State(state): State<AppState>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let body = SensitiveRequestBody(body);
    if let Err(msg) = validate_loopback_headers(&headers) {
        return (
            StatusCode::FORBIDDEN,
            Json(JsonRpcResponse::err(Some(Value::Null), -32004, msg)),
        )
            .into_response();
    }

    let principal = match state.auth.resolve_principal(&headers) {
        Ok(p) => p,
        Err(msg) => {
            let req_id = serde_json::from_slice::<Value>(&body)
                .ok()
                .and_then(|v| v.get("id").cloned())
                .or(Some(Value::Null));
            return (
                StatusCode::UNAUTHORIZED,
                Json(JsonRpcResponse::err(req_id, -32001, msg)),
            )
                .into_response();
        }
    };

    let (req, is_notification) = match parse_raw_jsonrpc_request(&body) {
        Ok(pair) => pair,
        Err(boxed) => {
            let (status, rpc_err) = *boxed;
            return (status, Json(rpc_err)).into_response();
        }
    };

    let resp = dispatch_rpc_as(&state, &principal, req).await;
    if is_notification {
        return StatusCode::ACCEPTED.into_response();
    }
    (StatusCode::OK, Json(resp)).into_response()
}

/// Dispatch as a role with its default (unbound) actor identity.
pub async fn dispatch_rpc(
    state: &AppState,
    role: PrincipalRole,
    req: JsonRpcRequest,
) -> JsonRpcResponse {
    dispatch_rpc_as(state, &Principal::role_default(role), req).await
}

pub async fn dispatch_rpc_as(
    state: &AppState,
    principal: &Principal,
    req: JsonRpcRequest,
) -> JsonRpcResponse {
    if principal.actor_id == "local-owner" && !principal.local_pipe {
        return access_denied(
            req.id,
            "local_principal",
            "local-owner identity is available only through named-pipe admission",
        );
    }
    if req.jsonrpc != "2.0" {
        return JsonRpcResponse::err(
            req.id.or(Some(Value::Null)),
            -32600,
            "Invalid Request: jsonrpc must be '2.0'",
        );
    }
    if req.method.trim().is_empty() {
        return JsonRpcResponse::err(
            req.id.or(Some(Value::Null)),
            -32600,
            "Invalid Request: method cannot be empty",
        );
    }

    match req.method.as_str() {
        "initialize" => handle_initialize(principal, req.id, &req.params),
        "notifications/initialized" | "notifications/cancelled" | "ping" => {
            JsonRpcResponse::ok(req.id, json!({}))
        }
        "tools/list" => {
            let tools: Vec<Value> = all_tool_definitions()
                .into_iter()
                .filter(|t| {
                    t.get("name")
                        .and_then(Value::as_str)
                        .is_some_and(|name| principal_can_invoke_tool(principal, name))
                })
                .collect();
            JsonRpcResponse::ok(req.id, json!({ "tools": tools }))
        }
        "tools/call" => handle_tool_call(state, principal, req.id, req.params).await,
        "resources/list" => JsonRpcResponse::ok(
            req.id,
            json!({
                "resources": [
                    {
                        "uri": "kammi://graph/stats",
                        "name": "Kammi V3 Graph Stats",
                        "mimeType": "application/json",
                        "description": "Live node, pain-signal, contradiction, supersession, revision, and identity_sha256 metrics from mentedb."
                    },
                    {
                        "uri": "kammi://graph/phoenix-snapshot",
                        "name": "Phoenix Native WGPU Graph Snapshot",
                        "mimeType": "application/json",
                        "description": "GraphSnapshot JSON projection ready for Phoenix Native's graph-render-wgpu."
                    },
                    {
                        "uri": "kammi://phoenix/status",
                        "name": "Phoenix Native Read-Only Bridge Status",
                        "mimeType": "application/json",
                        "description": "Live status of the optional Phoenix Native named-pipe bridge."
                    }
                ]
            }),
        ),
        "resources/read" => handle_resource_read(state, req.id, req.params).await,
        other => JsonRpcResponse::err(req.id, -32601, format!("method not found: {other}")),
    }
}

fn handle_initialize(principal: &Principal, id: Option<Value>, params: &Value) -> JsonRpcResponse {
    let role = principal.role;
    let negotiated_version = match params.get("protocolVersion") {
        None => MCP_PROTOCOL_VERSION,
        Some(v) => {
            let Some(s) = v.as_str() else {
                return JsonRpcResponse::err(
                    id,
                    -32602,
                    "Invalid params: 'protocolVersion' must be a string",
                );
            };
            if let Some(&matched) = SUPPORTED_MCP_VERSIONS.iter().find(|&&ver| ver == s) {
                matched
            } else {
                return JsonRpcResponse::err(
                    id,
                    -32602,
                    format!(
                        "Unsupported MCP protocolVersion '{s}': supported versions are {}",
                        SUPPORTED_MCP_VERSIONS.join(", ")
                    ),
                );
            }
        }
    };

    JsonRpcResponse::ok(
        id,
        json!({
            "protocolVersion": negotiated_version,
            "capabilities": {
                "tools": { "listChanged": false },
                "resources": { "subscribe": false, "listChanged": false }
            },
            "serverInfo": {
                "name": SERVER_NAME,
                "version": SERVER_VERSION,
                "principalRole": role,
                "principalActor": principal.actor_id
            },
            "instructions": "Kammi V3 standalone mentedb-graph + read-only Phoenix Native bridge. Contradiction and supersession edges are graph records, not automatic proofs of authority. Query graph_query_pain before modifying fragile schemas or launching experiments."
        }),
    )
}

async fn handle_resource_read(
    state: &AppState,
    id: Option<Value>,
    params: Value,
) -> JsonRpcResponse {
    let Some(uri) = params.get("uri").and_then(Value::as_str) else {
        return JsonRpcResponse::err(id, -32602, "missing params.uri");
    };
    let payload = match uri {
        "kammi://graph/stats" => serde_json::to_value(state.graph.stats()).unwrap_or(Value::Null),
        "kammi://graph/phoenix-snapshot" => {
            match state.graph.export_phoenix_snapshot(None, 2, None, 256) {
                Ok(snap) => serde_json::to_value(snap).unwrap_or(Value::Null),
                Err(e) => return JsonRpcResponse::err(id, -32000, e.to_string()),
            }
        }
        "kammi://phoenix/status" => {
            serde_json::to_value(state.phoenix.status().await).unwrap_or(Value::Null)
        }
        _ => return JsonRpcResponse::err(id, -32002, format!("unknown resource uri: {uri}")),
    };
    JsonRpcResponse::ok(
        id,
        json!({
            "contents": [{
                "uri": uri,
                "mimeType": "application/json",
                "text": serde_json::to_string_pretty(&payload).unwrap_or_default()
            }]
        }),
    )
}

fn tool_ok(id: Option<Value>, value: Value) -> JsonRpcResponse {
    let text = serde_json::to_string_pretty(&value).unwrap_or_else(|_| "{}".into());
    JsonRpcResponse::ok(
        id,
        json!({
            "content": [{ "type": "text", "text": text }],
            "structuredContent": value,
            "isError": false
        }),
    )
}

fn tool_err(id: Option<Value>, msg: impl Into<String>) -> JsonRpcResponse {
    let m = msg.into();
    JsonRpcResponse::ok(
        id,
        json!({
            "content": [{ "type": "text", "text": m }],
            "isError": true
        }),
    )
}

/// JSON-RPC `-32003` with `error.data.code = "ACCESS_DENIED"`: the single shape for every
/// authority refusal (capability, namespace, elevated authority, reserved key, cross-writer,
/// smuggled provenance, artifact exclusion).
pub fn access_denied(id: Option<Value>, rule: &str, reason: impl Into<String>) -> JsonRpcResponse {
    let reason = reason.into();
    JsonRpcResponse {
        jsonrpc: "2.0".into(),
        id,
        result: None,
        error: Some(JsonRpcError {
            code: -32003,
            message: format!("{ACCESS_DENIED}: {reason}"),
            data: Some(json!({ "code": ACCESS_DENIED, "rule": rule, "reason": reason })),
        }),
    }
}

fn error_code_for(err: &GraphStoreError) -> &'static str {
    match err {
        GraphStoreError::NodeNotFound(_) => "NOT_FOUND",
        GraphStoreError::AlreadyExists(_) | GraphStoreError::EvidenceHashMismatch { .. } => {
            "CONFLICT"
        }
        GraphStoreError::InvalidResearchInput(_)
        | GraphStoreError::Core(_)
        | GraphStoreError::Serde(_)
        | GraphStoreError::SupersessionCycle(..) => "INVALID_ARGUMENT",
        _ => "FAILED",
    }
}

fn map_graph_err(id: Option<Value>, err: GraphStoreError) -> JsonRpcResponse {
    if err.is_access_denied() {
        let rule = match &err {
            GraphStoreError::ArtifactAllowlistDenied(_) => "artifact_allowlist",
            GraphStoreError::Core(_) => "capability",
            _ => "authority_boundary",
        };
        return access_denied(id, rule, err.to_string());
    }
    let code = error_code_for(&err);
    let msg = err.to_string();
    JsonRpcResponse::ok(
        id,
        json!({
            "content": [{ "type": "text", "text": format!("{code}: {msg}") }],
            "structuredContent": { "code": code, "message": msg },
            "isError": true
        }),
    )
}

/// Reject client-supplied provenance fields, then stamp the authenticated writer server-side.
fn stamp_writer(principal: &Principal, metadata: &mut Value) -> Result<(), String> {
    if metadata.is_null() {
        *metadata = json!({});
    }
    let Some(obj) = metadata.as_object_mut() else {
        return Err("metadata must be a JSON object".into());
    };
    if principal.role != PrincipalRole::Custody {
        for f in SERVER_STAMPED_METADATA_FIELDS {
            if obj.contains_key(f) {
                return Err(format!(
                    "metadata field '{f}' is server-stamped provenance and cannot be supplied by the client"
                ));
            }
        }
    }
    obj.insert("written_by".into(), json!(principal.actor_id));
    obj.insert("written_ms".into(), json!(kammi_v3_core::now_ms()));
    Ok(())
}

fn attributed_rationale(principal: &Principal, rationale: &str) -> String {
    if principal.role == PrincipalRole::Custody {
        return rationale.to_string();
    }
    let r = rationale.trim();
    if r.is_empty() {
        format!("by={}", principal.actor_id)
    } else {
        format!("by={}; {r}", principal.actor_id)
    }
}

fn parse_args<T: serde::de::DeserializeOwned>(
    id: &Option<Value>,
    args: Value,
) -> Result<T, Box<JsonRpcResponse>> {
    serde_json::from_value(args).map_err(|e| {
        Box::new(JsonRpcResponse::ok(
            id.clone(),
            json!({
                "content": [{ "type": "text", "text": format!("INVALID_ARGUMENT: {e}") }],
                "structuredContent": { "code": "INVALID_ARGUMENT", "message": e.to_string() },
                "isError": true
            }),
        ))
    })
}

async fn handle_tool_call(
    state: &AppState,
    principal: &Principal,
    id: Option<Value>,
    mut params: Value,
) -> JsonRpcResponse {
    let role = principal.role;
    let Some(name) = params
        .get("name")
        .and_then(Value::as_str)
        .map(str::to_string)
    else {
        return JsonRpcResponse::err(id, -32602, "missing params.name");
    };
    if !all_tool_definitions()
        .iter()
        .any(|t| t.get("name").and_then(Value::as_str) == Some(name.as_str()))
    {
        return JsonRpcResponse::err(id, -32601, format!("unknown tool: {name}"));
    }
    if !principal_can_invoke_tool(principal, &name) {
        return access_denied(
            id,
            "capability",
            format!("capability denied: role '{role:?}' cannot invoke '{name}'"),
        );
    }
    let args = params
        .as_object_mut()
        .and_then(|object| object.remove("arguments"))
        .unwrap_or_else(|| json!({}));

    match name.as_str() {
        "graph_stats" => tool_ok(id, serde_json::to_value(state.graph.stats()).unwrap()),
        "graph_verify_consistency" => match state.graph.verify_consistency() {
            Ok(rep) => tool_ok(id, serde_json::to_value(rep).unwrap()),
            Err(e) => map_graph_err(id, e),
        },
        "graph_upsert_node" => {
            let mut input: UpsertNodeInput = match parse_args(&id, args) {
                Ok(v) => v,
                Err(resp) => return *resp,
            };
            if let Err(reason) = stamp_writer(principal, &mut input.metadata) {
                return access_denied(id, "server_stamped_provenance", reason);
            }
            match state.graph.upsert_node_as(role, input) {
                Ok(node) => tool_ok(id, serde_json::to_value(node).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "research_register_run" => {
            let input: RegisterRunInput = match parse_args(&id, args) {
                Ok(v) => v,
                Err(resp) => return *resp,
            };
            let has_local_stamp = input.provenance.get("registered_by").is_some();
            if has_local_stamp && !principal.local_pipe {
                return access_denied(
                    id,
                    "local_attribution",
                    "registered_by is reserved for daemon-stamped local-pipe attribution",
                );
            }
            if principal.local_pipe && !has_local_stamp {
                return tool_err(
                    id,
                    "local pipe registration is missing its daemon attribution stamp",
                );
            }
            match state
                .graph
                .register_research_run(role, &principal.actor_id, input)
            {
                Ok(reg) => tool_ok(id, serde_json::to_value(reg).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "research_set_run_status" => {
            let input: SetRunStatusInput = match parse_args(&id, args) {
                Ok(v) => v,
                Err(resp) => return *resp,
            };
            match state
                .graph
                .set_research_run_status(role, &principal.actor_id, input)
            {
                Ok(reg) => tool_ok(id, serde_json::to_value(reg).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "research_register_artifact" => {
            let input: RegisterArtifactInput = match parse_args(&id, args) {
                Ok(v) => v,
                Err(resp) => return *resp,
            };
            match state
                .graph
                .register_research_artifact(role, &principal.actor_id, input)
            {
                Ok(reg) => tool_ok(id, serde_json::to_value(reg).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "research_register_external_artifact" => {
            let input: RegisterExternalArtifactInput = match parse_args(&id, args) {
                Ok(v) => v,
                Err(resp) => return *resp,
            };
            match state
                .graph
                .register_external_research_artifact(role, &principal.actor_id, input)
            {
                Ok(reg) => tool_ok(id, serde_json::to_value(reg).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "research_link_owned_records" => {
            let input: ResearchLinkInput = match parse_args(&id, args) {
                Ok(v) => v,
                Err(resp) => return *resp,
            };
            match state
                .graph
                .link_owned_research_records(role, &principal.actor_id, input)
            {
                Ok(reg) => tool_ok(id, serde_json::to_value(reg).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "research_get_owned_run" => {
            let Some(key) = args.get("run_key").and_then(Value::as_str) else {
                return tool_err(id, "missing 'run_key'");
            };
            match state
                .graph
                .get_owned_research_run(role, &principal.actor_id, key)
            {
                Ok(view) => tool_ok(id, serde_json::to_value(view).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "research_get_run" => {
            let Some(key) = args.get("run_key").and_then(Value::as_str) else {
                return tool_err(id, "missing 'run_key'");
            };
            match state.graph.get_research_run(key) {
                Ok(view) => tool_ok(id, serde_json::to_value(view).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "graph_get_node" => {
            let Some(key) = args.get("key").and_then(Value::as_str) else {
                return tool_err(id, "missing 'key'");
            };
            if principal.local_pipe && !key.starts_with("research:") {
                return access_denied(
                    id,
                    "local_research_namespace",
                    "local workstation reads are restricted to research records",
                );
            }
            match state.graph.get_node(key) {
                Some(n) => tool_ok(id, serde_json::to_value(n).unwrap()),
                None => tool_err(id, format!("node not found: {key}")),
            }
        }
        "graph_search_nodes" => {
            let requested_namespace = args.get("namespace").and_then(Value::as_str);
            if principal.local_pipe
                && requested_namespace.is_some_and(|namespace| namespace != "research")
            {
                return access_denied(
                    id,
                    "local_research_namespace",
                    "local workstation search is restricted to the research namespace",
                );
            }
            let ns = if principal.local_pipe {
                Some(Namespace::Research)
            } else {
                requested_namespace.and_then(|s| Namespace::parse(s).ok())
            };
            let kind = args
                .get("kind")
                .and_then(|v| serde_json::from_value::<NodeKind>(v.clone()).ok());
            let tag = args.get("tag").and_then(Value::as_str);
            let query = args.get("query").and_then(Value::as_str);
            let active_only = args
                .get("active_only")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(50) as usize;
            let nodes = state
                .graph
                .search_nodes(ns, kind, tag, query, active_only, limit);
            tool_ok(id, json!({ "count": nodes.len(), "nodes": nodes }))
        }
        "graph_link" => {
            let mut input: LinkInput = match parse_args(&id, args) {
                Ok(v) => v,
                Err(resp) => return *resp,
            };
            input.rationale = attributed_rationale(principal, &input.rationale);
            match state.graph.link_nodes_as(role, input) {
                Ok(edge) => tool_ok(id, serde_json::to_value(edge).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "graph_traverse" => {
            let Some(start_key) = args.get("start_key").and_then(Value::as_str) else {
                return tool_err(id, "missing 'start_key'");
            };
            if principal.local_pipe && !start_key.starts_with("research:") {
                return access_denied(
                    id,
                    "local_research_namespace",
                    "local lineage traversal must start from a research record",
                );
            }
            let max_depth = args.get("max_depth").and_then(Value::as_u64).unwrap_or(2) as usize;
            let edge_filter: Option<Vec<EdgeKind>> = args
                .get("edge_kinds")
                .and_then(|v| serde_json::from_value(v.clone()).ok());
            let traversal = if principal.local_pipe {
                state
                    .graph
                    .traverse_research(start_key, max_depth, edge_filter.as_deref())
            } else {
                state
                    .graph
                    .traverse(start_key, max_depth, edge_filter.as_deref())
            };
            match traversal {
                Ok(hits) => tool_ok(id, json!({ "count": hits.len(), "hits": hits })),
                Err(e) => map_graph_err(id, e),
            }
        }
        "graph_shortest_path" => {
            if principal.local_pipe {
                return access_denied(
                    id,
                    "local_research_namespace",
                    "unfiltered shortest-path reads are unavailable on the local route",
                );
            }
            let (Some(from_key), Some(to_key)) = (
                args.get("from_key").and_then(Value::as_str),
                args.get("to_key").and_then(Value::as_str),
            ) else {
                return tool_err(id, "missing 'from_key' or 'to_key'");
            };
            match state.graph.shortest_path_keys(from_key, to_key) {
                Ok(path) => tool_ok(id, json!({ "found": path.is_some(), "path": path })),
                Err(e) => map_graph_err(id, e),
            }
        }
        "graph_supersede" => {
            let (Some(old_key), Some(new_key)) = (
                args.get("old_key").and_then(Value::as_str),
                args.get("new_key").and_then(Value::as_str),
            ) else {
                return tool_err(id, "missing 'old_key' or 'new_key'");
            };
            let rationale = attributed_rationale(
                principal,
                args.get("rationale").and_then(Value::as_str).unwrap_or(""),
            );
            match state
                .graph
                .supersede_node_as(role, old_key, new_key, &rationale)
            {
                Ok((old_node, edge)) => tool_ok(
                    id,
                    json!({ "superseded_node": old_node, "supersedes_edge": edge }),
                ),
                Err(e) => map_graph_err(id, e),
            }
        }
        "graph_contradictions" => {
            if principal.local_pipe {
                return access_denied(
                    id,
                    "local_research_namespace",
                    "unfiltered contradiction reads are unavailable on the local route",
                );
            }
            let key = args.get("key").and_then(Value::as_str);
            match state.graph.contradictions(key) {
                Ok(pairs) => tool_ok(id, json!({ "count": pairs.len(), "pairs": pairs })),
                Err(e) => map_graph_err(id, e),
            }
        }
        "graph_record_pain" => {
            let input: RecordPainInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid arguments: {e}")),
            };
            match state.graph.record_pain_signal_as(role, input) {
                Ok((node, edges)) => tool_ok(id, json!({ "pain_node": node, "edges": edges })),
                Err(e) => map_graph_err(id, e),
            }
        }
        "graph_query_pain" => {
            if principal.local_pipe {
                return access_denied(
                    id,
                    "local_research_namespace",
                    "unfiltered pain-signal reads are unavailable on the local route",
                );
            }
            let target_key = args.get("target_key").and_then(Value::as_str);
            let query = args.get("query").and_then(Value::as_str);
            let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(20) as usize;
            let pains = state.graph.query_pain_signals(target_key, query, limit);
            tool_ok(id, json!({ "count": pains.len(), "pain_signals": pains }))
        }
        "graph_export_phoenix_snapshot" => {
            let center_key = args.get("center_key").and_then(Value::as_str);
            let depth = args.get("depth").and_then(Value::as_u64).unwrap_or(2) as usize;
            let ns = args
                .get("namespace")
                .and_then(Value::as_str)
                .and_then(|s| Namespace::parse(s).ok());
            let max_nodes = args.get("max_nodes").and_then(Value::as_u64).unwrap_or(256) as usize;
            match state
                .graph
                .export_phoenix_snapshot(center_key, depth, ns, max_nodes)
            {
                Ok(snap) => tool_ok(id, serde_json::to_value(snap).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "graph_checkpoint" => match state.graph.checkpoint() {
            Ok(()) => tool_ok(
                id,
                json!({ "checkpointed": true, "stats": state.graph.stats() }),
            ),
            Err(e) => map_graph_err(id, e),
        },
        "custody_promote_claim" => {
            let (Some(key), Some(status_raw), Some(evidence_sha256)) = (
                args.get("key").and_then(Value::as_str),
                args.get("authority_status"),
                args.get("evidence_sha256").and_then(Value::as_str),
            ) else {
                return tool_err(
                    id,
                    "missing required 'key', 'authority_status', or 'evidence_sha256'",
                );
            };
            let new_status: AuthorityStatus = match serde_json::from_value(status_raw.clone()) {
                Ok(s) => s,
                Err(e) => return tool_err(id, format!("invalid authority_status: {e}")),
            };
            let supporting_receipt = args.get("supporting_receipt_key").and_then(Value::as_str);
            match state.graph.promote_claim_authority(
                role,
                key,
                new_status,
                evidence_sha256,
                supporting_receipt,
            ) {
                Ok(node) => tool_ok(id, serde_json::to_value(node).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "phoenix_status" => {
            let st = state.phoenix.status().await;
            tool_ok(id, serde_json::to_value(st).unwrap())
        }
        "phoenix_read" => {
            let Some(command) = args.get("command").and_then(Value::as_str) else {
                return tool_err(id, "missing 'command' (e.g. 'phx workspace ls')");
            };
            let min_kernel_rev = args.get("min_kernel_revision").and_then(Value::as_u64);
            let min_workspace_rev = args.get("min_workspace_revision").and_then(Value::as_u64);
            match state
                .phoenix
                .execute_read_only_with_min_revision(command, min_kernel_rev, min_workspace_rev)
                .await
            {
                Ok(resp) => tool_ok(id, serde_json::to_value(resp).unwrap()),
                Err(e) => tool_err(id, e.to_string()),
            }
        }
        "phoenix_sync_workspace" => {
            let resp = match state.phoenix.execute_read_only("phx workspace ls").await {
                Ok(r) => r,
                Err(e) => return tool_err(id, format!("phoenix_sync_workspace failed: {e}")),
            };
            let mut synced = 0usize;
            if let Some(entries) = resp
                .payload
                .get("entries")
                .and_then(Value::as_array)
                .or_else(|| resp.payload.as_array())
            {
                for entry in entries {
                    let entry_id = entry
                        .get("id")
                        .and_then(Value::as_u64)
                        .map(|n| n.to_string())
                        .unwrap_or_else(|| "unknown".into());
                    let name = entry
                        .get("name")
                        .and_then(Value::as_str)
                        .unwrap_or("unnamed");
                    let kind_str = entry.get("kind").and_then(Value::as_str).unwrap_or("note");
                    let _ = state.graph.sync_phoenix_node(
                        role,
                        UpsertNodeInput {
                            namespace: Namespace::Phoenix,
                            id: format!("entry:{entry_id}"),
                            kind: NodeKind::Note,
                            title: name.to_string(),
                            summary: format!("Phoenix Native {kind_str} (entry {entry_id})"),
                            tags: vec!["phoenix_workspace".into(), kind_str.to_string()],
                            evidence_sha256: None,
                            authority_status: Some(AuthorityStatus::Proposed),
                            source_uri: Some(format!("phoenix://entry/{entry_id}")),
                            metadata: entry.clone(),
                        },
                    );
                    synced += 1;
                }
            }
            tool_ok(
                id,
                json!({
                    "synced_entries": synced,
                    "workspace_revision": resp.workspace_revision,
                    "kernel_revision": resp.kernel_revision
                }),
            )
        }
        "research_hash_artifact" => {
            let Some(path) = args.get("path").and_then(Value::as_str) else {
                return tool_err(id, "missing 'path'");
            };
            match state.graph.hash_allowlisted_artifact(path) {
                Ok(rep) => tool_ok(id, serde_json::to_value(rep).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "research_request_promotion" => {
            let Some(key) = args.get("key").and_then(Value::as_str) else {
                return tool_err(id, "missing 'key'");
            };
            let rationale = args.get("rationale").and_then(Value::as_str).unwrap_or("");
            match state.graph.request_promotion_as(role, key, rationale) {
                Ok(rec) => tool_ok(id, serde_json::to_value(rec).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "graph_list_pending_promotions" => {
            let requested_only = args
                .get("requested_only")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            let entries = state.graph.list_pending_promotions(requested_only);
            tool_ok(id, json!({ "count": entries.len(), "entries": entries }))
        }
        "graph_panel_status" => {
            let Some(panel_id) = args.get("panel_id").and_then(Value::as_str) else {
                return tool_err(id, "missing 'panel_id'");
            };
            let stage = state.graph.panel_lifecycle_stage(panel_id.trim());
            tool_ok(id, json!({ "panel_id": panel_id.trim(), "stage": stage }))
        }
        "scorer_record_receipt" => {
            let input: ScorerReceiptInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid arguments: {e}")),
            };
            match state.graph.scorer_record_sealed_receipt(role, input) {
                Ok(res) => tool_ok(id, serde_json::to_value(res).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "scorer_verify_claim" => {
            let (Some(claim_key), Some(receipt_key)) = (
                args.get("claim_key").and_then(Value::as_str),
                args.get("receipt_key").and_then(Value::as_str),
            ) else {
                return tool_err(id, "missing 'claim_key' or 'receipt_key'");
            };
            let rationale = args
                .get("rationale")
                .and_then(Value::as_str)
                .unwrap_or("scorer_verified_by");
            match state.graph.link_nodes_as(
                role,
                LinkInput {
                    source_key: claim_key.to_string(),
                    target_key: receipt_key.to_string(),
                    kind: EdgeKind::VerifiedBy,
                    weight: 1.0,
                    rationale: rationale.to_string(),
                },
            ) {
                Ok(edge) => tool_ok(id, serde_json::to_value(edge).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        "research_submit_signed_grant" | "custody_execute_signed_grant" => {
            let Some(ref vk) = state.owner_verifying_key else {
                return tool_err(
                    id,
                    "signed grants are disabled: server has no configured owner verifying key (--owner-pubkey)",
                );
            };
            let grant_val = args.get("grant").cloned().unwrap_or(args);
            let grant: SignedOwnerGrant = match serde_json::from_value(grant_val) {
                Ok(g) => g,
                Err(e) => return tool_err(id, format!("invalid signed grant envelope: {e}")),
            };
            match state.graph.execute_signed_grant(
                role,
                &grant,
                vk,
                state.grant_max_ttl_ms,
                state.allow_test_signer,
            ) {
                Ok(rec) => tool_ok(id, serde_json::to_value(rec).unwrap()),
                Err(e) => map_graph_err(id, e),
            }
        }
        other => JsonRpcResponse::err(id, -32601, format!("unknown tool: {other}")),
    }
}

fn principal_can_invoke_tool(principal: &Principal, name: &str) -> bool {
    if name == "research_register_external_artifact" {
        return principal.role == PrincipalRole::Worker && principal.actor_id == "chatgpt-research";
    }
    if matches!(
        name,
        "research_link_owned_records" | "research_get_owned_run"
    ) {
        return principal.role == PrincipalRole::Worker
            && (principal.actor_id == "chatgpt-research"
                || (principal.actor_id == "local-owner" && principal.local_pipe));
    }
    principal.role.can_invoke_tool(name)
}

pub fn all_tool_definitions() -> Vec<Value> {
    vec![
        json!({
            "name": "graph_stats",
            "description": "Return live node, edge, pain-signal, contradiction, supersession, revision, and identity_sha256 metrics from mentedb.",
            "inputSchema": { "type": "object", "properties": {} }
        }),
        json!({
            "name": "graph_verify_consistency",
            "description": "Verify storage/index/graph CSR structural consistency, zero orphan nodes, zero supersession cycles, and return canonical identity_sha256.",
            "inputSchema": { "type": "object", "properties": {} }
        }),
        json!({
            "name": "graph_upsert_node",
            "description": "Create or update a typed, content-hashed node in mentedb-storage and register it in mentedb-graph.",
            "inputSchema": {
                "type": "object",
                "required": ["namespace", "id", "kind", "title", "summary"],
                "properties": {
                    "namespace": { "type": "string", "enum": ["research", "agent", "phoenix", "custody"] },
                    "id": { "type": "string" },
                    "kind": { "type": "string", "enum": ["entity", "fact", "hypothesis", "experiment", "artifact", "receipt", "pain_signal", "note", "agent_session", "grant"] },
                    "title": { "type": "string" },
                    "summary": { "type": "string" },
                    "tags": { "type": "array", "items": { "type": "string" } },
                    "evidence_sha256": { "type": "string", "description": "Optional 64-char hex SHA-256 evidence digest (immutable once bound)." },
                    "authority_status": { "type": "string", "enum": ["proposed", "verified", "governing"] },
                    "source_uri": { "type": "string" },
                    "metadata": { "type": "object" }
                }
            }
        }),
        json!({
            "name": "graph_get_node",
            "description": "Fetch a single node by canonical key (e.g. 'research:jev-l1-stage-b').",
            "inputSchema": {
                "type": "object",
                "required": ["key"],
                "properties": { "key": { "type": "string" } }
            }
        }),
        json!({
            "name": "graph_search_nodes",
            "description": "Search nodes by namespace, kind, tag, keyword, and active status.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "namespace": { "type": "string", "enum": ["research", "agent", "phoenix", "custody"] },
                    "kind": { "type": "string" },
                    "tag": { "type": "string" },
                    "query": { "type": "string" },
                    "active_only": { "type": "boolean" },
                    "limit": { "type": "integer", "minimum": 1, "maximum": 500 }
                }
            }
        }),
        json!({
            "name": "graph_link",
            "description": "Create a typed, weighted directed edge between two nodes in mentedb-graph.",
            "inputSchema": {
                "type": "object",
                "required": ["source_key", "target_key", "kind"],
                "properties": {
                    "source_key": { "type": "string" },
                    "target_key": { "type": "string" },
                    "kind": { "type": "string", "enum": ["relates_to", "derived_from", "supersedes", "contradicts", "verified_by", "produced", "blocked_by", "mentions", "pain_for", "part_of"] },
                    "weight": { "type": "number", "minimum": 0.0, "maximum": 1.0 },
                    "rationale": { "type": "string" }
                }
            }
        }),
        json!({
            "name": "graph_traverse",
            "description": "Run multi-hop BFS traversal on mentedb-graph CSR/CSC storage from start_key.",
            "inputSchema": {
                "type": "object",
                "required": ["start_key"],
                "properties": {
                    "start_key": { "type": "string" },
                    "max_depth": { "type": "integer", "minimum": 1, "maximum": 8 },
                    "edge_kinds": { "type": "array", "items": { "type": "string" } }
                }
            }
        }),
        json!({
            "name": "graph_shortest_path",
            "description": "Find shortest directed path between two canonical node keys in mentedb-graph.",
            "inputSchema": {
                "type": "object",
                "required": ["from_key", "to_key"],
                "properties": {
                    "from_key": { "type": "string" },
                    "to_key": { "type": "string" }
                }
            }
        }),
        json!({
            "name": "graph_supersede",
            "description": "Mark old_key inactive/superseded_by new_key and link a Supersedes edge preserving full lineage.",
            "inputSchema": {
                "type": "object",
                "required": ["old_key", "new_key"],
                "properties": {
                    "old_key": { "type": "string" },
                    "new_key": { "type": "string" },
                    "rationale": { "type": "string" }
                }
            }
        }),
        json!({
            "name": "graph_contradictions",
            "description": "Return contradiction/conflict edges for a specific node key or across the entire graph.",
            "inputSchema": {
                "type": "object",
                "properties": { "key": { "type": "string" } }
            }
        }),
        json!({
            "name": "graph_record_pain",
            "description": "Record an AntiPattern pain signal learned from a real bug/failure and link it to target nodes.",
            "inputSchema": {
                "type": "object",
                "required": ["id", "title", "lesson"],
                "properties": {
                    "id": { "type": "string" },
                    "title": { "type": "string" },
                    "lesson": { "type": "string" },
                    "targets": { "type": "array", "items": { "type": "string" } },
                    "tags": { "type": "array", "items": { "type": "string" } },
                    "metadata": { "type": "object" }
                }
            }
        }),
        json!({
            "name": "graph_query_pain",
            "description": "Retrieve active pain signals linked to target_key or matching a keyword/tag before acting.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "target_key": { "type": "string" },
                    "query": { "type": "string" },
                    "limit": { "type": "integer", "minimum": 1, "maximum": 100 }
                }
            }
        }),
        json!({
            "name": "graph_export_phoenix_snapshot",
            "description": "Export a Phoenix Native graph-model::GraphSnapshot compatible JSON payload for graph-render-wgpu.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "center_key": { "type": "string" },
                    "depth": { "type": "integer", "minimum": 1, "maximum": 6 },
                    "namespace": { "type": "string", "enum": ["research", "agent", "phoenix", "custody"] },
                    "max_nodes": { "type": "integer", "minimum": 1, "maximum": 2000 }
                }
            }
        }),
        json!({
            "name": "graph_checkpoint",
            "description": "Compact and checkpoint both mentedb-storage WAL and mentedb-graph CSR snapshot to disk.",
            "inputSchema": { "type": "object", "properties": {} }
        }),
        json!({
            "name": "graph_list_pending_promotions",
            "description": "List active Proposed nodes with bound evidence_sha256 alongside their full canonical promotion_digest.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "requested_only": { "type": "boolean" }
                }
            }
        }),
        json!({
            "name": "graph_panel_status",
            "description": "Query the explicit lifecycle stage (sealed, authorized, consumed, finalized) of a sealed evaluation panel.",
            "inputSchema": {
                "type": "object",
                "required": ["panel_id"],
                "properties": {
                    "panel_id": { "type": "string" }
                }
            }
        }),
        json!({
            "name": "research_hash_artifact",
            "description": "Compute server-side SHA-256 over a regular file strictly inside configured --artifact-allowlist-dir roots (rejects symlinks/reparse points).",
            "inputSchema": {
                "type": "object",
                "required": ["path"],
                "properties": { "path": { "type": "string" } }
            }
        }),
        json!({
            "name": "research_register_run",
            "description": "Create a proposed research run attempt (create-only). The server assigns the attempt number and stamps the authenticated writer. An optional request_id makes identical retries replay the original run; reusing it with changed input conflicts. Register failed, null and aborted attempts too; a new attempt uses retry_of.",
            "inputSchema": {
                "type": "object",
                "additionalProperties": false,
                "required": ["campaign", "run_slug", "title", "summary", "status", "review"],
                "properties": {
                    "campaign": { "type": "string", "description": "[a-z0-9._-], 1..=64" },
                    "run_slug": { "type": "string", "description": "[a-z0-9._-], 1..=96" },
                    "title": { "type": "string" },
                    "summary": { "type": "string" },
                    "status": { "type": "string", "enum": ["planned", "running", "succeeded", "failed", "null", "aborted"] },
                    "config_sha256": { "type": "object", "additionalProperties": { "type": "string" } },
                    "source_sha256": { "type": "object", "additionalProperties": { "type": "string" } },
                    "started_ms": { "type": "integer", "minimum": 0 },
                    "finished_ms": { "type": "integer", "minimum": 0 },
                    "provenance": { "type": "object", "description": "repo, branch, commit, host, tool …" },
                    "review": {
                        "type": "object",
                        "additionalProperties": false,
                        "required": ["kind"],
                        "properties": {
                            "kind": { "type": "string", "enum": ["ai_only", "single_reviewer", "human_adjudicated"] },
                            "reviewers": { "type": "array", "items": { "type": "string" } }
                        }
                    },
                    "retry_of": { "type": "string", "description": "Earlier attempt key this run retries" },
                    "tags": { "type": "array", "items": { "type": "string" } },
                    "request_id": { "type": "string", "description": "Optional caller-persisted idempotency key. Identical input replays its original run; changed input with the same key is rejected." }
                }
            }
        }),
        json!({
            "name": "research_set_run_status",
            "description": "Forward-only status transition (planned -> running -> terminal) of a run you created. Terminal runs are immutable.",
            "inputSchema": {
                "type": "object",
                "additionalProperties": false,
                "required": ["run_key", "status"],
                "properties": {
                    "run_key": { "type": "string" },
                    "status": { "type": "string", "enum": ["running", "succeeded", "failed", "null", "aborted"] },
                    "finished_ms": { "type": "integer", "minimum": 0 },
                    "summary": { "type": "string" }
                }
            }
        }),
        json!({
            "name": "research_register_artifact",
            "description": "Server-side hash of an allowlisted file and metadata-only registration as research:artifact:sha256:<hash>, linked to your run with a Produced edge. File contents are never copied or retained. Credentials, sealed/held-out material and custody paths are refused.",
            "inputSchema": {
                "type": "object",
                "additionalProperties": false,
                "required": ["run_key", "path", "artifact_class", "media_type", "retention_class"],
                "properties": {
                    "run_key": { "type": "string" },
                    "path": { "type": "string", "description": "Absolute path inside an allowlist root" },
                    "artifact_class": { "type": "string", "enum": ["receipt", "log", "design", "summary", "artifact"] },
                    "media_type": { "type": "string", "description": "e.g. application/json, text/markdown" },
                    "retention_class": { "type": "string", "enum": ["metadata_only"] },
                    "label": { "type": "string" }
                }
            }
        }),
        json!({
            "name": "research_register_external_artifact",
            "description": "Register a bounded JSON receipt submitted by the authenticated chatgpt-research Worker. The gateway and V3 server independently hash the bytes; only metadata and an opaque chatgpt:// source reference are retained. The body is never stored.",
            "inputSchema": {
                "type": "object",
                "additionalProperties": false,
                "required": ["run_key", "content_json", "expected_sha256", "artifact_class", "source_ref"],
                "properties": {
                    "run_key": { "type": "string" },
                    "content_json": { "type": "string", "maxLength": 262144, "description": "UTF-8 JSON receipt; max 256 KiB encoded" },
                    "expected_sha256": { "type": "string", "pattern": "^[a-fA-F0-9]{64}$" },
                    "artifact_class": { "type": "string", "enum": ["receipt", "log", "design", "summary", "artifact"] },
                    "source_ref": { "type": "string", "pattern": "^[A-Za-z0-9_-]{1,80}$", "description": "Opaque conversation reference; no prompt text or URL" },
                    "label": { "type": "string", "maxLength": 160 }
                }
            }
        }),
        json!({
            "name": "research_link_owned_records",
            "description": "Create a durable research lineage edge between two records written by this authenticated actor. Allowed relations are DerivedFrom, PartOf, and RelatesTo only.",
            "inputSchema": {
                "type": "object",
                "additionalProperties": false,
                "required": ["source_key", "target_key", "kind"],
                "properties": {
                    "source_key": { "type": "string" },
                    "target_key": { "type": "string" },
                    "kind": { "type": "string", "enum": ["derived_from", "part_of", "relates_to"] }
                }
            }
        }),
        json!({
            "name": "research_get_owned_run",
            "description": "Read back only a research run written by the authenticated caller, with attempt and artifact references filtered to that actor.",
            "inputSchema": {
                "type": "object",
                "additionalProperties": false,
                "required": ["run_key"],
                "properties": { "run_key": { "type": "string" } }
            }
        }),
        json!({
            "name": "research_get_run",
            "description": "Read back a run: record, linked artifacts with hashes, every attempt in its series, retry relations, and the current graph revision / identity hash.",
            "inputSchema": {
                "type": "object",
                "required": ["run_key"],
                "properties": { "run_key": { "type": "string" } }
            }
        }),
        json!({
            "name": "research_request_promotion",
            "description": "Non-privileged Worker request queueing an active Proposed node (with bound evidence_sha256) and recording its canonical promotion_digest.",
            "inputSchema": {
                "type": "object",
                "required": ["key"],
                "properties": {
                    "key": { "type": "string" },
                    "rationale": { "type": "string" }
                }
            }
        }),
        json!({
            "name": "research_submit_signed_grant",
            "description": "Submit an Owner Windows Hello (WebAuthn ES256/RS256) or Ed25519 signed single-use capability grant (promote for Worker/Custody; score_sealed for Scorer/Custody).",
            "inputSchema": {
                "type": "object",
                "required": ["grant"],
                "properties": {
                    "grant": { "type": "object" }
                }
            }
        }),
        json!({
            "name": "scorer_record_receipt",
            "description": "Scorer/Custody-only recording of a Verified scoring receipt under custody:scoring_receipt:* bound to exact dataset/scorer/scorecard/config SHA-256 hashes with atomic one-shot panel retirement.",
            "inputSchema": {
                "type": "object",
                "required": [
                    "panel_id",
                    "receipt_id",
                    "title",
                    "summary",
                    "artifact_sha256",
                    "dataset_sha256",
                    "scorer_binary_sha256",
                    "scorecard_sha256",
                    "config_sha256"
                ],
                "properties": {
                    "panel_id": { "type": "string" },
                    "receipt_id": { "type": "string" },
                    "title": { "type": "string" },
                    "summary": { "type": "string" },
                    "artifact_sha256": { "type": "string" },
                    "dataset_sha256": { "type": "string" },
                    "scorer_binary_sha256": { "type": "string" },
                    "scorecard_sha256": { "type": "string" },
                    "config_sha256": { "type": "string" },
                    "target_claim_key": { "type": "string" },
                    "tags": { "type": "array", "items": { "type": "string" } },
                    "metadata": { "type": "object" }
                }
            }
        }),
        json!({
            "name": "scorer_verify_claim",
            "description": "Scorer/Custody-only VerifiedBy edge linking a research:* claim to a custody:scoring_receipt:* node.",
            "inputSchema": {
                "type": "object",
                "required": ["claim_key", "receipt_key"],
                "properties": {
                    "claim_key": { "type": "string" },
                    "receipt_key": { "type": "string" },
                    "rationale": { "type": "string" }
                }
            }
        }),
        json!({
            "name": "custody_promote_claim",
            "description": "Custody-only authority promotion of a claim node to 'verified' or 'governing' with a bound 64-hex evidence_sha256 and supporting Receipt or Grant.",
            "inputSchema": {
                "type": "object",
                "required": ["key", "authority_status", "evidence_sha256"],
                "properties": {
                    "key": { "type": "string" },
                    "authority_status": { "type": "string", "enum": ["verified", "governing"] },
                    "evidence_sha256": { "type": "string" },
                    "supporting_receipt_key": { "type": "string" }
                }
            }
        }),
        json!({
            "name": "custody_execute_signed_grant",
            "description": "Custody-only execution endpoint for an Owner Windows Hello (WebAuthn ES256/RS256) or Ed25519 signed single-use capability grant.",
            "inputSchema": {
                "type": "object",
                "required": ["grant"],
                "properties": {
                    "grant": { "type": "object" }
                }
            }
        }),
        json!({
            "name": "phoenix_status",
            "description": "Check live read-only connection status to Phoenix Native via phoenix-agent-control.",
            "inputSchema": { "type": "object", "properties": {} }
        }),
        json!({
            "name": "phoenix_read",
            "description": "Execute a strictly allowlisted read-only phx command against a running Phoenix Native instance (app status, workspace ls, note stat/cat, block ls, events after).",
            "inputSchema": {
                "type": "object",
                "required": ["command"],
                "properties": {
                    "command": { "type": "string" },
                    "min_kernel_revision": { "type": "integer", "minimum": 0 },
                    "min_workspace_revision": { "type": "integer", "minimum": 0 }
                }
            }
        }),
        json!({
            "name": "phoenix_sync_workspace",
            "description": "Read-only import of Phoenix Native workspace entries into Kammi's phoenix:* graph namespace.",
            "inputSchema": { "type": "object", "properties": {} }
        }),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;
    use kammi_v3_core::grants::{
        encode_hex, generate_signing_key, parse_owner_verifying_key, sign_grant_payload,
        verify_signed_grant_with_policy, GrantAction, OwnerGrantPayload, SignerAssurance,
        DEFAULT_GRANT_MAX_TTL_MS, GRANT_SCHEMA_V1,
    };
    use tempfile::TempDir;

    fn test_state() -> (TempDir, AppState) {
        let dir = TempDir::new().unwrap();
        let graph = Arc::new(KammiGraphStore::open(dir.path()).unwrap());
        let phoenix = Arc::new(PhoenixBridgeClient::new(None));
        let state = AppState {
            graph,
            phoenix,
            auth: Arc::new(AuthConfig::default()),
            owner_verifying_key: None,
            grant_max_ttl_ms: DEFAULT_GRANT_MAX_TTL_MS,
            allow_test_signer: false,
        };
        (dir, state)
    }

    #[test]
    fn parses_verifying_key_hex_via_reexport() {
        let sk = generate_signing_key();
        let hex = encode_hex(sk.verifying_key().as_bytes());
        let parsed = parse_owner_verifying_key(&hex).unwrap();
        assert_eq!(parsed.pubkey_fingerprint(), hex);
        let signed = sign_grant_payload(
            &sk,
            OwnerGrantPayload {
                version: GRANT_SCHEMA_V1.into(),
                grant_id: "g-test".into(),
                action: GrantAction::Promote,
                nonce: "nonce-test-123".into(),
                issued_ms: 1,
                exp_ms: 20,
                signer_assurance: SignerAssurance::TestKeypairOnly,
                reason: "test".into(),
                target_key: Some("research:x".into()),
                expected_promotion_digest: Some("a".repeat(64)),
                expected_evidence_sha256: Some("b".repeat(64)),
                target_authority_status: Some(AuthorityStatus::Verified),
                supporting_receipt_key: None,
                panel_id: None,
                dataset_sha256: None,
                scorer_binary_sha256: None,
                scorecard_sha256: None,
                config_sha256: None,
                authorized_target_keys: Vec::new(),
            },
        )
        .unwrap();
        verify_signed_grant_with_policy(&signed, &parsed, 10, DEFAULT_GRANT_MAX_TTL_MS, true)
            .unwrap();
    }

    #[tokio::test]
    async fn mcp_initialize_list_call_and_role_enforcement() {
        let (_dir, state) = test_state();

        let init = dispatch_rpc(
            &state,
            PrincipalRole::Worker,
            JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(1)),
                method: "initialize".into(),
                params: json!({ "protocolVersion": "2025-03-26" }),
            },
        )
        .await;
        assert!(init.error.is_none());
        assert_eq!(
            init.result.unwrap()["protocolVersion"],
            MCP_PROTOCOL_VERSION
        );

        // Unsupported protocol version must be rejected with -32602
        let bad_ver = dispatch_rpc(
            &state,
            PrincipalRole::Worker,
            JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(11)),
                method: "initialize".into(),
                params: json!({ "protocolVersion": "1999-01-01" }),
            },
        )
        .await;
        assert_eq!(bad_ver.error.unwrap().code, -32602);

        // Reader cannot call mutating graph_upsert_node
        let denied = dispatch_rpc(
            &state,
            PrincipalRole::Reader,
            JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(2)),
                method: "tools/call".into(),
                params: json!({
                    "name": "graph_upsert_node",
                    "arguments": {
                        "namespace": "research", "id": "x", "kind": "fact",
                        "title": "t", "summary": "s"
                    }
                }),
            },
        )
        .await;
        assert_eq!(denied.error.unwrap().code, -32003);

        // Worker cannot invoke hidden custody_promote_claim tool
        let hidden_denied = dispatch_rpc(
            &state,
            PrincipalRole::Worker,
            JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(22)),
                method: "tools/call".into(),
                params: json!({
                    "name": "custody_promote_claim",
                    "arguments": {
                        "key": "research:jev-l1",
                        "authority_status": "verified",
                        "evidence_sha256": "a".repeat(64)
                    }
                }),
            },
        )
        .await;
        assert_eq!(hidden_denied.error.unwrap().code, -32003);
    }

    #[tokio::test]
    async fn external_artifact_tools_are_exposed_only_to_registered_writer_actors() {
        let (_dir, state) = test_state();
        let ordinary_worker = Principal {
            role: PrincipalRole::Worker,
            actor_id: "local-worker".into(),
            local_pipe: false,
        };
        let restricted_list = dispatch_rpc_as(
            &state,
            &ordinary_worker,
            JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(1)),
                method: "tools/list".into(),
                params: json!({}),
            },
        )
        .await;
        let restricted_tools = restricted_list.result.unwrap()["tools"]
            .as_array()
            .unwrap()
            .clone();
        assert!(!restricted_tools.iter().any(|tool| {
            tool["name"] == "research_register_external_artifact"
                || tool["name"] == "research_link_owned_records"
                || tool["name"] == "research_get_owned_run"
        }));

        let denied = dispatch_rpc_as(
            &state,
            &ordinary_worker,
            JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(2)),
                method: "tools/call".into(),
                params: json!({
                    "name": "research_register_external_artifact",
                    "arguments": {}
                }),
            },
        )
        .await;
        assert_eq!(denied.error.as_ref().unwrap().code, -32003);
        assert_eq!(denied.error.unwrap().data.unwrap()["code"], "ACCESS_DENIED");

        let chatgpt = Principal {
            role: PrincipalRole::Worker,
            actor_id: "chatgpt-research".into(),
            local_pipe: false,
        };
        let allowed_list = dispatch_rpc_as(
            &state,
            &chatgpt,
            JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(3)),
                method: "tools/list".into(),
                params: json!({}),
            },
        )
        .await;
        let allowed_tools = allowed_list.result.unwrap()["tools"]
            .as_array()
            .unwrap()
            .clone();
        assert!(allowed_tools
            .iter()
            .any(|tool| tool["name"] == "research_register_external_artifact"));
        assert!(allowed_tools
            .iter()
            .any(|tool| tool["name"] == "research_link_owned_records"));
        assert!(allowed_tools
            .iter()
            .any(|tool| tool["name"] == "research_get_owned_run"));

        let local_owner = Principal {
            role: PrincipalRole::Worker,
            actor_id: "local-owner".into(),
            local_pipe: true,
        };
        let local_list = dispatch_rpc_as(
            &state,
            &local_owner,
            JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(4)),
                method: "tools/list".into(),
                params: json!({}),
            },
        )
        .await;
        let local_tools = local_list.result.unwrap()["tools"]
            .as_array()
            .unwrap()
            .clone();
        assert!(local_tools
            .iter()
            .any(|tool| tool["name"] == "research_get_owned_run"));
        assert!(!local_tools
            .iter()
            .any(|tool| tool["name"] == "research_register_external_artifact"));

        for (id, name, arguments) in [
            (41, "graph_get_node", json!({"key":"custody:sealed-record"})),
            (
                42,
                "graph_search_nodes",
                json!({"namespace":"custody","query":"secret"}),
            ),
            (
                43,
                "graph_traverse",
                json!({"start_key":"custody:sealed-record","max_depth":8}),
            ),
            (
                44,
                "graph_shortest_path",
                json!({"from_key":"research:a","to_key":"custody:b"}),
            ),
        ] {
            let denied_read = dispatch_rpc_as(
                &state,
                &local_owner,
                JsonRpcRequest {
                    jsonrpc: "2.0".into(),
                    id: Some(json!(id)),
                    method: "tools/call".into(),
                    params: json!({"name":name,"arguments":arguments}),
                },
            )
            .await;
            assert_eq!(denied_read.error.as_ref().unwrap().code, -32003);
            assert_eq!(
                denied_read.error.unwrap().data.unwrap()["code"],
                ACCESS_DENIED
            );
        }

        let http_owner_spoof = Principal {
            role: PrincipalRole::Worker,
            actor_id: "local-owner".into(),
            local_pipe: false,
        };
        let spoofed_stamp = dispatch_rpc_as(
            &state,
            &http_owner_spoof,
            JsonRpcRequest {
                jsonrpc: "2.0".into(),
                id: Some(json!(6)),
                method: "tools/call".into(),
                params: json!({
                    "name": "research_register_run",
                    "arguments": {
                        "campaign": "synthetic-acceptance",
                        "run_slug": "spoofed-local-stamp",
                        "title": "Synthetic spoof test",
                        "summary": "must be denied",
                        "status": "succeeded",
                        "review": { "kind": "ai_only" },
                        "provenance": {
                            "registered_by": { "observed_app": "codex" }
                        }
                    }
                }),
            },
        )
        .await;
        assert_eq!(spoofed_stamp.error.as_ref().unwrap().code, -32003);
        assert_eq!(
            spoofed_stamp.error.unwrap().data.unwrap()["code"],
            "ACCESS_DENIED"
        );
    }

    #[test]
    fn enforces_loopback_bind_and_headers() {
        assert!(validate_loopback_bind("127.0.0.1:4193").is_ok());
        assert!(validate_loopback_bind("[::1]:4193").is_ok());
        assert!(validate_loopback_bind("localhost:4193").is_ok());
        assert!(validate_loopback_bind("0.0.0.0:4193").is_err());
        assert!(validate_loopback_bind("192.168.1.10:4193").is_err());

        let mut h = HeaderMap::new();
        h.insert(header::HOST, HeaderValue::from_static("127.0.0.1:4193"));
        assert!(validate_loopback_headers(&h).is_ok());

        h.insert(
            header::ORIGIN,
            HeaderValue::from_static("https://evil.example"),
        );
        assert!(validate_loopback_headers(&h).is_err());
    }
}
