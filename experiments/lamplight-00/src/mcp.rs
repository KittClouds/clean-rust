use std::{collections::BTreeMap, path::Path, process::Stdio};

use anyhow::{Context, Result, bail};
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::{
    io::{AsyncBufReadExt, AsyncWriteExt, BufReader, BufWriter},
    process::{Child, ChildStdin, ChildStdout, Command},
};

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
            "type": "function",
            "function": {
                "name": self.name,
                "description": self.description,
                "parameters": self.input_schema
            }
        })
    }
}

pub struct McpClient {
    _child: Child,
    stdin: BufWriter<ChildStdin>,
    stdout: BufReader<ChildStdout>,
    next_id: u64,
    tools: BTreeMap<String, McpTool>,
}

pub struct ToolCallResult {
    pub text: String,
    pub is_error: bool,
}

impl McpClient {
    pub async fn start(node: &str, reader_script: &Path) -> Result<Self> {
        let mut child = Command::new(node)
            .arg(reader_script)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .with_context(|| format!("start scoped Reader with {node}"))?;
        let stdin = child.stdin.take().context("Reader stdin missing")?;
        let stdout = child.stdout.take().context("Reader stdout missing")?;
        let mut client = Self {
            _child: child,
            stdin: BufWriter::new(stdin),
            stdout: BufReader::new(stdout),
            next_id: 1,
            tools: BTreeMap::new(),
        };

        let init = client
            .request(
                "initialize",
                json!({
                    "protocolVersion": "2025-11-25",
                    "capabilities": {},
                    "clientInfo": {"name": "lamplight-00", "version": "0.1.0"}
                }),
            )
            .await?;
        let server = init
            .pointer("/serverInfo/name")
            .and_then(Value::as_str)
            .unwrap_or_default();
        if server != "kammi-library-reader-desktop" {
            bail!("unexpected MCP Reader identity: {server}");
        }

        let listed = client.request("tools/list", json!({})).await?;
        let tools: Vec<McpTool> = serde_json::from_value(
            listed
                .get("tools")
                .cloned()
                .context("Reader returned no tool catalog")?,
        )?;
        let allowed = ["get_experiment", "read_artifact", "search_library"];
        if tools.len() != allowed.len() {
            bail!("Reader tool scope changed; expected exactly three read-only tools");
        }
        for tool in tools {
            if !allowed.contains(&tool.name.as_str()) || !tool.annotations.read_only {
                bail!(
                    "Reader exposed an unexpected or non-read-only tool: {}",
                    tool.name
                );
            }
            client.tools.insert(tool.name.clone(), tool);
        }
        for name in allowed {
            if !client.tools.contains_key(name) {
                bail!("Reader is missing the expected tool: {name}");
            }
        }
        Ok(client)
    }

    pub fn tools(&self) -> Vec<Value> {
        self.tools.values().map(McpTool::as_openai_tool).collect()
    }

    pub fn tool_names(&self) -> Vec<String> {
        self.tools.keys().cloned().collect()
    }

    pub async fn call(&mut self, name: &str, arguments: Value) -> Result<ToolCallResult> {
        if !self.tools.contains_key(name) {
            bail!("tool denied by LAMPlight read-only allowlist: {name}");
        }
        let result = self
            .request(
                "tools/call",
                json!({
                    "name": name,
                    "arguments": arguments
                }),
            )
            .await?;
        decode_tool_result(&result)
    }

    async fn request(&mut self, method: &str, params: Value) -> Result<Value> {
        let id = self.next_id;
        self.next_id += 1;
        let request = json!({"jsonrpc":"2.0", "id":id, "method":method, "params":params});
        let encoded = serde_json::to_vec(&request)?;
        self.stdin.write_all(&encoded).await?;
        self.stdin.write_all(b"\n").await?;
        self.stdin.flush().await?;

        let mut line = String::new();
        let bytes = self.stdout.read_line(&mut line).await?;
        if bytes == 0 {
            bail!("Reader exited before returning an MCP response");
        }
        let response: Value =
            serde_json::from_str(&line).context("Reader returned invalid JSON-RPC")?;
        if response.get("id").and_then(Value::as_u64) != Some(id) {
            bail!("Reader response id did not match request");
        }
        if let Some(error) = response.get("error") {
            bail!(
                "Reader rejected {method}: {}",
                error
                    .get("message")
                    .and_then(Value::as_str)
                    .unwrap_or("MCP error")
            );
        }
        response
            .get("result")
            .cloned()
            .context("MCP response has no result")
    }
}

fn decode_tool_result(result: &Value) -> Result<ToolCallResult> {
    let is_error = result.get("isError").and_then(Value::as_bool) == Some(true);
    let parts = result
        .get("content")
        .and_then(Value::as_array)
        .context("Reader tool result has no content array")?;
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

    #[test]
    fn only_read_only_reader_tools_become_model_tools() {
        let tool: McpTool = serde_json::from_value(json!({
            "name":"search_library", "description":"search",
            "inputSchema":{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]},
            "annotations":{"readOnlyHint":true}
        })).unwrap();
        assert!(tool.annotations.read_only);
        assert_eq!(tool.as_openai_tool()["function"]["name"], "search_library");
    }

    #[test]
    fn tool_error_is_preserved_as_untrusted_operation_state() {
        let response = decode_tool_result(&json!({
            "isError": true,
            "content": [{"type":"text", "text":"record is outside the approved Reader scope"}]
        }))
        .unwrap();
        assert!(response.is_error);
        assert_eq!(response.text, "record is outside the approved Reader scope");
    }
}
