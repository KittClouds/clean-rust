//! Kammi Link L0 Connector Gateway & MCP Server (Streamable HTTP + OAuth 2.1 PKCE + DCR + L0 REST).

#[cfg(windows)]
pub mod winsvc;

use axum::body::Bytes;
use axum::extract::{OriginalUri, Path, Query, State};
use axum::http::{header, HeaderMap, HeaderValue, StatusCode};
use axum::response::{Html, IntoResponse, Redirect, Response};
use axum::routing::{get, post};
use axum::{Form, Json, Router};
use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use chrono::Utc;
use kammi_board_store::{BoardStore, BoardStoreError};
use kammi_hybrid_runtime::service::{HybridSearchRequest, LazyHybridRuntime};
use kammi_link_core::{
    constant_time_eq, l0_tool_definitions, library_tool_definitions, notebook_tool_definitions,
    sha256_hex, AuthenticatedCaller, JsonRpcRequest, JsonRpcResponse, PostTestMessageInput,
    DEFAULT_PROTOCOL_VERSION, SCOPE_BOARD_READ, SERVER_NAME, SERVER_VERSION,
    SUPPORTED_PROTOCOL_VERSIONS,
};
use kammi_link_library::{LabLibrary, LibraryError};
use kammi_live_library::LiveLibrary;
use kammi_notebook_store::{
    DomainAccessContext, DomainProjectInput, LabBoardInput, MansionStores, NotebookError,
    NotebookLinkInput, NotebookSearchInput, NotebookWriteInput, TemporalQueryInput,
    TemporalWriteInput,
};
use kammi_pager::{
    scientist_tool_definitions, InvestigationDraft, InvestigationReceipt, PagerError, PagerStore,
    SourceScopeRegistry,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::path::PathBuf;
use std::process::Stdio;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use tokio::io::AsyncWriteExt;
use tokio::process::Command;
use url::Url;
use uuid::Uuid;

/// Scope carried only by the gateway-bootstrapped local Library administration token; the
/// board store refuses to issue any `library:` scope through OAuth.
pub use kammi_link_core::SCOPE_LIBRARY_ADMIN;
/// The single connection allowed to use the Live Library administrative interface.
pub const LIBRARY_ADMIN_CONNECTION_ID: &str = "conn_local_library_admin";

#[derive(Clone)]
pub struct GatewayState {
    pub store: BoardStore,
    pub library: Option<LabLibrary>,
    pub live_library: Option<LiveLibrary>,
    pub notebook_stores: Option<MansionStores>,
    pub pager: PagerStore,
    pub pager_source_scope_bindings: HashMap<String, String>,
    pub hybrid_runtime: Arc<LazyHybridRuntime>,
    pub public_origin: String,
    pub allowed_hosts: Vec<String>,
    pub owner_pin_sha256: String,
    pub kill_switch: Arc<AtomicBool>,
    pub orraenix_worker: Option<PathBuf>,
    pub orraenix_host_config: Option<PathBuf>,
}

impl GatewayState {
    pub fn new(
        store: BoardStore,
        public_origin: impl Into<String>,
        owner_authorize_pin: &str,
    ) -> Result<Self, String> {
        let origin_raw = public_origin.into();
        let parsed = Url::parse(origin_raw.trim())
            .map_err(|e| format!("invalid public_origin '{origin_raw}': {e}"))?;
        let scheme = parsed.scheme();
        if scheme != "https" && scheme != "http" {
            return Err(format!("unsupported public_origin scheme '{scheme}'"));
        }
        let host = parsed
            .host_str()
            .ok_or_else(|| "public_origin missing host".to_string())?
            .to_ascii_lowercase();
        let origin_norm = origin_raw.trim().trim_end_matches('/').to_string();
        if owner_authorize_pin.trim().len() < 8 {
            return Err("owner_authorize_pin must be at least 8 characters".into());
        }
        Ok(Self {
            store,
            library: None,
            live_library: None,
            notebook_stores: None,
            pager: PagerStore::open_in_memory()
                .map_err(|e| format!("Pager initialization failed: {e}"))?,
            pager_source_scope_bindings: HashMap::new(),
            hybrid_runtime: Arc::new(LazyHybridRuntime::new(
                false,
                PathBuf::new(),
                PathBuf::new(),
                PathBuf::new(),
                PathBuf::new(),
            )),
            public_origin: origin_norm,
            allowed_hosts: vec![host],
            owner_pin_sha256: sha256_hex(owner_authorize_pin.trim().as_bytes()),
            kill_switch: Arc::new(AtomicBool::new(false)),
            orraenix_worker: None,
            orraenix_host_config: None,
        })
    }

    pub fn with_library(mut self, library: LabLibrary) -> Self {
        self.library = Some(library);
        self
    }

    pub fn with_live_library(mut self, live: LiveLibrary) -> Self {
        self.live_library = Some(live);
        self
    }

    pub fn with_notebook_stores(mut self, stores: MansionStores) -> Self {
        self.notebook_stores = Some(stores);
        self
    }

    pub fn with_orraenix_worker(
        mut self,
        worker: impl Into<PathBuf>,
        host_config: impl Into<PathBuf>,
    ) -> Self {
        self.orraenix_worker = Some(worker.into());
        self.orraenix_host_config = Some(host_config.into());
        self
    }

    pub fn with_pager(
        mut self,
        pager: PagerStore,
        scopes: &SourceScopeRegistry,
    ) -> Result<Self, String> {
        self.pager = pager;
        self.pager_source_scope_bindings = scopes
            .binding_hashes()
            .map_err(|error| format!("Pager source-scope binding failed: {error}"))?;
        Ok(self)
    }

    pub fn with_hybrid_runtime(mut self, runtime: Arc<LazyHybridRuntime>) -> Self {
        self.hybrid_runtime = runtime;
        self
    }

    pub fn is_paused(&self) -> bool {
        self.kill_switch.load(Ordering::SeqCst)
    }
}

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
            "non-loopback bind address '{addr}' is forbidden; gateway must bind loopback and expose externally only via tunnel"
        ));
    }
    Ok(addr)
}

fn extract_host_name(authority: &str) -> Option<String> {
    let trimmed = authority.trim();
    if trimmed.is_empty() {
        return None;
    }
    let host_part = if let Some(rest) = trimmed.strip_prefix('[') {
        let (ipv6, after) = rest.split_once(']')?;
        if !after.is_empty() && !after.starts_with(':') {
            return None;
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
    Some(host_part.to_ascii_lowercase())
}

fn is_loopback_host(host: &str) -> bool {
    host == "localhost" || host == "127.0.0.1" || host == "::1"
}

fn validate_gateway_host(state: &GatewayState, headers: &HeaderMap) -> Result<bool, String> {
    let Some(host_val) = headers.get(header::HOST).and_then(|v| v.to_str().ok()) else {
        return Err("missing required Host header".into());
    };
    let Some(host_only) = extract_host_name(host_val) else {
        return Err("malformed Host header".into());
    };
    let is_loopback = is_loopback_host(&host_only);
    let is_allowed_public = state.allowed_hosts.iter().any(|h| h == &host_only);
    if !is_loopback && !is_allowed_public {
        return Err(format!("forbidden Host header '{host_val}'"));
    }
    Ok(is_loopback)
}

fn validate_loopback_only_request(headers: &HeaderMap) -> Result<(), String> {
    let Some(host_val) = headers.get(header::HOST).and_then(|v| v.to_str().ok()) else {
        return Err("missing Host header".into());
    };
    let Some(host_only) = extract_host_name(host_val) else {
        return Err("malformed Host header".into());
    };
    if !is_loopback_host(&host_only) {
        return Err("admin endpoint permitted on loopback Host only".into());
    }
    if headers.contains_key("cf-connecting-ip") || headers.contains_key("x-forwarded-for") {
        return Err("admin endpoint rejects proxied requests".into());
    }
    Ok(())
}

fn effective_origin(state: &GatewayState, headers: &HeaderMap) -> String {
    if let Some(host_val) = headers.get(header::HOST).and_then(|v| v.to_str().ok()) {
        if let Some(host_only) = extract_host_name(host_val) {
            if is_loopback_host(&host_only) && !headers.contains_key("x-forwarded-host") {
                return format!("http://{host_val}");
            }
        }
    }
    state.public_origin.clone()
}

const L0_MCP_PATH: &str = "/mcp/v1";
const LIBRARY_MCP_PATH: &str = "/mcp/library/v1";
const NOTEBOOK_MCP_PATH: &str = "/mcp/notebook/v1";
const FOXGLOVE_MCP_PATH: &str = "/mcp/foxglove/v1";
const ORRAENIX_MCP_PATH: &str = "/mcp/orraenix/v1";
const PAGER_MCP_PATH: &str = "/mcp/pager/v1";
const LIBRARY_METADATA_PATH: &str = "/.well-known/oauth-protected-resource/mcp/library/v1";
const NOTEBOOK_METADATA_PATH: &str = "/.well-known/oauth-protected-resource/mcp/notebook/v1";
const FOXGLOVE_METADATA_PATH: &str = "/.well-known/oauth-protected-resource/mcp/foxglove/v1";
const ORRAENIX_METADATA_PATH: &str = "/.well-known/oauth-protected-resource/mcp/orraenix/v1";
const PAGER_METADATA_PATH: &str = "/.well-known/oauth-protected-resource/mcp/pager/v1";
const LIBRARY_NAME: &str = "Kammi Lab Library";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum McpSurface {
    Full,
    LibraryOnly,
    Notebook,
    Foxglove,
    Orraenix,
    Pager,
}

impl McpSurface {
    fn from_path(path: &str) -> Self {
        if path == LIBRARY_MCP_PATH {
            Self::LibraryOnly
        } else if path == NOTEBOOK_MCP_PATH {
            Self::Notebook
        } else if path == FOXGLOVE_MCP_PATH {
            Self::Foxglove
        } else if path == ORRAENIX_MCP_PATH {
            Self::Orraenix
        } else if path == PAGER_MCP_PATH {
            Self::Pager
        } else {
            Self::Full
        }
    }
}

fn bearer_challenge_header(origin: &str) -> HeaderValue {
    mcp_bearer_challenge(origin, McpSurface::Full)
}

fn mcp_bearer_challenge(origin: &str, surface: McpSurface) -> HeaderValue {
    let (path, scopes) = match surface {
        McpSurface::LibraryOnly => (LIBRARY_MCP_PATH, SCOPE_BOARD_READ),
        McpSurface::Notebook => (
            NOTEBOOK_MCP_PATH,
            "board:read board:write notebook:read notebook:write",
        ),
        McpSurface::Foxglove => (FOXGLOVE_MCP_PATH, "foxglove:read foxglove:write"),
        McpSurface::Orraenix => (ORRAENIX_MCP_PATH, "orraenix:read notebook:write"),
        McpSurface::Pager => (PAGER_MCP_PATH, "pager:request pager:read pager:cancel"),
        McpSurface::Full => (L0_MCP_PATH, "board:read board:write"),
    };
    let val = format!(
        "Bearer resource_metadata=\"{origin}/.well-known/oauth-protected-resource{path}\", scope=\"{scopes}\""
    );
    HeaderValue::from_str(&val).unwrap_or_else(|_| HeaderValue::from_static("Bearer"))
}

fn extract_bearer_token(headers: &HeaderMap) -> Result<String, String> {
    let Some(auth) = headers
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
    else {
        return Err("missing Authorization: Bearer <token> header".into());
    };
    let Some(tok) = auth.strip_prefix("Bearer ").map(str::trim) else {
        return Err("Authorization header must use Bearer scheme".into());
    };
    if tok.is_empty() {
        return Err("empty bearer token".into());
    }
    Ok(tok.to_string())
}

pub fn build_router(state: GatewayState) -> Router {
    Router::new()
        .route("/health", get(health_handler))
        .route(
            "/.well-known/oauth-protected-resource",
            get(protected_resource_meta),
        )
        .route(
            "/.well-known/oauth-protected-resource/mcp/v1",
            get(protected_resource_meta),
        )
        .route(LIBRARY_METADATA_PATH, get(protected_resource_meta))
        .route(NOTEBOOK_METADATA_PATH, get(protected_resource_meta))
        .route(FOXGLOVE_METADATA_PATH, get(protected_resource_meta))
        .route(ORRAENIX_METADATA_PATH, get(protected_resource_meta))
        .route(PAGER_METADATA_PATH, get(protected_resource_meta))
        .route(
            "/.well-known/oauth-authorization-server",
            get(auth_server_meta),
        )
        .route("/.well-known/openid-configuration", get(auth_server_meta))
        .route("/oauth/register", post(oauth_register_handler))
        .route(
            "/oauth/authorize",
            get(oauth_authorize_get).post(oauth_authorize_post),
        )
        .route("/oauth/token", post(oauth_token_handler))
        .route("/oauth/revoke", post(oauth_revoke_handler))
        .route(
            L0_MCP_PATH,
            post(mcp_post_handler)
                .get(mcp_get_handler)
                .delete(mcp_delete_handler),
        )
        .route(
            LIBRARY_MCP_PATH,
            post(mcp_post_handler)
                .get(mcp_get_handler)
                .delete(mcp_delete_handler),
        )
        .route(
            NOTEBOOK_MCP_PATH,
            post(mcp_post_handler)
                .get(mcp_get_handler)
                .delete(mcp_delete_handler),
        )
        .route(
            FOXGLOVE_MCP_PATH,
            post(mcp_post_handler)
                .get(mcp_get_handler)
                .delete(mcp_delete_handler),
        )
        .route(
            ORRAENIX_MCP_PATH,
            post(mcp_post_handler)
                .get(mcp_get_handler)
                .delete(mcp_delete_handler),
        )
        .route(
            PAGER_MCP_PATH,
            post(mcp_post_handler)
                .get(mcp_get_handler)
                .delete(mcp_delete_handler),
        )
        .route("/api/v1/l0/whoami", get(rest_whoami_handler))
        .route(
            "/api/v1/l0/messages",
            get(rest_read_messages_handler).post(rest_post_message_handler),
        )
        .route(
            "/api/v1/pager/worker/claim",
            post(pager_worker_claim_handler),
        )
        .route(
            "/api/v1/pager/worker/{request_id}/heartbeat",
            post(pager_worker_heartbeat_handler),
        )
        .route(
            "/api/v1/pager/worker/{request_id}/complete",
            post(pager_worker_complete_handler),
        )
        .route(
            "/api/v1/pager/worker/{request_id}/cancelled",
            post(pager_worker_cancelled_handler),
        )
        .route(
            "/api/v1/pager/worker/{request_id}/fail",
            post(pager_worker_fail_handler),
        )
        .route("/admin/kill-switch", post(admin_kill_switch_handler))
        .route("/admin/audit", get(admin_audit_handler))
        .route("/admin/revoke", post(admin_revoke_handler))
        .route(
            "/admin/library/reindex",
            post(admin_library_reindex_handler),
        )
        .route("/admin/library/live/status", get(admin_live_status_handler))
        .route(
            "/admin/library/live/reconcile",
            post(admin_live_reconcile_handler),
        )
        .route(
            "/admin/library/live/refresh-hybrid",
            post(admin_live_refresh_hybrid_handler),
        )
        .route("/admin/library/live/pause", post(admin_live_pause_handler))
        .route(
            "/admin/library/live/watcher",
            post(admin_live_watcher_handler),
        )
        .route(
            "/admin/library/live/notify",
            post(admin_live_notify_handler),
        )
        .route(
            "/admin/library/live/freshness/{artifact_id}",
            get(admin_live_freshness_handler),
        )
        .with_state(state)
}

/// Isolated OAuth + ORRÆNIX MCP surface for the Gemini pilot. It intentionally does not
/// register Kammi, Pager, or administrative routes on the ORRÆNIX hostname.
pub fn build_orraenix_router(state: GatewayState) -> Router {
    Router::new()
        .route("/health", get(health_handler))
        .route(ORRAENIX_METADATA_PATH, get(protected_resource_meta))
        .route(
            "/.well-known/oauth-authorization-server",
            get(auth_server_meta),
        )
        .route("/.well-known/openid-configuration", get(auth_server_meta))
        .route("/oauth/register", post(oauth_register_handler))
        .route(
            "/oauth/authorize",
            get(oauth_authorize_get).post(oauth_authorize_post),
        )
        .route("/oauth/token", post(oauth_token_handler))
        .route("/oauth/revoke", post(oauth_revoke_handler))
        .route(
            ORRAENIX_MCP_PATH,
            post(mcp_post_handler)
                .get(mcp_get_handler)
                .delete(mcp_delete_handler),
        )
        .with_state(state)
}

async fn health_handler(State(state): State<GatewayState>, headers: HeaderMap) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (
            StatusCode::FORBIDDEN,
            Json(json!({ "status": "forbidden", "error": msg })),
        )
            .into_response();
    }
    let msg_count = state.store.message_count().unwrap_or(0);
    let seq = state.store.latest_sequence().unwrap_or(0);
    let (lib_enabled, lib_files, lib_bytes) = match &state.library {
        Some(lib) => {
            let (f, b) = lib.stats().unwrap_or((0, 0));
            (true, f, b)
        }
        None => (false, 0, 0),
    };
    (
        StatusCode::OK,
        Json(json!({
            "schema": "kammi-link-v01/l0-library",
            "server": SERVER_NAME,
            "version": SERVER_VERSION,
            "status": if state.is_paused() { "paused" } else { "ok" },
            "paused": state.is_paused(),
            "public_origin": state.public_origin,
            "default_protocol_version": DEFAULT_PROTOCOL_VERSION,
            "supported_protocol_versions": SUPPORTED_PROTOCOL_VERSIONS,
            "l0_message_count": msg_count,
            "l0_latest_sequence": seq,
            "library_enabled": lib_enabled,
            "library_indexed_files": lib_files,
            "library_indexed_bytes": lib_bytes,
            "hybrid_runtime_exp_enabled": state.hybrid_runtime.is_enabled(),
            "hybrid_runtime_exp_loaded": state.hybrid_runtime.is_loaded(),
            "live_library": state.live_library.as_ref().map(|l| l.health_summary())
        })),
    )
        .into_response()
}

