use std::{collections::BTreeMap, path::Path, time::Duration};

use anyhow::{Context, Result, bail};
use reqwest::{Client, StatusCode, header};
use serde::Deserialize;
use serde_json::{Map, Value, json};

use crate::oauth;

const ALLOWED_TOOLS: [&str; 9] = [
    "board_ping",
    "connector_whoami",
    "library_find_pain_signals",
    "library_get_record",
    "library_list_campaigns",
    "library_read_artifact",
    "library_search",
    "library_search_hybrid_exp",
    "library_trace_lineage",
];
const EXPECTED_SERVER_NAME: &str = "kammi-lab-library";
pub(crate) const LIBRARY_SEARCH_TOOL: &str = "library_search";

#[derive(Clone, Debug, Default, Deserialize)]
pub struct ToolAnnotations {
    #[serde(rename = "readOnlyHint", default)]
    pub read_only: bool,
}

#[derive(Clone, Debug, Deserialize)]
pub struct McpTool {
    pub name: String,
    #[serde(default)]
    pub description: String,
    #[serde(rename = "inputSchema")]
    pub input_schema: Value,
    #[serde(default)]
    pub annotations: ToolAnnotations,
}

impl McpTool {
    pub fn as_openai_tool(&self) -> Value {
        json!({
            "type":"function",
            "function": {
                "name": self.name,
                "description": self.description,
                "parameters": self.input_schema
            }
        })
    }
}

pub struct McpClient {
    client: Client,
    endpoint: String,
    token: String,
    session_id: Option<String>,
    next_id: u64,
    tools: BTreeMap<String, McpTool>,
    agent_id: String,
    connection_id: String,
    scopes: Vec<String>,
}

pub struct ToolCallResult {
    pub text: String,
    pub is_error: bool,
}

impl McpClient {
    pub async fn connect(endpoint: &str, auth_file: &Path) -> Result<Self> {
        oauth::validate_resource_endpoint(endpoint)?;
        let bundle = oauth::access_bundle(auth_file).await?;
        let client = Client::builder()
            .timeout(Duration::from_secs(45))
            .redirect(reqwest::redirect::Policy::none())
            .build()?;
        let mut mcp = Self {
            client,
            endpoint: endpoint.to_owned(),
            token: bundle.access_token,
            session_id: None,
            next_id: 1,
            tools: BTreeMap::new(),
            agent_id: String::new(),
            connection_id: String::new(),
            scopes: Vec::new(),
        };

        let init = mcp
            .request(
                "initialize",
                json!({
                    "protocolVersion":"2025-11-25",
                    "capabilities":{},
                    "clientInfo":{"name":"lamplight-01","version":"0.1.0"}
                }),
            )
            .await?;
        let server_name = init
            .pointer("/serverInfo/name")
            .and_then(Value::as_str)
            .unwrap_or_default();
        if server_name != EXPECTED_SERVER_NAME {
            bail!("unexpected MCP server identity: {server_name}")
        }
        let _ = mcp.notify("notifications/initialized", json!({})).await;

        let identity = mcp
            .request(
                "tools/call",
                json!({
                    "name":"connector_whoami",
                    "arguments":{}
                }),
            )
            .await?;
        let caller = structured_result(&identity)?;
        let agent_id = caller
            .get("agent_id")
            .and_then(Value::as_str)
            .unwrap_or_default();
        let authenticated = caller.get("authenticated").and_then(Value::as_bool) == Some(true);
        let scopes = caller
            .get("scopes")
            .and_then(Value::as_array)
            .context("identity response omitted scopes")?;
        let read_only =
            scopes.len() == 1 && scopes.first().and_then(Value::as_str) == Some("board:read");
        if !authenticated || agent_id != oauth::expected_agent() || !read_only {
            bail!(
                "authenticated MCP identity does not match the authorized read-only local profile"
            )
        }
        mcp.agent_id = agent_id.to_owned();
        mcp.connection_id = caller
            .get("connection_id")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned();
        if mcp.connection_id.is_empty() {
            bail!("authenticated identity response omitted its connection ID")
        }
        mcp.scopes = scopes
            .iter()
            .filter_map(Value::as_str)
            .map(str::to_owned)
            .collect();

        let listed = mcp.request("tools/list", json!({})).await?;
        let tools: Vec<McpTool> = serde_json::from_value(
            listed
                .get("tools")
                .cloned()
                .context("Library server returned no tool catalog")?,
        )?;
        if tools.len() != ALLOWED_TOOLS.len() {
            bail!("Library tool surface changed; expected the verified nine-tool read-only catalog")
        }
        for tool in tools {
            if !ALLOWED_TOOLS.contains(&tool.name.as_str()) || !tool.annotations.read_only {
                bail!(
                    "unexpected or non-read-only Library tool exposed: {}",
                    tool.name
                )
            }
            mcp.tools.insert(tool.name.clone(), tool);
        }
        for name in ALLOWED_TOOLS {
            if !mcp.tools.contains_key(name) {
                bail!("Library is missing an expected read-only tool: {name}")
            }
        }
        Ok(mcp)
    }

