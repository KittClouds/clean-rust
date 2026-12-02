use crate::audit::AuditLog;
use crate::backend::{BackendError, WriterBackend};
use crate::config::{authenticate, ClientConfig, MAX_SUBMITTED_JSON_BYTES, WRITER_ACTOR};
use axum::body::Bytes;
use axum::extract::State;
use axum::http::{header, HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::ops::Deref;
use std::sync::Arc;
use tokio::sync::Semaphore;
use uuid::Uuid;
use zeroize::{Zeroize, Zeroizing};

pub const MCP_PROTOCOL_VERSION: &str = "2025-03-26";
pub const MAX_REQUEST_BYTES: usize = 2 * 1024 * 1024;
const MAX_CONCURRENT: usize = 16;

#[derive(Clone)]
pub struct WriterService {
    backend: Arc<dyn WriterBackend>,
    clients: Arc<Vec<ClientConfig>>,
}

impl WriterService {
    pub fn new(backend: Arc<dyn WriterBackend>, clients: Vec<ClientConfig>) -> Self {
        Self {
            backend,
            clients: Arc::new(clients),
        }
    }

    pub fn authenticate(&self, token: &str) -> Option<&str> {
        authenticate(token, &self.clients)
    }

    async fn call_tool(&self, name: &str, args: Value) -> Result<Value, BackendError> {
        match name {
            "writer_whoami" => Ok(json!({
                "authenticated": true,
                "agent_id": WRITER_ACTOR,
                "provider": "chat_gpt",
                "transport": "streamable_http",
                "permitted_namespace": "research",
                "scopes": ["research:write"]
            })),
            "register_run" => self.register_run(args).await,
            "set_run_status" => self.set_run_status(args).await,
            "get_run" => self.get_run(args).await,
            "register_submitted_artifact" => self.register_submitted_artifact(args).await,
            "link_artifacts" => self.link_artifacts(args).await,
            _ => Err(BackendError {
                code: -32601,
                message: "unknown writer tool".into(),
                data: None,
            }),
        }
    }

    fn audit_context(&self, name: &str, args: &Value) -> (Option<String>, Option<String>) {
        let key = args
            .get("run_key")
            .and_then(Value::as_str)
            .map(str::to_string)
            .or_else(|| {
                args.get("source_key")
                    .and_then(Value::as_str)
                    .map(str::to_string)
            });
        let hash = if name == "register_submitted_artifact" {
            args.get("content_json")
                .and_then(Value::as_str)
                .map(|value| sha256_hex(value.as_bytes()))
        } else {
            None
        };
        (key, hash)
    }

    async fn register_run(&self, args: Value) -> Result<Value, BackendError> {
        let input: RegisterRunArgs = parse_args(args)?;
        validate_slug(&input.run_slug)?;
        validate_text("title", &input.title, 200)?;
        validate_text("summary", &input.summary, 4000)?;
        validate_status(&input.status, true)?;
        let provenance = filter_provenance(input.provenance)?;
        let call_args = json!({
            "campaign": "chatgpt-research",
            "run_slug": input.run_slug,
            "title": input.title,
            "summary": input.summary,
            "status": input.status,
            "config_sha256": input.config_sha256.unwrap_or_else(|| json!({})),
            "source_sha256": input.source_sha256.unwrap_or_else(|| json!({})),
            "started_ms": input.started_ms,
            "finished_ms": input.finished_ms,
            "provenance": {"surface":"chatgpt", "client":provenance},
            "review": {"kind":"ai_only", "reviewers":[]},
            "tags": ["chatgpt_writer_gateway"]
        });
        self.backend
            .call_tool("research_register_run", call_args)
            .await
    }

    async fn set_run_status(&self, args: Value) -> Result<Value, BackendError> {
        let input: SetRunStatusArgs = parse_args(args)?;
        validate_chatgpt_run_key(&input.run_key)?;
        validate_status(&input.status, false)?;
        let mut call_args = json!({"run_key":input.run_key, "status":input.status});
        if let Some(finished_ms) = input.finished_ms {
            call_args["finished_ms"] = json!(finished_ms);
        }
        if let Some(summary) = input.summary {
            validate_text("summary", &summary, 4000)?;
            call_args["summary"] = json!(summary);
        }
        self.backend
            .call_tool("research_set_run_status", call_args)
            .await
    }

    async fn get_run(&self, args: Value) -> Result<Value, BackendError> {
        let input: RunKeyArgs = parse_args(args)?;
        validate_chatgpt_run_key(&input.run_key)?;
        self.backend
            .call_tool("research_get_owned_run", json!({"run_key":input.run_key}))
            .await
    }

    async fn register_submitted_artifact(&self, args: Value) -> Result<Value, BackendError> {
        let input: SubmittedArtifactArgs = parse_args(args)?;
        validate_chatgpt_run_key(&input.run_key)?;
        if input.content_json.len() > MAX_SUBMITTED_JSON_BYTES {
            return Err(invalid("submitted JSON exceeds the 256 KiB limit"));
        }
        let content_json = Zeroizing::new(input.content_json);
        let mut deserializer = serde_json::Deserializer::from_str(content_json.as_str());
        serde::de::IgnoredAny::deserialize(&mut deserializer)
            .map_err(|_| invalid("content_json must contain valid JSON"))?;
        deserializer
            .end()
            .map_err(|_| invalid("content_json must contain one complete JSON value"))?;
        let digest = sha256_hex(content_json.as_bytes());
        let source_ref = Uuid::new_v4().simple().to_string();
        let call_args = json!({
            "run_key": input.run_key,
            "content_json": content_json.as_str(),
            "expected_sha256": digest,
            "artifact_class": input.artifact_class,
            "source_ref": source_ref,
            "label": input.label
        });
        self.backend
            .call_tool("research_register_external_artifact", call_args)
            .await
    }

    async fn link_artifacts(&self, args: Value) -> Result<Value, BackendError> {
        let input: LinkArgs = parse_args(args)?;
        validate_owned_record_key(&input.source_key)?;
        validate_owned_record_key(&input.target_key)?;
        if !matches!(
            input.kind.as_str(),
            "derived_from" | "part_of" | "relates_to"
        ) {
            return Err(invalid(
                "link kind must be derived_from, part_of, or relates_to",
            ));
        }
        self.backend
            .call_tool(
                "research_link_owned_records",
                json!({
                    "source_key":input.source_key,
                    "target_key":input.target_key,
                    "kind":input.kind
                }),
            )
            .await
    }
}

#[derive(Clone)]
struct AppState {
    service: Arc<WriterService>,
    audit: Arc<AuditLog>,
    concurrency: Arc<Semaphore>,
}

pub fn router(service: Arc<WriterService>, audit: Arc<AuditLog>) -> Router {
    Router::new()
        .route("/health", get(health))
        .route("/mcp/v1", post(mcp_post).get(mcp_get))
        .layer(axum::extract::DefaultBodyLimit::max(MAX_REQUEST_BYTES))
        .with_state(AppState {
            service,
            audit,
            concurrency: Arc::new(Semaphore::new(MAX_CONCURRENT)),
        })
}

async fn health() -> Json<Value> {
    Json(json!({"status":"ok", "service":"kammi-v3-research-writer-gateway"}))
}

async fn mcp_get() -> Response {
    (
        StatusCode::METHOD_NOT_ALLOWED,
        [(header::ALLOW, "POST")],
        Json(json!({"error":"stateless MCP endpoint accepts JSON-RPC POST requests"})),
    )
        .into_response()
}

async fn mcp_post(State(state): State<AppState>, headers: HeaderMap, body: Bytes) -> Response {
    let body = SensitiveBody(body);
    if body.len() > MAX_REQUEST_BYTES {
        return rpc_error(
            Value::Null,
            -32600,
            "request exceeds gateway limit",
            StatusCode::PAYLOAD_TOO_LARGE,
            None,
        );
    }
    if !is_json_content_type(&headers) {
        return rpc_error(
            Value::Null,
            -32600,
            "Content-Type must be application/json",
            StatusCode::UNSUPPORTED_MEDIA_TYPE,
            None,
        );
    }
    if !accepts_mcp_response(&headers) {
        return rpc_error(
            Value::Null,
            -32600,
            "Accept must include application/json and text/event-stream",
            StatusCode::NOT_ACCEPTABLE,
            None,
        );
    }
    if !is_loopback_host(&headers) {
        return rpc_error(
            Value::Null,
            -32004,
            "non-loopback Host or Origin is not accepted",
            StatusCode::FORBIDDEN,
            None,
        );
    }
    let Some(token) = bearer_token(&headers) else {
        let _ = state
            .audit
            .record("anonymous", "authenticate", "denied", None, None);
        return rpc_error(
            Value::Null,
            -32001,
            "authentication required",
            StatusCode::UNAUTHORIZED,
            None,
        );
    };
    let Some(client_id) = state.service.authenticate(token).map(str::to_string) else {
        let _ = state
            .audit
            .record("anonymous", "authenticate", "denied", None, None);
        return rpc_error(
            Value::Null,
            -32001,
            "invalid client credential",
            StatusCode::UNAUTHORIZED,
            None,
        );
    };
    let Ok(_permit) = state.concurrency.clone().try_acquire_owned() else {
        return rpc_error(
            Value::Null,
            -32028,
            "gateway concurrency limit reached",
            StatusCode::SERVICE_UNAVAILABLE,
            None,
        );
    };
    let mut request: Value = match serde_json::from_slice(&body) {
        Ok(value) => value,
        Err(_) => {
            return rpc_error(
                Value::Null,
                -32700,
                "invalid JSON-RPC body",
                StatusCode::BAD_REQUEST,
                None,
            )
        }
    };
    let id = request.get("id").cloned().unwrap_or(Value::Null);
    if request.get("jsonrpc").and_then(Value::as_str) != Some("2.0") {
        return rpc_error(
            id,
            -32600,
            "jsonrpc must be 2.0",
            StatusCode::BAD_REQUEST,
            None,
        );
    }
    let Some(method) = request
        .get("method")
        .and_then(Value::as_str)
        .map(str::to_string)
    else {
        return rpc_error(
            id,
            -32600,
            "method is required",
            StatusCode::BAD_REQUEST,
            None,
        );
    };
    if let Some(version) = headers
        .get("mcp-protocol-version")
        .and_then(|value| value.to_str().ok())
    {
        if version != MCP_PROTOCOL_VERSION {
            return rpc_error(
                id,
                -32602,
                "unsupported MCP protocol version",
                StatusCode::BAD_REQUEST,
                None,
            );
        }
    }
    let has_id = request.get("id").is_some();
    if !has_id
        && !matches!(
            method.as_str(),
            "notifications/initialized" | "notifications/cancelled"
        )
    {
        return rpc_error(
            id,
            -32600,
            "requests with a result must include an id",
            StatusCode::BAD_REQUEST,
            None,
        );
    }
    let params = request
        .as_object_mut()
        .and_then(|object| object.remove("params"))
        .unwrap_or_else(|| json!({}));
    zeroize_json_strings(&mut request);
    match method.as_str() {
        "initialize" => audit_single(&state, id, &client_id, "initialize", "success"),
        "notifications/initialized" | "notifications/cancelled" => {
            StatusCode::ACCEPTED.into_response()
        }
        "ping" => audit_single(&state, id, &client_id, "ping", "success"),
        "tools/list" => {
            let tools = writer_tools();
            audit_json(&state, id, &client_id, "tools/list", json!({"tools":tools}))
        }
        "tools/call" => call_writer_tool(&state, id, &client_id, params).await,
        _ => rpc_error(id, -32601, "unsupported MCP method", StatusCode::OK, None),
    }
}

async fn call_writer_tool(
    state: &AppState,
    id: Value,
    client_id: &str,
    mut params: Value,
) -> Response {
    let Some(name) = params
        .get("name")
        .and_then(Value::as_str)
        .map(str::to_string)
    else {
        return rpc_error(
            id,
            -32602,
            "params.name is required",
            StatusCode::BAD_REQUEST,
            None,
        );
    };
    if !writer_tools().iter().any(|tool| tool["name"] == name) {
        return rpc_error(id, -32601, "unknown writer tool", StatusCode::OK, None);
    }
    let args = params
        .as_object_mut()
        .and_then(|object| object.remove("arguments"))
        .unwrap_or_else(|| json!({}));
    let (run_key, content_sha256) = state.service.audit_context(&name, &args);
    if let Err(error) = state.audit.record(
        client_id,
        &name,
        "started",
        run_key.as_deref(),
        content_sha256.as_deref(),
    ) {
        return rpc_error(id, -32603, &error, StatusCode::SERVICE_UNAVAILABLE, None);
    }
    match state.service.call_tool(&name, args).await {
        Ok(value) => {
            let run_key = run_key.or_else(|| {
                value
                    .get("run")
                    .and_then(|run| run.get("key"))
                    .and_then(Value::as_str)
                    .map(str::to_string)
            });
            if let Err(error) = state.audit.record(
                client_id,
                &name,
                "success",
                run_key.as_deref(),
                content_sha256.as_deref(),
            ) {
                return rpc_error(id, -32603, &error, StatusCode::SERVICE_UNAVAILABLE, None);
            }
            tool_result(id, value, false)
        }
        Err(error) => {
            let outcome = if error.code == -32003 {
                "denied"
            } else {
                "failure"
            };
            if let Err(audit_error) = state.audit.record(
                client_id,
                &name,
                outcome,
                run_key.as_deref(),
                content_sha256.as_deref(),
            ) {
                return rpc_error(
                    id,
                    -32603,
                    &audit_error,
                    StatusCode::SERVICE_UNAVAILABLE,
                    None,
                );
            }
            rpc_error(id, error.code, &error.message, StatusCode::OK, error.data)
        }
    }
}

struct SensitiveBody(Bytes);

fn zeroize_json_strings(value: &mut Value) {
    match value {
        Value::String(text) => text.zeroize(),
        Value::Array(items) => items.iter_mut().for_each(zeroize_json_strings),
        Value::Object(items) => items.values_mut().for_each(zeroize_json_strings),
        _ => {}
    }
}

impl Deref for SensitiveBody {
    type Target = [u8];

    fn deref(&self) -> &Self::Target {
        &self.0
    }
}

impl Drop for SensitiveBody {
    fn drop(&mut self) {
        let bytes = std::mem::take(&mut self.0);
        if let Ok(mut unique) = bytes.try_into_mut() {
            unique.as_mut().zeroize();
        }
    }
}

fn audit_single(
    state: &AppState,
    id: Value,
    client: &str,
    method: &str,
    outcome: &str,
) -> Response {
    match state.audit.record(client, method, outcome, None, None) {
        Ok(()) => {
            let result = if method == "initialize" {
                json!({
                    "protocolVersion": MCP_PROTOCOL_VERSION,
                    "capabilities": {"tools":{"listChanged":false}},
                    "serverInfo": {"name":"kammi-v3-research-writer-gateway", "version":env!("CARGO_PKG_VERSION"), "principalActor":WRITER_ACTOR},
                    "instructions":"Write only exploratory research records through the attributable ChatGPT research Worker. Submitted artifact JSON is hashed and discarded; only metadata is stored."
                })
            } else {
                json!({})
            };
            Json(json!({"jsonrpc":"2.0", "id":id, "result":result})).into_response()
        }
        Err(error) => rpc_error(id, -32603, &error, StatusCode::SERVICE_UNAVAILABLE, None),
    }
}

fn audit_json(state: &AppState, id: Value, client: &str, method: &str, value: Value) -> Response {
    match state.audit.record(client, method, "success", None, None) {
        Ok(()) => Json(json!({"jsonrpc":"2.0", "id":id, "result":value})).into_response(),
        Err(error) => rpc_error(id, -32603, &error, StatusCode::SERVICE_UNAVAILABLE, None),
    }
}

fn tool_result(id: Value, structured: Value, is_error: bool) -> Response {
    let text = serde_json::to_string(&structured).unwrap_or_else(|_| "{}".into());
    Json(json!({
        "jsonrpc":"2.0",
        "id":id,
        "result": {
            "content":[{"type":"text", "text":text}],
            "structuredContent":structured,
            "isError":is_error
        }
    }))
    .into_response()
}

fn rpc_error(
    id: Value,
    code: i64,
    message: &str,
    status: StatusCode,
    data: Option<Value>,
) -> Response {
    let mut error = json!({"code":code, "message":message});
    if let Some(data) = data {
        error["data"] = data;
    }
    (
        status,
        Json(json!({"jsonrpc":"2.0", "id":id, "error":error})),
    )
        .into_response()
}

fn writer_tools() -> Vec<Value> {
    vec![
        tool("writer_whoami", "Return the authenticated ChatGPT research Worker identity and limited research write scope.", json!({"type":"object", "additionalProperties":false, "properties":{}})),
        tool("register_run", "Create a proposed AI-only ChatGPT research run. The campaign is fixed and the V3 server assigns a create-only attempt identity.", json!({"type":"object", "additionalProperties":false, "required":["run_slug","title","summary","status"], "properties":{"run_slug":{"type":"string", "maxLength":96}, "title":{"type":"string", "maxLength":200}, "summary":{"type":"string", "maxLength":4000}, "status":{"type":"string", "enum":["planned","running","succeeded","failed","null","aborted"]}, "config_sha256":{"type":"object", "additionalProperties":{"type":"string"}}, "source_sha256":{"type":"object", "additionalProperties":{"type":"string"}}, "started_ms":{"type":"integer", "minimum":0}, "finished_ms":{"type":"integer", "minimum":0}, "provenance":{"type":"object"}}})),
        tool("set_run_status", "Advance the status of a run created by this ChatGPT Worker; terminal status is immutable.", json!({"type":"object", "additionalProperties":false, "required":["run_key","status"], "properties":{"run_key":{"type":"string"}, "status":{"type":"string", "enum":["running","succeeded","failed","null","aborted"]}, "finished_ms":{"type":"integer", "minimum":0}, "summary":{"type":"string", "maxLength":4000}}})),
        tool("get_run", "Read one run created by this ChatGPT Worker, including its filtered attempts, linked metadata and write receipts.", json!({"type":"object", "additionalProperties":false, "required":["run_key"], "properties":{"run_key":{"type":"string"}}})),
        tool("register_submitted_artifact", "Register a UTF-8 JSON receipt up to 256 KiB. The gateway and V3 independently hash it; the body is discarded and only metadata is retained.", json!({"type":"object", "additionalProperties":false, "required":["run_key","content_json","artifact_class"], "properties":{"run_key":{"type":"string"}, "content_json":{"type":"string", "maxLength":262144}, "artifact_class":{"type":"string", "enum":["receipt","log","design","summary","artifact"]}, "label":{"type":"string", "maxLength":160}}})),
        tool("link_artifacts", "Create a durable typed lineage edge between two records owned by this ChatGPT Worker.", json!({"type":"object", "additionalProperties":false, "required":["source_key","target_key","kind"], "properties":{"source_key":{"type":"string"}, "target_key":{"type":"string"}, "kind":{"type":"string", "enum":["derived_from","part_of","relates_to"]}}})),
    ]
}

fn tool(name: &str, description: &str, input_schema: Value) -> Value {
    json!({"name":name, "description":description, "inputSchema":input_schema})
}

fn is_json_content_type(headers: &HeaderMap) -> bool {
    headers
        .get(header::CONTENT_TYPE)
        .and_then(|value| value.to_str().ok())
        .is_some_and(|value| {
            value
                .split(';')
                .next()
                .unwrap_or("")
                .trim()
                .eq_ignore_ascii_case("application/json")
        })
}

fn accepts_mcp_response(headers: &HeaderMap) -> bool {
    headers
        .get(header::ACCEPT)
        .and_then(|value| value.to_str().ok())
        .is_some_and(|value| {
            value.contains("application/json") && value.contains("text/event-stream")
        })
}

fn bearer_token(headers: &HeaderMap) -> Option<&str> {
    let value = headers.get(header::AUTHORIZATION)?.to_str().ok()?;
    value
        .strip_prefix("Bearer ")
        .map(str::trim)
        .filter(|token| !token.is_empty())
}

fn is_loopback_host(headers: &HeaderMap) -> bool {
    let valid_authority = |value: &str| {
        let host = value.trim().split(',').next().unwrap_or("").trim();
        let host = if let Some(rest) = host.strip_prefix('[') {
            rest.split(']').next().unwrap_or("")
        } else {
            host.split(':').next().unwrap_or("")
        };
        host.eq_ignore_ascii_case("localhost") || host == "127.0.0.1" || host == "::1"
    };
    headers
        .get(header::HOST)
        .and_then(|value| value.to_str().ok())
        .is_some_and(valid_authority)
        && headers.get(header::ORIGIN).is_none_or(|value| {
            value.to_str().ok().is_some_and(|origin| {
                origin.starts_with("http://")
                    && valid_authority(origin.trim_start_matches("http://"))
            })
        })
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct RegisterRunArgs {
    run_slug: String,
    title: String,
    summary: String,
    status: String,
    config_sha256: Option<Value>,
    source_sha256: Option<Value>,
    started_ms: Option<u64>,
    finished_ms: Option<u64>,
    provenance: Option<Value>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SetRunStatusArgs {
    run_key: String,
    status: String,
    finished_ms: Option<u64>,
    summary: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct RunKeyArgs {
    run_key: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SubmittedArtifactArgs {
    run_key: String,
    content_json: String,
    artifact_class: String,
    label: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct LinkArgs {
    source_key: String,
    target_key: String,
    kind: String,
}

fn parse_args<T: for<'de> Deserialize<'de>>(value: Value) -> Result<T, BackendError> {
    serde_json::from_value(value)
        .map_err(|_| invalid("tool arguments do not match the declared schema"))
}

fn validate_chatgpt_run_key(key: &str) -> Result<(), BackendError> {
    if key.starts_with("research:run:chatgpt-research:") {
        Ok(())
    } else {
        Err(denied("record is outside the ChatGPT research campaign"))
    }
}

fn validate_owned_record_key(key: &str) -> Result<(), BackendError> {
    if key.starts_with("research:run:chatgpt-research:")
        || (key.starts_with("research:artifact:")
            && key.len() <= 256
            && key
                .bytes()
                .all(|byte| byte.is_ascii_alphanumeric() || b"._:-".contains(&byte)))
    {
        Ok(())
    } else {
        Err(denied("record is outside the ChatGPT research campaign"))
    }
}

fn validate_slug(slug: &str) -> Result<(), BackendError> {
    if !slug.is_empty()
        && slug.len() <= 96
        && slug
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"._-".contains(&b))
    {
        Ok(())
    } else {
        Err(invalid(
            "run_slug must use lowercase ASCII letters, digits, '.', '_' or '-'",
        ))
    }
}

fn validate_text(label: &str, value: &str, max_chars: usize) -> Result<(), BackendError> {
    if !value.trim().is_empty() && value.chars().count() <= max_chars {
        Ok(())
    } else {
        Err(invalid(&format!(
            "{label} must contain 1..={max_chars} characters"
        )))
    }
}

fn validate_status(value: &str, allow_planned: bool) -> Result<(), BackendError> {
    let allowed = if allow_planned {
        &[
            "planned",
            "running",
            "succeeded",
            "failed",
            "null",
            "aborted",
        ][..]
    } else {
        &["running", "succeeded", "failed", "null", "aborted"][..]
    };
    if allowed.contains(&value) {
        Ok(())
    } else {
        Err(invalid("unsupported run status"))
    }
}

fn filter_provenance(value: Option<Value>) -> Result<Value, BackendError> {
    const ALLOWED: &[&str] = &["repo", "branch", "commit", "host", "tool", "build", "model"];
    let Some(value) = value else {
        return Ok(json!({}));
    };
    let Some(object) = value.as_object() else {
        return Err(invalid("provenance must be an object"));
    };
    let mut output = serde_json::Map::new();
    for (key, value) in object {
        if !ALLOWED.contains(&key.as_str()) {
            return Err(invalid("provenance contains an unsupported field"));
        }
        if let Some(text) = value.as_str() {
            if text.len() > 256 {
                return Err(invalid("provenance value is too long"));
            }
            output.insert(key.clone(), json!(text));
        } else if value.is_number() || value.is_boolean() {
            output.insert(key.clone(), value.clone());
        } else {
            return Err(invalid(
                "provenance values must be short strings, numbers or booleans",
            ));
        }
    }
    Ok(Value::Object(output))
}

fn invalid(message: &str) -> BackendError {
    BackendError {
        code: -32602,
        message: message.into(),
        data: Some(json!({"code":"INVALID_ARGUMENT"})),
    }
}

fn denied(message: &str) -> BackendError {
    BackendError {
        code: -32003,
        message: "ACCESS_DENIED".into(),
        data: Some(json!({"code":"ACCESS_DENIED", "rule":"campaign_scope", "reason":message})),
    }
}

fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut output = String::with_capacity(64);
    for byte in digest {
        use std::fmt::Write;
        let _ = write!(output, "{byte:02x}");
    }
    output
}