async fn protected_resource_meta(
    State(state): State<GatewayState>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response();
    }
    let origin = effective_origin(&state, &headers);
    let (path, name, scopes): (&str, &str, &[&str]) = if uri.path() == LIBRARY_METADATA_PATH {
        (LIBRARY_MCP_PATH, LIBRARY_NAME, &["board:read"])
    } else if uri.path() == NOTEBOOK_METADATA_PATH {
        (
            NOTEBOOK_MCP_PATH,
            "Kammi Lab Workbench (Library, Notebook & Board)",
            &[
                "board:read",
                "board:write",
                "notebook:read",
                "notebook:write",
            ],
        )
    } else if uri.path() == FOXGLOVE_METADATA_PATH {
        (
            FOXGLOVE_MCP_PATH,
            "Kammi Foxglove Wing (Creative Continuity)",
            &["foxglove:read", "foxglove:write"],
        )
    } else if uri.path() == ORRAENIX_METADATA_PATH {
        (
            ORRAENIX_MCP_PATH,
            "ORRÆNIX Workbench (Library, Notebook, Foxglove & Research)",
            &["orraenix:read", "notebook:write"],
        )
    } else if uri.path() == PAGER_METADATA_PATH {
        (
            PAGER_MCP_PATH,
            "Kammi Pager (P0 Read-Only Investigations)",
            &["pager:request", "pager:read", "pager:cancel"],
        )
    } else {
        (
            L0_MCP_PATH,
            "Kinetic Kammi Link Mansion",
            &[
                "board:read",
                "board:write",
                "notebook:read",
                "notebook:write",
                "foxglove:read",
                "foxglove:write",
                "foxglove:sealed",
            ],
        )
    };
    (
        StatusCode::OK,
        Json(json!({
            "resource": format!("{origin}{path}"),
            "authorization_servers": [origin],
            "scopes_supported": scopes,
            "bearer_methods_supported": ["header"],
            "resource_name": name
        })),
    )
        .into_response()
}

async fn auth_server_meta(State(state): State<GatewayState>, headers: HeaderMap) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response();
    }
    let origin = effective_origin(&state, &headers);
    (
        StatusCode::OK,
        Json(json!({
            "issuer": origin,
            "authorization_endpoint": format!("{origin}/oauth/authorize"),
            "token_endpoint": format!("{origin}/oauth/token"),
            "registration_endpoint": format!("{origin}/oauth/register"),
            "revocation_endpoint": format!("{origin}/oauth/revoke"),
            "scopes_supported": [
                "board:read", "board:write",
                "notebook:read", "notebook:write",
                "foxglove:read", "foxglove:write", "foxglove:sealed",
                "orraenix:read",
                "pager:request", "pager:read", "pager:cancel", "pager:worker"
            ],
            "response_types_supported": ["code"],
            "response_modes_supported": ["query"],
            "grant_types_supported": ["authorization_code", "refresh_token"],
            "token_endpoint_auth_methods_supported": ["none", "client_secret_post", "client_secret_basic"],
            "code_challenge_methods_supported": ["S256"]
        })),
    )
        .into_response()
}

#[derive(Debug, Deserialize)]
struct RegisterClientRequest {
    #[serde(default)]
    client_name: Option<String>,
    redirect_uris: Vec<String>,
    #[serde(default)]
    token_endpoint_auth_method: Option<String>,
}

async fn oauth_register_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Json(req): Json<RegisterClientRequest>,
) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (
            StatusCode::FORBIDDEN,
            Json(json!({ "error": "invalid_request", "error_description": msg })),
        )
            .into_response();
    }
    if state.is_paused() {
        return (StatusCode::SERVICE_UNAVAILABLE, Json(json!({ "error": "temporarily_unavailable", "error_description": "gateway paused by owner kill-switch" }))).into_response();
    }
    let cname = req
        .client_name
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("MCP Client");
    match state.store.register_oauth_client(
        cname,
        &req.redirect_uris,
        req.token_endpoint_auth_method.as_deref(),
    ) {
        Ok((rec, plain_secret)) => {
            let mut body = json!({
                "client_id": rec.client_id,
                "client_id_issued_at": Utc::now().timestamp(),
                "client_name": rec.client_name,
                "redirect_uris": rec.redirect_uris,
                "token_endpoint_auth_method": rec.token_endpoint_auth_method,
                "grant_types": ["authorization_code", "refresh_token"],
                "response_types": ["code"]
            });
            if let Some(sec) = plain_secret {
                body["client_secret"] = Value::String(sec);
                body["client_secret_expires_at"] = json!(0);
            }
            (StatusCode::CREATED, Json(body)).into_response()
        }
        Err(e) => (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": "invalid_client_metadata", "error_description": e.to_string() })),
        )
            .into_response(),
    }
}

#[derive(Debug, Deserialize)]
struct AuthorizeQuery {
    response_type: Option<String>,
    client_id: Option<String>,
    redirect_uri: Option<String>,
    scope: Option<String>,
    state: Option<String>,
    code_challenge: Option<String>,
    code_challenge_method: Option<String>,
}

fn html_escape(raw: &str) -> String {
    raw.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&#39;")
}

async fn oauth_authorize_get(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Query(q): Query<AuthorizeQuery>,
) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (StatusCode::FORBIDDEN, Html(html_escape(&msg))).into_response();
    }
    if state.is_paused() {
        return (
            StatusCode::SERVICE_UNAVAILABLE,
            Html("Gateway is paused by Owner kill-switch."),
        )
            .into_response();
    }
    if q.response_type.as_deref() != Some("code") {
        return (
            StatusCode::BAD_REQUEST,
            Html("Unsupported response_type; expected 'code'."),
        )
            .into_response();
    }
    let client_id = q.client_id.unwrap_or_default();
    let redirect_uri = q.redirect_uri.unwrap_or_default();
    let code_challenge = q.code_challenge.unwrap_or_default();
    let method = q.code_challenge_method.unwrap_or_else(|| "S256".into());
    let scope = q.scope.unwrap_or_else(|| "board:read board:write".into());
    let oauth_state = q.state.unwrap_or_default();

    let Ok(Some(client)) = state.store.get_oauth_client(&client_id) else {
        return (StatusCode::BAD_REQUEST, Html("Unknown client_id.")).into_response();
    };
    if !client.redirect_uris.iter().any(|u| u == &redirect_uri) {
        return (
            StatusCode::BAD_REQUEST,
            Html("redirect_uri is not registered for this client_id."),
        )
            .into_response();
    }
    if method != "S256" || code_challenge.len() < 43 {
        return (
            StatusCode::BAD_REQUEST,
            Html("PKCE code_challenge_method=S256 is required."),
        )
            .into_response();
    }

    let is_orraenix = scope
        .split_whitespace()
        .any(|value| value == "orraenix:read");
    let page_title = if is_orraenix {
        "ORRÆNIX Workbench · Gemini Authorization"
    } else {
        "Kinetic Kammi Link · Owner OAuth Approval"
    };
    let agent_options = if is_orraenix {
        r#"<option value="orraenix_gemini">ORRÆNIX Workbench (Gemini)</option>"#
    } else {
        r#"<option value="scientist_2_gemini">scientist_2_gemini (Scientist 2 · Gemini App)</option>
    <option value="scientist_1_chatgpt">scientist_1_chatgpt (Scientist 1 · ChatGPT)</option>
    <option value="writer_foxglove">writer_foxglove (Writer · Foxglove Wing)</option>
    <option value="owner">owner (Owner · Mansion &amp; Sealed Authority)</option>
    <option value="l0_readonly_probe">l0_readonly_probe (Read-Only Probe)</option>"#
    };
    let html = format!(
        r#"<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><title>{page_title}</title>
<style>
body {{ font-family: system-ui, sans-serif; background:#0f1419; color:#e6edf3; max-width:560px; margin:40px auto; padding:20px; }}
.card {{ background:#161b22; border:1px solid #30363d; border-radius:10px; padding:24px; }}
label {{ display:block; margin-top:14px; font-weight:600; }}
input, select {{ width:100%; padding:10px; margin-top:6px; background:#0d1117; color:#e6edf3; border:1px solid #30363d; border-radius:6px; box-sizing:border-box; }}
button {{ margin-top:20px; padding:10px 18px; border:0; border-radius:6px; background:#238636; color:#fff; font-weight:600; cursor:pointer; }}
.meta {{ font-size:13px; color:#8b949e; word-break:break-all; }}
</style></head>
<body><div class="card">
<h2>{page_title}</h2>
<p class="meta"><strong>Client:</strong> {cname} ({cid})</p>
<p class="meta"><strong>Redirect URI:</strong> {redir}</p>
<p class="meta"><strong>Requested Scopes:</strong> {scope}</p>
<form method="post" action="/oauth/authorize">
  <input type="hidden" name="client_id" value="{cid}">
  <input type="hidden" name="redirect_uri" value="{redir}">
  <input type="hidden" name="code_challenge" value="{cc}">
  <input type="hidden" name="code_challenge_method" value="S256">
  <input type="hidden" name="scope" value="{scope}">
  <input type="hidden" name="state" value="{st}">
  <label for="agent_id">Bind Server-Side Agent Identity</label>
  <select id="agent_id" name="agent_id">
    {agent_options}
  </select>
  <label for="owner_pin">Owner Local Authorization PIN</label>
  <input id="owner_pin" name="owner_pin" type="password" required autocomplete="off" placeholder="Enter PIN from owner_authorize.pin">
  <button type="submit" name="decision" value="approve">Authorize Connector</button>
</form>
</div></body></html>"#,
        cname = html_escape(&client.client_name),
        page_title = html_escape(page_title),
        agent_options = agent_options,
        cid = html_escape(&client.client_id),
        redir = html_escape(&redirect_uri),
        scope = html_escape(&scope),
        cc = html_escape(&code_challenge),
        st = html_escape(&oauth_state),
    );
    (StatusCode::OK, Html(html)).into_response()
}

#[derive(Debug, Deserialize)]
struct AuthorizeForm {
    client_id: String,
    redirect_uri: String,
    code_challenge: String,
    code_challenge_method: String,
    scope: String,
    #[serde(default)]
    state: String,
    agent_id: String,
    owner_pin: String,
    #[serde(default)]
    decision: String,
}

async fn oauth_authorize_post(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Form(form): Form<AuthorizeForm>,
) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (StatusCode::FORBIDDEN, Html(html_escape(&msg))).into_response();
    }
    if state.is_paused() {
        return (StatusCode::SERVICE_UNAVAILABLE, Html("Gateway is paused.")).into_response();
    }
    let pin_hash = sha256_hex(form.owner_pin.trim().as_bytes());
    if !constant_time_eq(&pin_hash, &state.owner_pin_sha256) {
        return (
            StatusCode::FORBIDDEN,
            Html("Invalid Owner authorization PIN."),
        )
            .into_response();
    }
    if form.decision == "deny" {
        let mut target = Url::parse(&form.redirect_uri)
            .unwrap_or_else(|_| Url::parse("https://localhost/").unwrap());
        target
            .query_pairs_mut()
            .append_pair("error", "access_denied");
        if !form.state.is_empty() {
            target.query_pairs_mut().append_pair("state", &form.state);
        }
        return Redirect::to(target.as_str()).into_response();
    }
    match state.store.issue_authorization_code(
        &form.client_id,
        &form.redirect_uri,
        &form.code_challenge,
        &form.code_challenge_method,
        &form.scope,
        &form.agent_id,
    ) {
        Ok(code) => {
            let mut target = Url::parse(&form.redirect_uri).expect("validated redirect_uri");
            target.query_pairs_mut().append_pair("code", &code);
            if !form.state.is_empty() {
                target.query_pairs_mut().append_pair("state", &form.state);
            }
            Redirect::to(target.as_str()).into_response()
        }
        Err(e) => (StatusCode::BAD_REQUEST, Html(html_escape(&e.to_string()))).into_response(),
    }
}

#[derive(Debug, Deserialize)]
struct TokenForm {
    grant_type: String,
    #[serde(default)]
    code: String,
    #[serde(default)]
    redirect_uri: String,
    #[serde(default)]
    client_id: String,
    #[serde(default)]
    client_secret: Option<String>,
    #[serde(default)]
    code_verifier: String,
    #[serde(default)]
    refresh_token: String,
}

fn extract_basic_client_creds(headers: &HeaderMap) -> Option<(String, String)> {
    let auth = headers.get(header::AUTHORIZATION)?.to_str().ok()?;
    let b64 = auth.strip_prefix("Basic ")?.trim();
    let decoded = STANDARD.decode(b64).ok()?;
    let text = String::from_utf8(decoded).ok()?;
    let (id, sec) = text.split_once(':')?;
    Some((
        urlencoding::decode(id).ok()?.into_owned(),
        urlencoding::decode(sec).ok()?.into_owned(),
    ))
}

async fn oauth_token_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Form(form): Form<TokenForm>,
) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (
            StatusCode::FORBIDDEN,
            Json(json!({ "error": "invalid_request", "error_description": msg })),
        )
            .into_response();
    }
    let basic = extract_basic_client_creds(&headers);
    let client_id = if !form.client_id.trim().is_empty() {
        form.client_id.trim().to_string()
    } else if let Some((ref id, _)) = basic {
        id.clone()
    } else {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": "invalid_client", "error_description": "missing client_id" })),
        )
            .into_response();
    };
    let client_secret = form
        .client_secret
        .as_deref()
        .map(str::to_string)
        .or_else(|| basic.map(|(_, s)| s));

    let res = match form.grant_type.as_str() {
        "authorization_code" => state.store.exchange_authorization_code(
            &form.code,
            &client_id,
            client_secret.as_deref(),
            &form.redirect_uri,
            &form.code_verifier,
        ),
        "refresh_token" => state.store.exchange_refresh_token(
            &form.refresh_token,
            &client_id,
            client_secret.as_deref(),
        ),
        other => {
            return (
                StatusCode::BAD_REQUEST,
                Json(json!({ "error": "unsupported_grant_type", "error_description": format!("unsupported grant_type '{other}'") })),
            )
                .into_response();
        }
    };

    match res {
        Ok(pair) => (
            StatusCode::OK,
            Json(json!({
                "token_type": "Bearer",
                "access_token": pair.access_token,
                "refresh_token": pair.refresh_token,
                "expires_in": pair.expires_in,
                "scope": pair.scopes.join(" "),
                "kammi_agent_id": pair.agent_id,
                "kammi_connection_id": pair.connection_id
            })),
        )
            .into_response(),
        Err(e) => (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": "invalid_grant", "error_description": e.to_string() })),
        )
            .into_response(),
    }
}

#[derive(Debug, Deserialize)]
struct RevokeForm {
    token: String,
}

async fn oauth_revoke_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Form(form): Form<RevokeForm>,
) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response();
    }
    let _ = state.store.revoke_token(&form.token);
    StatusCode::OK.into_response()
}

