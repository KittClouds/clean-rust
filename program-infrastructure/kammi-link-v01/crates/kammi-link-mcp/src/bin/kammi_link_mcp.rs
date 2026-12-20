//! Local stdio MCP adapter for Codex, Antigravity, and ChatGPT Desktop local plugins.
//! Reads bearer credentials strictly from `--token-file` or `KAMMI_LINK_TOKEN_FILE`
//! (never via raw CLI arguments).

use anyhow::{anyhow, Result};
use kammi_link_core::JsonRpcResponse;
use serde_json::{json, Value};
use std::io::{self, BufRead, Write};
use std::path::PathBuf;

#[tokio::main]
async fn main() -> Result<()> {
    let mut args = std::env::args().skip(1).peekable();
    if matches!(args.peek().map(String::as_str), Some("stdio")) {
        let _ = args.next();
    }

    let mut endpoint = std::env::var("KAMMI_LINK_ENDPOINT")
        .unwrap_or_else(|_| "http://127.0.0.1:4196/mcp/v1".to_string());
    let mut token_file: Option<PathBuf> = std::env::var("KAMMI_LINK_TOKEN_FILE")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from);
    let mut expected_agent: Option<String> = None;

    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--endpoint" => {
                endpoint = args
                    .next()
                    .ok_or_else(|| anyhow!("missing value for --endpoint"))?;
            }
            "--token-file" => {
                token_file = Some(PathBuf::from(
                    args.next()
                        .ok_or_else(|| anyhow!("missing value for --token-file"))?,
                ));
            }
            "--agent" => {
                expected_agent = Some(
                    args.next()
                        .ok_or_else(|| anyhow!("missing value for --agent"))?,
                );
            }
            "--token" => {
                return Err(anyhow!(
                    "raw --token CLI flag is disabled for secret hygiene; use --token-file or KAMMI_LINK_TOKEN_FILE"
                ));
            }
            other => {
                return Err(anyhow!("unknown argument '{other}'"));
            }
        }
    }

    let tok_path = token_file.ok_or_else(|| {
        anyhow!("missing --token-file <path> or KAMMI_LINK_TOKEN_FILE environment variable")
    })?;
    let token = std::fs::read_to_string(&tok_path)
        .map_err(|e| anyhow!("failed to read token file '{}': {e}", tok_path.display()))?
        .trim()
        .to_string();
    if token.is_empty() {
        return Err(anyhow!("token file '{}' is empty", tok_path.display()));
    }

    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(30))
        .build()?;

    if let Some(ref claimed) = expected_agent {
        let probe: Value = client
            .post(&endpoint)
            .bearer_auth(&token)
            .header("X-Kammi-Link-Stdio-Client", "1")
            .json(&json!({
                "jsonrpc": "2.0",
                "id": 0,
                "method": "tools/call",
                "params": { "name": "connector_whoami", "arguments": {} }
            }))
            .send()
            .await
            .map_err(|e| anyhow!("failed to reach gateway '{endpoint}': {e}"))?
            .json()
            .await?;
        let actual_agent = probe["result"]["structuredContent"]["agent_id"]
            .as_str()
            .unwrap_or("");
        if actual_agent != claimed.trim() {
            return Err(anyhow!(
                "credential identity mismatch: token belongs to '{actual_agent}', not --agent '{}'",
                claimed.trim()
            ));
        }
    }

    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    for line_res in stdin.lock().lines() {
        let line = line_res?;
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let val: Value = match serde_json::from_str(trimmed) {
            Ok(v) => v,
            Err(e) => {
                let err =
                    JsonRpcResponse::err(Some(Value::Null), -32700, format!("Parse error: {e}"));
                writeln!(out, "{}", serde_json::to_string(&err)?)?;
                out.flush()?;
                continue;
            }
        };
        let is_notification = val.get("id").is_none();
        let req_id = val.get("id").cloned();

        let http_res = client
            .post(&endpoint)
            .bearer_auth(&token)
            .header("X-Kammi-Link-Stdio-Client", "1")
            .header("Content-Type", "application/json")
            .body(trimmed.to_string())
            .send()
            .await;

        match http_res {
            Ok(resp) => {
                if is_notification || resp.status() == reqwest::StatusCode::ACCEPTED {
                    continue;
                }
                let text = resp.text().await?;
                if !text.trim().is_empty() {
                    writeln!(out, "{}", text.trim())?;
                    out.flush()?;
                }
            }
            Err(e) => {
                if !is_notification {
                    let err = JsonRpcResponse::err(
                        req_id.or(Some(Value::Null)),
                        -32000,
                        format!("gateway transport error: {e}"),
                    );
                    writeln!(out, "{}", serde_json::to_string(&err)?)?;
                    out.flush()?;
                }
            }
        }
    }

    Ok(())
}
