use loom_broker::actor::ActorSession;
use loom_broker::mcp::{dispatch_loom_mcp, trigger_cancel_key, CancelKey, MAX_CODE_BYTES, MAX_INPUTS_BYTES};
use loom_broker::LoomBroker;
use loom_contracts::{build_contract_matrix, ClientChannel, RawDescriptorBundle};
use loom_sandbox::job_object::RunCancellation;
use loom_sandbox::SandboxBudget;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::{self, BufRead, Write};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::TrySendError;
use std::sync::{mpsc, Arc, Mutex};
use std::thread;

const MAX_FRAME_BYTES: usize = 262_144;
const MAX_QUEUED_RUNS: usize = 8;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ServerLaunchConfig {
    principal_id: String,
    channel: String,
    domains: Vec<String>,
    #[serde(default)]
    writable: Vec<String>,
    #[serde(default)]
    oauth_scopes: Vec<String>,
    #[serde(default)]
    allow_disposable_foundry: bool,
    database_path: PathBuf,
    #[serde(default)]
    foundry_fixture_path: Option<PathBuf>,
    workspace_exe: PathBuf,
    matrix_descriptors_path: PathBuf,
    #[serde(default)]
    max_budget: Option<SandboxBudget>,
}

fn parse_channel(s: &str) -> Result<ClientChannel, String> {
    match s {
        "stdio" | "Stdio" => Ok(ClientChannel::Stdio),
        "tunnel" | "tunnel_equivalent" | "TunnelEquivalent" => Ok(ClientChannel::TunnelEquivalent),
        "gemini" | "Gemini" => Ok(ClientChannel::Gemini),
        "foundry" | "conditional_foundry" | "ConditionalFoundry" => Ok(ClientChannel::ConditionalFoundry),
        other => Err(format!("invalid channel: {other}")),
    }
}

struct WorkItem {
    id: Value,
    method: String,
    params: Value,
    cancel_keys: Vec<CancelKey>,
    preregistered_cancel: Option<RunCancellation>,
}

