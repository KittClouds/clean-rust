//! Hardened, read-only-by-default Streamable HTTP MCP client for Phoenix Native.
//!
//! Security boundary:
//! - Enforces client-side tool allowlisting strictly independent of model tool-selection output.
//! - Autonomous model tool calls are restricted to `READ_ONLY_LIBRARY_TOOLS`; mutating tools
//!   (e.g. `board_post_test_message`) are rejected locally before opening any HTTP request.
//! - Rejects cleartext non-loopback endpoints; defaults to loopback `http://127.0.0.1:4196/mcp/v1`.
//! - Bounds tool response payloads and computes SHA-256 hashes for durable audit receipts.

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};
use thiserror::Error;
use url::Url;

pub const DEFAULT_MCP_ENDPOINT: &str = "http://127.0.0.1:4196/mcp/v1";
pub const DEFAULT_MCP_SERVER_ID: &str = "kammi-link-local";
pub const DEFAULT_MAX_RESULT_BYTES: usize = 24 * 1024;
pub const DEFAULT_TIMEOUT_MS: u64 = 10_000;

/// Tools an LLM inside Phoenix Native is permitted to invoke autonomously.
/// Every tool in this list is strictly read-only (`readOnlyHint: true`).
pub const READ_ONLY_LIBRARY_TOOLS: &[&str] = &[
    "library_search",
    "library_get_record",
    "library_read_artifact",
    "library_list_campaigns",
    "library_find_pain_signals",
    "library_trace_lineage",
    "notebook_search",
    "notebook_read",
    "temporal_query",
    "connector_whoami",
    "board_ping",
    "board_read_test_messages",
];

#[derive(Debug, Error)]
pub enum McpClientError {
    #[error("invalid MCP endpoint '{0}': only loopback HTTP or HTTPS is permitted")]
    InvalidEndpoint(String),
    #[error("missing or unreadable MCP token file at {0}")]
    MissingTokenFile(String),
    #[error(
        "client policy denied autonomous invocation of tool '{0}' (read-only allowlist enforced)"
    )]
    PolicyDenied(String),
    #[error("MCP HTTP transport error: {0}")]
    Http(String),
    #[error("MCP JSON-RPC error ({code}): {message}")]
    Rpc { code: i64, message: String },
    #[error("invalid MCP response: {0}")]
    Protocol(String),
}

#[derive(Clone, Debug)]
pub struct McpClientConfig {
    pub server_id: String,
    pub endpoint: String,
    pub token_file: PathBuf,
    pub timeout_ms: u64,
    pub max_result_bytes: usize,
}

impl Default for McpClientConfig {
    fn default() -> Self {
        Self {
            server_id: DEFAULT_MCP_SERVER_ID.to_string(),
            endpoint: DEFAULT_MCP_ENDPOINT.to_string(),
            token_file: default_phoenix_token_path(),
            timeout_ms: DEFAULT_TIMEOUT_MS,
            max_result_bytes: DEFAULT_MAX_RESULT_BYTES,
        }
    }
}

pub fn default_phoenix_token_path() -> PathBuf {
    if let Ok(local) = std::env::var("LOCALAPPDATA") {
        if !local.trim().is_empty() {
            return PathBuf::from(local)
                .join("KammiLinkV01")
                .join("secrets")
                .join("phoenix_native.token");
        }
    }
    PathBuf::from(".kammi-link-v01")
        .join("secrets")
        .join("phoenix_native.token")
}

pub fn validate_endpoint_url(raw: &str) -> Result<Url, McpClientError> {
    let parsed =
        Url::parse(raw.trim()).map_err(|_| McpClientError::InvalidEndpoint(raw.to_string()))?;
    match parsed.scheme() {
        "https" => Ok(parsed),
        "http" => {
            let host = parsed.host_str().unwrap_or("");
            if host.eq_ignore_ascii_case("localhost") || host == "127.0.0.1" || host == "[::1]" {
                Ok(parsed)
            } else {
                Err(McpClientError::InvalidEndpoint(raw.to_string()))
            }
        }
        _ => Err(McpClientError::InvalidEndpoint(raw.to_string())),
    }
}