    pub fn tools(&self) -> Vec<Value> {
        self.tools.values().map(McpTool::as_openai_tool).collect()
    }

    pub fn tool_names(&self) -> Vec<String> {
        self.tools.keys().cloned().collect()
    }

    pub fn identity(&self) -> (&str, &str, &[String]) {
        (&self.agent_id, &self.connection_id, &self.scopes)
    }

    pub async fn call(&mut self, name: &str, arguments: Value) -> Result<ToolCallResult> {
        self.call_with_retry_limit(name, arguments, 0).await.0
    }

    pub async fn call_readonly_with_transport_retry(
        &mut self,
        name: &str,
        arguments: Value,
    ) -> (Result<ToolCallResult>, u32) {
        self.call_with_retry_limit(name, arguments, 1).await
    }

    async fn call_with_retry_limit(
        &mut self,
        name: &str,
        arguments: Value,
        max_transport_retries: u32,
    ) -> (Result<ToolCallResult>, u32) {
        if !self.tools.contains_key(name) {
            return (
                Err(anyhow::anyhow!(
                    "tool denied by LAMPlight read-only allowlist: {name}"
                )),
                0,
            );
        }
        let mut transport_retries = 0;
        loop {
            let result = self
                .request(
                    "tools/call",
                    json!({"name":name,"arguments":arguments.clone()}),
                )
                .await;
            match result {
                Ok(value) => {
                    return (decode_tool_result(&value), transport_retries);
                }
                Err(error)
                    if transport_retries < max_transport_retries
                        && retryable_transport_error(&error) =>
                {
                    transport_retries += 1;
                    tokio::time::sleep(Duration::from_millis(150)).await;
                }
                Err(error) => return (Err(error), transport_retries),
            }
        }
    }

    async fn notify(&self, method: &str, params: Value) -> Result<()> {
        let mut request = self
            .client
            .post(&self.endpoint)
            .bearer_auth(&self.token)
            .header(header::CONTENT_TYPE, "application/json")
            .header(header::ACCEPT, "application/json, text/event-stream")
            .header("MCP-Protocol-Version", "2025-11-25");
        if let Some(session_id) = &self.session_id {
            request = request.header("Mcp-Session-Id", session_id);
        }
        let response = request
            .json(&json!({"jsonrpc":"2.0","method":method,"params":params}))
            .send()
            .await
            .context("send MCP initialization notification")?;
        if response.status() != StatusCode::ACCEPTED && !response.status().is_success() {
            bail!(
                "Library MCP notification returned HTTP {}",
                response.status()
            )
        }
        Ok(())
    }

    async fn request(&mut self, method: &str, params: Value) -> Result<Value> {
        let id = self.next_id;
        self.next_id += 1;
        let mut request = self
            .client
            .post(&self.endpoint)
            .bearer_auth(&self.token)
            .header(header::CONTENT_TYPE, "application/json")
            .header(header::ACCEPT, "application/json, text/event-stream")
            .json(&json!({"jsonrpc":"2.0","id":id,"method":method,"params":params}));
        if let Some(session_id) = &self.session_id {
            request = request.header("Mcp-Session-Id", session_id);
        }
        if self.session_id.is_some() {
            request = request.header("MCP-Protocol-Version", "2025-11-25");
        }
        let response = request
            .send()
            .await
            .with_context(|| format!("call Library MCP {method}"))?;
        let status = response.status();
        if status == StatusCode::UNAUTHORIZED {
            bail!("Library MCP authorization expired; rerun LAMPlight-01 --authorize")
        }
        if !status.is_success() {
            bail!("Library MCP {method} returned HTTP {status}")
        }
        if let Some(session_id) = response
            .headers()
            .get("Mcp-Session-Id")
            .and_then(|h| h.to_str().ok())
        {
            self.session_id = Some(session_id.to_owned());
        }
        let content_type = response
            .headers()
            .get(header::CONTENT_TYPE)
            .and_then(|h| h.to_str().ok())
            .unwrap_or_default()
            .to_owned();
        let body = response.text().await.context("read Library MCP response")?;
        let value: Value = if content_type.contains("text/event-stream") {
            parse_sse_json(&body)?
        } else {
            serde_json::from_str(&body).context("Library MCP returned invalid JSON")?
        };
        if value.get("id").and_then(Value::as_u64) != Some(id) {
            bail!("Library MCP response id did not match request")
        }
        if let Some(error) = value.get("error") {
            bail!(
                "Library MCP rejected {method}: {}",
                error
                    .get("message")
                    .and_then(Value::as_str)
                    .unwrap_or("MCP error")
            )
        }
        value
            .get("result")
            .cloned()
            .context("Library MCP response has no result")
    }
}