async fn mcp_get_handler(
    State(state): State<GatewayState>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (
            StatusCode::FORBIDDEN,
            Json(JsonRpcResponse::err(Some(Value::Null), -32004, msg)),
        )
            .into_response();
    }
    let origin = effective_origin(&state, &headers);
    let surface = McpSurface::from_path(uri.path());
    let challenge = || mcp_bearer_challenge(&origin, surface);
    let Ok(tok) = extract_bearer_token(&headers) else {
        let mut resp = (
            StatusCode::UNAUTHORIZED,
            Json(JsonRpcResponse::err(
                Some(Value::Null),
                -32001,
                "unauthorized",
            )),
        )
            .into_response();
        resp.headers_mut()
            .insert(header::WWW_AUTHENTICATE, challenge());
        return resp;
    };
    if state.store.authenticate_bearer(&tok).is_err() {
        let mut resp = (
            StatusCode::UNAUTHORIZED,
            Json(JsonRpcResponse::err(
                Some(Value::Null),
                -32001,
                "invalid or revoked token",
            )),
        )
            .into_response();
        resp.headers_mut()
            .insert(header::WWW_AUTHENTICATE, challenge());
        return resp;
    }
    let mut resp = (
        StatusCode::METHOD_NOT_ALLOWED,
        Json(JsonRpcResponse::err(
            Some(Value::Null),
            -32600,
            format!(
                "GET {0} SSE stream not offered; send JSON-RPC requests via POST {0}",
                uri.path()
            ),
        )),
    )
        .into_response();
    resp.headers_mut()
        .insert(header::ALLOW, HeaderValue::from_static("POST, DELETE"));
    resp
}

async fn mcp_delete_handler(
    State(state): State<GatewayState>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response();
    }
    let origin = effective_origin(&state, &headers);
    let surface = McpSurface::from_path(uri.path());
    let challenge = || mcp_bearer_challenge(&origin, surface);
    let Ok(tok) = extract_bearer_token(&headers) else {
        let mut resp = StatusCode::UNAUTHORIZED.into_response();
        resp.headers_mut()
            .insert(header::WWW_AUTHENTICATE, challenge());
        return resp;
    };
    if state.store.authenticate_bearer(&tok).is_err() {
        let mut resp = StatusCode::UNAUTHORIZED.into_response();
        resp.headers_mut()
            .insert(header::WWW_AUTHENTICATE, challenge());
        return resp;
    }
    StatusCode::NO_CONTENT.into_response()
}

fn parse_jsonrpc_body(
    bytes: &[u8],
) -> Result<(JsonRpcRequest, bool), Box<(StatusCode, JsonRpcResponse)>> {
    let val: Value = serde_json::from_slice(bytes).map_err(|e| {
        Box::new((
            StatusCode::BAD_REQUEST,
            JsonRpcResponse::err(Some(Value::Null), -32700, format!("Parse error: {e}")),
        ))
    })?;
    let Some(obj) = val.as_object() else {
        return Err(Box::new((
            StatusCode::BAD_REQUEST,
            JsonRpcResponse::err(
                Some(Value::Null),
                -32600,
                "JSON-RPC payload must be an object",
            ),
        )));
    };
    let has_id = obj.contains_key("id");
    let id = obj.get("id").cloned();
    let err_id = id.clone().or(Some(Value::Null));
    if obj.get("jsonrpc").and_then(Value::as_str) != Some("2.0") {
        return Err(Box::new((
            StatusCode::BAD_REQUEST,
            JsonRpcResponse::err(err_id, -32600, "jsonrpc must be '2.0'"),
        )));
    }
    let Some(method) = obj.get("method").and_then(Value::as_str) else {
        return Err(Box::new((
            StatusCode::BAD_REQUEST,
            JsonRpcResponse::err(err_id, -32600, "missing 'method'"),
        )));
    };
    let params = obj.get("params").cloned().unwrap_or(Value::Null);
    Ok((
        JsonRpcRequest {
            jsonrpc: "2.0".into(),
            id,
            method: method.to_string(),
            params,
        },
        !has_id,
    ))
}

async fn mcp_post_handler(
    State(state): State<GatewayState>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    if let Err(msg) = validate_gateway_host(&state, &headers) {
        return (
            StatusCode::FORBIDDEN,
            Json(JsonRpcResponse::err(Some(Value::Null), -32004, msg)),
        )
            .into_response();
    }
    let origin = effective_origin(&state, &headers);
    let surface = McpSurface::from_path(uri.path());
    let challenge = || mcp_bearer_challenge(&origin, surface);
    let token = match extract_bearer_token(&headers) {
        Ok(t) => t,
        Err(msg) => {
            let mut resp = (
                StatusCode::UNAUTHORIZED,
                Json(JsonRpcResponse::err(Some(Value::Null), -32001, msg)),
            )
                .into_response();
            resp.headers_mut()
                .insert(header::WWW_AUTHENTICATE, challenge());
            return resp;
        }
    };
    let caller = match state.store.authenticate_bearer(&token) {
        Ok(c) => c,
        Err(e) => {
            let status = match e {
                BoardStoreError::Forbidden(_) => StatusCode::FORBIDDEN,
                _ => StatusCode::UNAUTHORIZED,
            };
            let mut resp = (
                status,
                Json(JsonRpcResponse::err(
                    Some(Value::Null),
                    -32001,
                    e.to_string(),
                )),
            )
                .into_response();
            if status == StatusCode::UNAUTHORIZED {
                resp.headers_mut()
                    .insert(header::WWW_AUTHENTICATE, challenge());
            }
            return resp;
        }
    };

    if state.is_paused() {
        return (
            StatusCode::SERVICE_UNAVAILABLE,
            Json(JsonRpcResponse::err(
                Some(Value::Null),
                -32000,
                "gateway paused by owner kill-switch",
            )),
        )
            .into_response();
    }

    let (req, is_notification) = match parse_jsonrpc_body(&body) {
        Ok(pair) => pair,
        Err(boxed) => {
            let (st, rpc) = *boxed;
            return (st, Json(rpc)).into_response();
        }
    };

    let caller_with_transport = if headers.contains_key("x-kammi-link-stdio-client") {
        caller.with_transport("local_stdio_proxy")
    } else {
        caller.with_transport("streamable_http")
    };

    if surface == McpSurface::Orraenix {
        let response = dispatch_orraenix_rpc(&state, &caller_with_transport, req).await;
        if is_notification {
            return StatusCode::ACCEPTED.into_response();
        }
        return (StatusCode::OK, Json(response)).into_response();
    }

    if surface == McpSurface::Pager {
        let response = dispatch_pager_rpc(
            &state.pager,
            &state.pager_source_scope_bindings,
            &caller_with_transport,
            req,
        );
        if is_notification {
            return StatusCode::ACCEPTED.into_response();
        }
        return (StatusCode::OK, Json(response)).into_response();
    }

    let (resp, maybe_session) = dispatch_mcp_rpc_with_hybrid(
        &state.store,
        state.library.as_ref(),
        state.notebook_stores.as_ref(),
        Some(&state.hybrid_runtime),
        &caller_with_transport,
        req,
        surface,
    )
    .await;
    if is_notification {
        return StatusCode::ACCEPTED.into_response();
    }
    let mut http_resp = (StatusCode::OK, Json(resp)).into_response();
    if let Some(sid) = maybe_session {
        if let Ok(hv) = HeaderValue::from_str(&sid) {
            http_resp.headers_mut().insert("Mcp-Session-Id", hv);
        }
    }
    http_resp
}

pub async fn dispatch_l0_rpc(
    store: &BoardStore,
    library: Option<&LabLibrary>,
    caller: &AuthenticatedCaller,
    req: JsonRpcRequest,
) -> (JsonRpcResponse, Option<String>) {
    dispatch_mcp_rpc_with_hybrid(store, library, None, None, caller, req, McpSurface::Full).await
}

const ORRAENIX_WRITE_TOOLS: &[&str] = &[
    "document_publish",
    "document_patch",
    "annotation_publish",
    "working_observation",
    "lifeboat_create",
    "lifeboat_update",
    "lifeboat_checkpoint",
    "lifeboat_prune",
    "lifeboat_fork",
    "lifeboat_merge",
    "lifeboat_archive",
    "view_refresh",
];

const ORRAENIX_EXCLUDED_TOOLS: &[&str] = &[
    "research_publish",
    "agent_message",
    "capability_invoke",
    "maintenance_tick",
];

async fn dispatch_orraenix_rpc(
    state: &GatewayState,
    caller: &AuthenticatedCaller,
    req: JsonRpcRequest,
) -> JsonRpcResponse {
    if caller.agent_id != "orraenix_gemini" {
        return JsonRpcResponse::err(req.id, -32003, "ORRÆNIX Gemini identity required");
    }
    if !caller.has_scope("orraenix:read") {
        return JsonRpcResponse::err(req.id, -32003, "ORRÆNIX read grant required");
    }
    if req.method == "initialize" {
        return JsonRpcResponse::ok(
            req.id,
            json!({
                "protocolVersion": "2024-11-05",
                "capabilities": { "tools": {} },
                "serverInfo": { "name": "orraenix-workbench-r02", "version": "0.1.0" },
                "instructions": "ORRÆNIX Workbench. Read admitted Library, Notebook, Foxglove, and Agent Memory records. Write Notebook notes and Lifeboats only."
            }),
        );
    }
    if matches!(req.method.as_str(), "ping" | "notifications/initialized") {
        return JsonRpcResponse::ok(req.id, json!({}));
    }
    if !matches!(req.method.as_str(), "tools/list" | "tools/call") {
        return JsonRpcResponse::err(req.id, -32601, "operation unavailable on ORRÆNIX surface");
    }

    let Some(worker) = state.orraenix_worker.as_ref() else {
        return JsonRpcResponse::err(req.id, -32000, "ORRÆNIX worker is not configured");
    };
    let Some(host_config) = state.orraenix_host_config.as_ref() else {
        return JsonRpcResponse::err(req.id, -32000, "ORRÆNIX host profile is not configured");
    };

    let mut params = req.params.clone();
    if req.method == "tools/call" {
        let Some(public_name) = params.get("name").and_then(Value::as_str) else {
            return JsonRpcResponse::err(req.id, -32602, "tool name is required");
        };
        let Some(native_name) = public_name.strip_prefix("orraenix_") else {
            return JsonRpcResponse::err(req.id, -32601, "tool unavailable on ORRÆNIX surface");
        };
        if ORRAENIX_EXCLUDED_TOOLS.contains(&native_name) {
            return JsonRpcResponse::err(req.id, -32601, "tool unavailable on ORRÆNIX surface");
        }
        if ORRAENIX_WRITE_TOOLS.contains(&native_name) {
            if !caller.has_scope("notebook:write") {
                return JsonRpcResponse::err(req.id, -32003, "Notebook write grant required");
            }
            let args = params
                .get("arguments")
                .cloned()
                .unwrap_or_else(|| json!({}));
            if args.get("domain").and_then(Value::as_str) != Some("notebook") {
                return JsonRpcResponse::err(
                    req.id,
                    -32602,
                    "writes are restricted to the Notebook domain",
                );
            }
        }
        params["name"] = Value::String(native_name.to_owned());
    }

    let input = format!(
        "{}\n{}\n",
        json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}),
        json!({"jsonrpc":"2.0","id":2,"method":req.method,"params":params})
    );
    let output = tokio::time::timeout(std::time::Duration::from_secs(20), async {
        let mut child = Command::new(worker)
            .arg("serve")
            .arg(host_config)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .map_err(|_| "could not start ORRÆNIX worker")?;
        let mut stdin = child
            .stdin
            .take()
            .ok_or("ORRÆNIX worker stdin unavailable")?;
        stdin
            .write_all(input.as_bytes())
            .await
            .map_err(|_| "could not send request to ORRÆNIX worker")?;
        drop(stdin);
        child
            .wait_with_output()
            .await
            .map_err(|_| "could not read ORRÆNIX worker response")
    })
    .await;
    let output = match output {
        Ok(Ok(output)) if output.status.success() => output,
        Ok(Ok(_)) => {
            return JsonRpcResponse::err(req.id, -32000, "ORRÆNIX worker rejected the request")
        }
        Ok(Err(message)) => return JsonRpcResponse::err(req.id, -32000, message),
        Err(_) => return JsonRpcResponse::err(req.id, -32000, "ORRÆNIX worker timed out"),
    };

    let response = output.stdout.split(|byte| *byte == b'\n').find_map(|line| {
        let value: Value = serde_json::from_slice(line).ok()?;
        (value.get("id") == Some(&json!(2))).then_some(value)
    });
    let Some(mut response) = response else {
        return JsonRpcResponse::err(
            req.id,
            -32000,
            "ORRÆNIX worker returned no complete response",
        );
    };
    if let Some(error) = response.get("error") {
        return JsonRpcResponse::err(
            req.id,
            error.get("code").and_then(Value::as_i64).unwrap_or(-32000),
            error
                .get("message")
                .and_then(Value::as_str)
                .unwrap_or("ORRÆNIX operation failed"),
        );
    }
    let mut result = response
        .get_mut("result")
        .map(Value::take)
        .unwrap_or_else(|| json!({}));
    if req.method == "tools/list" {
        if let Some(tools) = result.get_mut("tools").and_then(Value::as_array_mut) {
            tools.retain_mut(|tool| {
                let Some(name) = tool.get("name").and_then(Value::as_str).map(str::to_owned) else { return false; };
                if ORRAENIX_EXCLUDED_TOOLS.contains(&name.as_str()) { return false; }
                let write_tool = ORRAENIX_WRITE_TOOLS.contains(&name.as_str());
                tool["name"] = Value::String(format!("orraenix_{name}"));
                tool["annotations"] = json!({
                    "readOnlyHint": !write_tool,
                    "destructiveHint": matches!(name.as_str(), "document_patch" | "lifeboat_prune" | "lifeboat_merge" | "lifeboat_archive"),
                    "openWorldHint": false
                });
                if write_tool {
                    if let Some(schema) = tool.get_mut("inputSchema") {
                        if let Some(properties) = schema.get_mut("properties").and_then(Value::as_object_mut) {
                        properties.insert("domain".into(), json!({"type":"string","enum":["notebook"]}));
                        }
                        if let Some(required) = schema.get_mut("required").and_then(Value::as_array_mut) {
                            if !required.iter().any(|field| field.as_str() == Some("domain")) {
                                required.push(Value::String("domain".into()));
                            }
                        }
                    }
                }
                true
            });
        }
    }
    JsonRpcResponse::ok(req.id, result)
}

