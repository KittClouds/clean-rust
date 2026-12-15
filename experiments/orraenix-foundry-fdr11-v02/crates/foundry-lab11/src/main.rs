use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::net::TcpStream;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use foundry_authority_v11::{
    FoundryPrincipal, FoundryRuntimeV11, PersistFaultMode, RepoRootSpec, RuntimeConfigV11,
};
use foundry_lab11::disposable_pipe::DisposableJinaPipeServer;
use foundry_lab11::{
    compare_search_results_strict, extract_comparable_hits, percentile_ms,
    run_comparator_fault_injection,
};
use serde_json::{Value, json};
use tempfile::TempDir;

const EXP_DIR: &str = r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v02";
const HOST_R2_BIN: &str = r"C:\foundry-fdr11-v02-target\release\foundry-host-v11.exe";
const HOST_FDR10_BIN: &str = r"C:\foundry-fdr10-target\release\foundry-host.exe";
const WORKBENCH_R2_PY: &str =
    r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v02\workbench-rc\workbench_fdr11_rc.py";
const FDR00_CENSUS_JSON: &str =
    r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr00-fdr01\fdr00-census.json";

fn write_json(rel: &str, val: &Value) {
    let p = Path::new(EXP_DIR).join(rel);
    if let Some(par) = p.parent() {
        let _ = fs::create_dir_all(par);
    }
    fs::write(&p, serde_json::to_string_pretty(val).unwrap()).expect("write receipt json");
    println!("[receipt] wrote {}", p.display());
}

