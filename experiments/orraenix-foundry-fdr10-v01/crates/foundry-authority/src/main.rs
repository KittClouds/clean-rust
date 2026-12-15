use std::env;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::thread;

use foundry_authority::{FoundryAuthorityEngine, FoundryPrincipal, default_admitted_repos};
use serde_json::{Value, json};

fn main() {
    let args: Vec<String> = env::args().collect();
    let mode = args.get(1).map(String::as_str).unwrap_or("--stdio");
    let state_dir = env::var_os("FOUNDRY_FDR10_STATE_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(r"C:\foundry-fdr10-state"));
    let max_files: usize = env::var("FOUNDRY_FDR10_MAX_FILES_PER_REPO")
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or(140);

    let engine = FoundryAuthorityEngine::open_with_roots(
        &state_dir,
        default_admitted_repos(max_files),
    )
    .expect("initialize shared Foundry authority");
    let shared = Arc::new(Mutex::new(engine));

    match mode {
        "--serve" => {
            let endpoint_file = args
                .get(2)
                .map(PathBuf::from)
                .unwrap_or_else(|| state_dir.join("foundry-endpoint.json"));
            let listener = TcpListener::bind("127.0.0.1:0").expect("bind shared foundry host");
            let addr = listener.local_addr().unwrap().to_string();
            let token = blake3::hash(format!("fdr10-{}-{}", std::process::id(), addr).as_bytes()).to_hex().to_string();
            let tmp = endpoint_file.with_extension("json.tmp");
            if let Some(p) = endpoint_file.parent() {
                let _ = fs::create_dir_all(p);
            }
            fs::write(&tmp, serde_json::to_vec_pretty(&json!({ "addr": addr, "token": token })).unwrap()).unwrap();
            fs::rename(&tmp, &endpoint_file).unwrap();
            eprintln!("foundry-host listening on {addr} (endpoint={})", endpoint_file.display());

            for stream in listener.incoming() {
                if let Ok(s) = stream {
                    let eng = Arc::clone(&shared);
                    let tok = token.clone();
                    thread::spawn(move || handle_tcp_client(s, eng, &tok));
                }
            }
        }
        _ => {
            let stdin = std::io::stdin();
            let mut stdout = std::io::stdout();
            for line in BufReader::new(stdin.lock()).lines().map_while(Result::ok) {
                if line.trim().is_empty() {
                    continue;
                }
                let reply = handle_rpc_line(&line, &shared, None);
                if let Some(r) = reply {
                    let _ = writeln!(stdout, "{r}");
                    let _ = stdout.flush();
                }
            }
        }
    }
}

fn handle_tcp_client(mut stream: TcpStream, shared: Arc<Mutex<FoundryAuthorityEngine>>, expected_token: &str) {
    let Ok(cloned) = stream.try_clone() else {
        return;
    };
    let reader = BufReader::new(cloned);
    for line in reader.lines().map_while(Result::ok) {
        if line.trim().is_empty() {
            continue;
        }
        if let Some(reply) = handle_rpc_line(&line, &shared, Some(expected_token)) {
            if writeln!(stream, "{reply}").is_err() || stream.flush().is_err() {
                break;
            }
        }
    }
}

fn handle_rpc_line(
    line: &str,
    shared: &Arc<Mutex<FoundryAuthorityEngine>>,
    required_token: Option<&str>,
) -> Option<String> {
    let req: Value = match serde_json::from_str(line) {
        Ok(v) => v,
        Err(_) => return Some(json!({"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}}).to_string()),
    };
    let id = req.get("id").cloned().unwrap_or(Value::Null);
    let method = req.get("method").and_then(Value::as_str).unwrap_or("");
    if method == "notifications/initialized" || id.is_null() {
        return None;
    }
    if let Some(tok) = required_token {
        let supplied = req.get("auth_token").and_then(Value::as_str).unwrap_or("");
        if supplied != tok {
            return Some(json!({"jsonrpc":"2.0","id":id,"error":{"code":-32001,"message":"unauthorized connection token"}}).to_string());
        }
    }

    let params = req.get("params").cloned().unwrap_or_else(|| json!({}));
    match method {
        "initialize" => Some(json!({
            "jsonrpc": "2.0",
            "id": id,
            "result": { "protocolVersion": "2024-11-05", "serverInfo": { "name": "foundry-host", "version": "0.1.0" }, "capabilities": { "tools": {} } }
        }).to_string()),
        "tools/call" => {
            let tool = params.get("name").and_then(Value::as_str).unwrap_or("");
            let args = params.get("arguments").cloned().unwrap_or_else(|| json!({}));
            // Authenticated principal MUST come from verified runtime metadata, not arbitrary query params
            let principal_str = req
                .get("authenticated_principal")
                .or_else(|| params.get("authenticated_principal"))
                .and_then(Value::as_str)
                .unwrap_or("unknown");
            let principal = FoundryPrincipal::from_config_principal(principal_str);
            let mut eng = shared.lock().expect("poisoned engine mutex");
            match eng.dispatch_tool(principal, tool, &args) {
                Ok(val) => Some(json!({
                    "jsonrpc": "2.0",
                    "id": id,
                    "result": { "content": [{ "type": "text", "text": serde_json::to_string(&val).unwrap_or_default() }], "structuredContent": val }
                }).to_string()),
                Err(msg) => Some(json!({
                    "jsonrpc": "2.0",
                    "id": id,
                    "result": { "isError": true, "content": [{ "type": "text", "text": msg }] }
                }).to_string()),
            }
        }
        _ => Some(json!({"jsonrpc":"2.0","id":id,"error":{"code":-32601,"message":"method not found"}}).to_string()),
    }
}
