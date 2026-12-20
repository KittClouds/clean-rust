//! Thin MCP `stdio` shim (`kammi-mcp`) for Antigravity, Codex, Claude Code, and custom clients.
//!
//! Reads newline-delimited JSON-RPC 2.0 requests from stdin, forwards each call to the single-owner
//! `kammid` daemon's `/mcp` HTTP endpoint (default `127.0.0.1:4193`), and writes the JSON-RPC
//! response line to stdout. This lets unlimited concurrent MCP clients share one `mentedb` database
//! with zero `LOCK` contention.

use std::io::{self, BufRead, Write};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;

fn parse_addr_and_token() -> Result<(String, Option<String>), String> {
    let mut addr = std::env::var("KAMMI_V3_ADDR").unwrap_or_else(|_| "127.0.0.1:4193".to_string());
    let mut token = std::env::var("KAMMI_V3_TOKEN")
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    let mut token_file = std::env::var("KAMMI_V3_TOKEN_FILE")
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());

    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--addr" => {
                if let Some(v) = args.next() {
                    addr = v;
                }
            }
            "--token-file" => {
                token_file = args.next();
            }
            "--token" => {
                return Err(
                    "passing bearer token via '--token' CLI argument is disabled (G9 security hardening); use '--token-file <path>' or KAMMI_V3_TOKEN / KAMMI_V3_TOKEN_FILE"
                        .into(),
                );
            }
            _ => {}
        }
    }
    if let Some(path) = token_file {
        let raw = std::fs::read_to_string(&path)
            .map_err(|e| format!("failed to read token file '{path}': {e}"))?;
        let trimmed = raw.trim().to_string();
        if trimmed.is_empty() {
            return Err(format!("token file '{path}' is empty"));
        }
        token = Some(trimmed);
    }
    Ok((addr, token))
}

async fn post_mcp(addr: &str, token: Option<&str>, body: &str) -> Result<String, String> {
    let mut stream = TcpStream::connect(addr)
        .await
        .map_err(|e| format!("cannot connect to kammid at {addr}: {e}"))?;

    let mut req = format!(
        "POST /mcp HTTP/1.1\r\nHost: {addr}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n",
        body.len()
    );
    if let Some(tok) = token {
        req.push_str(&format!("Authorization: Bearer {tok}\r\n"));
    }
    req.push_str("\r\n");
    req.push_str(body);

    stream
        .write_all(req.as_bytes())
        .await
        .map_err(|e| format!("write error: {e}"))?;
    stream
        .flush()
        .await
        .map_err(|e| format!("flush error: {e}"))?;

    let mut resp_bytes = Vec::new();
    stream
        .read_to_end(&mut resp_bytes)
        .await
        .map_err(|e| format!("read error: {e}"))?;

    let resp_str = String::from_utf8_lossy(&resp_bytes);
    let Some((headers, resp_body)) = resp_str.split_once("\r\n\r\n") else {
        return Err("malformed HTTP response from kammid".into());
    };
    if headers
        .to_ascii_lowercase()
        .contains("transfer-encoding: chunked")
    {
        let mut out = String::new();
        let mut rest = resp_body;
        while let Some((size_hex, after)) = rest.split_once("\r\n") {
            let size = usize::from_str_radix(size_hex.trim(), 16).unwrap_or(0);
            if size == 0 {
                break;
            }
            if after.len() < size {
                break;
            }
            out.push_str(&after[..size]);
            rest = after[size..].trim_start_matches("\r\n");
        }
        Ok(out)
    } else {
        Ok(resp_body.trim().to_string())
    }
}

#[tokio::main(flavor = "current_thread")]
async fn main() {
    let (addr, token) = match parse_addr_and_token() {
        Ok(pair) => pair,
        Err(msg) => {
            eprintln!("kammi-mcp configuration error: {msg}");
            std::process::exit(2);
        }
    };
    let stdin = io::stdin();
    let mut stdout = io::stdout();

    for line_res in stdin.lock().lines() {
        let Ok(line) = line_res else {
            break;
        };
        // Windows consoles/pipes with a UTF-8 code page prepend a BOM to the first line.
        let trimmed = line.trim_start_matches('\u{feff}').trim();
        if trimmed.is_empty() {
            continue;
        }
        let parsed = serde_json::from_str::<serde_json::Value>(trimmed).ok();
        let is_valid_notification =
            parsed
                .as_ref()
                .and_then(|v| v.as_object())
                .is_some_and(|obj| {
                    obj.get("jsonrpc").and_then(|j| j.as_str()) == Some("2.0")
                        && obj.get("method").and_then(|m| m.as_str()).is_some()
                        && !obj.contains_key("id")
                });
        let parsed_id = parsed
            .as_ref()
            .and_then(|v| v.get("id").cloned())
            .unwrap_or(serde_json::Value::Null);

        match post_mcp(&addr, token.as_deref(), trimmed).await {
            Ok(resp_body) => {
                if !is_valid_notification && !resp_body.is_empty() {
                    let _ = writeln!(stdout, "{resp_body}");
                    let _ = stdout.flush();
                }
            }
            Err(err_msg) => {
                if !is_valid_notification {
                    let err_json = serde_json::json!({
                        "jsonrpc": "2.0",
                        "id": parsed_id,
                        "error": { "code": -32000, "message": err_msg }
                    });
                    let _ = writeln!(stdout, "{err_json}");
                    let _ = stdout.flush();
                }
            }
        }
    }
}