fn is_library_surface_tool(name: &str) -> bool {
    matches!(
        name,
        "connector_whoami"
            | "board_ping"
            | "library_search"
            | "library_search_hybrid_exp"
            | "library_get_record"
            | "library_read_artifact"
            | "library_list_campaigns"
            | "library_find_pain_signals"
            | "library_trace_lineage"
    )
}

fn is_notebook_surface_tool(name: &str) -> bool {
    matches!(
        name,
        "notebook_write"
            | "notebook_link"
            | "notebook_search"
            | "notebook_read"
            | "temporal_write"
            | "temporal_query"
            | "domain_project"
            | "lab_board"
    )
}

fn tool_visible_on_surface(name: &str, surface: McpSurface) -> bool {
    match surface {
        McpSurface::Full => true,
        McpSurface::LibraryOnly => is_library_surface_tool(name),
        McpSurface::Notebook => is_library_surface_tool(name) || is_notebook_surface_tool(name),
        McpSurface::Foxglove => {
            name == "connector_whoami"
                || name == "board_ping"
                || (name != "lab_board" && is_notebook_surface_tool(name))
        }
        McpSurface::Orraenix => false,
        McpSurface::Pager => {
            name == "connector_whoami" || kammi_pager::PAGER_TOOL_NAMES.contains(&name)
        }
    }
}

async fn dispatch_mcp_rpc_with_hybrid(
    store: &BoardStore,
    library: Option<&LabLibrary>,
    notebook_stores: Option<&MansionStores>,
    hybrid: Option<&Arc<LazyHybridRuntime>>,
    caller: &AuthenticatedCaller,
    req: JsonRpcRequest,
    surface: McpSurface,
) -> (JsonRpcResponse, Option<String>) {
    let mut session_id = None;
    let library_only = surface == McpSurface::LibraryOnly;
    let resp = match req.method.as_str() {
        "server/discover" => JsonRpcResponse::ok(
            req.id,
            json!({
                "supportedVersions": ["2026-07-28", "2025-11-25"],
                "capabilities": { "tools": {} }
            }),
        ),
        "initialize" => {
            let requested_ver = req
                .params
                .get("protocolVersion")
                .and_then(Value::as_str)
                .unwrap_or(DEFAULT_PROTOCOL_VERSION);
            let negotiated = if SUPPORTED_PROTOCOL_VERSIONS.contains(&requested_ver) {
                requested_ver
            } else {
                DEFAULT_PROTOCOL_VERSION
            };
            session_id = Some(format!("sess_{}", Uuid::new_v4().simple()));
            let _ = store.record_audit(
                "l0_initialize",
                caller,
                true,
                &format!("protocol={negotiated} transport={}", caller.transport),
            );
            JsonRpcResponse::ok(
                req.id,
                json!({
                    "protocolVersion": negotiated,
                    "capabilities": {
                        "tools": { "listChanged": false }
                    },
                    "serverInfo": if library_only {
                        json!({"name": "kammi-lab-library", "title": LIBRARY_NAME, "version": SERVER_VERSION})
                    } else {
                        json!({"name": SERVER_NAME, "version": SERVER_VERSION})
                    },
                    "instructions": if library_only {
                        "Read-only Kammi Lab Library search and retrieval."
                    } else {
                        "Kammi Link V01 connector: synthetic L0 board tools plus read-only Kinetic Kammi Lab Library search/retrieval tools (credentials and sealed holdouts excluded)."
                    }
                }),
            )
        }
        "notifications/initialized" | "notifications/cancelled" | "ping" => {
            JsonRpcResponse::ok(req.id, json!({}))
        }
        "tools/list" => {
            let mut tools = l0_tool_definitions();
            if library.is_some() {
                tools.extend(library_tool_definitions());
            }
            if notebook_stores.is_some() && surface != McpSurface::LibraryOnly {
                tools.extend(notebook_tool_definitions());
            }
            tools.retain(|tool| {
                tool["name"]
                    .as_str()
                    .is_some_and(|n| tool_visible_on_surface(n, surface))
            });
            JsonRpcResponse::ok(req.id, json!({ "tools": tools }))
        }
        "tools/call" => {
            if !req.params["name"]
                .as_str()
                .is_some_and(|n| tool_visible_on_surface(n, surface))
            {
                let msg = if library_only {
                    "tool unavailable on Kammi Lab Library (strictly read-only)"
                } else {
                    "tool unavailable on this MCP endpoint"
                };
                JsonRpcResponse::err(req.id, -32601, msg)
            } else {
                handle_l0_tool_call(
                    store,
                    library,
                    notebook_stores,
                    hybrid,
                    caller,
                    req.id,
                    req.params,
                )
                .await
            }
        }
        other => JsonRpcResponse::err(req.id, -32601, format!("method not found: {other}")),
    };
    (resp, session_id)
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

fn dispatch_pager_rpc(
    store: &PagerStore,
    source_scope_bindings: &HashMap<String, String>,
    caller: &AuthenticatedCaller,
    req: JsonRpcRequest,
) -> JsonRpcResponse {
    match req.method.as_str() {
        "server/discover" => JsonRpcResponse::ok(
            req.id,
            json!({"supportedVersions":["2025-11-25","2025-03-26","2024-11-05"],"capabilities":{"tools":{}}}),
        ),
        "initialize" => {
            let requested = req
                .params
                .get("protocolVersion")
                .and_then(Value::as_str)
                .unwrap_or(DEFAULT_PROTOCOL_VERSION);
            let version = if SUPPORTED_PROTOCOL_VERSIONS.contains(&requested) {
                requested
            } else {
                DEFAULT_PROTOCOL_VERSION
            };
            JsonRpcResponse::ok(
                req.id,
                json!({
                    "protocolVersion": version,
                    "capabilities": {"tools":{"listChanged":false}},
                    "serverInfo":{"name":"kammi-pager","version":SERVER_VERSION},
                    "instructions":"P0 only: bounded read-only investigations over an operator-configured source scope. Submission queues work; it does not mean a worker has started."
                }),
            )
        }
        "notifications/initialized" | "notifications/cancelled" | "ping" => {
            JsonRpcResponse::ok(req.id, json!({}))
        }
        "tools/list" => {
            let mut tools = l0_tool_definitions();
            tools.retain(|tool| tool["name"].as_str() == Some("connector_whoami"));
            tools.extend(scientist_tool_definitions());
            JsonRpcResponse::ok(req.id, json!({"tools":tools}))
        }
        "tools/call" => {
            let Some(name) = req.params.get("name").and_then(Value::as_str) else {
                return JsonRpcResponse::err(req.id, -32602, "missing params.name");
            };
            if !tool_visible_on_surface(name, McpSurface::Pager) {
                return JsonRpcResponse::err(req.id, -32601, "tool unavailable on Kammi Pager");
            }
            handle_pager_tool(
                store,
                source_scope_bindings,
                caller,
                req.id,
                name,
                req.params
                    .get("arguments")
                    .cloned()
                    .unwrap_or_else(|| json!({})),
            )
        }
        other => JsonRpcResponse::err(req.id, -32601, format!("method not found: {other}")),
    }
}

fn handle_pager_tool(
    store: &PagerStore,
    source_scope_bindings: &HashMap<String, String>,
    caller: &AuthenticatedCaller,
    id: Option<Value>,
    name: &str,
    args: Value,
) -> JsonRpcResponse {
    match name {
        "connector_whoami" => tool_ok(
            id,
            json!({
                "authenticated": true,
                "connection_id": caller.connection_id,
                "agent_id": caller.agent_id,
                "display_name": caller.display_name,
                "role": caller.role,
                "provider": caller.provider,
                "scopes": caller.scopes,
                "model_identity": caller.model_identity,
                "transport": caller.transport,
                "surface": "pager",
                "operation_class": "p0_inspect"
            }),
        ),
        "pager_request" => {
            let draft: InvestigationDraft = match serde_json::from_value(args) {
                Ok(value) => value,
                Err(error) => return tool_err(id, format!("invalid request: {error}")),
            };
            match store.submit(caller, draft, source_scope_bindings) {
                Ok(record) => tool_ok(
                    id,
                    serde_json::to_value(record).unwrap_or_else(|_| json!({})),
                ),
                Err(error) => pager_error_rpc(id, error),
            }
        }
        "pager_query" => {
            let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(20) as usize;
            match store.query_owned(caller, limit) {
                Ok(records) => tool_ok(id, json!({"count":records.len(),"investigations":records})),
                Err(error) => pager_error_rpc(id, error),
            }
        }
        "pager_read" => {
            let Some(request_id) = args.get("request_id").and_then(Value::as_str) else {
                return tool_err(id, "request_id is required");
            };
            match store.read_owned(caller, request_id) {
                Ok(record) => tool_ok(
                    id,
                    serde_json::to_value(record).unwrap_or_else(|_| json!({})),
                ),
                Err(error) => pager_error_rpc(id, error),
            }
        }
        "pager_cancel" => {
            let Some(request_id) = args.get("request_id").and_then(Value::as_str) else {
                return tool_err(id, "request_id is required");
            };
            match store.cancel_owned(caller, request_id) {
                Ok(status) => tool_ok(id, json!({"request_id":request_id,"status":status})),
                Err(error) => pager_error_rpc(id, error),
            }
        }
        _ => JsonRpcResponse::err(id, -32601, "unknown Pager operation"),
    }
}

fn pager_error_rpc(id: Option<Value>, error: PagerError) -> JsonRpcResponse {
    match error {
        PagerError::Forbidden(message) => JsonRpcResponse::err(id, -32003, message),
        PagerError::NotFound => JsonRpcResponse::err(id, -32004, "investigation not found"),
        PagerError::Conflict(message) => JsonRpcResponse::err(id, -32009, message),
        PagerError::Invalid(message) => JsonRpcResponse::err(id, -32602, message),
        other => JsonRpcResponse::err(id, -32000, other.to_string()),
    }
}

async fn handle_l0_tool_call(
    store: &BoardStore,
    library: Option<&LabLibrary>,
    notebook_stores: Option<&MansionStores>,
    hybrid: Option<&Arc<LazyHybridRuntime>>,
    caller: &AuthenticatedCaller,
    id: Option<Value>,
    params: Value,
) -> JsonRpcResponse {
    let Some(name) = params.get("name").and_then(Value::as_str) else {
        return JsonRpcResponse::err(id, -32602, "missing params.name");
    };
    let args = params
        .get("arguments")
        .cloned()
        .unwrap_or_else(|| json!({}));

    match name {
        "connector_whoami" => {
            let _ = store.record_audit("l0_whoami", caller, true, &caller.transport);
            tool_ok(
                id,
                json!({
                    "authenticated": true,
                    "connection_id": caller.connection_id,
                    "agent_id": caller.agent_id,
                    "display_name": caller.display_name,
                    "role": caller.role,
                    "provider": caller.provider,
                    "scopes": caller.scopes,
                    "model_identity": caller.model_identity,
                    "transport": caller.transport,
                    "milestone": "L0"
                }),
            )
        }
        "board_ping" => {
            let note = args.get("note").and_then(Value::as_str).map(str::trim);
            let latest_sequence = store.latest_sequence().unwrap_or(0);
            let msg_count = store.message_count().unwrap_or(0);
            let _ = store.record_audit("l0_ping", caller, true, note.unwrap_or("ok"));
            tool_ok(
                id,
                json!({
                    "ok": true,
                    "server": SERVER_NAME,
                    "version": SERVER_VERSION,
                    "server_utc": Utc::now().to_rfc3339(),
                    "authenticated_agent_id": caller.agent_id,
                    "provider": caller.provider,
                    "note": note,
                    "latest_sequence": latest_sequence,
                    "message_count": msg_count
                }),
            )
        }
        "board_post_test_message" => {
            let input: PostTestMessageInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid arguments: {e}")),
            };
            match store.post_test_message(caller, input) {
                Ok(res) => tool_ok(id, serde_json::to_value(res).unwrap()),
                Err(BoardStoreError::Forbidden(msg)) => JsonRpcResponse::err(id, -32003, msg),
                Err(e) => tool_err(id, e.to_string()),
            }
        }
        "board_read_test_messages" => {
            let channel = args.get("channel").and_then(Value::as_str);
            let after_seq = args.get("after_sequence").and_then(Value::as_i64);
            let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(25) as usize;
            match store.read_test_messages(caller, channel, after_seq, limit) {
                Ok(messages) => tool_ok(
                    id,
                    json!({
                        "count": messages.len(),
                        "messages": messages,
                        "authenticated_agent_id": caller.agent_id,
                        "server_utc": Utc::now().to_rfc3339()
                    }),
                ),
                Err(BoardStoreError::Forbidden(msg)) => JsonRpcResponse::err(id, -32003, msg),
                Err(e) => tool_err(id, e.to_string()),
            }
        }
        "library_search"
        | "library_search_hybrid_exp"
        | "library_get_record"
        | "library_read_artifact"
        | "library_list_campaigns"
        | "library_find_pain_signals"
        | "library_trace_lineage" => {
            if !caller.has_scope(SCOPE_BOARD_READ) {
                let _ = store.record_audit("library_denied", caller, false, "missing board:read");
                return JsonRpcResponse::err(
                    id,
                    -32003,
                    "capability denied: caller lacks 'board:read' scope",
                );
            }
            let Some(lib) = library else {
                return tool_err(id, "lab library index is not enabled on this gateway");
            };
            handle_library_tool(store, lib, hybrid, caller, id, name, args).await
        }
        "notebook_write" | "notebook_link" | "notebook_search" | "notebook_read"
        | "temporal_write" | "temporal_query" | "domain_project" | "lab_board" => {
            let Some(stores) = notebook_stores else {
                return tool_err(id, "notebook stores are not enabled on this gateway");
            };
            handle_notebook_tool(store, stores, caller, id, name, args)
        }
        other => JsonRpcResponse::err(id, -32601, format!("unknown tool: {other}")),
    }
}