fn retryable_transport_error(error: &anyhow::Error) -> bool {
    error.chain().any(|cause| {
        cause.downcast_ref::<reqwest::Error>().is_some_and(|error| {
            error.is_timeout() || error.is_connect() || error.is_request() || error.is_body()
        })
    })
}

fn structured_result(result: &Value) -> Result<Value> {
    if let Some(value) = result.get("structuredContent") {
        return Ok(value.clone());
    }
    let text = result
        .pointer("/content/0/text")
        .and_then(Value::as_str)
        .context("identity tool returned no text")?;
    serde_json::from_str(text).context("identity tool returned invalid JSON")
}

pub fn search_metadata_only(result_text: &str) -> Result<Value> {
    let result: Value =
        serde_json::from_str(result_text).context("search result was not valid JSON")?;
    let response_keys = result
        .as_object()
        .map(|object| object.keys().cloned().collect::<Vec<_>>())
        .unwrap_or_default();
    let artifacts = result
        .get("artifact_hits")
        .and_then(Value::as_array)
        .map(|items| {
            items
                .iter()
                .map(|item| {
                    pick_metadata(
                        item,
                        &[
                            "artifact_id",
                            "campaign",
                            "rel_path",
                            "title",
                            "sha256",
                            "bytes",
                            "ext",
                        ],
                    )
                })
                .collect::<Vec<_>>()
        })
        .unwrap_or_default();
    let records = result
        .get("v3_research_records")
        .and_then(Value::as_array)
        .map(|items| {
            items
                .iter()
                .map(|item| pick_metadata(item, &["key", "title", "namespace", "kind", "active"]))
                .collect::<Vec<_>>()
        })
        .unwrap_or_default();
    Ok(json!({
        "response_keys": response_keys,
        "artifact_count": result.get("artifact_count").cloned().unwrap_or(Value::Null),
        "v3_research_count": result.get("v3_research_count").cloned().unwrap_or(Value::Null),
        "artifact_hits": artifacts,
        "v3_research_records": records
    }))
}

fn pick_metadata(value: &Value, keys: &[&str]) -> Value {
    let mut fields = Map::new();
    for key in keys {
        if let Some(value) = value.get(*key) {
            fields.insert((*key).to_owned(), value.clone());
        }
    }
    Value::Object(fields)
}

fn parse_sse_json(body: &str) -> Result<Value> {
    let data = body
        .lines()
        .filter_map(|line| line.strip_prefix("data:"))
        .map(str::trim)
        .find(|line| !line.is_empty())
        .context("Library MCP event stream had no data event")?;
    serde_json::from_str(data).context("Library MCP event contained invalid JSON")
}