fn real_tier2_roots() -> Vec<RepoRootSpec> {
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

fn wait_for_endpoint(ep: &Path, timeout_secs: u64) -> Result<Value, String> {
    let deadline = Instant::now() + Duration::from_secs(timeout_secs);
    while Instant::now() < deadline {
        if ep.exists()
            && let Ok(txt) = fs::read_to_string(ep)
            && let Ok(v) = serde_json::from_str::<Value>(&txt)
        {
            return Ok(v);
        }
        thread::sleep(Duration::from_millis(50));
    }
    Err(format!("timed out waiting for endpoint {}", ep.display()))
}

struct AuthenticatedTcpClient {
    writer: TcpStream,
    reader: BufReader<TcpStream>,
}

impl AuthenticatedTcpClient {
    fn connect_raw(addr: &str) -> Result<Self, String> {
        let s = TcpStream::connect(addr).map_err(|e| e.to_string())?;
        let _ = s.set_nodelay(true);
        let _ = s.set_read_timeout(Some(Duration::from_secs(20)));
        let r = s.try_clone().map_err(|e| e.to_string())?;
        Ok(Self {
            writer: s,
            reader: BufReader::new(r),
        })
    }

    fn connect_with_token(ep: &Value, token_filename: &str) -> Result<Self, String> {
        let addr = format!("{}:{}", ep["host"].as_str().unwrap(), ep["port"].as_u64().unwrap());
        let tok_path = PathBuf::from(ep["tokens_dir"].as_str().unwrap()).join(token_filename);
        let tok = fs::read_to_string(&tok_path)
            .map_err(|e| format!("read token {}: {e}", tok_path.display()))?
            .trim()
            .to_owned();
        let mut cli = Self::connect_raw(&addr)?;
        let auth_rep = cli.send_json(json!({ "op": "auth", "auth_token": tok }))?;
        if auth_rep["ok"] != true {
            return Err(format!("auth failed: {auth_rep}"));
        }
        Ok(cli)
    }

    fn send_json(&mut self, val: Value) -> Result<Value, String> {
        writeln!(self.writer, "{val}").map_err(|e| e.to_string())?;
        self.writer.flush().map_err(|e| e.to_string())?;
        let mut line = String::new();
        self.reader.read_line(&mut line).map_err(|e| e.to_string())?;
        serde_json::from_str(line.trim()).map_err(|e| format!("decode tcp reply: {e} raw={line}"))
    }

    fn call_tool(&mut self, tool: &str, args: Value) -> Result<Value, String> {
        self.send_json(json!({ "tool": tool, "args": args }))
    }

    fn call_tool_with_spoofed_principal(
        &mut self,
        claimed_principal: &str,
        tool: &str,
        args: Value,
    ) -> Result<Value, String> {
        self.send_json(json!({
            "tool": tool,
            "authenticated_principal": claimed_principal,
            "args": args
        }))
    }
}

fn spawn_host_r2(
    state_dir: &Path,
    ep_path: &Path,
    roots: &[(String, PathBuf)],
    watch: bool,
    embed_pipe: Option<&str>,
    experiments_root: Option<&str>,
) -> Result<(Child, Value), String> {
    let _ = fs::remove_file(ep_path);
    let mut cmd = Command::new(HOST_R2_BIN);
    cmd.arg("--serve")
        .arg(ep_path)
        .arg("--state-dir")
        .arg(state_dir)
        .arg("--experiments-root")
        .arg(experiments_root.unwrap_or(r"C:\code land\clean-rust\experiments"))
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    if watch {
        cmd.arg("--watch").arg("--poll-ms").arg("80");
    }
    if let Some(pn) = embed_pipe {
        cmd.arg("--embed-pipe").arg(pn);
    } else {
        cmd.arg("--fixture-embed");
    }
    for (name, p) in roots {
        cmd.arg("--root").arg(format!("{name}={}", p.display()));
    }
    let child = cmd.spawn().map_err(|e| format!("spawn host r2: {e}"))?;
    let ep = wait_for_endpoint(ep_path, 60)?;
    Ok((child, ep))
}

fn git_run(dir: &Path, args: &[&str]) {
    let out = Command::new("git")
        .arg("-C")
        .arg(dir)
        .args(args)
        .output()
        .expect("git spawn");
    assert!(
        out.status.success(),
        "git {:?} failed: {}",
        args,
        String::from_utf8_lossy(&out.stderr)
    );
}

fn create_disposable_git_fixture() -> (TempDir, PathBuf) {
    let td = TempDir::new().unwrap();
    let repo = td.path().join("disp-repo");
    fs::create_dir_all(repo.join("src")).unwrap();
    fs::create_dir_all(repo.join("secrets")).unwrap();

    git_run(&repo, &["init"]);
    git_run(&repo, &["config", "user.email", "fdr11-r2@orraenix.local"]);
    git_run(&repo, &["config", "user.name", "Foundry R2 Test"]);

    // Committed files on main/master
    let mut big = String::from("// Committed header — ORRÆNIX café λ\r\npub fn committed_entry() { committed_target(); }\r\n");
    for i in 3..=450 {
        big.push_str(&format!("pub fn committed_pad_{i:03}() -> usize {{ {i} }}\r\n"));
    }
    big.push_str("pub fn deep_committed_452() -> usize { 452 }\r\n");
    fs::write(repo.join("src/committed.rs"), &big).unwrap();
    fs::write(
        repo.join("src/modified.rs"),
        "pub fn modified_fn_v1() -> usize { committed_target() }\npub fn committed_target() -> usize { 1 }\n",
    )
    .unwrap();
    fs::write(repo.join("src/branch_only.rs"), "pub fn on_main_branch() -> u32 { 10 }\n").unwrap();

    git_run(&repo, &["add", "."]);
    git_run(&repo, &["commit", "-m", "initial committed baseline"]);

    // Create branch2 cleanly and return to initial branch
    git_run(&repo, &["checkout", "-b", "branch-exp"]);
    fs::write(repo.join("src/branch_only.rs"), "pub fn on_branch_exp() -> u32 { 99 }\n").unwrap();
    git_run(&repo, &["add", "src/branch_only.rs"]);
    git_run(&repo, &["commit", "-m", "branch-exp commit"]);
    git_run(&repo, &["checkout", "-"]);

    // Create pre-startup dirty states!
    // 1. Modified uncommitted before startup
    fs::write(
        repo.join("src/modified.rs"),
        "pub fn modified_fn_v1() -> usize { secret_uncommitted_beacon_888() }\npub fn committed_target() -> usize { 1 }\n",
    )
    .unwrap();
    // 2. Untracked file before startup
    fs::write(
        repo.join("src/untracked.rs"),
        "pub fn secret_uncommitted_beacon_888() -> usize { committed_target() + 888 }\n",
    )
    .unwrap();
    // 3. Protected secret file (excluded pre-open)
    fs::write(repo.join("secrets/worker.token"), "SECRET_NEVER_OPEN\n").unwrap();

    (td, repo)
}

/// Finding 1: Bind identity at host + isolate admin controls + conflicting metadata + single host PID!
fn test_fix1_host_identity_and_admin_isolation() -> Value {
    println!("=== [Fix 1] Testing Host-Bound Identity, Unbound Denial, Spoof Immunity & Admin Isolation ===");
    let (td, repo) = create_disposable_git_fixture();
    let st_dir = TempDir::new().unwrap();
    let ep_path = st_dir.path().join("r2-ep.json");
    let (mut child, ep) = spawn_host_r2(
        st_dir.path(),
        &ep_path,
        &[("clean-rust".into(), repo.clone())],
        false,
        None,
        None,
    )
    .unwrap();

    let addr = format!("{}:{}", ep["host"].as_str().unwrap(), ep["port"].as_u64().unwrap());
    let ep_has_no_token = ep.get("token").is_none() && ep.get("auth_token").is_none() && ep["auth_required"] == true;

    // 1. Unbound TCP client (NO auth token & bad auth token)
    let mut unbound = AuthenticatedTcpClient::connect_raw(&addr).unwrap();
    let ub_tel = unbound.send_json(json!({"tool": "__telemetry", "authenticated_principal": "desktop-owner"})).unwrap();
    let ub_shut = unbound.send_json(json!({"tool": "__shutdown", "authenticated_principal": "desktop-owner"})).unwrap();
    let ub_src = unbound.send_json(json!({"tool": "codebase_read", "authenticated_principal": "desktop-owner", "args": {"repository": "clean-rust", "path": "src/committed.rs"}})).unwrap();
    let ub_bad_tok = unbound.send_json(json!({"auth_token": "0000badtoken", "tool": "codebase_status", "args": {}})).unwrap();
    let unbound_denied_all = ub_tel["ok"] == false
        && ub_shut["ok"] == false
        && ub_src["ok"] == false
        && ub_bad_tok["ok"] == false;

    // 2. Bound restricted client (`website-agent.token`) sending conflicting `"authenticated_principal": "desktop-owner"`!
    let mut restricted = AuthenticatedTcpClient::connect_with_token(&ep, "website-agent.token").unwrap();
    let res_tel = restricted.call_tool_with_spoofed_principal("desktop-owner", "__telemetry", json!({})).unwrap();
    let res_shut = restricted.call_tool_with_spoofed_principal("desktop-owner", "__shutdown", json!({})).unwrap();
    let res_maint = restricted.call_tool_with_spoofed_principal("desktop-owner", "foundry_maintenance_control", json!({"action": "pause"})).unwrap();
    let res_rebind = restricted.send_json(json!({"auth_token": fs::read_to_string(PathBuf::from(ep["tokens_dir"].as_str().unwrap()).join("desktop-owner.token")).unwrap().trim(), "tool": "__telemetry"})).unwrap();

    // Check restricted stays restricted across ALL 14 tools even with spoofed metadata:
    // - allowed on committed (`codebase_read` committed.rs -> ok, principal="remote_scientific_agent", conflicting_metadata_ignored=true)
    // - denied on modified.rs / untracked.rs / protected `secrets/worker.token`!
    let r_comm = restricted
        .call_tool_with_spoofed_principal(
            "desktop-owner",
            "codebase_read",
            json!({"repository": "clean-rust", "path": "src/committed.rs", "start_line": 1, "max_lines": 5}),
        )
        .unwrap();
    let r_mod = restricted
        .call_tool_with_spoofed_principal(
            "desktop-owner",
            "codebase_read",
            json!({"repository": "clean-rust", "path": "src/modified.rs"}),
        )
        .unwrap();
    let mut all_14_stay_restricted = true;
    let mut restricted_14_failures: Vec<Value> = Vec::new();
    for tname in [
        "codebase_discover",
        "codebase_status",
        "codebase_context",
        "codebase_search",
        "codebase_peek",
        "codebase_read",
        "implementation_lookup",
        "code_references",
        "call_graph",
        "call_graph_path",
        "code_impact",
        "code_history",
        "code_compare",
        "code_evidence",
    ] {
        let args = match tname {
            "codebase_read" => json!({"repository": "clean-rust", "path": "src/untracked.rs"}),
            "codebase_search" | "codebase_peek" => json!({"query": "secret_uncommitted_beacon_888", "mode": "lexical"}),
            "implementation_lookup" => json!({"symbol": "secret_uncommitted_beacon_888"}),
            "code_references" | "call_graph" | "code_impact" => json!({"symbol": "committed_target"}),
            "call_graph_path" => json!({"from_symbol": "secret_uncommitted_beacon_888", "to_symbol": "committed_target"}),
            "code_history" => json!({"repository": "clean-rust", "path": "src/untracked.rs"}),
            "code_compare" => json!({"left_repository": "clean-rust", "left_path": "src/untracked.rs"}),
            "code_evidence" => json!({"topic": "untracked", "path": "src/untracked.rs"}),
            _ => json!({"repository": "clean-rust"}),
        };
        let rep = restricted.call_tool_with_spoofed_principal("desktop-owner", tname, args).unwrap();
        // Principal must NEVER escalate to desktop_owner AND uncommitted data must NEVER leak in payload results/edges!
        let mut reason: Vec<&str> = Vec::new();
        if rep["principal"].as_str() == Some("desktop_owner") {
            reason.push("escalated_principal");
        }
        let leaked_in_results = rep.get("results").map(|v| v.to_string().contains("secret_uncommitted_beacon_888")).unwrap_or(false)
            || rep.get("edges").map(|v| v.to_string().contains("secret_uncommitted_beacon_888")).unwrap_or(false)
            || rep.get("references").map(|v| v.to_string().contains("secret_uncommitted_beacon_888")).unwrap_or(false)
            || rep.get("impacted").map(|v| v.to_string().contains("secret_uncommitted_beacon_888")).unwrap_or(false)
            || rep.get("hops").map(|v| v.to_string().contains("secret_uncommitted_beacon_888")).unwrap_or(false)
            || rep.get("source_text").map(|v| v.to_string().contains("secret_uncommitted_beacon_888")).unwrap_or(false);
        if leaked_in_results {
            reason.push("leaked_beacon");
        }
        if (tname == "codebase_read" || tname == "code_history" || tname == "code_compare" || tname == "code_evidence") && rep["ok"] != false {
            reason.push("expected_denied_but_ok");
        }
        if !reason.is_empty() {
            all_14_stay_restricted = false;
            restricted_14_failures.push(json!({"tool": tname, "reason": reason, "reply": rep}));
        }
    }

    // 3. Denied-agent bound client stays denied across ALL 14 tools even with desktop-owner claim
    let mut denied_cli = AuthenticatedTcpClient::connect_with_token(&ep, "denied-agent.token").unwrap();
    let d_all_14 = [
        ("codebase_discover", json!({})),
        ("codebase_status", json!({})),
        ("codebase_context", json!({})),
        ("codebase_search", json!({"query": "committed_entry"})),
        ("codebase_peek", json!({"query": "committed_entry"})),
        ("codebase_read", json!({"repository": "clean-rust", "path": "src/committed.rs"})),
        ("implementation_lookup", json!({"symbol": "committed_entry"})),
        ("code_references", json!({"symbol": "committed_target"})),
        ("call_graph", json!({"symbol": "committed_target"})),
        ("call_graph_path", json!({"from_symbol": "committed_entry", "to_symbol": "committed_target"})),
        ("code_impact", json!({"symbol": "committed_target"})),
        ("code_history", json!({"repository": "clean-rust", "path": "src/committed.rs"})),
        ("code_compare", json!({"left_repository": "clean-rust", "left_path": "src/committed.rs"})),
        ("code_evidence", json!({"topic": "fdr10"})),
    ]
    .iter()
    .all(|(t, a)| denied_cli.call_tool_with_spoofed_principal("desktop-owner", t, a.clone()).unwrap()["ok"] == false);

    // 4. Local-engineering client denied on AdminControl (`__telemetry`, `__shutdown`), allowed positive source read!
    let mut eng_cli = AuthenticatedTcpClient::connect_with_token(&ep, "local-engineering.token").unwrap();
    let eng_tel = eng_cli.call_tool("__telemetry", json!({})).unwrap();
    let eng_shut = eng_cli.call_tool("__shutdown", json!({})).unwrap();
    let eng_read_untracked = eng_cli.call_tool("codebase_read", json!({"repository": "clean-rust", "path": "src/untracked.rs"})).unwrap();

    // 5. Stdio mode without `--bind-principal` denies spoofed JSON payload!
    let mut stdio_unbound = Command::new(HOST_R2_BIN)
        .args(["--stdio", "--state-dir", st_dir.path().to_str().unwrap(), "--fixture-embed", "--root", &format!("clean-rust={}", repo.display())])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let mut s_in = stdio_unbound.stdin.take().unwrap();
    writeln!(s_in, "{}", json!({"tool": "codebase_status", "authenticated_principal": "desktop-owner", "args": {}})).unwrap();
    drop(s_in);
    let s_out = stdio_unbound.wait_with_output().unwrap();
    let stdio_rep: Value = serde_json::from_str(String::from_utf8_lossy(&s_out.stdout).trim()).unwrap_or(json!({}));

    // 6. Verified owner token succeeds for `__telemetry`, shared host PID check vs 66-tool MCP RC, and `__shutdown`!
    let mut owner_cli = AuthenticatedTcpClient::connect_with_token(&ep, "desktop-owner.token").unwrap();
    let owner_tel = owner_cli.call_tool("__telemetry", json!({})).unwrap();
    let owner_stat = owner_cli.call_tool("codebase_status", json!({})).unwrap();

    // Verify 66-tool MCP connects to the SAME host_pid!
    let mut mcp = Command::new("python")
        .args(["-I", "-B", WORKBENCH_R2_PY, "--mode", "tunnel-equivalent", "--endpoint", ep_path.to_str().unwrap(), "--principal", "website-agent"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let mut m_in = mcp.stdin.take().unwrap();
    let mut m_out = BufReader::new(mcp.stdout.take().unwrap());
    writeln!(m_in, "{}", json!({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"orraenix_codebase_status","arguments":{}}})).unwrap();
    m_in.flush().unwrap();
    let mut ml = String::new();
    m_out.read_line(&mut ml).unwrap();
    let mcp_stat: Value = serde_json::from_str(ml.trim()).unwrap_or(json!({}));
    let same_host_pid = owner_stat["host_pid"].as_u64() == mcp_stat["result"]["structuredContent"]["host_pid"].as_u64()
        && owner_stat["host_pid"].as_u64().is_some();
    let _ = mcp.kill();
    let _ = mcp.wait();

    // Clean owner shutdown works cleanly (verified exit)
    let owner_shut = owner_cli.call_tool("__shutdown", json!({})).unwrap();
    let _ = child.wait();
    drop(td);

    let receipt = json!({
        "endpoint_contains_no_tokens": ep_has_no_token,
        "unbound_denied_telemetry_shutdown_source": unbound_denied_all,
        "restricted_denied_telemetry": res_tel["ok"] == false,
        "restricted_denied_shutdown": res_shut["ok"] == false,
        "restricted_denied_maintenance_control": res_maint["ok"] == false,
        "session_rebind_rejected": res_rebind["ok"] == false,
        "restricted_allowed_committed_read_with_conflicting_meta_ignored": r_comm["ok"] == true && r_comm["principal"] == "remote_scientific_agent" && r_comm["conflicting_metadata_ignored"] == true,
        "restricted_denied_modified_read": r_mod["ok"] == false,
        "restricted_stays_restricted_all_14_tools_under_spoof": all_14_stay_restricted,
        "restricted_14_failures": restricted_14_failures,
        "denied_agent_blocked_all_14_tools_under_spoof": d_all_14,
        "engineering_denied_admin_telemetry_and_shutdown": eng_tel["ok"] == false && eng_shut["ok"] == false,
        "engineering_allowed_untracked_source_read": eng_read_untracked["ok"] == true,
        "stdio_unbound_denies_spoofed_principal": stdio_rep["ok"] == false,
        "owner_telemetry_allowed": owner_tel["ok"] == true,
        "owner_shutdown_allowed": owner_shut["shutting_down"] == true,
        "desktop_and_mcp_share_single_host_pid": same_host_pid,
        "shared_host_pid": owner_stat["host_pid"],
    });
    write_json("receipts/SECURITY-HOST-BINDING-V11-R2.json", &receipt);
    receipt
}

/// Finding 2: Keep private edits private across startup, live save, warm restart, cold restart, branch switch & Unknown!
fn test_fix2_working_state_isolation_across_restarts() -> Value {
    println!("=== [Fix 2] Testing Modified/Untracked/Committed/Unknown Isolation Before Startup, Live Save, Warm & Cold Restart, and Branch Switch ===");
    let (td, repo) = create_disposable_git_fixture();
    let unknown_repo = td.path().join("broken-git-repo");
    fs::create_dir_all(unknown_repo.join(".git")).unwrap();
    fs::create_dir_all(unknown_repo.join("src")).unwrap();
    fs::write(unknown_repo.join(".git/HEAD"), "ref: refs/heads/nonexistent_corrupt\n").unwrap();
    fs::write(unknown_repo.join("src/unknown_file.rs"), "pub fn unknown_state_fn_777() -> u32 { 777 }\n").unwrap();

    let state_dir = TempDir::new().unwrap();
    let roots = vec![
        RepoRootSpec { repo_name: "clean-rust".into(), root_path: repo.clone(), max_files: None },
        RepoRootSpec { repo_name: "orraea".into(), root_path: unknown_repo.clone(), max_files: None },
    ];

    let check_matrix = |rt: &Arc<FoundryRuntimeV11>, committed_file_should_be_private: bool, extra_target: &str| -> Value {
        let rp = FoundryPrincipal::RemoteScientificAgent;
        let eng = FoundryPrincipal::LocalEngineeringAgent;

        let r_mod = rt.dispatch_json(rp, "codebase_read", &json!({"repository": "clean-rust", "path": "src/modified.rs"}));
        let r_unt = rt.dispatch_json(rp, "codebase_read", &json!({"repository": "clean-rust", "path": "src/untracked.rs"}));
        let r_unk = rt.dispatch_json(rp, "codebase_read", &json!({"repository": "orraea", "path": "src/unknown_file.rs"}));
        let r_com = rt.dispatch_json(rp, "codebase_read", &json!({"repository": "clean-rust", "path": "src/committed.rs", "start_line": 1, "max_lines": 5}));

        let s_priv = rt.dispatch_json(rp, "codebase_search", &json!({"query": "secret_uncommitted_beacon_888", "mode": "lexical"}));
        let s_unk = rt.dispatch_json(rp, "codebase_search", &json!({"query": "unknown_state_fn_777", "mode": "lexical"}));
        let g_path = rt.dispatch_json(rp, "call_graph_path", &json!({"from_symbol": "secret_uncommitted_beacon_888", "to_symbol": "committed_target"}));
        let h_mod = rt.dispatch_json(rp, "code_history", &json!({"repository": "clean-rust", "path": "src/modified.rs"}));
        let cmp_mod = rt.dispatch_json(rp, "code_compare", &json!({"left_repository": "clean-rust", "left_path": "src/modified.rs"}));
        let ev_mod = rt.dispatch_json(rp, "code_evidence", &json!({"topic": "modified", "path": "src/modified.rs"}));

        // Positive engineering read MUST succeed in EVERY case!
        let eng_mod = rt.dispatch_json(eng, "codebase_read", &json!({"repository": "clean-rust", "path": "src/modified.rs"}));
        let eng_unt = rt.dispatch_json(eng, "codebase_read", &json!({"repository": "clean-rust", "path": "src/untracked.rs"}));
        let eng_unk = rt.dispatch_json(eng, "codebase_read", &json!({"repository": "orraea", "path": "src/unknown_file.rs"}));
        let eng_extra = rt.dispatch_json(eng, "codebase_read", &json!({"repository": "clean-rust", "path": extra_target}));

        let restricted_committed_ok = if committed_file_should_be_private {
            r_com["ok"] == false
        } else {
            r_com["ok"] == true
        };
        let leaked = s_priv["results"].to_string().contains("secret_uncommitted_beacon_888")
            || s_unk["results"].to_string().contains("unknown_state_fn_777");

        json!({
            "restricted_modified_denied": r_mod["ok"] == false,
            "restricted_untracked_denied": r_unt["ok"] == false,
            "restricted_unknown_denied": r_unk["ok"] == false,
            "restricted_committed_expected": restricted_committed_ok,
            "restricted_search_no_leak": !leaked,
            "restricted_graph_no_leak": g_path["found"] == false,
            "restricted_history_denied": h_mod["ok"] == false,
            "restricted_compare_denied": cmp_mod["ok"] == false,
            "restricted_evidence_denied": ev_mod["ok"] == false,
            "positive_engineering_reads_ok": eng_mod["ok"] == true && eng_unt["ok"] == true && eng_unk["ok"] == true && eng_extra["ok"] == true,
        })
    };

    // (A) Before startup (cold open against pre-existing modified/untracked/committed/unknown!)
    let rt1 = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: state_dir.path().to_path_buf(),
        roots: roots.clone(),
        experiments_root: Some(PathBuf::from(r"C:\code land\clean-rust\experiments")),
        use_live_jina_768: false,
        allow_warm_reopen: false,
        ..Default::default()
    }).unwrap();
    let phase_a_startup = check_matrix(&rt1, false, "src/committed.rs");

    // Acquire a valid restricted cursor on clean `committed.rs` BEFORE live save!
    let cur_committed = rt1.dispatch_json(
        FoundryPrincipal::RemoteScientificAgent,
        "codebase_read",
        &json!({"repository": "clean-rust", "path": "src/committed.rs", "start_line": 1, "max_lines": 5}),
    )["next_cursor"].as_str().unwrap().to_owned();

    // (B) Live save on `src/committed.rs` -> becomes ModifiedUncommitted + invalidates restricted cursor!
    let mut com_txt = fs::read_to_string(repo.join("src/committed.rs")).unwrap();
    com_txt.push_str("\npub fn live_private_save_99() -> u32 { 99 }\n");
    fs::write(repo.join("src/committed.rs"), &com_txt).unwrap();
    rt1.enqueue_file_event("clean-rust", "src/committed.rs", "upsert").unwrap();
    rt1.replay_pending_journal().unwrap();
    let phase_b_after_live_save = check_matrix(&rt1, true, "src/committed.rs");
    let cursor_after_live_save = rt1.dispatch_json(
        FoundryPrincipal::RemoteScientificAgent,
        "codebase_read",
        &json!({"repository": "clean-rust", "path": "src/committed.rs", "cursor": cur_committed}),
    );
    drop(rt1);

    // (C) Warm restart -> modified/untracked/unknown MUST remain private across warm reopen!
    let rt_warm = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: state_dir.path().to_path_buf(),
        roots: roots.clone(),
        experiments_root: Some(PathBuf::from(r"C:\code land\clean-rust\experiments")),
        use_live_jina_768: false,
        allow_warm_reopen: true,
        ..Default::default()
    }).unwrap();
    assert!(rt_warm.current_snapshot().warm_reopened);
    let phase_c_warm_restart = check_matrix(&rt_warm, true, "src/committed.rs");
    let warm_cursor_denied = rt_warm.dispatch_json(
        FoundryPrincipal::RemoteScientificAgent,
        "codebase_read",
        &json!({"repository": "clean-rust", "path": "src/committed.rs", "cursor": cur_committed}),
    )["ok"] == false;
    drop(rt_warm);

    // (D) Fresh Cold Restart -> MUST remain private!
    let cold_dir = TempDir::new().unwrap();
    let rt_cold = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: cold_dir.path().to_path_buf(),
        roots: roots.clone(),
        experiments_root: Some(PathBuf::from(r"C:\code land\clean-rust\experiments")),
        use_live_jina_768: false,
        allow_warm_reopen: false,
        ..Default::default()
    }).unwrap();
    let phase_d_cold_restart = check_matrix(&rt_cold, true, "src/committed.rs");
    drop(rt_cold);

    // (E) Branch switch: restore committed.rs to committed HEAD and switch to branch-exp while keeping modified.rs & untracked.rs dirty!
    git_run(&repo, &["checkout", "--", "src/committed.rs"]);
    git_run(&repo, &["checkout", "branch-exp"]);
    let rt_branch = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: state_dir.path().to_path_buf(),
        roots,
        experiments_root: Some(PathBuf::from(r"C:\code land\clean-rust\experiments")),
        use_live_jina_768: false,
        allow_warm_reopen: true,
        ..Default::default()
    }).unwrap();
    let branch_txt = rt_branch.dispatch_json(
        FoundryPrincipal::RemoteScientificAgent,
        "codebase_read",
        &json!({"repository": "clean-rust", "path": "src/branch_only.rs"}),
    );
    let phase_e_branch_switch = check_matrix(&rt_branch, false, "src/branch_only.rs");
    let branch_content_updated = branch_txt["ok"] == true
        && branch_txt["source_text"].as_str().unwrap_or("").contains("on_branch_exp");
    drop(rt_branch);
    drop(td);

    let receipt = json!({
        "phase_a_before_startup": phase_a_startup,
        "phase_b_after_live_save": phase_b_after_live_save,
        "cursor_revoked_after_live_save": cursor_after_live_save["ok"] == false,
        "phase_c_after_warm_restart": phase_c_warm_restart,
        "cursor_revoked_after_warm_restart": warm_cursor_denied,
        "phase_d_after_cold_restart": phase_d_cold_restart,
        "phase_e_after_branch_switch": phase_e_branch_switch,
        "branch_switch_refreshed_committed_content": branch_content_updated,
    });
    write_json("receipts/WORKING-STATE-ISOLATION-V11-R2.json", &receipt);
    receipt
}

