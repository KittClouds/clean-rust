use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::Arc;
use std::thread;

use foundry_authority_v11::{
    FoundryCapability, FoundryPrincipal, FoundryRuntimeV11, HostTokenRegistry, RepoRootSpec,
    RuntimeConfigV11, now_millis, sample_current_process_telemetry,
};
use foundry_first_breath::DEFAULT_PLUG_PIPE;
use serde_json::{Value, json};

fn default_real_roots() -> Vec<RepoRootSpec> {
    vec![
        RepoRootSpec {
            repo_name: "clean-rust".into(),
            root_path: PathBuf::from(r"C:\code land\clean-rust\rust"),
            max_files: Some(120),
        },
        RepoRootSpec {
            repo_name: "orraea".into(),
            root_path: PathBuf::from(
                r"C:\code land\orraea-grand-foundation-v01\experiments\orraea-grand-foundation-v01\crates",
            ),
            max_files: Some(120),
        },
        RepoRootSpec {
            repo_name: "phoenix".into(),
            root_path: PathBuf::from(r"C:\code land\orraenix-r11-fdr11-v02-rc\apps\phoenix-shell-proof\src"),
            max_files: Some(120),
        },
        RepoRootSpec {
            repo_name: "foundry-archive".into(),
            root_path: PathBuf::from(
                r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr06-v01\crates",
            ),
            max_files: Some(120),
        },
    ]
}

fn handle_client_stream(
    stream: TcpStream,
    rt: Arc<FoundryRuntimeV11>,
    tokens: Arc<HostTokenRegistry>,
    cli_bound_principal: Option<FoundryPrincipal>,
) {
    let _ = stream.set_nodelay(true);
    let Ok(writer_stream) = stream.try_clone() else {
        return;
    };
    let mut reader = BufReader::new(stream);
    let mut writer = writer_stream;
    let mut line = String::new();
    let mut session_principal: Option<FoundryPrincipal> = cli_bound_principal;

    loop {
        line.clear();
        match reader.read_line(&mut line) {
            Ok(0) => break,
            Ok(_) => {
                let trimmed = line.trim();
                if trimmed.is_empty() {
                    continue;
                }
                let resp = match serde_json::from_str::<Value>(trimmed) {
                    Ok(req) => dispatch_authenticated_tcp_frame(
                        &req,
                        &rt,
                        &tokens,
                        &mut session_principal,
                        &mut writer,
                    ),
                    Err(e) => json!({ "ok": false, "error": format!("invalid json request: {e}") }),
                };
                if writeln!(writer, "{resp}").is_err() || writer.flush().is_err() {
                    break;
                }
            }
            Err(_) => break,
        }
    }
}