fn decode_tool_result(result: &Value) -> Result<ToolCallResult> {
    let is_error = result.get("isError").and_then(Value::as_bool) == Some(true);
    let parts = result
        .get("content")
        .and_then(Value::as_array)
        .context("MCP tool result has no content array")?;
    let mut text = String::new();
    for part in parts {
        if part.get("type").and_then(Value::as_str) == Some("text")
            && let Some(body) = part.get("text").and_then(Value::as_str)
        {
            if !text.is_empty() {
                text.push('\n');
            }
            text.push_str(body);
        }
    }
    Ok(ToolCallResult { text, is_error })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn read_only_call_retries_once_after_transport_drop() {
        use tokio::{
            io::{AsyncReadExt, AsyncWriteExt},
            net::{TcpListener, TcpStream},
        };

        async fn read_http_request(stream: &mut TcpStream) {
            let mut bytes = Vec::new();
            let mut buffer = [0u8; 2048];
            loop {
                let read = stream.read(&mut buffer).await.unwrap();
                if read == 0 {
                    break;
                }
                bytes.extend_from_slice(&buffer[..read]);
                let Some(header_end) = bytes.windows(4).position(|window| window == b"\r\n\r\n")
                else {
                    continue;
                };
                let headers = String::from_utf8_lossy(&bytes[..header_end]);
                let content_length = headers
                    .lines()
                    .find_map(|line| {
                        line.to_ascii_lowercase()
                            .strip_prefix("content-length:")
                            .and_then(|value| value.trim().parse::<usize>().ok())
                    })
                    .unwrap_or(0);
                if bytes.len() >= header_end + 4 + content_length {
                    break;
                }
            }
        }

        let listener = TcpListener::bind(("127.0.0.1", 0)).await.unwrap();
        let address = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let (mut first, _) = listener.accept().await.unwrap();
            read_http_request(&mut first).await;
            drop(first);

            let (mut second, _) = listener.accept().await.unwrap();
            read_http_request(&mut second).await;
            let body = r#"{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"{\"ok\":true}"}]}}"#;
            let response = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                body.len(),
                body
            );
            second.write_all(response.as_bytes()).await.unwrap();
        });

        let tool = McpTool {
            name: "library_search".to_owned(),
            description: String::new(),
            input_schema: json!({"type":"object"}),
            annotations: ToolAnnotations { read_only: true },
        };
        let mut client = McpClient {
            client: Client::builder()
                .timeout(Duration::from_secs(2))
                .build()
                .unwrap(),
            endpoint: format!("http://{address}"),
            token: "synthetic".to_owned(),
            session_id: None,
            next_id: 1,
            tools: BTreeMap::from([("library_search".to_owned(), tool)]),
            agent_id: String::new(),
            connection_id: String::new(),
            scopes: Vec::new(),
        };
        let (result, retries) = client
            .call_readonly_with_transport_retry("library_search", json!({"query":"synthetic"}))
            .await;
        let result = result.unwrap();
        assert_eq!(retries, 1);
        assert_eq!(result.text, r#"{"ok":true}"#);
        server.await.unwrap();
    }

    #[test]
    fn only_the_expected_read_only_library_tools_are_in_scope() {
        assert_eq!(ALLOWED_TOOLS.len(), 9);
        assert!(ALLOWED_TOOLS.contains(&LIBRARY_SEARCH_TOOL));
        assert_eq!(EXPECTED_SERVER_NAME, "kammi-lab-library");
        assert!(ALLOWED_TOOLS.contains(&"library_trace_lineage"));
        assert!(!ALLOWED_TOOLS.contains(&"board_post_test_message"));
        assert!(!ALLOWED_TOOLS.contains(&"notebook_write"));
    }

    #[test]
    fn identity_requires_the_local_probe_and_exact_read_scope() {
        let identity =
            json!({"agent_id":"l0_readonly_probe","authenticated":true,"scopes":["board:read"]});
        let scopes = identity["scopes"].as_array().unwrap();
        assert_eq!(identity["agent_id"], oauth::expected_agent());
        assert_eq!(scopes.len(), 1);
        assert_eq!(scopes[0], "board:read");
        let write = json!({"agent_id":"l0_readonly_probe","authenticated":true,"scopes":["board:read","board:write"]});
        assert_ne!(write["scopes"].as_array().unwrap().len(), 1);
    }

    #[test]
    fn sse_parser_extracts_one_json_event_without_saving_it() {
        let value =
            parse_sse_json("event: message\ndata: {\"jsonrpc\":\"2.0\",\"id\":1}\n\n").unwrap();
        assert_eq!(value["id"], 1);
    }

    #[test]
    fn search_metadata_view_excludes_snippets_and_document_content() {
        let summary = search_metadata_only(
            r#"{"artifact_count":1,"v3_research_count":0,"artifact_hits":[{"artifact_id":"art_123456789","campaign":"demo","rel_path":"demo/report.md","title":"Report","sha256":"abc","bytes":42,"snippet":"private snippet","content":"private document"}],"v3_research_records":[]}"#,
        )
        .unwrap();
        let encoded = summary.to_string();
        assert!(encoded.contains("art_123456789"));
        assert!(encoded.contains("demo/report.md"));
        assert!(
            summary["response_keys"]
                .as_array()
                .unwrap()
                .iter()
                .any(|key| key == "artifact_hits")
        );
        assert!(!encoded.contains("private snippet"));
        assert!(!encoded.contains("private document"));
    }
}