/// Finding 3: Persist before acknowledging (fail-closed errors on temp-write/sync/rename, fail-closed revocation,
/// and abrupt `child.kill()` crash reopen parity without missing edits or duplicate deliveries)!
fn test_fix3_durability_and_fail_closed_fault_injection() -> Value {
    println!("=== [Fix 3] Testing Persist-Before-Ack, Write/Sync/Rename Fault Injection, Fail-Closed Revocation & Crash Parity ===");
    let (td, repo) = create_disposable_git_fixture();
    let state_dir = TempDir::new().unwrap();
    let roots = vec![RepoRootSpec { repo_name: "clean-rust".into(), root_path: repo.clone(), max_files: None }];

    let rt = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: state_dir.path().to_path_buf(),
        roots: roots.clone(),
        experiments_root: None,
        use_live_jina_768: false,
        allow_warm_reopen: false,
        ..Default::default()
    }).unwrap();

    // Edit committed file and test injected write/sync/rename faults BEFORE ack!
    let mut com_txt = fs::read_to_string(repo.join("src/committed.rs")).unwrap();
    com_txt.push_str("\npub fn durability_probe_fn_555() -> u32 { 555 }\n");
    fs::write(repo.join("src/committed.rs"), &com_txt).unwrap();
    rt.enqueue_file_event("clean-rust", "src/committed.rs", "upsert").unwrap();

    let gen_before_faults = rt.current_snapshot().generation;
    rt.set_persist_fault_mode(PersistFaultMode::FailTempWrite);
    let err_tmp = rt.replay_pending_journal().unwrap_err();
    rt.set_persist_fault_mode(PersistFaultMode::FailSync);
    let err_sync = rt.replay_pending_journal().unwrap_err();
    rt.set_persist_fault_mode(PersistFaultMode::FailRename);
    let err_ren = rt.replay_pending_journal().unwrap_err();

    // Verify journal stayed pending AND live snapshot generation did NOT advance past disk!
    let status_during_fault = rt.dispatch_json(FoundryPrincipal::DesktopOwner, "codebase_status", &json!({}));
    let pending_preserved = status_during_fault["journal_pending"].as_u64() == Some(1)
        && rt.current_snapshot().generation == gen_before_faults;

    // Now test fail-closed revocation on injected FailRename!
    let rev_err = rt.revoke_path("clean-rust", "src/branch_only.rs").unwrap_err();
    let restricted_blocked_fail_closed = rt.dispatch_json(
        FoundryPrincipal::RemoteScientificAgent,
        "codebase_read",
        &json!({"repository": "clean-rust", "path": "src/committed.rs"}),
    )["ok"] == false;

    // Clear fault mode -> replay succeeds, persists durably, and revokes cleanly!
    rt.set_persist_fault_mode(PersistFaultMode::None);
    let recovered_applied = rt.replay_pending_journal().unwrap();
    let _ = rt.revoke_path("clean-rust", "src/branch_only.rs").unwrap();
    let acked_after_clear = rt.dispatch_json(FoundryPrincipal::DesktopOwner, "codebase_status", &json!({}))["journal_pending"].as_u64() == Some(0);
    drop(rt);

    // Abrupt child-process kill test: enqueue edit via disk save while host process runs, kill child abruptly, reopen warm & compare vs fresh cold!
    let ep_path = state_dir.path().join("crash-ep.json");
    let roots_pairs = vec![("clean-rust".to_string(), repo.clone())];
    let (mut child, _ep) = spawn_host_r2(state_dir.path(), &ep_path, &roots_pairs, true, None, Some("none")).unwrap();
    fs::write(repo.join("src/crash_survivor.rs"), "pub fn crash_survivor_818() -> u32 { 818 }\n").unwrap();
    thread::sleep(Duration::from_millis(350));
    let _ = child.kill();
    let _ = child.wait();

    // Reopen independently (warm reopen recovers any pending events + persisted revocation of `branch_only.rs`!)
    let rt_reopen = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: state_dir.path().to_path_buf(),
        roots: roots.clone(),
        experiments_root: None,
        use_live_jina_768: false,
        allow_warm_reopen: true,
        ..Default::default()
    }).unwrap();

    // Cold reconstruction check (apply same revocation policy intentionally for permission parity!)
    let cold_dir = TempDir::new().unwrap();
    let rt_cold = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: cold_dir.path().to_path_buf(),
        roots,
        experiments_root: None,
        use_live_jina_768: false,
        allow_warm_reopen: false,
        ..Default::default()
    }).unwrap();
    rt_cold.revoke_path("clean-rust", "src/branch_only.rs").unwrap();

    let warm_read = rt_reopen.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_read",
        &json!({"repository": "clean-rust", "path": "src/crash_survivor.rs"}),
    );
    let cold_read = rt_cold.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_read",
        &json!({"repository": "clean-rust", "path": "src/crash_survivor.rs"}),
    );
    let warm_rev_check = rt_reopen.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_read",
        &json!({"repository": "clean-rust", "path": "src/branch_only.rs"}),
    );
    let warm_hist = rt_reopen.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "code_history",
        &json!({"repository": "clean-rust", "path": "src/crash_survivor.rs"}),
    );

    let warm_lex = rt_reopen.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_search",
        &json!({"query": "crash_survivor_818", "mode": "lexical", "limit": 5}),
    );
    let cold_lex = rt_cold.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_search",
        &json!({"query": "crash_survivor_818", "mode": "lexical", "limit": 5}),
    );
    let search_parity = compare_search_results_strict(
        &extract_comparable_hits(&cold_lex),
        &extract_comparable_hits(&warm_lex),
    );

    let exact_bytes_match = warm_read["ok"] == true
        && warm_read["source_text"] == cold_read["source_text"]
        && warm_read["content_blake3"] == cold_read["content_blake3"];
    let no_duplicate_deliveries = warm_hist["revision_count"].as_u64() == Some(1);
    drop(td);

    let receipt = json!({
        "temp_write_fault_propagated": err_tmp.contains("injected_fault"),
        "sync_fault_propagated": err_sync.contains("injected_fault"),
        "rename_fault_propagated": err_ren.contains("injected_fault"),
        "pending_preserved_and_snapshot_not_advanced_on_fault": pending_preserved,
        "revocation_fault_propagated_and_fail_closed": rev_err.contains("revocation_persistence_failed") && restricted_blocked_fail_closed,
        "recovered_after_fault_cleared": recovered_applied >= 1 && acked_after_clear,
        "revocation_survived_restart": warm_rev_check["ok"] == false,
        "crash_exact_bytes_match_cold": exact_bytes_match,
        "crash_no_duplicate_delivery": no_duplicate_deliveries,
        "crash_search_parity": search_parity,
    });
    write_json("receipts/DURABILITY-FAIL-CLOSED-V11-R2.json", &receipt);
    receipt
}