fn format_reply(id: Value, payload: &Value) -> Value {
    let mut reply = serde_json::Map::new();
    reply.insert("jsonrpc".into(), json!("2.0"));
    reply.insert("id".into(), id);
    if let Some(res) = payload.get("result") {
        reply.insert("result".into(), res.clone());
    } else if let Some(err) = payload.get("error") {
        reply.insert("error".into(), err.clone());
    }
    Value::Object(reply)
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let cfg_path = std::env::args()
        .nth(1)
        .ok_or("usage: loom_mcp_server <launch_config.json>")?;
    let cfg_bytes = fs::read(&cfg_path)?;
    let cfg: ServerLaunchConfig = serde_json::from_slice(&cfg_bytes)?;

    if let Some(ref fpath) = cfg.foundry_fixture_path {
        let lower = fpath.to_string_lossy().to_ascii_lowercase();
        if lower.contains("foundry-fdr11-v02-soak") {
            return Err("refusing access to active 24h Foundry soak state".into());
        }
    }

    let session = Arc::new(ActorSession {
        principal_id: cfg.principal_id,
        channel: parse_channel(&cfg.channel)?,
        domains: cfg.domains.into_iter().collect::<BTreeSet<_>>(),
        writable: cfg.writable.into_iter().collect::<BTreeSet<_>>(),
        oauth_scopes: cfg.oauth_scopes.into_iter().collect::<BTreeSet<_>>(),
        allow_disposable_foundry: cfg.allow_disposable_foundry,
        database_path: cfg.database_path,
        foundry_fixture_path: cfg.foundry_fixture_path,
        workspace_exe: cfg.workspace_exe,
        max_budget: cfg.max_budget.unwrap_or_default(),
    });

    let raw_bytes = fs::read(&cfg.matrix_descriptors_path)?;
    let raw: RawDescriptorBundle = serde_json::from_slice(&raw_bytes)?;
    let matrix = build_contract_matrix(&raw)?;

    let mut broker = LoomBroker::new(matrix);
    let active_cancels: Arc<Mutex<BTreeMap<CancelKey, RunCancellation>>> =
        Arc::new(Mutex::new(BTreeMap::new()));
    let next_token = AtomicU64::new(1);

    // Bounded stdout writer channel so slow readers cannot grow memory unboundedly.
    let (out_tx, out_rx) = mpsc::sync_channel::<String>(64);
    let writer_handle = thread::spawn(move || {
        let mut stdout = io::stdout();
        for msg in out_rx {
            if writeln!(stdout, "{msg}").is_err() {
                break;
            }
            let _ = stdout.flush();
        }
    });

    // Bounded execution queue (`MAX_QUEUED_RUNS = 8`) so overload is rejected immediately without blocking cancellation!
    let (work_tx, work_rx) = mpsc::sync_channel::<WorkItem>(MAX_QUEUED_RUNS);
    let cancels_for_worker = active_cancels.clone();
    let out_tx_worker = out_tx.clone();
    let session_worker = session.clone();
    let worker_handle = thread::spawn(move || {
        for item in work_rx {
            let payload = if item.method == "initialize" {
                json!({
                    "result": {
                        "protocolVersion": "2024-11-05",
                        "serverInfo": { "name": "orraenix-loom-v01", "version": "0.2.0" },
                        "capabilities": { "tools": {} }
                    }
                })
            } else {
                dispatch_loom_mcp(
                    &mut broker,
                    &session_worker,
                    &item.method,
                    &item.params,
                    &cancels_for_worker,
                    item.preregistered_cancel,
                )
            };
            if !item.cancel_keys.is_empty() {
                if let Ok(mut guard) = cancels_for_worker.lock() {
                    for k in &item.cancel_keys {
                        guard.remove(k);
                    }
                }
            }
            let reply_json = format_reply(item.id, &payload);
            let _ = out_tx_worker.send(reply_json.to_string());
        }
        broker.worker.kill_and_clear();
    });

    // Dedicated stdin reader thread handles cancel requests, frame caps, duplicate IDs, and overload immediately!
    let stdin = io::stdin();
    let mut locked = stdin.lock();
    let mut raw_buf = Vec::new();
    loop {
        raw_buf.clear();
        let n = locked.read_until(b'\n', &mut raw_buf)?;
        if n == 0 {
            break;
        }
        if raw_buf.len() > MAX_FRAME_BYTES {
            let err = json!({"jsonrpc":"2.0","id":null,"error":{"code":-32600,"message":"Frame exceeds 262144 byte limit"}});
            let _ = out_tx.try_send(err.to_string());
            continue;
        }
        let Ok(line) = std::str::from_utf8(&raw_buf) else {
            let err = json!({"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Invalid UTF-8 frame"}});
            let _ = out_tx.try_send(err.to_string());
            continue;
        };
        if line.trim().is_empty() {
            continue;
        }
        let Ok(req) = serde_json::from_str::<Value>(line) else {
            let err = json!({"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Parse error"}});
            let _ = out_tx.try_send(err.to_string());
            continue;
        };
        let method = req.get("method").and_then(Value::as_str).unwrap_or_default().to_string();
        let params = req.get("params").cloned().unwrap_or_else(|| json!({}));

        // Immediate same-connection JSON-RPC notification cancellation (`notifications/cancelled` / `$/cancelRequest`)
        if method == "notifications/cancelled" || method == "$/cancelRequest" {
            if let Some(req_id_val) = params.get("requestId") {
                if let Some(key) = CancelKey::from_jsonrpc_id(req_id_val) {
                    let _ = trigger_cancel_key(&active_cancels, &key);
                }
            } else if let Some(cid) = params.get("cancel_id").and_then(Value::as_str) {
                let _ = trigger_cancel_key(&active_cancels, &CancelKey::Explicit(cid.to_string()));
            }
            continue;
        }

        let Some(id) = req.get("id").cloned() else {
            continue;
        };

        // Immediate same-connection explicit cancellation (`orraenix_program_cancel`) strictly by Explicit key!
        if method == "tools/call" && params.get("name").and_then(Value::as_str) == Some("orraenix_program_cancel") {
            let cid = params
                .get("arguments")
                .and_then(|a| a.get("cancel_id"))
                .and_then(Value::as_str)
                .unwrap_or_default();
            let found = trigger_cancel_key(&active_cancels, &CancelKey::Explicit(cid.to_string()));
            let payload = json!({
                "result": {
                    "isError": false,
                    "content": [{ "type": "text", "text": serde_json::to_string(&json!({"cancelled": found})).unwrap() }]
                }
            });
            let _ = out_tx.try_send(format_reply(id, &payload).to_string());
            continue;
        }

        // Pre-validate oversized program code/inputs & register execution-specific RunCancellation (zero shared hooks!)
        let mut cancel_keys = Vec::new();
        let mut preregistered_cancel = None;
        if method == "tools/call" && params.get("name").and_then(Value::as_str) == Some("orraenix_program_run") {
            if let Some(args) = params.get("arguments") {
                if let Some(code) = args.get("code").and_then(Value::as_str) {
                    if code.len() > MAX_CODE_BYTES {
                        let err = json!({"error":{"code":-32602,"message":"code exceeds 65536 byte limit"}});
                        let _ = out_tx.try_send(format_reply(id, &err).to_string());
                        continue;
                    }
                }
                if let Some(inp) = args.get("inputs") {
                    if serde_json::to_vec(inp).map(|v| v.len()).unwrap_or(usize::MAX) > MAX_INPUTS_BYTES {
                        let err = json!({"error":{"code":-32602,"message":"inputs exceed 65536 byte limit"}});
                        let _ = out_tx.try_send(format_reply(id, &err).to_string());
                        continue;
                    }
                }
                if let Some(cid) = args.get("cancel_id").and_then(Value::as_str) {
                    cancel_keys.push(CancelKey::Explicit(cid.to_string()));
                }
            }
            if let Some(rpc_key) = CancelKey::from_jsonrpc_id(&id) {
                cancel_keys.push(rpc_key);
            }

            let run_token = next_token.fetch_add(1, Ordering::Relaxed);
            let run_cancel = RunCancellation::new(run_token);
            let mut duplicate_found = false;
            if let Ok(mut guard) = active_cancels.lock() {
                for k in &cancel_keys {
                    if guard.contains_key(k) {
                        duplicate_found = true;
                        break;
                    }
                }
                if !duplicate_found {
                    for k in &cancel_keys {
                        guard.insert(k.clone(), run_cancel.clone());
                    }
                }
            }
            if duplicate_found {
                let err = json!({"error":{"code":-32602,"message":"Duplicate active request ID or cancel_id"}});
                let _ = out_tx.try_send(format_reply(id, &err).to_string());
                continue;
            }
            preregistered_cancel = Some(run_cancel);
        }

        let item = WorkItem {
            id: id.clone(),
            method,
            params,
            cancel_keys: cancel_keys.clone(),
            preregistered_cancel,
        };
        if let Err(TrySendError::Full(_)) = work_tx.try_send(item) {
            // Release registered keys and return overload immediately WITHOUT blocking cancellation!
            if !cancel_keys.is_empty() {
                if let Ok(mut guard) = active_cancels.lock() {
                    for k in &cancel_keys {
                        guard.remove(k);
                    }
                }
            }
            let err = json!({"error":{"code":-32003,"message":"Execution queue overloaded"}});
            let _ = out_tx.try_send(format_reply(id, &err).to_string());
        }
    }

    drop(work_tx);
    let _ = worker_handle.join();
    drop(out_tx);
    let _ = writer_handle.join();
    Ok(())
}