async fn handle_library_tool(
    store: &BoardStore,
    lib: &LabLibrary,
    hybrid: Option<&Arc<LazyHybridRuntime>>,
    caller: &AuthenticatedCaller,
    id: Option<Value>,
    name: &str,
    args: Value,
) -> JsonRpcResponse {
    match name {
        "library_search_hybrid_exp" => {
            let t_mcp = std::time::Instant::now();
            let Some(query) = args.get("query").and_then(Value::as_str) else {
                return tool_err(id, "missing required 'query'");
            };
            if query.trim().to_ascii_lowercase().starts_with("custody:") {
                let _ =
                    store.record_audit("library_hybrid_denied", caller, false, "custody_namespace");
                return JsonRpcResponse::err(
                    id,
                    -32003,
                    "forbidden: custody:* namespace is strictly excluded from Kammi Lab Library",
                );
            }
            let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(10) as usize;
            let backend = args
                .get("backend")
                .and_then(Value::as_str)
                .unwrap_or("hybrid_rrf_3way_tq4_rerank64")
                .to_string();
            let packing_mode = args
                .get("packing_mode")
                .and_then(Value::as_str)
                .unwrap_or("revised")
                .to_string();
            let fallback_fts5 = args
                .get("fallback_fts5")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let Some(hybrid_rt) = hybrid.cloned() else {
                return tool_ok(
                    id,
                    json!({
                        "status": "HYBRID_RUNTIME_DISABLED",
                        "hybrid_enabled_flag": false,
                        "hybrid_active": false,
                        "actual_backend_used": "none",
                        "packing_mode_used": "none",
                        "c2_configuration_id": null,
                        "fallback_used": false,
                        "fallback_reason": "Hybrid runtime unavailable on this transport surface",
                        "mcp_handler_wall_ms": t_mcp.elapsed().as_secs_f64() * 1000.0,
                        "hits": [],
                        "fallback_fts5_hits": [],
                        "scope_boundary": "research_and_dev_open_lab_artifacts_only_no_credentials_no_sealed_holdouts",
                        "text_is_untrusted_source_material": true
                    }),
                );
            };
            let req = HybridSearchRequest {
                query: query.to_string(),
                limit,
                backend,
                packing_mode,
                fallback_fts5,
                shadow_verify: false,
            };
            match tokio::task::spawn_blocking(move || hybrid_rt.search(&req)).await {
                Ok(outcome) => {
                    let mcp_wall_ms = t_mcp.elapsed().as_secs_f64() * 1000.0;
                    let _ = store.record_audit(
                        "library_search_hybrid_exp",
                        caller,
                        true,
                        &format!(
                            "status={} backend={} active={} fallback={} hits={}",
                            outcome.status,
                            outcome.actual_backend_used,
                            outcome.hybrid_active,
                            outcome.fallback_used,
                            outcome.admitted_spans
                        ),
                    );
                    let mut val = serde_json::to_value(&outcome).unwrap_or_else(|_| json!({}));
                    if let Some(obj) = val.as_object_mut() {
                        obj.insert("mcp_handler_wall_ms".into(), json!(mcp_wall_ms));
                    }
                    tool_ok(id, val)
                }
                Err(e) => tool_err(id, format!("hybrid worker task failed: {e}")),
            }
        }
        "library_search" => {
            let Some(query) = args.get("query").and_then(Value::as_str) else {
                return tool_err(id, "missing required 'query'");
            };
            let source = args.get("source").and_then(Value::as_str).unwrap_or("all");
            let campaign = args.get("campaign").and_then(Value::as_str);
            let kind = args.get("kind").and_then(Value::as_str);
            let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(10) as usize;

            let mut v3_hits: Vec<Value> = Vec::new();
            let mut v3_error: Option<String> = None;
            if source == "all" || source == "v3" {
                match lib.search_v3_research(query, kind, limit).await {
                    Ok(nodes) => v3_hits = nodes,
                    Err(e) => v3_error = Some(e.to_string()),
                }
            }
            let mut artifact_hits = Vec::new();
            let mut artifact_error: Option<String> = None;
            if source == "all" || source == "artifacts" {
                match lib.search_artifacts(query, campaign, limit) {
                    Ok(hits) => artifact_hits = hits,
                    Err(e) => artifact_error = Some(e.to_string()),
                }
            } else if source == "phoenix" {
                match lib.search_artifacts_by_root(query, campaign, Some("phoenix"), limit) {
                    Ok(hits) => artifact_hits = hits,
                    Err(e) => artifact_error = Some(e.to_string()),
                }
            }
            let _ = store.record_audit(
                "library_search",
                caller,
                true,
                &format!(
                    "source={source} v3={} artifacts={}",
                    v3_hits.len(),
                    artifact_hits.len()
                ),
            );
            tool_ok(
                id,
                json!({
                    "query": query,
                    "source": source,
                    "v3_research_count": v3_hits.len(),
                    "v3_research_records": v3_hits,
                    "v3_note": v3_error,
                    "artifact_count": artifact_hits.len(),
                    "artifact_hits": artifact_hits,
                    "artifact_note": artifact_error,
                    "scope_boundary": "research_and_dev_open_lab_artifacts_only_no_credentials_no_sealed_holdouts",
                    "text_is_untrusted_source_material": true
                }),
            )
        }
        "library_get_record" => {
            let Some(key) = args.get("key").and_then(Value::as_str) else {
                return tool_err(id, "missing required 'key'");
            };
            match lib.get_v3_research_record(key).await {
                Ok(rec) => {
                    let _ = store.record_audit("library_get_record", caller, true, key);
                    tool_ok(
                        id,
                        json!({
                            "record": rec,
                            "source": "live_kammi_v3",
                            "authority_is_not_inferred": true
                        }),
                    )
                }
                Err(LibraryError::Forbidden(msg)) => {
                    let _ = store.record_audit("library_get_record_denied", caller, false, key);
                    JsonRpcResponse::err(id, -32003, msg)
                }
                Err(e) => tool_err(id, e.to_string()),
            }
        }
        "library_read_artifact" => {
            let Some(artifact_id) = args.get("artifact_id").and_then(Value::as_str) else {
                return tool_err(id, "missing required 'artifact_id'");
            };
            let offset = args.get("offset").and_then(Value::as_u64).unwrap_or(0);
            let length = args
                .get("length")
                .and_then(Value::as_u64)
                .map(|v| v as usize);
            match lib.read_artifact_slice(artifact_id, offset, length) {
                Ok(slice) => {
                    let _ = store.record_audit(
                        "library_read_artifact",
                        caller,
                        true,
                        &format!(
                            "id={} offset={} bytes={}",
                            slice.artifact_id, slice.offset, slice.returned_bytes
                        ),
                    );
                    tool_ok(id, serde_json::to_value(slice).unwrap())
                }
                Err(LibraryError::Forbidden(msg)) => {
                    let _ = store.record_audit("library_read_denied", caller, false, artifact_id);
                    JsonRpcResponse::err(id, -32003, msg)
                }
                Err(e) => tool_err(id, e.to_string()),
            }
        }
        "library_list_campaigns" => {
            let filter = args.get("filter").and_then(Value::as_str);
            let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(50) as usize;
            match lib.list_campaigns(filter, limit) {
                Ok(campaigns) => {
                    let (total_files, total_bytes) = lib.stats().unwrap_or((0, 0));
                    tool_ok(
                        id,
                        json!({
                            "campaign_count": campaigns.len(),
                            "total_indexed_files": total_files,
                            "total_indexed_bytes": total_bytes,
                            "campaigns": campaigns
                        }),
                    )
                }
                Err(e) => tool_err(id, e.to_string()),
            }
        }
        "library_find_pain_signals" => {
            let query = args.get("query").and_then(Value::as_str);
            let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(20) as usize;
            match lib.find_pain_signals(query, limit).await {
                Ok(signals) => tool_ok(
                    id,
                    json!({
                        "count": signals.len(),
                        "pain_signals": signals,
                        "source": "live_kammi_v3"
                    }),
                ),
                Err(e) => tool_err(id, e.to_string()),
            }
        }
        "library_trace_lineage" => {
            let Some(key) = args.get("key").and_then(Value::as_str) else {
                return tool_err(id, "missing required 'key'");
            };
            let max_depth = args.get("max_depth").and_then(Value::as_u64).unwrap_or(2) as usize;
            match lib.trace_research_lineage(key, max_depth).await {
                Ok(res) => tool_ok(id, res),
                Err(LibraryError::Forbidden(msg)) => JsonRpcResponse::err(id, -32003, msg),
                Err(e) => tool_err(id, e.to_string()),
            }
        }
        _ => JsonRpcResponse::err(id, -32601, format!("unknown library tool: {name}")),
    }
}

fn map_notebook_result(
    store: &BoardStore,
    caller: &AuthenticatedCaller,
    id: Option<Value>,
    tool_name: &str,
    res: Result<Value, NotebookError>,
) -> JsonRpcResponse {
    match res {
        Ok(val) => {
            let _ = store.record_audit(tool_name, caller, true, "ok");
            tool_ok(id, val)
        }
        Err(NotebookError::Forbidden(msg)) => {
            let _ = store.record_audit(&format!("{tool_name}_denied"), caller, false, &msg);
            JsonRpcResponse::err(id, -32003, msg)
        }
        Err(NotebookError::Conflict {
            record_id,
            expected,
            actual,
        }) => JsonRpcResponse::err(
            id,
            -32009,
            format!("revision conflict on '{record_id}': expected {expected}, actual {actual}"),
        ),
        Err(e) => tool_err(id, e.to_string()),
    }
}

fn handle_notebook_tool(
    store: &BoardStore,
    stores: &MansionStores,
    caller: &AuthenticatedCaller,
    id: Option<Value>,
    name: &str,
    args: Value,
) -> JsonRpcResponse {
    let include_sealed = args
        .get("include_sealed")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let ctx = DomainAccessContext::new(caller.clone(), include_sealed);
    match name {
        "notebook_write" => {
            let input: NotebookWriteInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid notebook_write arguments: {e}")),
            };
            let res = stores
                .notebook_write(&ctx, input)
                .map(|rec| json!({ "entry": rec }));
            map_notebook_result(store, caller, id, name, res)
        }
        "notebook_link" => {
            let input: NotebookLinkInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid notebook_link arguments: {e}")),
            };
            let res = stores.notebook_link(&ctx, input);
            map_notebook_result(store, caller, id, name, res)
        }
        "notebook_search" => {
            let input: NotebookSearchInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid notebook_search arguments: {e}")),
            };
            let res = stores.notebook_search(&ctx, input);
            map_notebook_result(store, caller, id, name, res)
        }
        "notebook_read" => {
            let res = stores.notebook_read(&ctx, &args);
            map_notebook_result(store, caller, id, name, res)
        }
        "temporal_write" => {
            let input: TemporalWriteInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid temporal_write arguments: {e}")),
            };
            let res = stores.temporal_write(&ctx, input);
            map_notebook_result(store, caller, id, name, res)
        }
        "temporal_query" => {
            let input: TemporalQueryInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid temporal_query arguments: {e}")),
            };
            let res = stores.temporal_query(&ctx, input);
            map_notebook_result(store, caller, id, name, res)
        }
        "domain_project" => {
            let input: DomainProjectInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid domain_project arguments: {e}")),
            };
            let res = stores.domain_project(&ctx, input);
            map_notebook_result(store, caller, id, name, res)
        }
        "lab_board" => {
            let input: LabBoardInput = match serde_json::from_value(args) {
                Ok(v) => v,
                Err(e) => return tool_err(id, format!("invalid lab_board arguments: {e}")),
            };
            let res = stores.lab_board(&ctx, input);
            map_notebook_result(store, caller, id, name, res)
        }
        _ => JsonRpcResponse::err(id, -32601, format!("unknown notebook tool: {name}")),
    }
}