fn dispatch_authenticated_tcp_frame(
    req: &Value,
    rt: &Arc<FoundryRuntimeV11>,
    tokens: &HostTokenRegistry,
    session_principal: &mut Option<FoundryPrincipal>,
    writer: &mut TcpStream,
) -> Value {
    // Step 1: Verify local transport session identity BEFORE inspecting tools or control ops!
    if let Some(presented_tok) = req.get("auth_token").and_then(|v| v.as_str()) {
        match tokens.verify_token(presented_tok) {
            Some(verified) => {
                if let Some(existing) = *session_principal {
                    if existing != verified {
                        return json!({
                            "ok": false,
                            "error": format!(
                                "access_denied: session already bound to '{}', cannot rebind to '{}'",
                                existing.as_str(),
                                verified.as_str()
                            ),
                            "session_bound": true
                        });
                    }
                } else {
                    *session_principal = Some(verified);
                }
            }
            None => {
                return json!({
                    "ok": false,
                    "error": "access_denied: invalid local transport auth_token",
                    "session_bound": false
                });
            }
        }
    }

    let Some(verified_principal) = *session_principal else {
        return json!({
            "ok": false,
            "error": "access_denied: unauthenticated local transport session (missing auth_token)",
            "session_bound": false
        });
    };

    // Pure auth handshake frame succeeds cleanly once bound
    if req.get("op").and_then(|v| v.as_str()) == Some("auth") {
        return json!({
            "ok": true,
            "session_bound": true,
            "bound_principal": verified_principal.as_str()
        });
    }

    // Detect conflicting client-supplied role metadata and ignore it (host authority ONLY!)
    let mut conflicting_metadata_ignored = false;
    if let Some(claimed) = req
        .get("authenticated_principal")
        .or_else(|| req.get("args").and_then(|a| a.get("authenticated_principal")))
        .and_then(|v| v.as_str())
    {
        if FoundryPrincipal::from_authenticated_id(claimed) != verified_principal {
            conflicting_metadata_ignored = true;
        }
    }

    let tool = req.get("tool").and_then(|v| v.as_str()).unwrap_or("");
    let snap = rt.current_snapshot();

    // Administrative control isolation: ONLY verified `DesktopOwner` (`AdminControl`) allowed!
    if tool == "__telemetry" {
        if !snap
            .policy
            .has_capability(verified_principal, FoundryCapability::AdminControl)
        {
            return json!({
                "ok": false,
                "error": format!(
                    "access_denied: AdminControl required for '__telemetry' (bound='{}')",
                    verified_principal.as_str()
                ),
                "bound_principal": verified_principal.as_str(),
                "conflicting_metadata_ignored": conflicting_metadata_ignored
            });
        }
        return json!({
            "ok": true,
            "bound_principal": verified_principal.as_str(),
            "telemetry": sample_current_process_telemetry()
        });
    }

    if tool == "__shutdown" {
        if !snap
            .policy
            .has_capability(verified_principal, FoundryCapability::AdminControl)
        {
            return json!({
                "ok": false,
                "error": format!(
                    "access_denied: AdminControl required for '__shutdown' (bound='{}')",
                    verified_principal.as_str()
                ),
                "bound_principal": verified_principal.as_str(),
                "conflicting_metadata_ignored": conflicting_metadata_ignored
            });
        }
        let ack = json!({
            "ok": true,
            "shutting_down": true,
            "bound_principal": verified_principal.as_str()
        });
        let _ = writeln!(writer, "{ack}");
        let _ = writer.flush();
        std::process::exit(0);
    }

    let args = req.get("args").cloned().unwrap_or_else(|| json!({}));
    let mut reply = rt.dispatch_json(verified_principal, tool, &args);
    if let Some(o) = reply.as_object_mut() {
        o.insert("session_bound".into(), json!(true));
        if conflicting_metadata_ignored {
            o.insert("conflicting_metadata_ignored".into(), json!(true));
        }
    }
    reply
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mut serve_endpoint: Option<PathBuf> = None;
    let mut state_dir = PathBuf::from(r"C:\foundry-fdr11-v02-state");
    let mut experiments_root = Some(PathBuf::from(r"C:\code land\clean-rust\experiments"));
    let mut roots: Vec<RepoRootSpec> = Vec::new();
    let mut use_live_jina = true;
    let mut embed_pipe_name = DEFAULT_PLUG_PIPE.to_owned();
    let mut enable_watch = false;
    let mut stdio_mode = false;
    let mut poll_ms: u64 = 120;
    let mut no_warm = false;
    let mut cli_bind_principal: Option<FoundryPrincipal> = None;

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--serve" => {
                if i + 1 < args.len() {
                    serve_endpoint = Some(PathBuf::from(&args[i + 1]));
                    i += 1;
                }
            }
            "--state-dir" => {
                if i + 1 < args.len() {
                    state_dir = PathBuf::from(&args[i + 1]);
                    i += 1;
                }
            }
            "--experiments-root" => {
                if i + 1 < args.len() {
                    let v = &args[i + 1];
                    experiments_root = if v == "none" { None } else { Some(PathBuf::from(v)) };
                    i += 1;
                }
            }
            "--embed-pipe" => {
                if i + 1 < args.len() {
                    embed_pipe_name = args[i + 1].clone();
                    use_live_jina = true;
                    i += 1;
                }
            }
            "--bind-principal" => {
                if i + 1 < args.len() {
                    cli_bind_principal = Some(FoundryPrincipal::from_authenticated_id(&args[i + 1]));
                    i += 1;
                }
            }
            "--root" => {
                if i + 1 < args.len() {
                    let spec = &args[i + 1];
                    if let Some((name, path)) = spec.split_once('=') {
                        roots.push(RepoRootSpec {
                            repo_name: name.to_owned(),
                            root_path: PathBuf::from(path),
                            max_files: Some(250),
                        });
                    }
                    i += 1;
                }
            }
            "--fixture-embed" => use_live_jina = false,
            "--use-live-jina" => use_live_jina = true,
            "--watch" => enable_watch = true,
            "--poll-ms" => {
                if i + 1 < args.len() {
                    poll_ms = args[i + 1].parse().unwrap_or(120);
                    i += 1;
                }
            }
            "--no-warm" => no_warm = true,
            "--stdio" => stdio_mode = true,
            _ => {}
        }
        i += 1;
    }

    if roots.is_empty() {
        roots = default_real_roots();
    }

    let cfg = RuntimeConfigV11 {
        state_dir: state_dir.clone(),
        roots,
        experiments_root,
        use_live_jina_768: use_live_jina,
        embed_pipe_name,
        allow_warm_reopen: !no_warm,
        watcher_poll_ms: poll_ms,
        max_in_mem_vectors: 16_384,
    };

    let rt = match FoundryRuntimeV11::open(cfg) {
        Ok(r) => r,
        Err(e) => {
            eprintln!("foundry-host-v11 fatal startup error: {e}");
            std::process::exit(1);
        }
    };

    if enable_watch {
        rt.start_watcher(poll_ms);
    }

    if stdio_mode {
        // Stdio mode strictly uses `--bind-principal` (default `Unknown` -> denied) and NEVER trusts request fields,
        // and never touches `<state_dir>/tokens` belonging to a resident `--serve` daemon!
        let pinned = cli_bind_principal.unwrap_or(FoundryPrincipal::Unknown);
        let stdin = std::io::stdin();
        let stdout = std::io::stdout();
        let mut out = stdout.lock();
        for line in stdin.lock().lines().map_while(Result::ok) {
            let trimmed = line.trim();
            if trimmed.is_empty() {
                continue;
            }
            let resp = match serde_json::from_str::<Value>(trimmed) {
                Ok(req) => {
                    let tool = req.get("tool").and_then(|v| v.as_str()).unwrap_or("");
                    let args = req.get("args").cloned().unwrap_or_else(|| json!({}));
                    rt.dispatch_json(pinned, tool, &args)
                }
                Err(e) => json!({ "ok": false, "error": format!("invalid json: {e}") }),
            };
            let _ = writeln!(out, "{resp}");
            let _ = out.flush();
        }
        return;
    }

    if let Some(ep_path) = serve_endpoint {
        let token_registry = match HostTokenRegistry::init_for_state_dir(&state_dir) {
            Ok(r) => Arc::new(r),
            Err(e) => {
                eprintln!("foundry-host-v11 fatal token registry error: {e}");
                std::process::exit(1);
            }
        };

        // Production unattended semantic recovery worker always active on resident server!
        rt.start_recovery_worker(120);

        let listener = TcpListener::bind("127.0.0.1:0").expect("bind loopback");
        let port = listener.local_addr().expect("local addr").port();
        if let Some(p) = ep_path.parent() {
            let _ = fs::create_dir_all(p);
        }
        let snap = rt.current_snapshot();
        // NOTE: Endpoint JSON contains ZERO tokens and ZERO admin credentials!
        let ep_json = json!({
            "authority": "foundry-authority-v11-r2",
            "host": "127.0.0.1",
            "port": port,
            "pid": std::process::id(),
            "state_dir": state_dir.to_string_lossy(),
            "tokens_dir": token_registry.tokens_dir().to_string_lossy(),
            "auth_required": true,
            "auth_scheme": "session_bearer_v2",
            "started_ms": now_millis(),
            "generation": snap.generation,
            "warm_reopened": snap.warm_reopened,
            "warm_reopen_ms": snap.warm_reopen_ms,
            "cold_build_ms": snap.cold_build_ms,
            "watcher_enabled": enable_watch,
            "recovery_worker_enabled": true,
            "semantic_backend": snap.semantic_telemetry.backend_label,
            "semantic_dimension": snap.semantic_telemetry.dimension,
        });
        let tmp = ep_path.with_extension("json.tmp");
        fs::write(&tmp, serde_json::to_vec_pretty(&ep_json).unwrap()).expect("write ep tmp");
        fs::rename(&tmp, &ep_path).expect("rename ep");

        for stream in listener.incoming().flatten() {
            let r = Arc::clone(&rt);
            let t = Arc::clone(&token_registry);
            thread::spawn(move || handle_client_stream(stream, r, t, cli_bind_principal));
        }
    } else {
        let status = rt.dispatch_json(FoundryPrincipal::DesktopOwner, "codebase_status", &json!({}));
        println!("{}", serde_json::to_string_pretty(&status).unwrap());
    }
}