pub fn is_readonly_allowed(tool_name: &str) -> bool {
    READ_ONLY_LIBRARY_TOOLS.contains(&tool_name.trim())
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct McpToolSpec {
    pub name: String,
    pub description: String,
    pub input_schema: Value,
}

impl McpToolSpec {
    /// Converts this MCP tool schema into an OpenAI-compatible `function` tool definition
    /// understood by OpenRouter and `llama.cpp`.
    pub fn to_openai_tool(&self) -> Value {
        json!({
            "type": "function",
            "function": {
                "name": self.name,
                "description": self.description,
                "parameters": self.input_schema
            }
        })
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct McpToolOutcome {
    pub server_id: String,
    pub tool_name: String,
    pub args_json: String,
    pub args_sha256: String,
    pub result_text: String,
    pub result_sha256: String,
    pub is_error: bool,
    pub truncated: bool,
    pub untrusted_source_material: bool,
    pub latency_ms: u64,
}

#[derive(Clone)]
pub struct McpClient {
    config: McpClientConfig,
    endpoint_url: Url,
    http: reqwest::Client,
}

impl McpClient {
    pub fn new(config: McpClientConfig) -> Result<Self, McpClientError> {
        let endpoint_url = validate_endpoint_url(&config.endpoint)?;
        let http = reqwest::Client::builder()
            .timeout(Duration::from_millis(
                config.timeout_ms.clamp(1_000, 60_000),
            ))
            .build()
            .map_err(|e| McpClientError::Http(e.to_string()))?;
        Ok(Self {
            config,
            endpoint_url,
            http,
        })
    }

    pub fn server_id(&self) -> &str {
        &self.config.server_id
    }

    pub fn token_available(&self) -> bool {
        read_token_file(&self.config.token_file).is_ok()
    }

    /// Fast health check against `<origin>/health` (2s timeout) so Phoenix degrades gracefully
    /// whenever the Kammi gateway is stopped.
    pub async fn is_gateway_online(&self) -> bool {
        if !self.token_available() {
            return false;
        }
        let Ok(mut health_url) = Url::parse(self.endpoint_url.as_str()) else {
            return false;
        };
        health_url.set_path("/health");
        health_url.set_query(None);
        self.http
            .get(health_url)
            .timeout(Duration::from_secs(2))
            .send()
            .await
            .is_ok_and(|r| r.status().is_success())
    }

    /// Performs MCP `initialize` + `tools/list` and returns ONLY tools permitted by the
    /// client-side read-only allowlist.
    pub async fn discover_readonly_tools(&self) -> Result<Vec<McpToolSpec>, McpClientError> {
        let token = read_token_file(&self.config.token_file)?;
        let _init = self
            .post_jsonrpc(
                &token,
                json!({
                    "jsonrpc": "2.0",
                    "id": 1,
                    "method": "initialize",
                    "params": {
                        "protocolVersion": "2025-11-25",
                        "capabilities": {},
                        "clientInfo": { "name": "phoenix-native", "version": "0.1.0" }
                    }
                }),
            )
            .await?;

        let list_res = self
            .post_jsonrpc(
                &token,
                json!({
                    "jsonrpc": "2.0",
                    "id": 2,
                    "method": "tools/list",
                    "params": {}
                }),
            )
            .await?;

        let raw_tools = list_res
            .get("tools")
            .and_then(Value::as_array)
            .ok_or_else(|| McpClientError::Protocol("tools/list missing 'tools' array".into()))?;

        let mut allowed = Vec::new();
        for tool in raw_tools {
            let Some(name) = tool.get("name").and_then(Value::as_str) else {
                continue;
            };
            if !is_readonly_allowed(name) {
                continue;
            }
            let description = tool
                .get("description")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
            let input_schema = tool
                .get("inputSchema")
                .cloned()
                .unwrap_or_else(|| json!({ "type": "object", "properties": {} }));
            allowed.push(McpToolSpec {
                name: name.to_string(),
                description,
                input_schema,
            });
        }
        Ok(allowed)
    }

    /// Executes a tool call on behalf of an autonomous model turn.
    /// Hard-enforces [`READ_ONLY_LIBRARY_TOOLS`] before any network call.
    pub async fn call_tool_for_model(
        &self,
        tool_name: &str,
        arguments: Value,
    ) -> Result<McpToolOutcome, McpClientError> {
        let trimmed = tool_name.trim();
        if !is_readonly_allowed(trimmed) {
            return Err(McpClientError::PolicyDenied(trimmed.to_string()));
        }
        self.call_tool_raw(trimmed, arguments).await
    }

    /// Executes an explicit user-triggered Owner UI action (e.g. saving a checkpoint or
    /// annotating a peer note) outside autonomous model turns.
    pub async fn call_tool_explicit_user_action(
        &self,
        tool_name: &str,
        arguments: Value,
    ) -> Result<McpToolOutcome, McpClientError> {
        self.call_tool_raw(tool_name.trim(), arguments).await
    }

    /// Reads the unified `lab_board` tool strictly in read-only mode (`inbox`, `thread`, `search`),
    /// denying mutating `post` / `ack` actions locally before any network request.
    pub async fn call_lab_board_read(
        &self,
        arguments: Value,
    ) -> Result<McpToolOutcome, McpClientError> {
        let action = arguments
            .get("action")
            .and_then(Value::as_str)
            .unwrap_or("")
            .trim()
            .to_ascii_lowercase();
        if !matches!(action.as_str(), "inbox" | "thread" | "search") {
            return Err(McpClientError::PolicyDenied(format!("lab_board:{action}")));
        }
        self.call_tool_raw("lab_board", arguments).await
    }

    async fn call_tool_raw(
        &self,
        trimmed: &str,
        arguments: Value,
    ) -> Result<McpToolOutcome, McpClientError> {
        let token = read_token_file(&self.config.token_file)?;
        let args_obj = if arguments.is_object() {
            arguments
        } else {
            json!({})
        };
        let args_json = serde_json::to_string(&args_obj).unwrap_or_else(|_| "{}".into());
        let args_sha256 = sha256_hex(args_json.as_bytes());

        let started = Instant::now();
        let rpc_res = self
            .post_jsonrpc(
                &token,
                json!({
                    "jsonrpc": "2.0",
                    "id": 3,
                    "method": "tools/call",
                    "params": {
                        "name": trimmed,
                        "arguments": args_obj
                    }
                }),
            )
            .await?;
        let latency_ms = started.elapsed().as_millis() as u64;

        let is_error = rpc_res
            .get("isError")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let raw_text = extract_tool_text(&rpc_res);
        let (bounded, truncated) = truncate_utf8(&raw_text, self.config.max_result_bytes);
        let result_sha256 = sha256_hex(bounded.as_bytes());

        Ok(McpToolOutcome {
            server_id: self.config.server_id.clone(),
            tool_name: trimmed.to_string(),
            args_json,
            args_sha256,
            result_text: bounded,
            result_sha256,
            is_error,
            truncated,
            untrusted_source_material: true,
            latency_ms,
        })
    }

    async fn post_jsonrpc(&self, token: &str, payload: Value) -> Result<Value, McpClientError> {
        let resp = self
            .http
            .post(self.endpoint_url.clone())
            .bearer_auth(token)
            .header("Accept", "application/json")
            .json(&payload)
            .send()
            .await
            .map_err(|e| McpClientError::Http(e.to_string()))?;

        let status = resp.status();
        let body: Value = resp
            .json()
            .await
            .map_err(|e| McpClientError::Protocol(format!("HTTP {status} invalid JSON: {e}")))?;

        if let Some(err) = body.get("error") {
            let code = err.get("code").and_then(Value::as_i64).unwrap_or(-32000);
            let message = err
                .get("message")
                .and_then(Value::as_str)
                .unwrap_or("unknown MCP error")
                .to_string();
            return Err(McpClientError::Rpc { code, message });
        }
        if !status.is_success() {
            return Err(McpClientError::Http(format!("HTTP {status}")));
        }
        body.get("result")
            .cloned()
            .ok_or_else(|| McpClientError::Protocol("missing 'result' in JSON-RPC reply".into()))
    }
}

fn read_token_file(path: &Path) -> Result<String, McpClientError> {
    let raw = fs::read_to_string(path)
        .map_err(|_| McpClientError::MissingTokenFile(path.display().to_string()))?;
    let trimmed = raw.trim().to_string();
    if trimmed.len() < 12 {
        return Err(McpClientError::MissingTokenFile(path.display().to_string()));
    }
    Ok(trimmed)
}

fn extract_tool_text(result: &Value) -> String {
    if let Some(items) = result.get("content").and_then(Value::as_array) {
        let joined: Vec<&str> = items
            .iter()
            .filter_map(|item| item.get("text").and_then(Value::as_str))
            .collect();
        if !joined.is_empty() {
            return joined.join("\n");
        }
    }
    if let Some(sc) = result.get("structuredContent") {
        return serde_json::to_string_pretty(sc).unwrap_or_else(|_| "{}".into());
    }
    serde_json::to_string_pretty(result).unwrap_or_else(|_| "{}".into())
}

fn truncate_utf8(input: &str, max_bytes: usize) -> (String, bool) {
    if input.len() <= max_bytes {
        return (input.to_string(), false);
    }
    let mut end = max_bytes.min(input.len());
    while end > 0 && !input.is_char_boundary(end) {
        end -= 1;
    }
    let mut out = input[..end].to_string();
    out.push_str("\n[truncated by phoenix-mcp-client size cap]");
    (out, true)
}

fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write as _;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn endpoint_validation_allows_loopback_and_https_and_rejects_remote_http() {
        assert!(validate_endpoint_url("http://127.0.0.1:4196/mcp/v1").is_ok());
        assert!(validate_endpoint_url("http://localhost:4196/mcp/v1").is_ok());
        assert!(validate_endpoint_url("https://kammi-link.kittcloudworx.dpdns.org/mcp/v1").is_ok());
        assert!(validate_endpoint_url("http://example.com/mcp/v1").is_err());
        assert!(validate_endpoint_url("file:///etc/passwd").is_err());
    }

    #[tokio::test]
    async fn autonomous_model_write_tool_is_denied_locally_before_network() {
        let client = McpClient::new(McpClientConfig {
            token_file: PathBuf::from("nonexistent.token"),
            ..Default::default()
        })
        .unwrap();

        let err = client
            .call_tool_for_model("board_post_test_message", json!({ "body": "sneaky write" }))
            .await
            .expect_err("write tool must be blocked locally");

        assert!(matches!(err, McpClientError::PolicyDenied(_)));
    }

    #[test]
    fn openai_tool_conversion_and_utf8_truncation_are_safe() {
        let spec = McpToolSpec {
            name: "library_search".into(),
            description: "Search lab library".into(),
            input_schema: json!({ "type": "object", "properties": { "query": { "type": "string" } } }),
        };
        let oai = spec.to_openai_tool();
        assert_eq!(oai["type"], "function");
        assert_eq!(oai["function"]["name"], "library_search");

        let (cut, truncated) = truncate_utf8("🦊🦊🦊🦊", 6);
        assert!(truncated);
        assert!(cut.starts_with('🦊'));
    }

    #[tokio::test]
    async fn live_loopback_gateway_discovery_search_and_custody_rejection() {
        let client = McpClient::new(McpClientConfig::default()).unwrap();
        if !client.is_gateway_online().await {
            // Skip cleanly on hosts where kammi-link-gateway is not running.
            return;
        }
        let tools = client
            .discover_readonly_tools()
            .await
            .expect("discover tools");
        assert!(
            tools.len() >= 6,
            "expected >= 6 read-only tools, got {}",
            tools.len()
        );
        assert!(
            !tools.iter().any(|t| t.name == "board_post_test_message"),
            "write tool must never appear in read-only discovery"
        );

        let search = client
            .call_tool_for_model(
                "library_search",
                json!({ "query": "phoenix-qps-revc-owner-closeout", "limit": 5 }),
            )
            .await
            .expect("live QPS closeout search");
        assert!(!search.is_error);
        assert!(search.untrusted_source_material);
        assert!(search
            .result_text
            .contains("phoenix-qps-revc-owner-closeout"));

        let custody_err = client
            .call_tool_for_model(
                "library_get_record",
                json!({ "key": "custody:v1-terminal-freeze-grant-v01" }),
            )
            .await
            .expect_err("custody namespace must be rejected with -32003");
        match custody_err {
            McpClientError::Rpc { code, .. } => assert_eq!(code, -32003),
            other => panic!("expected RPC -32003, got {other:?}"),
        }
    }

    #[tokio::test]
    async fn lab_board_read_gate_denies_post_and_ack_locally() {
        let client = McpClient::new(McpClientConfig::default()).unwrap();
        let post_err = client
            .call_lab_board_read(json!({ "action": "post", "body": "x" }))
            .await
            .unwrap_err();
        assert!(matches!(post_err, McpClientError::PolicyDenied(_)));
        let ack_err = client
            .call_lab_board_read(json!({ "action": "ack", "up_to_sequence": 1 }))
            .await
            .unwrap_err();
        assert!(matches!(ack_err, McpClientError::PolicyDenied(_)));
        let model_err = client
            .call_tool_for_model("lab_board", json!({ "action": "inbox" }))
            .await
            .unwrap_err();
        assert!(matches!(model_err, McpClientError::PolicyDenied(_)));
    }
}