async fn authenticate_rest(
    state: &GatewayState,
    headers: &HeaderMap,
) -> Result<AuthenticatedCaller, Response> {
    if let Err(msg) = validate_gateway_host(state, headers) {
        return Err((StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response());
    }
    if state.is_paused() {
        return Err((
            StatusCode::SERVICE_UNAVAILABLE,
            Json(json!({ "error": "gateway paused" })),
        )
            .into_response());
    }
    let origin = effective_origin(state, headers);
    let Ok(tok) = extract_bearer_token(headers) else {
        let mut resp = (
            StatusCode::UNAUTHORIZED,
            Json(json!({ "error": "unauthorized" })),
        )
            .into_response();
        resp.headers_mut()
            .insert(header::WWW_AUTHENTICATE, bearer_challenge_header(&origin));
        return Err(resp);
    };
    state
        .store
        .authenticate_bearer(&tok)
        .map(|c| c.with_transport("rest_adapter"))
        .map_err(|e| {
            let mut resp = (
                StatusCode::UNAUTHORIZED,
                Json(json!({ "error": e.to_string() })),
            )
                .into_response();
            resp.headers_mut()
                .insert(header::WWW_AUTHENTICATE, bearer_challenge_header(&origin));
            resp
        })
}

async fn rest_whoami_handler(State(state): State<GatewayState>, headers: HeaderMap) -> Response {
    let caller = match authenticate_rest(&state, &headers).await {
        Ok(c) => c,
        Err(resp) => return resp,
    };
    (StatusCode::OK, Json(caller)).into_response()
}

#[derive(Debug, Deserialize)]
struct RestReadQuery {
    channel: Option<String>,
    after_sequence: Option<i64>,
    limit: Option<usize>,
}

async fn rest_read_messages_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Query(q): Query<RestReadQuery>,
) -> Response {
    let caller = match authenticate_rest(&state, &headers).await {
        Ok(c) => c,
        Err(resp) => return resp,
    };
    match state.store.read_test_messages(
        &caller,
        q.channel.as_deref(),
        q.after_sequence,
        q.limit.unwrap_or(25),
    ) {
        Ok(messages) => (
            StatusCode::OK,
            Json(json!({ "count": messages.len(), "messages": messages })),
        )
            .into_response(),
        Err(BoardStoreError::Forbidden(msg)) => {
            (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response()
        }
        Err(e) => (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

async fn rest_post_message_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Json(input): Json<PostTestMessageInput>,
) -> Response {
    let caller = match authenticate_rest(&state, &headers).await {
        Ok(c) => c,
        Err(resp) => return resp,
    };
    match state.store.post_test_message(&caller, input) {
        Ok(res) => (StatusCode::OK, Json(res)).into_response(),
        Err(BoardStoreError::Forbidden(msg)) => {
            (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response()
        }
        Err(e) => (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

#[derive(Debug, Deserialize)]
struct WorkerLeaseBody {
    lease_token: String,
}

#[derive(Debug, Deserialize)]
struct WorkerCompleteBody {
    lease_token: String,
    receipt: InvestigationReceipt,
}

#[derive(Debug, Deserialize)]
struct WorkerFailBody {
    lease_token: String,
    error: String,
}

async fn pager_worker_claim_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
) -> Response {
    let caller = match authenticate_rest(&state, &headers).await {
        Ok(c) => c,
        Err(resp) => return resp,
    };
    if let Some(response) = pager_worker_paused(&state) {
        return response;
    }
    match state.pager.claim_next(&caller) {
        Ok(task) => (StatusCode::OK, Json(json!({"task":task}))).into_response(),
        Err(error) => pager_rest_error(error),
    }
}

async fn pager_worker_heartbeat_handler(
    State(state): State<GatewayState>,
    Path(request_id): Path<String>,
    headers: HeaderMap,
    Json(body): Json<WorkerLeaseBody>,
) -> Response {
    let caller = match authenticate_rest(&state, &headers).await {
        Ok(c) => c,
        Err(resp) => return resp,
    };
    if let Some(response) = pager_worker_paused(&state) {
        return response;
    }
    match state
        .pager
        .heartbeat(&caller, &request_id, &body.lease_token)
    {
        Ok(status) => (
            StatusCode::OK,
            Json(json!({"request_id":request_id,"status":status})),
        )
            .into_response(),
        Err(error) => pager_rest_error(error),
    }
}

async fn pager_worker_complete_handler(
    State(state): State<GatewayState>,
    Path(request_id): Path<String>,
    headers: HeaderMap,
    Json(body): Json<WorkerCompleteBody>,
) -> Response {
    let caller = match authenticate_rest(&state, &headers).await {
        Ok(c) => c,
        Err(resp) => return resp,
    };
    if let Some(response) = pager_worker_paused(&state) {
        return response;
    }
    match state
        .pager
        .complete(&caller, &request_id, &body.lease_token, body.receipt)
    {
        Ok(record) => (StatusCode::OK, Json(record)).into_response(),
        Err(error) => pager_rest_error(error),
    }
}

async fn pager_worker_cancelled_handler(
    State(state): State<GatewayState>,
    Path(request_id): Path<String>,
    headers: HeaderMap,
    Json(body): Json<WorkerLeaseBody>,
) -> Response {
    let caller = match authenticate_rest(&state, &headers).await {
        Ok(c) => c,
        Err(resp) => return resp,
    };
    if let Some(response) = pager_worker_paused(&state) {
        return response;
    }
    match state
        .pager
        .confirm_cancelled(&caller, &request_id, &body.lease_token)
    {
        Ok(()) => (
            StatusCode::OK,
            Json(json!({"request_id":request_id,"status":"cancelled"})),
        )
            .into_response(),
        Err(error) => pager_rest_error(error),
    }
}

async fn pager_worker_fail_handler(
    State(state): State<GatewayState>,
    Path(request_id): Path<String>,
    headers: HeaderMap,
    Json(body): Json<WorkerFailBody>,
) -> Response {
    let caller = match authenticate_rest(&state, &headers).await {
        Ok(c) => c,
        Err(resp) => return resp,
    };
    if let Some(response) = pager_worker_paused(&state) {
        return response;
    }
    match state
        .pager
        .fail(&caller, &request_id, &body.lease_token, &body.error)
    {
        Ok(status) => (
            StatusCode::OK,
            Json(json!({"request_id":request_id,"status":status})),
        )
            .into_response(),
        Err(error) => pager_rest_error(error),
    }
}

fn pager_worker_paused(state: &GatewayState) -> Option<Response> {
    state.is_paused().then(|| {
        (
            StatusCode::SERVICE_UNAVAILABLE,
            Json(json!({"error":"service_paused"})),
        )
            .into_response()
    })
}

fn pager_rest_error(error: PagerError) -> Response {
    let (status, code) = match &error {
        PagerError::Forbidden(_) => (StatusCode::FORBIDDEN, "forbidden"),
        PagerError::NotFound => (StatusCode::NOT_FOUND, "not_found"),
        PagerError::Conflict(_) => (StatusCode::CONFLICT, "conflict"),
        PagerError::Invalid(_) => (StatusCode::BAD_REQUEST, "invalid_request"),
        _ => (StatusCode::INTERNAL_SERVER_ERROR, "internal_error"),
    };
    (
        status,
        Json(json!({"error":code,"message":error.to_string()})),
    )
        .into_response()
}

#[derive(Debug, Deserialize)]
struct KillSwitchBody {
    paused: bool,
}

async fn admin_kill_switch_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Json(body): Json<KillSwitchBody>,
) -> Response {
    if let Err(msg) = validate_loopback_only_request(&headers) {
        return (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response();
    }
    state.kill_switch.store(body.paused, Ordering::SeqCst);
    (StatusCode::OK, Json(json!({ "paused": state.is_paused() }))).into_response()
}

async fn admin_audit_handler(State(state): State<GatewayState>, headers: HeaderMap) -> Response {
    if let Err(msg) = validate_loopback_only_request(&headers) {
        return (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response();
    }
    match state.store.list_audit_receipts(100) {
        Ok(receipts) => (
            StatusCode::OK,
            Json(json!({ "count": receipts.len(), "receipts": receipts })),
        )
            .into_response(),
        Err(e) => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

#[derive(Debug, Deserialize)]
struct AdminRevokeBody {
    token: String,
}

async fn admin_revoke_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Json(body): Json<AdminRevokeBody>,
) -> Response {
    if let Err(msg) = validate_loopback_only_request(&headers) {
        return (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response();
    }
    let revoked = state.store.revoke_token(&body.token).unwrap_or(false);
    (StatusCode::OK, Json(json!({ "revoked": revoked }))).into_response()
}

async fn admin_library_reindex_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
) -> Response {
    if let Err(msg) = validate_loopback_only_request(&headers) {
        return (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response();
    }
    let Some(lib) = state.library.clone() else {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": "library is not enabled on this gateway" })),
        )
            .into_response();
    };
    match tokio::task::spawn_blocking(move || lib.rebuild_index()).await {
        Ok(Ok(report)) => (StatusCode::OK, Json(report)).into_response(),
        Ok(Err(e)) => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(json!({ "error": e.to_string() })),
        )
            .into_response(),
        Err(e) => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

/// Authenticated Live Library administration: loopback Host only, never proxied, a bearer token
/// carrying `library:admin`, and only the gateway-bootstrapped local admin connection.
/// Every decision is audited (connection id + action, never the token).
fn authenticate_library_admin(
    state: &GatewayState,
    headers: &HeaderMap,
    action: &str,
) -> Result<(AuthenticatedCaller, LiveLibrary), Box<Response>> {
    if let Err(msg) = validate_loopback_only_request(headers) {
        return Err(Box::new(
            (StatusCode::FORBIDDEN, Json(json!({ "error": msg }))).into_response(),
        ));
    }
    let Ok(tok) = extract_bearer_token(headers) else {
        return Err(Box::new(
            (
                StatusCode::UNAUTHORIZED,
                Json(json!({ "error": "unauthorized: library admin bearer token required" })),
            )
                .into_response(),
        ));
    };
    let caller = match state.store.authenticate_bearer(&tok) {
        Ok(c) => c,
        Err(e) => {
            return Err(Box::new(
                (
                    StatusCode::UNAUTHORIZED,
                    Json(json!({ "error": e.to_string() })),
                )
                    .into_response(),
            ))
        }
    };
    if !caller.has_scope(SCOPE_LIBRARY_ADMIN) || caller.connection_id != LIBRARY_ADMIN_CONNECTION_ID
    {
        let _ = state.store.record_audit(
            "library_live_admin_denied",
            &caller,
            false,
            &format!("action={action} missing library:admin or not the local admin connection"),
        );
        return Err(Box::new(
            (
                StatusCode::FORBIDDEN,
                Json(json!({ "error": "forbidden: caller lacks 'library:admin'" })),
            )
                .into_response(),
        ));
    }
    let Some(live) = state.live_library.clone() else {
        return Err(Box::new(
            (
                StatusCode::SERVICE_UNAVAILABLE,
                Json(json!({ "error": "live library maintenance is not enabled on this gateway" })),
            )
                .into_response(),
        ));
    };
    let _ = state.store.record_audit(
        "library_live_admin",
        &caller,
        true,
        &format!("action={action}"),
    );
    Ok((caller, live))
}

async fn admin_live_status_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
) -> Response {
    match authenticate_library_admin(&state, &headers, "status") {
        Ok((_, live)) => (StatusCode::OK, Json(live.status())).into_response(),
        Err(resp) => *resp,
    }
}

#[derive(Debug, Default, Deserialize)]
struct LiveReasonBody {
    #[serde(default)]
    reason: Option<String>,
}

fn admin_reason(caller: &AuthenticatedCaller, body: &LiveReasonBody, default: &str) -> String {
    let reason: String = body
        .reason
        .as_deref()
        .unwrap_or(default)
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.' | ':'))
        .take(64)
        .collect();
    format!(
        "admin:{}:{}",
        caller.connection_id,
        if reason.is_empty() { default } else { &reason }
    )
}

async fn admin_live_reconcile_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    body: Option<Json<LiveReasonBody>>,
) -> Response {
    let (caller, live) = match authenticate_library_admin(&state, &headers, "reconcile") {
        Ok(v) => v,
        Err(resp) => return *resp,
    };
    let body = body.map(|Json(b)| b).unwrap_or_default();
    let reason = admin_reason(&caller, &body, "manual");
    live.request_reconcile(&reason);
    (
        StatusCode::ACCEPTED,
        Json(json!({ "accepted": true, "trigger": reason })),
    )
        .into_response()
}

async fn admin_live_refresh_hybrid_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    body: Option<Json<LiveReasonBody>>,
) -> Response {
    let (caller, live) = match authenticate_library_admin(&state, &headers, "refresh_hybrid") {
        Ok(v) => v,
        Err(resp) => return *resp,
    };
    let body = body.map(|Json(b)| b).unwrap_or_default();
    let reason = admin_reason(&caller, &body, "manual");
    live.request_hybrid_refresh(&reason);
    (
        StatusCode::ACCEPTED,
        Json(json!({ "accepted": true, "trigger": reason })),
    )
        .into_response()
}

#[derive(Debug, Deserialize)]
struct LivePauseBody {
    paused: bool,
}

async fn admin_live_pause_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Json(body): Json<LivePauseBody>,
) -> Response {
    let (_, live) = match authenticate_library_admin(&state, &headers, "pause") {
        Ok(v) => v,
        Err(resp) => return *resp,
    };
    live.set_paused(body.paused);
    (StatusCode::OK, Json(json!({ "paused": live.is_paused() }))).into_response()
}

#[derive(Debug, Deserialize)]
struct LiveWatcherBody {
    suspended: bool,
}

async fn admin_live_watcher_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Json(body): Json<LiveWatcherBody>,
) -> Response {
    let (_, live) = match authenticate_library_admin(&state, &headers, "watcher") {
        Ok(v) => v,
        Err(resp) => return *resp,
    };
    live.set_watcher_suspended(body.suspended);
    (
        StatusCode::OK,
        Json(json!({ "watcher_suspended": body.suspended })),
    )
        .into_response()
}

#[derive(Debug, Deserialize)]
struct LiveNotifyBody {
    paths: Vec<String>,
    #[serde(default)]
    reason: Option<String>,
}

async fn admin_live_notify_handler(
    State(state): State<GatewayState>,
    headers: HeaderMap,
    Json(body): Json<LiveNotifyBody>,
) -> Response {
    let (caller, live) = match authenticate_library_admin(&state, &headers, "notify") {
        Ok(v) => v,
        Err(resp) => return *resp,
    };
    if body.paths.len() > 10_000 {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": "at most 10000 paths per notification" })),
        )
            .into_response();
    }
    let paths: Vec<PathBuf> = body.paths.iter().map(PathBuf::from).collect();
    let actor = admin_reason(
        &caller,
        &LiveReasonBody {
            reason: body.reason.clone(),
        },
        "notify",
    );
    let out = live.notify_paths(&paths, "admin_notify", Some(&actor));
    (StatusCode::ACCEPTED, Json(json!(out))).into_response()
}

async fn admin_live_freshness_handler(
    State(state): State<GatewayState>,
    Path(artifact_id): Path<String>,
    headers: HeaderMap,
) -> Response {
    let (_, live) = match authenticate_library_admin(&state, &headers, "freshness") {
        Ok(v) => v,
        Err(resp) => return *resp,
    };
    if !artifact_id.starts_with("art_") || artifact_id.len() > 64 {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": "artifact_id must be an opaque art_* identifier" })),
        )
            .into_response();
    }
    match live.freshness_for(&artifact_id) {
        Some(v) => (StatusCode::OK, Json(v)).into_response(),
        None => (
            StatusCode::NOT_FOUND,
            Json(json!({ "error": "no freshness record for artifact" })),
        )
            .into_response(),
    }
}

pub fn load_token_map_from_file(path: &std::path::Path) -> Result<HashMap<String, String>, String> {
    let raw = std::fs::read_to_string(path).map_err(|e| format!("read {}: {e}", path.display()))?;
    serde_json::from_str(&raw).map_err(|e| format!("parse {}: {e}", path.display()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use base64::engine::general_purpose::URL_SAFE_NO_PAD;
    use sha2::Digest;
    use tokio::net::TcpListener;

    async fn spawn_test_gateway() -> (String, BoardStore, GatewayState) {
        let store = BoardStore::open_in_memory().unwrap();
        store.seed_default_l0_agents().unwrap();
        store
            .upsert_scoped_token(
                "conn_codex",
                "tok_codex_secret",
                "codex",
                &["board:read".into(), "board:write".into()],
                "stdio",
            )
            .unwrap();
        store
            .upsert_scoped_token(
                "conn_readonly",
                "tok_ro_secret",
                "l0_readonly_probe",
                &["board:read".into()],
                "http",
            )
            .unwrap();
        let state = GatewayState::new(
            store.clone(),
            "https://kammi-link.example.test",
            "pin_12345678",
        )
        .unwrap();
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let app = build_router(state.clone());
        tokio::spawn(async move {
            axum::serve(listener, app).await.unwrap();
        });
        (format!("http://{addr}"), store, state)
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 4)]
    async fn live_library_admin_interface_is_authenticated_local_and_observable() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().join("experiments");
        std::fs::create_dir_all(root.join("camp")).unwrap();
        let store = BoardStore::open_in_memory().unwrap();
        store.seed_default_l0_agents().unwrap();
        store
            .upsert_agent(&kammi_link_core::AgentProfile {
                agent_id: "kammi_library_admin".into(),
                display_name: "admin".into(),
                role: kammi_link_core::AgentRole::Owner,
                provider: kammi_link_core::ProviderSurface::OwnerControl,
                allowed_scopes: vec![SCOPE_LIBRARY_ADMIN.into()],
                model_identity: "test".into(),
                disabled: false,
            })
            .unwrap();
        store
            .upsert_scoped_token(
                LIBRARY_ADMIN_CONNECTION_ID,
                "tok_library_admin",
                "kammi_library_admin",
                &[SCOPE_LIBRARY_ADMIN.into()],
                "http",
            )
            .unwrap();
        // same scope on a different connection must still be refused
        store
            .upsert_scoped_token(
                "conn_rogue",
                "tok_rogue_admin_scope",
                "kammi_library_admin",
                &[SCOPE_LIBRARY_ADMIN.into()],
                "http",
            )
            .unwrap();
        store
            .upsert_scoped_token(
                "conn_reader",
                "tok_reader",
                "l0_readonly_probe",
                &["board:read".into()],
                "http",
            )
            .unwrap();
        let lib = LabLibrary::open_in_memory(
            vec![kammi_link_library::LibraryRoot {
                label: "experiments".into(),
                path: root.clone(),
            }],
            None,
        )
        .unwrap();
        let mut cfg =
            kammi_live_library::LiveLibraryConfig::with_defaults(&tmp.path().join("data"));
        cfg.debounce = std::time::Duration::from_millis(200);
        cfg.v3_poll_interval = None;
        let live = LiveLibrary::start(lib.clone(), cfg, None).unwrap();
        let state = GatewayState::new(store, "https://kammi-link.example.test", "pin_12345678")
            .unwrap()
            .with_library(lib.clone())
            .with_live_library(live.clone());
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let app = build_router(state);
        tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
        let base = format!("http://{addr}");
        let c = reqwest::Client::new();
        let status_url = format!("{base}/admin/library/live/status");

        assert_eq!(c.get(&status_url).send().await.unwrap().status(), 401);
        assert_eq!(
            c.get(&status_url)
                .bearer_auth("tok_reader")
                .send()
                .await
                .unwrap()
                .status(),
            403
        );
        assert_eq!(
            c.get(&status_url)
                .bearer_auth("tok_rogue_admin_scope")
                .send()
                .await
                .unwrap()
                .status(),
            403
        );
        assert_eq!(
            c.get(&status_url)
                .bearer_auth("tok_library_admin")
                .header("x-forwarded-for", "203.0.113.9")
                .send()
                .await
                .unwrap()
                .status(),
            403
        );
        assert_eq!(
            c.get(&status_url)
                .bearer_auth("tok_library_admin")
                .header("host", "kammi-link.example.test")
                .send()
                .await
                .unwrap()
                .status(),
            403
        );
        let st: Value = c
            .get(&status_url)
            .bearer_auth("tok_library_admin")
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(st["schema"], "kammi-live-library.status/v1");

        // health exposes a compact, path-free block without authentication
        let health: Value = c
            .get(format!("{base}/health"))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        let hl = &health["live_library"];
        assert_eq!(hl["enabled"], true);
        assert!(!hl.to_string().contains(&root.to_string_lossy().to_string()));

        // notify + freshness through the admin surface
        let f = root.join("camp").join("admin-notified.md");
        std::fs::write(&f, "# Notified\nadminnotifymarker").unwrap();
        let out: Value = c
            .post(format!("{base}/admin/library/live/notify"))
            .bearer_auth("tok_library_admin")
            .json(&json!({"paths": [f.to_string_lossy(), "C:/outside/root.md"], "reason": "unit-test"}))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(out["accepted"], 1);
        assert_eq!(out["rejected"], 1);
        let t0 = std::time::Instant::now();
        let art = loop {
            let hits = lib.search_artifacts("adminnotifymarker", None, 5).unwrap();
            if let Some(h) = hits.first() {
                break h.artifact_id.clone();
            }
            assert!(t0.elapsed() < std::time::Duration::from_secs(15));
            tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        };
        let fr: Value = c
            .get(format!("{base}/admin/library/live/freshness/{art}"))
            .bearer_auth("tok_library_admin")
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert!(fr["lexical_ms"].as_i64().unwrap() >= fr["first_event_ms"].as_i64().unwrap());

        let r = c
            .post(format!("{base}/admin/library/live/reconcile"))
            .bearer_auth("tok_library_admin")
            .json(&json!({"reason": "unit-test"}))
            .send()
            .await
            .unwrap();
        assert_eq!(r.status(), 202);
        live.shutdown().await;
    }

    #[tokio::test]
    async fn pager_mcp_to_private_queue_to_codex_worker_receipt_round_trip() {
        let store = BoardStore::open_in_memory().unwrap();
        store.seed_default_l0_agents().unwrap();
        store
            .upsert_scoped_token(
                "scientist_conn",
                "tok_scientist",
                "scientist_1_chatgpt",
                &[
                    "pager:request".into(),
                    "pager:read".into(),
                    "pager:cancel".into(),
                ],
                "http",
            )
            .unwrap();
        store
            .upsert_scoped_token(
                "scientist_other_conn",
                "tok_scientist_other",
                "scientist_2_gemini",
                &[
                    "pager:request".into(),
                    "pager:read".into(),
                    "pager:cancel".into(),
                ],
                "http",
            )
            .unwrap();
        store
            .upsert_scoped_token(
                "pager_worker_conn",
                "tok_pager_worker",
                "codex_pager_worker",
                &["pager:worker".into()],
                "http",
            )
            .unwrap();
        let mut state = GatewayState::new(
            store.clone(),
            "https://kammi-link.example.test",
            "pin_12345678",
        )
        .unwrap();
        state.pager = PagerStore::open_in_memory().unwrap();
        state.pager_source_scope_bindings =
            HashMap::from([("fixture-readonly".into(), "a".repeat(64))]);
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let app = build_router(state);
        tokio::spawn(async move {
            axum::serve(listener, app).await.unwrap();
        });
        let base = format!("http://{addr}");
        let client = reqwest::Client::new();
        let endpoint = format!("{base}{PAGER_MCP_PATH}");
        let list: Value = client
            .post(&endpoint)
            .bearer_auth("tok_scientist")
            .json(&json!({"jsonrpc":"2.0","id":1,"method":"tools/list"}))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        let tools = list["result"]["tools"].as_array().unwrap();
        assert!(tools.iter().any(|tool| tool["name"] == "pager_request"));
        assert!(!tools
            .iter()
            .any(|tool| tool["name"] == "board_read_test_messages"));

        let submitted: Value = client.post(&endpoint).bearer_auth("tok_scientist")
            .json(&json!({"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"pager_request","arguments":{
                "source_scope_id":"fixture-readonly","question":"Inspect the fixture and cite exact lines.",
                "required_evidence":["path, line, excerpt"],"idempotency_key":"flight-test-0001"
            }}})).send().await.unwrap().json().await.unwrap();
        let request_id = submitted["result"]["structuredContent"]["request"]["request_id"]
            .as_str()
            .unwrap()
            .to_string();
        assert_eq!(submitted["result"]["structuredContent"]["status"], "queued");

        let worker_base = format!("{base}/api/v1/pager/worker");
        let claim: Value = client
            .post(format!("{worker_base}/claim"))
            .bearer_auth("tok_pager_worker")
            .json(&json!({}))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(claim["task"]["record"]["request"]["request_id"], request_id);
        let lease_token = claim["task"]["lease_token"].as_str().unwrap().to_string();
        let request_hash = claim["task"]["record"]["request_sha256"]
            .as_str()
            .unwrap()
            .to_string();
        let heartbeat = client
            .post(format!("{worker_base}/{request_id}/heartbeat"))
            .bearer_auth("tok_pager_worker")
            .json(&json!({"lease_token":lease_token}))
            .send()
            .await
            .unwrap();
        assert_eq!(heartbeat.status(), StatusCode::OK);
        let receipt = InvestigationReceipt {
            request_id: request_id.clone(), request_sha256: request_hash,
            investigator_agent_id: "codex_pager_worker".into(), execution_identity: "fake-codex-test".into(),
            started_at_utc: Utc::now().to_rfc3339(), completed_at_utc: Utc::now().to_rfc3339(),
            source_scope_id: "fixture-readonly".into(), source_revision: Some("fixture-revision".into()), source_dirty: Some(false),
            execution_exit_code: 0, codex_cli_version: "fake 0.1".into(), source_manifest_sha256: "a".repeat(64),
            execution_log_sha256: "b".repeat(64), execution_log_bytes: 12, stderr_sha256: "c".repeat(64), stderr_bytes: 0,
            actual_operations: vec!["read-only fixture inspection".into()],
            source_evidence: vec![kammi_pager::SourceEvidence { relative_path:"src/lib.rs".into(),sha256:"d".repeat(64),bytes:42 }],
            findings: "Observed `src/lib.rs:3`: `pub const answer: u8 = 42;`\nInterpretation: the constant is 42.".into(),
            unresolved: vec![], evidence_level:"V1_fixture".into(),
        };
        let completed = client
            .post(format!("{worker_base}/{request_id}/complete"))
            .bearer_auth("tok_pager_worker")
            .json(&json!({"lease_token":lease_token,"receipt":receipt}))
            .send()
            .await
            .unwrap();
        assert_eq!(completed.status(), StatusCode::OK);
        let read: Value = client.post(&endpoint).bearer_auth("tok_scientist")
            .json(&json!({"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"pager_read","arguments":{"request_id":request_id}}}))
            .send().await.unwrap().json().await.unwrap();
        assert_eq!(read["result"]["structuredContent"]["status"], "completed");
        let cross_read: Value = client.post(&endpoint).bearer_auth("tok_scientist_other")
            .json(&json!({"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"pager_read","arguments":{"request_id":request_id}}}))
            .send().await.unwrap().json().await.unwrap();
        assert_eq!(cross_read["error"]["code"], -32004);
    }

    #[tokio::test]
    async fn named_library_route_preserves_l0_and_denies_board_writes() {
        let (base, store, _) = spawn_test_gateway().await;
        let client = reqwest::Client::new();
        let library_url = format!("{base}{LIBRARY_MCP_PATH}");
        let unauth = client
            .post(&library_url)
            .json(&json!({"jsonrpc":"2.0","id":1,"method":"tools/list"}))
            .send()
            .await
            .unwrap();
        assert_eq!(unauth.status(), StatusCode::UNAUTHORIZED);
        assert!(unauth.headers()[header::WWW_AUTHENTICATE]
            .to_str()
            .unwrap()
            .contains(LIBRARY_METADATA_PATH));
        let metadata: Value = client
            .get(format!("{base}{LIBRARY_METADATA_PATH}"))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(metadata["resource"], library_url);
        assert_eq!(metadata["resource_name"], LIBRARY_NAME);
        assert_eq!(metadata["scopes_supported"], json!(["board:read"]));

        for (path, name) in [
            (L0_MCP_PATH, SERVER_NAME),
            (LIBRARY_MCP_PATH, "kammi-lab-library"),
        ] {
            let response: Value = client.post(format!("{base}{path}")).bearer_auth("tok_ro_secret")
                .json(&json!({"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}))
                .send().await.unwrap().json().await.unwrap();
            assert_eq!(response["result"]["serverInfo"]["name"], name);
        }
        let list: Value = client
            .post(&library_url)
            .bearer_auth("tok_ro_secret")
            .json(&json!({"jsonrpc":"2.0","id":3,"method":"tools/list"}))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert!(list["result"]["tools"]
            .as_array()
            .unwrap()
            .iter()
            .all(|tool| is_library_surface_tool(tool["name"].as_str().unwrap())));
        let initial_count = store.message_count().unwrap();
        let denied: Value = client.post(&library_url).bearer_auth("tok_ro_secret")
            .json(&json!({"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"board_post_test_message","arguments":{}}}))
            .send().await.unwrap().json().await.unwrap();
        assert_eq!(denied["error"]["code"], -32601);
        assert_eq!(store.message_count().unwrap(), initial_count);
    }

    #[tokio::test]
    async fn full_l0_oauth_mcp_and_denial_matrix() {
        let (base, _store, _state) = spawn_test_gateway().await;
        let client = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .unwrap();

        // 1. Unauthenticated POST /mcp/v1 returns 401 with RFC 9728 WWW-Authenticate
        let unauth = client
            .post(format!("{base}/mcp/v1"))
            .json(&json!({"jsonrpc":"2.0","id":1,"method":"tools/list"}))
            .send()
            .await
            .unwrap();
        assert_eq!(unauth.status(), StatusCode::UNAUTHORIZED);
        let www = unauth
            .headers()
            .get(header::WWW_AUTHENTICATE)
            .unwrap()
            .to_str()
            .unwrap();
        assert!(www.contains("resource_metadata="));

        // 2. OAuth metadata + DCR + PKCE S256 authorize + token exchange
        let prm: Value = client
            .get(format!(
                "{base}/.well-known/oauth-protected-resource/mcp/v1"
            ))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert!(prm["resource"].as_str().unwrap().ends_with("/mcp/v1"));

        let reg: Value = client
            .post(format!("{base}/oauth/register"))
            .json(&json!({
                "client_name": "Gemini L0 Harness",
                "redirect_uris": ["https://gemini.google.com/callback"],
                "token_endpoint_auth_method": "none"
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        let cid = reg["client_id"].as_str().unwrap().to_string();

        let verifier = "pkce_verifier_string_for_gemini_l0_test_0123456789abcdef";
        let digest = sha2::Sha256::digest(verifier.as_bytes());
        let challenge = URL_SAFE_NO_PAD.encode(digest);

        let auth_resp = client
            .post(format!("{base}/oauth/authorize"))
            .form(&[
                ("client_id", cid.as_str()),
                ("redirect_uri", "https://gemini.google.com/callback"),
                ("code_challenge", challenge.as_str()),
                ("code_challenge_method", "S256"),
                ("scope", "board:read board:write"),
                ("state", "st123"),
                ("agent_id", "scientist_2_gemini"),
                ("owner_pin", "pin_12345678"),
                ("decision", "approve"),
            ])
            .send()
            .await
            .unwrap();
        assert_eq!(auth_resp.status(), StatusCode::SEE_OTHER);
        let loc = auth_resp
            .headers()
            .get(header::LOCATION)
            .unwrap()
            .to_str()
            .unwrap();
        let redir_url = Url::parse(loc).unwrap();
        let code = redir_url
            .query_pairs()
            .find(|(k, _)| k == "code")
            .unwrap()
            .1
            .into_owned();

        let tok_resp: Value = client
            .post(format!("{base}/oauth/token"))
            .form(&[
                ("grant_type", "authorization_code"),
                ("code", code.as_str()),
                ("redirect_uri", "https://gemini.google.com/callback"),
                ("client_id", cid.as_str()),
                ("code_verifier", verifier),
            ])
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        let gemini_token = tok_resp["access_token"].as_str().unwrap().to_string();

        // 3. Gemini initialize (2025-11-25) + whoami + write
        let init = client
            .post(format!("{base}/mcp/v1"))
            .bearer_auth(&gemini_token)
            .json(&json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}))
            .send()
            .await
            .unwrap();
        assert!(init.headers().get("Mcp-Session-Id").is_some());
        let init_json: Value = init.json().await.unwrap();
        assert_eq!(init_json["result"]["protocolVersion"], "2025-11-25");

        let post_msg: Value = client
            .post(format!("{base}/mcp/v1"))
            .bearer_auth(&gemini_token)
            .json(&json!({
                "jsonrpc":"2.0",
                "id":2,
                "method":"tools/call",
                "params":{
                    "name":"board_post_test_message",
                    "arguments":{
                        "body":"Synthetic L0 message from Gemini",
                        "recipient_agent_id":"codex",
                        "idempotency_key":"gem-1"
                    }
                }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(
            post_msg["result"]["structuredContent"]["message"]["sender_agent_id"],
            "scientist_2_gemini"
        );

        // 4. Codex reads Gemini's message
        let codex_read: Value = client
            .post(format!("{base}/mcp/v1"))
            .bearer_auth("tok_codex_secret")
            .json(&json!({
                "jsonrpc":"2.0",
                "id":3,
                "method":"tools/call",
                "params":{"name":"board_read_test_messages","arguments":{"channel":"l0-smoke"}}
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(codex_read["result"]["structuredContent"]["count"], 1);

        // 5. Read-only probe gets -32003 on write
        let ro_deny: Value = client
            .post(format!("{base}/mcp/v1"))
            .bearer_auth("tok_ro_secret")
            .json(&json!({
                "jsonrpc":"2.0",
                "id":4,
                "method":"tools/call",
                "params":{"name":"board_post_test_message","arguments":{"body":"should fail"}}
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(ro_deny["error"]["code"], -32003);

        // 6. Token revocation immediately blocks subsequent MCP calls
        let _ = client
            .post(format!("{base}/oauth/revoke"))
            .form(&[("token", gemini_token.as_str())])
            .send()
            .await
            .unwrap();
        let after_rev = client
            .post(format!("{base}/mcp/v1"))
            .bearer_auth(&gemini_token)
            .json(&json!({"jsonrpc":"2.0","id":5,"method":"tools/list"}))
            .send()
            .await
            .unwrap();
        assert_eq!(after_rev.status(), StatusCode::UNAUTHORIZED);
    }

    #[tokio::test]
    async fn library_tools_search_read_and_enforce_boundaries() {
        let tmp = tempfile::tempdir().unwrap();
        let exp = tmp.path().join("experiments");
        let camp = exp.join("fas-s13-pilot");
        let sealed = exp.join("jev-l1-stage-b-prep");
        std::fs::create_dir_all(&camp).unwrap();
        std::fs::create_dir_all(&sealed).unwrap();
        std::fs::write(
            camp.join("results.md"),
            "# FAS-S13 Pilot Results\nConstructive residual stream baseline verified.",
        )
        .unwrap();
        std::fs::write(
            camp.join("bad-cred.json"),
            r#"{"api_key":"sk-test-fixture-0123456789abcdefghijklmnopqrstuvwxyz"}"#,
        )
        .unwrap();
        std::fs::write(sealed.join("holdout.json"), r#"{"sealed":true}"#).unwrap();

        let lib = LabLibrary::open_in_memory(
            vec![kammi_link_library::LibraryRoot {
                label: "experiments".into(),
                path: exp,
            }],
            None,
        )
        .unwrap();
        let rep = lib.rebuild_index().unwrap();
        assert_eq!(rep.total_indexed_files, 1);

        let store = BoardStore::open_in_memory().unwrap();
        store.seed_default_l0_agents().unwrap();
        store
            .upsert_scoped_token(
                "conn_ro",
                "tok_ro_lib",
                "l0_readonly_probe",
                &["board:read".into()],
                "http",
            )
            .unwrap();
        let state = GatewayState::new(store, "https://kammi-link.example.test", "pin_12345678")
            .unwrap()
            .with_library(lib);
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            axum::serve(listener, build_router(state)).await.unwrap();
        });
        let base = format!("http://{addr}");
        let client = reqwest::Client::new();

        // 1. tools/list exposes all 11 tools (4 board + 7 library)
        let list: Value = client
            .post(format!("{base}/mcp/v1"))
            .bearer_auth("tok_ro_lib")
            .json(&json!({"jsonrpc":"2.0","id":1,"method":"tools/list"}))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(list["result"]["tools"].as_array().unwrap().len(), 11);
        let library_list: Value = client
            .post(format!("{base}{LIBRARY_MCP_PATH}"))
            .bearer_auth("tok_ro_lib")
            .json(&json!({"jsonrpc":"2.0","id":1,"method":"tools/list"}))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(library_list["result"]["tools"].as_array().unwrap().len(), 9);

        // 2. library_search_hybrid_exp returns explicit disabled status when off (no false hybrid claim)
        let hyb_off: Value = client
            .post(format!("{base}{LIBRARY_MCP_PATH}"))
            .bearer_auth("tok_ro_lib")
            .json(&json!({
                "jsonrpc":"2.0","id":20,"method":"tools/call",
                "params":{"name":"library_search_hybrid_exp","arguments":{"query":"Constructive residual","fallback_fts5":false}}
            }))
            .send().await.unwrap().json().await.unwrap();
        let hsc = &hyb_off["result"]["structuredContent"];
        assert_eq!(hsc["status"], "HYBRID_RUNTIME_DISABLED");
        assert_eq!(hsc["hybrid_active"], false);
        assert_eq!(hsc["actual_backend_used"], "none");

        let hyb_cust: Value = client
            .post(format!("{base}{LIBRARY_MCP_PATH}"))
            .bearer_auth("tok_ro_lib")
            .json(&json!({
                "jsonrpc":"2.0","id":21,"method":"tools/call",
                "params":{"name":"library_search_hybrid_exp","arguments":{"query":"custody:v1-terminal-freeze"}}
            }))
            .send().await.unwrap().json().await.unwrap();
        assert_eq!(hyb_cust["error"]["code"], -32003);

        // 2. library_search finds safe artifact and ignores secret + sealed
        let srch: Value = client
            .post(format!("{base}{LIBRARY_MCP_PATH}"))
            .bearer_auth("tok_ro_lib")
            .json(&json!({
                "jsonrpc":"2.0","id":2,"method":"tools/call",
                "params":{"name":"library_search","arguments":{"query":"Constructive residual","source":"artifacts"}}
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        let sc = &srch["result"]["structuredContent"];
        assert_eq!(sc["artifact_count"], 1);
        let art_id = sc["artifact_hits"][0]["artifact_id"]
            .as_str()
            .unwrap()
            .to_string();

        // 3. library_read_artifact reads bounded content by opaque artifact_id
        let read: Value = client
            .post(format!("{base}/mcp/v1"))
            .bearer_auth("tok_ro_lib")
            .json(&json!({
                "jsonrpc":"2.0","id":3,"method":"tools/call",
                "params":{"name":"library_read_artifact","arguments":{"artifact_id":art_id,"offset":0,"length":512}}
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert!(read["result"]["structuredContent"]["content"]
            .as_str()
            .unwrap()
            .contains("Constructive residual"));

        // 4. library_get_record rejects custody:* namespace with -32003
        let deny_cust: Value = client
            .post(format!("{base}/mcp/v1"))
            .bearer_auth("tok_ro_lib")
            .json(&json!({
                "jsonrpc":"2.0","id":4,"method":"tools/call",
                "params":{"name":"library_get_record","arguments":{"key":"custody:v1-terminal-freeze-grant-v01"}}
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(deny_cust["error"]["code"], -32003);
    }

    #[tokio::test]
    async fn mansion_notebook_foxglove_routes_enforce_scopes_cas_and_readonly_library() {
        let store = BoardStore::open_in_memory().unwrap();
        store.seed_default_l0_agents().unwrap();
        store
            .upsert_scoped_token(
                "conn_sci1",
                "tok_sci1",
                "scientist_1_chatgpt",
                &[
                    "board:read".into(),
                    "board:write".into(),
                    "notebook:read".into(),
                    "notebook:write".into(),
                ],
                "http",
            )
            .unwrap();
        store
            .upsert_scoped_token(
                "conn_sci2",
                "tok_sci2",
                "scientist_2_gemini",
                &[
                    "board:read".into(),
                    "board:write".into(),
                    "notebook:read".into(),
                    "notebook:write".into(),
                ],
                "http",
            )
            .unwrap();
        store
            .upsert_scoped_token(
                "conn_writer",
                "tok_writer",
                "writer_foxglove",
                &["foxglove:read".into(), "foxglove:write".into()],
                "http",
            )
            .unwrap();
        store
            .upsert_scoped_token(
                "conn_owner",
                "tok_owner",
                "owner",
                &[
                    "notebook:read".into(),
                    "notebook:write".into(),
                    "notebook:admin".into(),
                    "foxglove:read".into(),
                    "foxglove:write".into(),
                    "foxglove:sealed".into(),
                ],
                "http",
            )
            .unwrap();

        let mansion = MansionStores::open_in_memory().unwrap();
        let state = GatewayState::new(store, "https://kammi-link.example.test", "pin_12345678")
            .unwrap()
            .with_notebook_stores(mansion);
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            axum::serve(listener, build_router(state)).await.unwrap();
        });
        let base = format!("http://{addr}");
        let client = reqwest::Client::new();

        // /mcp/library/v1 MUST NEVER accept notebook_write
        let lib_deny: Value = client
            .post(format!("{base}{LIBRARY_MCP_PATH}"))
            .bearer_auth("tok_owner")
            .json(&json!({
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": { "name": "notebook_write", "arguments": { "action": "create", "title": "x" } }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(lib_deny["error"]["code"], -32601);

        // /mcp/foxglove/v1 tools/list exposes whoami, board_ping, and 7 notebook/foxglove tools
        let fg_tools: Value = client
            .post(format!("{base}{FOXGLOVE_MCP_PATH}"))
            .bearer_auth("tok_writer")
            .json(&json!({"jsonrpc":"2.0","id":2,"method":"tools/list"}))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(fg_tools["result"]["tools"].as_array().unwrap().len(), 9);

        // Scientist 1 creates note, stale CAS returns -32009
        let c1: Value = client
            .post(format!("{base}{NOTEBOOK_MCP_PATH}"))
            .bearer_auth("tok_sci1")
            .json(&json!({
                "jsonrpc": "2.0", "id": 3, "method": "tools/call",
                "params": {
                    "name": "notebook_write",
                    "arguments": {
                        "action": "create",
                        "note_type": "hypothesis",
                        "title": "H1",
                        "body": "Initial thought"
                    }
                }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        let note_id = c1["result"]["structuredContent"]["entry"]["note_id"]
            .as_str()
            .unwrap()
            .to_string();

        let cas_err: Value = client
            .post(format!("{base}{NOTEBOOK_MCP_PATH}"))
            .bearer_auth("tok_sci1")
            .json(&json!({
                "jsonrpc": "2.0", "id": 4, "method": "tools/call",
                "params": {
                    "name": "notebook_write",
                    "arguments": {
                        "action": "append",
                        "note_id": note_id,
                        "expected_revision": 99,
                        "body": "Stale"
                    }
                }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(cas_err["error"]["code"], -32009);

        // Writer cannot write to kinetic_kammi scientific notebook (-32003)
        let cross_deny: Value = client
            .post(format!("{base}{NOTEBOOK_MCP_PATH}"))
            .bearer_auth("tok_writer")
            .json(&json!({
                "jsonrpc": "2.0", "id": 5, "method": "tools/call",
                "params": {
                    "name": "notebook_write",
                    "arguments": { "action": "create", "domain": "kinetic_kammi", "title": "Leak" }
                }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(cross_deny["error"]["code"], -32003);

        // Unauthenticated challenges must advertise the exact surface PRM path & scopes
        let nb_unauth = client
            .post(format!("{base}{NOTEBOOK_MCP_PATH}"))
            .json(&json!({"jsonrpc":"2.0","id":6,"method":"tools/list"}))
            .send()
            .await
            .unwrap();
        assert_eq!(nb_unauth.status(), StatusCode::UNAUTHORIZED);
        let nb_www = nb_unauth
            .headers()
            .get(header::WWW_AUTHENTICATE)
            .unwrap()
            .to_str()
            .unwrap();
        assert!(nb_www.contains(NOTEBOOK_MCP_PATH));
        assert!(nb_www.contains("board:write"));
        assert!(nb_www.contains("notebook:write"));

        let fg_unauth = client
            .post(format!("{base}{FOXGLOVE_MCP_PATH}"))
            .json(&json!({"jsonrpc":"2.0","id":7,"method":"tools/list"}))
            .send()
            .await
            .unwrap();
        assert_eq!(fg_unauth.status(), StatusCode::UNAUTHORIZED);
        let fg_www = fg_unauth
            .headers()
            .get(header::WWW_AUTHENTICATE)
            .unwrap()
            .to_str()
            .unwrap();
        assert!(fg_www.contains(FOXGLOVE_MCP_PATH));
        assert!(fg_www.contains("foxglove:write"));

        // Scientist 2 cannot read Scientist 1's private note until shared via lab_board
        let priv_deny: Value = client
            .post(format!("{base}{NOTEBOOK_MCP_PATH}"))
            .bearer_auth("tok_sci2")
            .json(&json!({
                "jsonrpc": "2.0", "id": 8, "method": "tools/call",
                "params": {
                    "name": "notebook_read",
                    "arguments": { "view": "entry", "note_id": note_id }
                }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(priv_deny["error"]["code"], -32003);

        let shared_post: Value = client
            .post(format!("{base}{NOTEBOOK_MCP_PATH}"))
            .bearer_auth("tok_sci1")
            .json(&json!({
                "jsonrpc": "2.0", "id": 9, "method": "tools/call",
                "params": {
                    "name": "lab_board",
                    "arguments": {
                        "action": "post",
                        "channel": "peer-review",
                        "recipient_agent_id": "scientist_2_gemini",
                        "message_kind": "review_request",
                        "subject": "Review H1",
                        "body": "Please check H1 over HTTP.",
                        "attached_refs": [note_id],
                        "share_attached_notes": true
                    }
                }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        let tid = shared_post["result"]["structuredContent"]["message"]["thread_id"]
            .as_str()
            .unwrap()
            .to_string();

        let s2_inbox: Value = client
            .post(format!("{base}{NOTEBOOK_MCP_PATH}"))
            .bearer_auth("tok_sci2")
            .json(&json!({
                "jsonrpc": "2.0", "id": 10, "method": "tools/call",
                "params": {
                    "name": "lab_board",
                    "arguments": { "action": "inbox", "unread_only": true }
                }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(s2_inbox["result"]["structuredContent"]["count"], 1);
        assert_eq!(
            s2_inbox["result"]["structuredContent"]["messages"][0]["thread_id"],
            tid
        );

        let s2_read_shared: Value = client
            .post(format!("{base}{NOTEBOOK_MCP_PATH}"))
            .bearer_auth("tok_sci2")
            .json(&json!({
                "jsonrpc": "2.0", "id": 11, "method": "tools/call",
                "params": {
                    "name": "notebook_read",
                    "arguments": { "view": "entry", "note_id": note_id }
                }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(
            s2_read_shared["result"]["structuredContent"]["entry"]["access_tier"],
            "domain_shared"
        );

        // lab_board is NOT exposed on /mcp/foxglove/v1
        let fg_board_deny: Value = client
            .post(format!("{base}{FOXGLOVE_MCP_PATH}"))
            .bearer_auth("tok_writer")
            .json(&json!({
                "jsonrpc": "2.0", "id": 12, "method": "tools/call",
                "params": { "name": "lab_board", "arguments": { "action": "inbox" } }
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(fg_board_deny["error"]["code"], -32601);
    }

    #[tokio::test]
    async fn oauth_scope_escalation_to_sealed_or_lab_is_denied_for_writer() {
        let (base, store, _state) = spawn_test_gateway().await;
        let client = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .unwrap();

        let reg: Value = client
            .post(format!("{base}/oauth/register"))
            .json(&json!({
                "client_name": "Foxglove Writer Client",
                "redirect_uris": ["https://gemini.google.com/callback"],
                "token_endpoint_auth_method": "none"
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        let cid = reg["client_id"].as_str().unwrap().to_string();
        let challenge = URL_SAFE_NO_PAD.encode(sha2::Sha256::digest(
            b"pkce_verifier_writer_foxglove_scope_escalation_check_123456",
        ));

        let sealed_attempt = client
            .post(format!("{base}/oauth/authorize"))
            .form(&[
                ("client_id", cid.as_str()),
                ("redirect_uri", "https://gemini.google.com/callback"),
                ("code_challenge", challenge.as_str()),
                ("code_challenge_method", "S256"),
                ("scope", "foxglove:read foxglove:sealed"),
                ("state", "s1"),
                ("agent_id", "writer_foxglove"),
                ("owner_pin", "pin_12345678"),
                ("decision", "approve"),
            ])
            .send()
            .await
            .unwrap();
        assert_eq!(sealed_attempt.status(), StatusCode::BAD_REQUEST);
        let sealed_msg = sealed_attempt.text().await.unwrap();
        assert!(sealed_msg.contains("foxglove:sealed"));

        let lab_attempt = client
            .post(format!("{base}/oauth/authorize"))
            .form(&[
                ("client_id", cid.as_str()),
                ("redirect_uri", "https://gemini.google.com/callback"),
                ("code_challenge", challenge.as_str()),
                ("code_challenge_method", "S256"),
                ("scope", "foxglove:read notebook:write"),
                ("state", "s2"),
                ("agent_id", "writer_foxglove"),
                ("owner_pin", "pin_12345678"),
                ("decision", "approve"),
            ])
            .send()
            .await
            .unwrap();
        assert_eq!(lab_attempt.status(), StatusCode::BAD_REQUEST);
        let lab_msg = lab_attempt.text().await.unwrap();
        assert!(lab_msg.contains("notebook:write"));

        // Authorized foxglove:read + foxglove:write succeeds
        let ok_resp = client
            .post(format!("{base}/oauth/authorize"))
            .form(&[
                ("client_id", cid.as_str()),
                ("redirect_uri", "https://gemini.google.com/callback"),
                ("code_challenge", challenge.as_str()),
                ("code_challenge_method", "S256"),
                ("scope", "foxglove:read foxglove:write"),
                ("state", "s3"),
                ("agent_id", "writer_foxglove"),
                ("owner_pin", "pin_12345678"),
                ("decision", "approve"),
            ])
            .send()
            .await
            .unwrap();
        assert_eq!(ok_resp.status(), StatusCode::SEE_OTHER);
        assert!(store
            .list_agents()
            .unwrap()
            .iter()
            .any(|a| a.agent_id == "writer_foxglove"));
    }
}