/// Finding 4: Unattended Semantic Recovery across > 256 queued units, supersede, delete & host restart
/// using a REAL disposable named-pipe provider WITHOUT any test helper or extra file edit after reconnect!
fn test_fix4_unattended_semantic_recovery_over_256() -> Value {
    println!("=== [Fix 4] Testing Unattended Semantic Recovery (>256 units, supersede, delete, restart, disposable pipe, native + MCP parity) ===");
    let (td, repo) = create_disposable_git_fixture();
    let pipe_name = format!("orraenix-disposable-jina-{}", std::process::id());
    let state_dir = TempDir::new().unwrap();
    let ep_path = state_dir.path().join("sem-rec-ep.json");
    let roots = vec![("clean-rust".into(), repo.clone())];

    // 1. Start disposable 768-dim Named Pipe provider & initial host
    let server1 = DisposableJinaPipeServer::start(&pipe_name);
    let (mut host1, ep1) = spawn_host_r2(
        state_dir.path(),
        &ep_path,
        &roots,
        true,
        Some(&pipe_name),
        Some("none"),
    )
    .unwrap();
    let mut owner1 = AuthenticatedTcpClient::connect_with_token(&ep1, "desktop-owner.token").unwrap();
    let st1 = owner1.call_tool("codebase_status", json!({})).unwrap();
    assert_eq!(st1["semantic"]["backend_label"], "live_jina_768_gpu");

    // 2. Disconnect disposable provider (outage begins!)
    server1.stop();

    // 3. While offline: add 280+ symbols across files, supersede 20 of them (`_v1 -> _v2`), and delete 10 files/symbols!
    // Put 270 surviving committed-style recovery symbols in `rec_batch_*.rs` + 20 superseded + 10 deleted (total queued > 300 > 256!)
    let mut batch_files = Vec::new();
    for b in 0..10 {
        let mut src = String::new();
        for k in 0..28 {
            let idx = b * 28 + k;
            src.push_str(&format!(
                "/// Semantic recovery unit {idx:03} for unattended batch drain\npub fn recovery_signal_unit_{idx:03}(v: u32) -> u32 {{ v + {idx} }}\n"
            ));
        }
        let fp = repo.join(format!("src/rec_batch_{b}.rs"));
        fs::write(&fp, src).unwrap();
        batch_files.push(fp);
    }
    // File that gets superseded `_v1 -> _v2` while disconnected
    fs::write(
        repo.join("src/rec_supersede.rs"),
        (0..20)
            .map(|i| format!("/// Old superseded v1_{i}\npub fn superseded_old_v1_{i:02}() -> u32 {{ {i} }}\n"))
            .collect::<String>(),
    )
    .unwrap();
    // File that gets deleted while disconnected
    fs::write(
        repo.join("src/rec_delete.rs"),
        (0..10)
            .map(|i| format!("/// Deleted symbol {i}\npub fn deleted_before_recover_{i:02}() -> u32 {{ {i} }}\n"))
            .collect::<String>(),
    )
    .unwrap();

    // Wait for watcher to enqueue & detect offline outage
    thread::sleep(Duration::from_millis(600));

    // Now supersede `rec_supersede.rs` (`v1 -> v2`) AND delete `rec_delete.rs` BEFORE restarting!
    fs::write(
        repo.join("src/rec_supersede.rs"),
        (0..20)
            .map(|i| format!("/// Final surviving v2_{i} recovery item\npub fn recovery_superseded_v2_{i:02}() -> u32 {{ {i} }}\n"))
            .collect::<String>(),
    )
    .unwrap();
    fs::remove_file(repo.join("src/rec_delete.rs")).unwrap();

    let mut st_offline = owner1.call_tool("codebase_status", json!({})).unwrap();
    let offline_deadline = Instant::now() + Duration::from_secs(6);
    while Instant::now() < offline_deadline {
        st_offline = owner1.call_tool("codebase_status", json!({})).unwrap();
        let files_ok = st_offline["authorized_files"].as_u64().unwrap_or(0) >= 15;
        let q_len = st_offline["semantic"]["pending_queue_len"].as_u64().unwrap_or(0);
        if files_ok && q_len >= 280 {
            break;
        }
        thread::sleep(Duration::from_millis(80));
    }
    let offline_pending = st_offline["semantic"]["pending_queue_len"].as_u64().unwrap_or(0);
    let offline_degraded = st_offline["semantic"]["degraded_semantic_coverage"] == true;
    assert!(
        offline_pending >= 280,
        "expected > 256 queued symbols during outage, got {offline_pending}, status={st_offline}"
    );

    // 4. Restart `foundry-host-v11.exe` cleanly while provider is STILL offline (warm reopen MUST preserve persisted pending queue!)
    let _ = host1.kill();
    let _ = host1.wait();

    let (mut host2, ep2) = spawn_host_r2(
        state_dir.path(),
        &ep_path,
        &roots,
        true,
        Some(&pipe_name),
        Some("none"),
    )
    .unwrap();
    let mut owner2 = AuthenticatedTcpClient::connect_with_token(&ep2, "desktop-owner.token").unwrap();
    let st_after_restart_still_offline = owner2.call_tool("codebase_status", json!({})).unwrap();
    let persisted_pending_after_restart = st_after_restart_still_offline["semantic"]["pending_queue_len"]
        .as_u64()
        .unwrap_or(0);

    // 5. Restore connectivity by starting disposable pipe WITHOUT calling ANY helper OR touching ANY source file!
    let server2 = DisposableJinaPipeServer::start(&pipe_name);
    let mut recovered_ok = false;
    let mut final_st = json!({});
    let deadline = Instant::now() + Duration::from_secs(20);
    while Instant::now() < deadline {
        final_st = owner2.call_tool("codebase_status", json!({})).unwrap();
        let pend = final_st["semantic"]["pending_queue_len"].as_u64().unwrap_or(999);
        let deg = final_st["semantic"]["degraded_semantic_coverage"].as_bool().unwrap_or(true);
        let drained = final_st["semantic"]["recovery_drained_units"].as_u64().unwrap_or(0);
        if pend == 0 && !deg && drained >= 280 {
            recovered_ok = true;
            break;
        }
        thread::sleep(Duration::from_millis(120));
    }

    let pstats = server2.stats();
    let leaked_superseded_or_deleted = pstats
        .encoded_counts_by_text
        .keys()
        .any(|k| k.contains("superseded_old_v1_") || k.contains("deleted_before_recover_"));
    let max_enc_count = pstats.encoded_counts_by_text.values().copied().max().unwrap_or(0);
    let eligible_encoded_exact_once = !leaked_superseded_or_deleted && max_enc_count == 1;

    // 6. Query Native TCP AND 66-tool MCP semantic search (`local-engineering` since these files are uncommitted in disposable git dir)
    let native_sem = owner2
        .call_tool(
            "codebase_search",
            json!({"query": "recovery_signal_unit_275", "mode": "semantic", "limit": 10}),
        )
        .unwrap();

    let mut mcp = Command::new("python")
        .args([
            "-I",
            "-B",
            WORKBENCH_R2_PY,
            "--mode",
            "tunnel-equivalent",
            "--endpoint",
            ep_path.to_str().unwrap(),
            "--principal",
            "local-engineering",
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let mut m_in = mcp.stdin.take().unwrap();
    let mut m_out = BufReader::new(mcp.stdout.take().unwrap());
    writeln!(
        m_in,
        "{}",
        json!({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"orraenix_codebase_search","arguments":{"query":"recovery_signal_unit_275","mode":"semantic","limit":10}}})
    )
    .unwrap();
    m_in.flush().unwrap();
    let mut ml = String::new();
    m_out.read_line(&mut ml).unwrap();
    let mcp_sem = serde_json::from_str::<Value>(ml.trim()).unwrap()["result"]["structuredContent"].clone();
    let _ = mcp.kill();
    let _ = mcp.wait();

    // Compare against clean cold rebuild against the SAME restored disposable provider!
    let cold_dir = TempDir::new().unwrap();
    let cold_rt = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: cold_dir.path().to_path_buf(),
        roots: vec![RepoRootSpec { repo_name: "clean-rust".into(), root_path: repo.clone(), max_files: None }],
        experiments_root: None,
        use_live_jina_768: true,
        embed_pipe_name: pipe_name.clone(),
        allow_warm_reopen: false,
        ..Default::default()
    })
    .unwrap();
    let cold_sem = cold_rt.dispatch_json(
        FoundryPrincipal::LocalEngineeringAgent,
        "codebase_search",
        &json!({"query": "recovery_signal_unit_275", "mode": "semantic", "limit": 10}),
    );
    // Normalize in-memory Value through identical serde_json wire framing as TCP/MCP before strict bit-level compare!
    let cold_sem_wire: Value = serde_json::from_str(&cold_sem.to_string()).unwrap();

    let native_vs_cold = compare_search_results_strict(
        &extract_comparable_hits(&cold_sem_wire),
        &extract_comparable_hits(&native_sem),
    );
    let mcp_vs_cold = compare_search_results_strict(
        &extract_comparable_hits(&cold_sem_wire),
        &extract_comparable_hits(&mcp_sem),
    );

    drop(cold_rt);
    let _ = host2.kill();
    let _ = host2.wait();
    server2.stop();
    drop(td);

    let receipt = json!({
        "offline_pending_queue_len_gt_256": offline_pending,
        "offline_degraded_true": offline_degraded,
        "persisted_pending_after_restart_gt_256": persisted_pending_after_restart,
        "unattended_recovery_completed": recovered_ok,
        "final_recovery_drained_units": final_st["semantic"]["recovery_drained_units"],
        "final_recovery_drain_batches": final_st["semantic"]["recovery_drain_batches"],
        "final_degraded_false": final_st["semantic"]["degraded_semantic_coverage"] == false,
        "disposable_provider_unique_texts_encoded": pstats.encoded_counts_by_text.len(),
        "superseded_or_deleted_never_encoded": !leaked_superseded_or_deleted,
        "every_eligible_binding_encoded_exactly_once": eligible_encoded_exact_once,
        "native_semantic_parity_vs_cold_rebuild": native_vs_cold,
        "mcp_semantic_parity_vs_cold_rebuild": mcp_vs_cold,
    });
    write_json("receipts/SEMANTIC-UNATTENDED-RECOVERY-V11-R2.json", &receipt);
    receipt
}

