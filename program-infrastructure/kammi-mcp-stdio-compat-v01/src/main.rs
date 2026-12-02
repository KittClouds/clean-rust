//! `kammi-mcp-compat`: the V02 `kammi-mcp` stdio bridge plus MCP protocol-version negotiation.
//!
//! Copied from `kammi-v3-custody-v02/crates/kammi-v3-mcp/src/bin/kammi_mcp_stdio.rs` (the source of
//! the installed `C:\Program Files\KammiV3\bin\kammi-mcp.exe`, sha256 1b561636...). The only
//! behavioural change: an `initialize` request whose `protocolVersion` the live V02 `kammid` does not
//! support is rewritten to the daemon's latest supported version before forwarding. Per the MCP
//! lifecycle spec, a server that does not support the client's requested version answers with a
//! version it does support, and the client decides whether to proceed. V02 `kammid` instead
//! returns -32602, which made newer clients (protocol 2025-11-25) fail to connect.
//!
//! Authentication, role checks and namespace denials remain entirely inside `kammid`; this bridge
//! never inspects or logs the token beyond attaching it as the bearer header, exactly as before.

use serde_json::Value;
use std::io::{self, BufRead, Write};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;

/// Versions accepted by V02 `kammid` (`SUPPORTED_MCP_VERSIONS` in kammi-v3-custody-v02), newest first.
const DAEMON_SUPPORTED_VERSIONS: &[&str] = &["2025-03-26", "2024-11-05"];

/// If `msg` is an `initialize` request asking for a protocol version the daemon does not support,
/// rewrite it to the daemon's newest version. Returns the (possibly rewritten) body and, when a
/// rewrite happened, the originally requested version.
fn negotiate_initialize(body: &str, parsed: Option<&Value>) -> (String, Option<String>) {
    let Some(v) = parsed else {
        return (body.to_string(), None);
    };
    if v.get("method").and_then(Value::as_str) != Some("initialize") {
        return (body.to_string(), None);
    }
    let Some(requested) = v
        .get("params")
        .and_then(|p| p.get("protocolVersion"))
        .and_then(Value::as_str)
    else {
        return (body.to_string(), None);
    };
    if DAEMON_SUPPORTED_VERSIONS.contains(&requested) {
        return (body.to_string(), None);
    }
    let requested = requested.to_string();
    let mut rewritten = v.clone();
    rewritten["params"]["protocolVersion"] = Value::String(DAEMON_SUPPORTED_VERSIONS[0].to_string());
    (rewritten.to_string(), Some(requested))
}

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
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let parsed = serde_json::from_str::<Value>(trimmed).ok();
        let is_valid_notification = parsed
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
            .unwrap_or(Value::Null);

        let (body, rewritten_from) = negotiate_initialize(trimmed, parsed.as_ref());
        if let Some(requested) = rewritten_from {
            eprintln!(
                "kammi-mcp-compat: client requested protocolVersion '{requested}'; offering daemon-supported '{}'",
                DAEMON_SUPPORTED_VERSIONS[0]
            );
        }

        match post_mcp(&addr, token.as_deref(), &body).await {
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

#[cfg(test)]
mod tests {
    use super::*;

    fn run(body: &str) -> (Value, Option<String>) {
        let parsed: Value = serde_json::from_str(body).unwrap();
        let (out, from) = negotiate_initialize(body, Some(&parsed));
        (serde_json::from_str(&out).unwrap(), from)
    }

    #[test]
    fn newer_client_version_is_rewritten_to_daemon_latest() {
        let (v, from) = run(r#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"x","version":"1"}}}"#);
        assert_eq!(from.as_deref(), Some("2025-11-25"));
        assert_eq!(v["params"]["protocolVersion"], "2025-03-26");
        assert_eq!(v["params"]["clientInfo"]["name"], "x");
        assert_eq!(v["id"], 0);
    }

    #[test]
    fn supported_versions_pass_through_unchanged() {
        for ver in DAEMON_SUPPORTED_VERSIONS {
            let body = format!(r#"{{"jsonrpc":"2.0","id":1,"method":"initialize","params":{{"protocolVersion":"{ver}"}}}}"#);
            let parsed: Value = serde_json::from_str(&body).unwrap();
            let (out, from) = negotiate_initialize(&body, Some(&parsed));
            assert_eq!(out, body);
            assert!(from.is_none());
        }
    }

    #[test]
    fn non_initialize_and_unparsable_untouched() {
        let body = r#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"protocolVersion":"2025-11-25"}}"#;
        let parsed: Value = serde_json::from_str(body).unwrap();
        assert_eq!(negotiate_initialize(body, Some(&parsed)), (body.to_string(), None));
        assert_eq!(negotiate_initialize("not json", None), ("not json".to_string(), None));
    }

    #[test]
    fn non_string_version_left_for_daemon_to_reject() {
        let body = r#"{"jsonrpc":"2.0","id":3,"method":"initialize","params":{"protocolVersion":7}}"#;
        let parsed: Value = serde_json::from_str(body).unwrap();
        assert_eq!(negotiate_initialize(body, Some(&parsed)), (body.to_string(), None));
    }
}
