use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::Arc;
use std::thread;

use foundry_authority_v11::{
    FoundryPrincipal, FoundryRuntimeV11, RepoRootSpec, RuntimeConfigV11, now_millis,
    sample_current_process_telemetry,
};
use serde_json::{Value, json};

fn default_real_roots() -> Vec<RepoRootSpec> {
    vec![
        RepoRootSpec {
            repo_name: "clean-rust".into(),
            root_path: PathBuf::from(r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr06-v01\crates"),
            max_files: Some(120),
        },
        RepoRootSpec {
            repo_name: "orraea".into(),
            root_path: PathBuf::from(r"C:\code land\orraea-grand-foundation-v01\experiments\orraea-grand-foundation-v01\crates"),
            max_files: Some(120),
        },
        RepoRootSpec {
            repo_name: "phoenix".into(),
            root_path: PathBuf::from(r"C:\code land\orraenix-r11-fdr11-rc\apps\phoenix-shell-proof\src"),
            max_files: Some(120),
        },
        RepoRootSpec {
            repo_name: "foundry-archive".into(),
            root_path: PathBuf::from(r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr09-v01\crates"),
            max_files: Some(120),
        },
    ]
}

fn handle_client_stream(stream: TcpStream, rt: Arc<FoundryRuntimeV11>, bound_principal: Option<FoundryPrincipal>) {
    let _ = stream.set_nodelay(true);
    let Ok(writer_stream) = stream.try_clone() else {
        return;
    };
    let mut reader = BufReader::new(stream);
    let mut writer = writer_stream;
    let mut line = String::new();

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
                    Ok(req) => {
                        let tool = req.get("tool").and_then(|v| v.as_str()).unwrap_or("");
                        if tool == "__telemetry" {
                            json!({
                                "ok": true,
                                "telemetry": sample_current_process_telemetry()
                            })
                        } else if tool == "__shutdown" {
                            let _ = writeln!(writer, "{}", json!({"ok": true, "shutting_down": true}));
                            let _ = writer.flush();
                            std::process::exit(0);
                        } else {
                            // Never allow remote/untrusted override if bound_principal is pinned!
                            let principal = if let Some(bp) = bound_principal {
                                bp
                            } else {
                                let pid_str = req
                                    .get("authenticated_principal")
                                    .and_then(|v| v.as_str())
                                    .unwrap_or("unknown");
                                FoundryPrincipal::from_authenticated_id(pid_str)
                            };
                            let args = req.get("args").cloned().unwrap_or_else(|| json!({}));
                            rt.dispatch_json(principal, tool, &args)
                        }
                    }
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

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mut serve_endpoint: Option<PathBuf> = None;
    let mut state_dir = PathBuf::from(r"C:\foundry-fdr11-state");
    let mut experiments_root = Some(PathBuf::from(r"C:\code land\clean-rust\experiments"));
    let mut roots: Vec<RepoRootSpec> = Vec::new();
    let mut use_live_jina = true;
    let mut enable_watch = false;
    let mut stdio_mode = false;
    let mut poll_ms: u64 = 150;
    let mut no_warm = false;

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
                    experiments_root = Some(PathBuf::from(&args[i + 1]));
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
                    poll_ms = args[i + 1].parse().unwrap_or(150);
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
                    let pid = req
                        .get("authenticated_principal")
                        .and_then(|v| v.as_str())
                        .unwrap_or("unknown");
                    let args = req.get("args").cloned().unwrap_or_else(|| json!({}));
                    rt.dispatch_json(FoundryPrincipal::from_authenticated_id(pid), tool, &args)
                }
                Err(e) => json!({ "ok": false, "error": format!("invalid json: {e}") }),
            };
            let _ = writeln!(out, "{resp}");
            let _ = out.flush();
        }
        return;
    }

    if let Some(ep_path) = serve_endpoint {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind loopback");
        let port = listener.local_addr().expect("local addr").port();
        if let Some(p) = ep_path.parent() {
            let _ = fs::create_dir_all(p);
        }
        let snap = rt.current_snapshot();
        let ep_json = json!({
            "authority": "foundry-authority-v11",
            "host": "127.0.0.1",
            "port": port,
            "pid": std::process::id(),
            "started_ms": now_millis(),
            "generation": snap.generation,
            "warm_reopened": snap.warm_reopened,
            "warm_reopen_ms": snap.warm_reopen_ms,
            "cold_build_ms": snap.cold_build_ms,
            "watcher_enabled": enable_watch,
            "semantic_backend": snap.semantic_telemetry.backend_label,
            "semantic_dimension": snap.semantic_telemetry.dimension,
        });
        let tmp = ep_path.with_extension("json.tmp");
        fs::write(&tmp, serde_json::to_vec_pretty(&ep_json).unwrap()).expect("write ep tmp");
        fs::rename(&tmp, &ep_path).expect("rename ep");

        for stream in listener.incoming().flatten() {
            let r = Arc::clone(&rt);
            thread::spawn(move || handle_client_stream(stream, r, None));
        }
    } else {
        // One-shot status summary print
        let status = rt.dispatch_json(FoundryPrincipal::DesktopOwner, "codebase_status", &json!({}));
        println!("{}", serde_json::to_string_pretty(&status).unwrap());
    }
}