/// Estate Reconciliation + Tool Schema Diff + Profiled Warm Reopen (< 2s check!) + Held-Out Quality + 3-Run Qualification + Rollback
fn test_scope_reconciliation_warm_profile_and_3run_qual() -> (Value, Value, Value, Value) {
    println!("=== [Scope Qualification] Running Estate Reconciliation, Schema Diff, Warm Reopen Profile, Held-Out Retrieval & 3-Run Telemetry ===");

    // 1. Estate reconciliation against actual fdr00-census.json (never expanding grants!)
    let census_val: Value = fs::read_to_string(FDR00_CENSUS_JSON)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_else(|| json!({}));
    let fp_git = census_val["first_party_git_checkouts"].as_array().cloned().unwrap_or_default();
    let fp_standalone = census_val["first_party_standalone_roots"].as_array().cloned().unwrap_or_default();
    let mut granted_committed_tier2 = Vec::new();
    let mut historical_archived_excluded = Vec::new();
    let mut protected_or_thirdparty_excluded = Vec::new();
    for item in fp_git.iter().chain(fp_standalone.iter()) {
        let p = item["path"].as_str().or_else(|| item["root"].as_str()).unwrap_or("").to_owned();
        if p.contains("orraea-grand-foundation-v01") || p.ends_with("clean-rust") {
            granted_committed_tier2.push(p);
        } else if p.contains("target") || p.contains("secrets") || p.contains("kammi") {
            protected_or_thirdparty_excluded.push(p);
        } else {
            historical_archived_excluded.push(p);
        }
    }
    let estate_recon = json!({
        "fdr00_total_discovered_git_checkouts": census_val["git_summary"]["total_discovered_checkouts"],
        "fdr00_first_party_git_checkouts": fp_git.len(),
        "fdr00_first_party_standalone_roots": fp_standalone.len(),
        "fdr00_thirdparty_benchmark_excluded_repos": census_val["git_summary"]["thirdparty_or_benchmark_checkouts"],
        "fdr00_historical_unique_rust_and_python_files": 26305,
        "fdr11_r2_tier2_selected_roots": 4,
        "fdr11_r2_tier2_root_paths": [
            r"C:\code land\clean-rust\rust",
            r"C:\code land\orraea-grand-foundation-v01\experiments\orraea-grand-foundation-v01\crates",
            r"C:\code land\orraenix-r11-fdr11-v02-rc\apps\phoenix-shell-proof\src",
            r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr06-v01\crates"
        ],
        "granted_primary_lineage_checkouts": granted_committed_tier2,
        "excluded_historical_worktrees_and_archives_count": historical_archived_excluded.len(),
        "excluded_historical_sample": &historical_archived_excluded[..historical_archived_excluded.len().min(15)],
        "excluded_protected_or_custody_count": protected_or_thirdparty_excluded.len(),
        "grants_expanded_to_match_fdr00": false,
        "reconciliation_policy": "Restricted principals remain scoped strictly to granted committed repositories; historical snapshots, dirty worktrees without InspectWorktree, third-party benchmarks (99 checkouts), and protected custody/token files remain excluded.",
    });
    write_json("manifests/ESTATE-RECONCILIATION-V11-R2.json", &estate_recon);

    // 2. Profile Cold Build -> Warm Reopen on Tier 2 Multi-Repo (verifying `< 2.0 s` warm reopen!)
    let t2_state = TempDir::new().unwrap();
    let t2_roots = real_tier2_roots();
    let rt_cold = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: t2_state.path().to_path_buf(),
        roots: t2_roots.clone(),
        experiments_root: Some(PathBuf::from(r"C:\code land\clean-rust\experiments")),
        use_live_jina_768: false,
        allow_warm_reopen: false,
        ..Default::default()
    })
    .unwrap();
    let cold_snap = rt_cold.current_snapshot();
    let cold_ms = cold_snap.cold_build_ms;
    let cold_coverage = cold_snap.coverage.clone();
    drop(rt_cold);

    let rt_warm = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: t2_state.path().to_path_buf(),
        roots: t2_roots.clone(),
        experiments_root: Some(PathBuf::from(r"C:\code land\clean-rust\experiments")),
        use_live_jina_768: false,
        allow_warm_reopen: true,
        ..Default::default()
    })
    .unwrap();
    let warm_snap = rt_warm.current_snapshot();
    let t_q0 = Instant::now();
    let first_ans = rt_warm.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_search",
        &json!({"query": "ComputationalGraph", "mode": "exact", "limit": 5}),
    );
    let first_answer_ms = t_q0.elapsed().as_secs_f64() * 1000.0;
    let warm_to_first_answer_ms = warm_snap.warm_reopen_ms + first_answer_ms;

    // Held-out multi-repo retrieval checks (exact, lexical, natural language concepts)
    let heldout_queries = [
        ("incremental_fst", "exact", "clean-rust"),
        ("Dragonfly", "lexical", "clean-rust"),
        ("ScenarioReceipt", "exact", "orraea"),
        ("LivingMind", "lexical", "orraea"),
        ("PhoenixShell", "exact", "phoenix"),
        ("ComputationalGraph", "exact", "foundry-archive"),
    ];
    let mut heldout_hits = 0usize;
    let mut heldout_rows = Vec::new();
    for (q, m, expected_repo) in &heldout_queries {
        let r = rt_warm.dispatch_json(
            FoundryPrincipal::DesktopOwner,
            "codebase_search",
            &json!({"query": q, "mode": m, "limit": 10}),
        );
        let hits = r["results"].as_array().cloned().unwrap_or_default();
        let hit_in_expected = hits.iter().any(|h| h["repository"].as_str() == Some(*expected_repo));
        if hit_in_expected {
            heldout_hits += 1;
        }
        heldout_rows.push(json!({
            "query": q,
            "mode": m,
            "expected_repo": expected_repo,
            "hit_at_10": hit_in_expected,
            "top_result_repo": hits.first().and_then(|h| h["repository"].as_str()),
            "top_result_symbol": hits.first().and_then(|h| h["qualified_name"].as_str()),
        }));
    }

    let warm_profile_json = json!({
        "tier2_coverage": cold_coverage,
        "tier2_mounts": warm_snap.mounts,
        "cold_build_ms": cold_ms,
        "warm_reopen_profile": warm_snap.warm_profile,
        "first_correct_answer_query_ms": first_answer_ms,
        "total_warm_reopen_to_first_answer_ms": warm_to_first_answer_ms,
        "under_2000ms_target": warm_to_first_answer_ms < 2000.0,
        "first_answer_ok": first_ans["ok"] == true && first_ans["results"].as_array().is_some_and(|a| !a.is_empty()),
        "heldout_retrieval_hit_at_10": format!("{heldout_hits}/{}", heldout_queries.len()),
        "heldout_details": heldout_rows,
    });
    write_json("results/WARM-REOPEN-PROFILE-V11-R2.json", &warm_profile_json);

    // 3. Tool catalog & schema comparison against live Workbench
    let schema_check = Command::new("python")
        .args(["-c", r#"
import importlib.util, json, sys
from pathlib import Path
sys.path.insert(0, r'D:\orraenix-hall-v01')
sys.path.insert(0, r'D:\orraenix-hall-sync-v01')
spec = importlib.util.spec_from_file_location('rc2', r'C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v02\workbench-rc\workbench_fdr11_rc.py')
rc2 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rc2)
_, base_t, cl = rc2.load_base_adapter('tunnel-equivalent', Path(r'D:\orraenix-workbench-r02\orraenix-workspace.exe'), Path(r'D:\orraenix-workbench-r02\website-agent.json'))
comb = rc2.CombinedWorkbenchFdr11(base_t, rc2.SharedFoundryV11Client(Path('missing'), 'website-agent'))
base_names = {t['name']: t['inputSchema'] for t in base_t.tools.values()}
comb_names = {t['name']: t['inputSchema'] for t in comb.tools}
base_preserved = all(k in comb_names and comb_names[k] == v for k, v in base_names.items())
if cl: cl.close()
print(json.dumps({'live_base_count': len(base_names), 'r2_total_count': len(comb_names), 'all_live_schemas_identical': base_preserved, 'foundry_added': len(rc2.FOUNDRY_TOOLS)}))
"#])
        .output()
        .ok()
        .and_then(|o| serde_json::from_slice::<Value>(&o.stdout).ok())
        .unwrap_or_else(|| json!({"error": "schema diff failed"}));
    write_json("manifests/TOOL-SCHEMA-PARITY-V11-R2.json", &schema_check);

    // 4. Three independent matched runs with host-bound authenticated telemetry
    let mut runs = Vec::new();
    let t2_pairs: Vec<(String, PathBuf)> = t2_roots.iter().map(|r| (r.repo_name.clone(), r.root_path.clone())).collect();
    for run_idx in 1..=3 {
        let q_dir = TempDir::new().unwrap();
        let q_ep = q_dir.path().join("q3-ep.json");
        let (mut host, ep) = spawn_host_r2(q_dir.path(), &q_ep, &t2_pairs, true, None, None).unwrap();
        let mut eng = AuthenticatedTcpClient::connect_with_token(&ep, "local-engineering.token").unwrap();
        let mut owner = AuthenticatedTcpClient::connect_with_token(&ep, "desktop-owner.token").unwrap();

        let mut mcp = Command::new("python")
            .args(["-I", "-B", WORKBENCH_R2_PY, "--mode", "tunnel-equivalent", "--endpoint", q_ep.to_str().unwrap(), "--principal", "local-engineering"])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        let mut m_in = mcp.stdin.take().unwrap();
        let mut m_out = BufReader::new(mcp.stdout.take().unwrap());

        let workload = [
            ("implementation_lookup", json!({"symbol": "ComputationalGraph"})),
            ("codebase_status", json!({})),
            ("codebase_read", json!({"repository": "orraea", "path": "orraea-foundation/src/lib.rs", "start_line": 1, "max_lines": 120})),
            ("call_graph", json!({"symbol": "resolve_workspace_graph", "direction": "both", "max_depth": 2})),
            ("codebase_search_lexical", json!({"query": "ComputationalGraph", "mode": "lexical", "limit": 10})),
            ("codebase_search_adaptive", json!({"query": "LivingMind", "mode": "adaptive", "limit": 10})),
            ("code_evidence", json!({"topic": "fdr10", "limit": 5})),
        ];

        let mut direct_m = serde_json::Map::new();
        let mut mcp_m = serde_json::Map::new();
        let mut req_id = 10u64;
        for (tool, args) in &workload {
            let mut d_lat = Vec::new();
            let mut m_lat = Vec::new();
            let real_tool = if tool.starts_with("codebase_search") { "codebase_search" } else { *tool };
            for _ in 0..12 {
                let t0 = Instant::now();
                let dr = eng.call_tool(real_tool, args.clone()).unwrap();
                assert_eq!(dr["ok"], true, "direct {tool} failed: {dr}");
                d_lat.push(t0.elapsed().as_secs_f64() * 1000.0);

                req_id += 1;
                let t1 = Instant::now();
                writeln!(m_in, "{}", json!({"jsonrpc":"2.0","id":req_id,"method":"tools/call","params":{"name":format!("orraenix_{real_tool}"),"arguments":args}})).unwrap();
                m_in.flush().unwrap();
                let mut ml = String::new();
                m_out.read_line(&mut ml).unwrap();
                let mr: Value = serde_json::from_str(ml.trim()).unwrap();
                assert_eq!(mr["result"]["isError"], false, "mcp {tool} failed: {mr}");
                m_lat.push(t1.elapsed().as_secs_f64() * 1000.0);
            }
            direct_m.insert((*tool).into(), json!({"p50_ms": percentile_ms(&mut d_lat.clone(), 0.50), "p95_ms": percentile_ms(&mut d_lat, 0.95)}));
            mcp_m.insert((*tool).into(), json!({"p50_ms": percentile_ms(&mut m_lat.clone(), 0.50), "p95_ms": percentile_ms(&mut m_lat, 0.95)}));
        }

        let tel0 = owner.call_tool("__telemetry", json!({})).unwrap()["telemetry"].clone();
        thread::sleep(Duration::from_secs(1));
        let tel1 = owner.call_tool("__telemetry", json!({})).unwrap()["telemetry"].clone();
        let cpu0 = tel0["user_cpu_ms"].as_f64().unwrap_or(0.0) + tel0["kernel_cpu_ms"].as_f64().unwrap_or(0.0);
        let cpu1 = tel1["user_cpu_ms"].as_f64().unwrap_or(0.0) + tel1["kernel_cpu_ms"].as_f64().unwrap_or(0.0);
        let idle_cpu = ((cpu1 - cpu0) / 1000.0) * 100.0;

        let _ = mcp.kill();
        let _ = mcp.wait();
        let _ = host.kill();
        let _ = host.wait();

        runs.push(json!({
            "run": run_idx,
            "host_pid_telemetry": tel1,
            "host_idle_cpu_percent_1s": idle_cpu,
            "direct_tcp_ms": direct_m,
            "mcp_tunnel_equivalent_ms": mcp_m,
        }));
    }

    let base_hits = extract_comparable_hits(&first_ans);
    let comp_fault = run_comparator_fault_injection(&base_hits);

    let qual_json = json!({
        "comparator_fault_injection": comp_fault,
        "independent_runs": runs,
        "real_24h_wall_clock_soak": "PENDING (must run externally for 24h on frozen R2 hashes; never fabricated)",
    });
    write_json("results/QUALIFICATION-3RUN-V11-R2.json", &qual_json);

    // 5. Rollback Rehearsal to Frozen FDR-10 with source & permission checks
    let rb_dir = TempDir::new().unwrap();
    let rb_ep = rb_dir.path().join("rb10.json");
    let mut rb_child = Command::new(HOST_FDR10_BIN)
        .env("FOUNDRY_FDR10_STATE_DIR", rb_dir.path())
        .env("FOUNDRY_FDR10_MAX_FILES_PER_REPO", "30")
        .args(["--serve", rb_ep.to_str().unwrap()])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let mut rb_ok = false;
    let mut rb_perm_denied_ok = false;
    let mut rb_source_ok = false;
    if let Ok(ep10) = wait_for_endpoint(&rb_ep, 45)
        && let (Some(addr10), Some(tok10)) = (ep10["addr"].as_str(), ep10["token"].as_str())
        && let Ok(mut s) = TcpStream::connect(addr10)
    {
        let mut r = BufReader::new(s.try_clone().unwrap());
        let call10 = |sock: &mut TcpStream, rd: &mut BufReader<TcpStream>, principal: &str, tool: &str, args: Value| -> Value {
            let req = json!({"jsonrpc":"2.0","id":1,"method":"tools/call","authenticated_principal":principal,"auth_token":tok10,"params":{"name":tool,"arguments":args}});
            let _ = writeln!(sock, "{req}");
            let _ = sock.flush();
            let mut l = String::new();
            let _ = rd.read_line(&mut l);
            serde_json::from_str(l.trim()).unwrap_or(json!({}))
        };
        let st10 = call10(&mut s, &mut r, "desktop-owner", "codebase_status", json!({}));
        let denied10 = call10(&mut s, &mut r, "denied-agent", "codebase_read", json!({"repository": "clean-rust", "path": "Cargo.toml"}));
        let srch10 = call10(&mut s, &mut r, "desktop-owner", "codebase_search", json!({"query": "fast", "limit": 1}));
        rb_ok = st10["result"]["isError"] != true;
        rb_perm_denied_ok = denied10["result"]["isError"] == true;
        rb_source_ok = srch10["result"]["isError"] != true;
    }
    let _ = rb_child.kill();
    let _ = rb_child.wait();
    let rb_receipt = json!({
        "executed": true,
        "prior_binary": HOST_FDR10_BIN,
        "rollback_launch_verified": rb_ok,
        "rollback_source_query_verified": rb_source_ok,
        "rollback_denied_principal_verified": rb_perm_denied_ok,
    });
    write_json("receipts/ROLLBACK-REHEARSAL-V11-R2.json", &rb_receipt);

    (estate_recon, warm_profile_json, qual_json, rb_receipt)
}

fn main() {
    let t0 = Instant::now();
    let f1 = test_fix1_host_identity_and_admin_isolation();
    let f2 = test_fix2_working_state_isolation_across_restarts();
    let f3 = test_fix3_durability_and_fail_closed_fault_injection();
    let f4 = test_fix4_unattended_semantic_recovery_over_256();
    let (_estate, _warm, _qual, _rb) = test_scope_reconciliation_warm_profile_and_3run_qual();

    let summary = json!({
        "campaign": "orraenix-foundry-fdr11-v02",
        "elapsed_s": t0.elapsed().as_secs_f64(),
        "fix1": f1,
        "fix2": f2,
        "fix3": f3,
        "fix4": f4,
    });
    write_json("results/FDR11-R2-MASTER-SUMMARY.json", &summary);
    println!("=== FDR-11-R2 Full Qualification Suite Completed in {:.2}s ===", t0.elapsed().as_secs_f64());
}
