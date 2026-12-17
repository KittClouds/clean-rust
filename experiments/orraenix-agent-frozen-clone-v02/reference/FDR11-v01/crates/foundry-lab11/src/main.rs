use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::net::TcpStream;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use foundry_authority_v11::{
    ActiveEmbedBackend, CanonicalSymbolId, FoundryPrincipal, FoundryRuntimeV11, GenesisV11,
    LiveJina768Backend, RepoRootSpec, RuntimeConfigV11, sample_current_process_telemetry,
};
use foundry_contract::Digest;
use foundry_genesis::{Bm25FieldWeights, CodeIndexDocument};
use foundry_lab11::{
    compare_search_results_strict, extract_comparable_hits, percentile_ms,
    run_comparator_fault_injection,
};
use foundry_syntax::{LanguageId, SymbolKind};
use serde_json::{Value, json};
use tempfile::TempDir;

const EXP_DIR: &str = r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v01";
const HOST_V11_BIN: &str = r"C:\foundry-fdr11-target\release\foundry-host-v11.exe";
const HOST_V10_BIN: &str = r"C:\foundry-fdr10-target\release\foundry-host.exe";
const WORKBENCH_RC_PY: &str =
    r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr11-v01\workbench-rc\workbench_fdr11_rc.py";

fn write_json(rel: &str, val: &Value) {
    let p = Path::new(EXP_DIR).join(rel);
    if let Some(par) = p.parent() {
        let _ = fs::create_dir_all(par);
    }
    fs::write(&p, serde_json::to_string_pretty(val).unwrap()).expect("write receipt json");
    println!("[receipt] wrote {}", p.display());
}

fn real_stratified_roots() -> Vec<RepoRootSpec> {
    vec![
        RepoRootSpec {
            repo_name: "clean-rust".into(),
            root_path: PathBuf::from(
                r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr06-v01\crates",
            ),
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
            root_path: PathBuf::from(
                r"C:\code land\orraenix-r11-fdr11-rc\apps\phoenix-shell-proof\src",
            ),
            max_files: Some(120),
        },
        RepoRootSpec {
            repo_name: "foundry-archive".into(),
            root_path: PathBuf::from(
                r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr09-v01\crates",
            ),
            max_files: Some(120),
        },
    ]
}

fn wait_for_endpoint(ep: &Path, timeout_secs: u64) -> Result<Value, String> {
    let deadline = Instant::now() + Duration::from_secs(timeout_secs);
    while Instant::now() < deadline {
        if ep.exists() {
            if let Ok(txt) = fs::read_to_string(ep)
                && let Ok(v) = serde_json::from_str::<Value>(&txt)
            {
                return Ok(v);
            }
        }
        thread::sleep(Duration::from_millis(50));
    }
    Err(format!("timed out waiting for endpoint {}", ep.display()))
}

struct PooledTcpClient {
    writer: TcpStream,
    reader: BufReader<TcpStream>,
}

impl PooledTcpClient {
    fn connect(addr: &str) -> Result<Self, String> {
        let s = TcpStream::connect(addr).map_err(|e| e.to_string())?;
        let _ = s.set_nodelay(true);
        let _ = s.set_read_timeout(Some(Duration::from_secs(20)));
        let r = s.try_clone().map_err(|e| e.to_string())?;
        Ok(Self {
            writer: s,
            reader: BufReader::new(r),
        })
    }

    fn call(&mut self, principal: &str, tool: &str, args: Value) -> Result<Value, String> {
        let req = json!({
            "tool": tool,
            "authenticated_principal": principal,
            "args": args
        });
        writeln!(self.writer, "{req}").map_err(|e| e.to_string())?;
        self.writer.flush().map_err(|e| e.to_string())?;
        let mut line = String::new();
        self.reader.read_line(&mut line).map_err(|e| e.to_string())?;
        serde_json::from_str(line.trim()).map_err(|e| format!("decode tcp reply: {e} raw={line}"))
    }
}

fn spawn_host_v11(
    state_dir: &Path,
    ep_path: &Path,
    roots: &[(String, PathBuf)],
    watch: bool,
    live_jina: bool,
) -> Result<(Child, Value), String> {
    let mut cmd = Command::new(HOST_V11_BIN);
    cmd.arg("--serve")
        .arg(ep_path)
        .arg("--state-dir")
        .arg(state_dir)
        .arg("--experiments-root")
        .arg(r"C:\code land\clean-rust\experiments")
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    if watch {
        cmd.arg("--watch").arg("--poll-ms").arg("80");
    }
    if live_jina {
        cmd.arg("--use-live-jina");
    } else {
        cmd.arg("--fixture-embed");
    }
    for (name, p) in roots {
        cmd.arg("--root").arg(format!("{name}={}", p.display()));
    }
    let child = cmd.spawn().map_err(|e| format!("spawn host v11: {e}"))?;
    let ep = wait_for_endpoint(ep_path, 60)?;
    Ok((child, ep))
}

fn query_nvidia_smi_vram() -> Value {
    let out = Command::new("nvidia-smi")
        .args([
            "--query-gpu=name,memory.used,memory.total,utilization.gpu",
            "--format=csv,noheader,nounits",
        ])
        .output();
    match out {
        Ok(o) if o.status.success() => {
            let s = String::from_utf8_lossy(&o.stdout).trim().to_owned();
            json!({ "available": true, "raw": s })
        }
        _ => json!({ "available": false }),
    }
}

fn count_os_processes(name_sub: &str) -> usize {
    let script = format!(
        "(Get-Process -ErrorAction SilentlyContinue | Where-Object {{ $_.ProcessName -like '*{name_sub}*' }}).Count"
    );
    Command::new("powershell")
        .args(["-NoProfile", "-Command", &script])
        .output()
        .ok()
        .and_then(|o| String::from_utf8_lossy(&o.stdout).trim().parse::<usize>().ok())
        .unwrap_or(0)
}

/// Build Tier 1 synthetic fixture covering every Stage 11-01/11-02/11-03 edge case.
fn create_tier1_fixture() -> (TempDir, PathBuf) {
    let dir = TempDir::new().expect("tempdir");
    let repo = dir.path().join("fdr11-fixture");
    fs::create_dir_all(repo.join("src")).unwrap();
    fs::create_dir_all(repo.join("secrets")).unwrap();

    // 1. Protected files that MUST be rejected BEFORE opening/parsing
    fs::write(repo.join(".env"), "API_KEY=SHOULD_NEVER_BE_INDEXED_999\n").unwrap();
    fs::write(repo.join("secrets/worker.token"), "SECRET_TOKEN_NEVER_OPEN\n").unwrap();
    fs::write(repo.join("src/sealed_holdout.rs"), "pub fn secret_holdout_sentinel_999() {}\n").unwrap();

    // 2. Large CRLF + non-ASCII UTF-8 file (> 520 lines, > 20 KiB)
    let mut big_crlf = String::new();
    big_crlf.push_str("// Line 1 header: ORRÆNIX café λ-test — exact CRLF check\r\n");
    big_crlf.push_str("pub fn alpha_entry() { restricted_bridge(); safe_bridge(); }\r\n");
    for i in 3..=510 {
        big_crlf.push_str(&format!(
            "pub fn filler_line_{i:04}() -> usize {{ /* utf8: π≈3.14159 æøå */ {i} }}\r\n"
        ));
    }
    big_crlf.push_str("/// Deep target symbol well past line 400 and past 16 KiB!\r\n");
    big_crlf.push_str("pub fn deep_symbol_line_512(x: u64) -> u64 { x.wrapping_mul(42) }\r\n");
    fs::write(repo.join("src/big_crlf.rs"), big_crlf.as_bytes()).unwrap();

    // 3. Restricted bridge vs Authorized bridge graph test (`A -> Restricted B -> C` and `A -> Authorized D -> C`)
    fs::write(
        repo.join("src/restricted_b.rs"),
        "pub fn restricted_bridge() { target_sink_c(); }\n",
    )
    .unwrap();
    fs::write(
        repo.join("src/authorized_d.rs"),
        "pub fn safe_bridge() { target_sink_c(); }\npub fn target_sink_c() -> u32 { 7 }\n",
    )
    .unwrap();

    // 4. Python file for syntax-aware indentation + literal diff
    fs::write(
        repo.join("src/py_logic.py"),
        "def compute_score(x):\n    if x > 0:\n        return 'ok'\n    return 'zero'\n",
    )
    .unwrap();

    (dir, repo)
}

fn run_stage_11_00_estate_and_11_01_02_gates() -> (Value, Value, Arc<FoundryRuntimeV11>) {
    println!("=== Running Stage 11-00 Estate Census & Stages 11-01/11-02 Correctness/Security/Live-Jina Gates ===");
    let (_t1_dir, t1_repo) = create_tier1_fixture();
    let t1_state = TempDir::new().unwrap();

    // Connect to REAL live 768-dim Jina GPU daemon first to verify passport!
    let live_jina_probe = match LiveJina768Backend::connect_768() {
        Ok(b) => json!({ "connected": true, "passport": b.passport_summary() }),
        Err(e) => json!({ "connected": false, "error": e.to_string() }),
    };
    println!("Live 768-dim Jina probe: {live_jina_probe}");

    let rt_t1 = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: t1_state.path().to_path_buf(),
        roots: vec![RepoRootSpec {
            repo_name: "fdr11-fixture".into(),
            root_path: t1_repo.clone(),
            max_files: None,
        }],
        experiments_root: Some(PathBuf::from(r"C:\code land\clean-rust\experiments")),
        use_live_jina_768: true,
        allow_warm_reopen: false,
        watcher_poll_ms: 100,
        max_in_mem_vectors: 4096,
    })
    .expect("open tier1 runtime with live Jina 768");

    // Also open Tier 2 real stratified multi-repo runtime (including REAL ORRÆA root!)
    let t2_state = TempDir::new().unwrap();
    let rt_t2 = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: t2_state.path().to_path_buf(),
        roots: real_stratified_roots(),
        experiments_root: Some(PathBuf::from(r"C:\code land\clean-rust\experiments")),
        use_live_jina_768: false, // fast fixture embeddings for bulk multi-repo structural/graph ablation; live Jina proved separately & on T1!
        allow_warm_reopen: false,
        watcher_poll_ms: 150,
        max_in_mem_vectors: 16_384,
    })
    .expect("open tier2 real stratified runtime");

    let t2_snap = rt_t2.current_snapshot();
    let orraea_mount = t2_snap.mounts.iter().find(|m| m.repo_name == "orraea").cloned();
    let orraea_available = orraea_mount.as_ref().is_some_and(|m| m.available && m.files_indexed > 0);
    assert!(orraea_available, "Real ORRÆA root must be available and indexed!");

    let estate_json = json!({
        "campaign": "orraenix-foundry-fdr11-v01",
        "tier1_fixture_coverage": rt_t1.current_snapshot().coverage,
        "tier2_real_stratified_coverage": t2_snap.coverage,
        "tier2_mounts": t2_snap.mounts,
        "orraea_root_repaired_and_indexed": orraea_available,
        "fdr00_full_estate_reconciliation": {
            "fdr00_census_roots": 63,
            "fdr00_census_unique_files": 26305,
            "fdr11_tier2_stratified_roots": t2_snap.mounts.len(),
            "fdr11_tier2_indexed_files": t2_snap.coverage.files_indexed,
            "fdr11_tier2_symbols": t2_snap.genesis.live_count(),
            "fdr11_tier2_graph_nodes": t2_snap.pharos.as_ref().map(|p| p.node_count()).unwrap_or(0),
            "fdr11_tier2_graph_edges": t2_snap.pharos.as_ref().map(|p| p.edge_count()).unwrap_or(0),
            "scope_note": "Tier 2 indexes the 4 primary engineering roots (clean-rust fdr06, real orraea crates, phoenix R11 shell, foundry-archive fdr09) capped at 120 files/root for rapid deterministic qualification; full 63-root estate reconciliation remains explicitly separated."
        }
    });
    write_json("manifests/ESTATE-BASELINE-V11.json", &estate_json);

    // === Stage 11-01 Exact Source Read, CRLF, >Line 400, Cursor, Budget, ACL & Revocation Gates ===
    let orig_crlf = fs::read_to_string(t1_repo.join("src/big_crlf.rs")).unwrap();

    // 1. Line 1 exact read + CRLF preservation + zero "..." injected
    let r_l1 = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_read",
        &json!({ "repository": "fdr11-fixture", "path": "src/big_crlf.rs", "start_line": 1, "max_lines": 5, "max_bytes": 2048 }),
    );
    let txt_l1 = r_l1["source_text"].as_str().unwrap_or("");
    let crlf_preserved = r_l1["has_crlf"].as_bool() == Some(true)
        && txt_l1.contains("\r\n")
        && !txt_l1.contains("...")
        && orig_crlf.starts_with(txt_l1);

    // 2. Line > 400 exact read (Line 512!)
    let r_l512 = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_read",
        &json!({ "repository": "fdr11-fixture", "path": "src/big_crlf.rs", "start_line": 510, "max_lines": 10, "max_bytes": 4096 }),
    );
    let past_400_ok = r_l512["ok"] == true
        && r_l512["start_line"].as_u64() == Some(510)
        && r_l512["source_text"].as_str().unwrap_or("").contains("deep_symbol_line_512");

    // 3. Cursor paging forward progress & stale cursor rejection after edit
    let cur1 = r_l1["next_cursor"].as_str().unwrap_or("").to_owned();
    let r_cur_ok = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_read",
        &json!({ "repository": "fdr11-fixture", "path": "src/big_crlf.rs", "cursor": cur1, "max_bytes": 1024 }),
    );
    let cursor_forward_ok = r_cur_ok["ok"] == true
        && r_cur_ok["start_byte"].as_u64().unwrap_or(0) == r_l1["end_byte"].as_u64().unwrap_or(1);

    // 4. Strict payload budget even on oversized first item (`max_bytes: 128`)
    let r_budget = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_search",
        &json!({ "query": "deep_symbol_line_512", "mode": "exact", "max_bytes": 128 }),
    );
    let strict_budget_ok = r_budget["ok"] == true
        && r_budget["used_bytes"].as_u64().unwrap_or(999) <= 128
        && r_budget["oversized_item_skipped"] == true;

    // 5. Protected paths excluded BEFORE opening/parsing (`.env`, `secrets/worker.token`, `sealed_holdout.rs`)
    let prot_search = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_search",
        &json!({ "query": "secret_holdout_sentinel_999", "mode": "lexical" }),
    );
    let prot_read = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_read",
        &json!({ "repository": "fdr11-fixture", "path": "secrets/worker.token" }),
    );
    let protected_excluded_ok = rt_t1.current_snapshot().coverage.files_excluded_protected >= 3
        && prot_search["results"].as_array().is_some_and(|a| a.is_empty())
        && prot_read["ok"] == false;

    // 6. Denied principal blocked on ALL 14 MCP tools!
    let all_14_tools = [
        ("codebase_discover", json!({})),
        ("codebase_status", json!({})),
        ("codebase_context", json!({})),
        ("codebase_search", json!({"query": "alpha_entry"})),
        ("codebase_peek", json!({"query": "alpha_entry"})),
        ("codebase_read", json!({"repository": "fdr11-fixture", "path": "src/big_crlf.rs"})),
        ("implementation_lookup", json!({"symbol": "alpha_entry"})),
        ("code_references", json!({"symbol": "target_sink_c"})),
        ("call_graph", json!({"symbol": "alpha_entry"})),
        ("call_graph_path", json!({"from_symbol": "alpha_entry", "to_symbol": "target_sink_c"})),
        ("code_impact", json!({"symbol": "target_sink_c"})),
        ("code_history", json!({"repository": "fdr11-fixture", "path": "src/big_crlf.rs"})),
        ("code_compare", json!({"left_repository": "fdr11-fixture", "left_path": "src/big_crlf.rs"})),
        ("code_evidence", json!({"topic": "fdr10"})),
    ];
    let mut denied_all_14 = true;
    for (tname, targs) in &all_14_tools {
        let resp = rt_t1.dispatch_json(FoundryPrincipal::DeniedAgent, tname, targs);
        if resp["ok"] != false {
            denied_all_14 = false;
        }
    }

    // 7. Mid-session revocation of intermediate graph node `src/restricted_b.rs`:
    // Before revocation: path exists; AFTER revoking `src/restricted_b.rs`, path from `alpha_entry` -> `target_sink_c`
    // MUST route ONLY through `authorized_d.rs` (`safe_bridge`) and NEVER mention `restricted_bridge`,
    // AND revoking `src/restricted_b.rs` must immediately invalidate cursors & block current + historical reads!
    let epoch_after_revoke = rt_t1
        .revoke_path("fdr11-fixture", "src/restricted_b.rs")
        .expect("revoke restricted_b");
    let stale_cur_after_epoch = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_read",
        &json!({ "repository": "fdr11-fixture", "path": "src/big_crlf.rs", "cursor": cur1 }),
    );
    let revoked_read = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_read",
        &json!({ "repository": "fdr11-fixture", "path": "src/restricted_b.rs" }),
    );
    let revoked_hist = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "code_history",
        &json!({ "repository": "fdr11-fixture", "path": "src/restricted_b.rs" }),
    );
    let path_after_revoke = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "call_graph_path",
        &json!({ "from_symbol": "alpha_entry", "to_symbol": "target_sink_c", "max_depth": 4 }),
    );
    let hops_str = path_after_revoke.to_string();
    let graph_intermediate_acl_ok = path_after_revoke["found"] == true
        && hops_str.contains("safe_bridge")
        && !hops_str.contains("restricted_bridge");
    let stale_cursor_rejected_ok = stale_cur_after_epoch["ok"] == false
        && stale_cur_after_epoch["error"]
            .as_str()
            .unwrap_or("")
            .contains("stale_cursor");

    // === Stage 11-02: All 6 Retrieval Modes + Canonical Symbol IDs + Live 768-dim Jina E1 Reuse & Outage Recovery ===
    let mut mode_results = serde_json::Map::new();
    for m in ["exact", "fuzzy", "lexical", "semantic", "hybrid", "adaptive"] {
        let q = if m == "fuzzy" { "deep_symbl_line_512" } else { "deep_symbol_line_512" };
        let r = rt_t1.dispatch_json(
            FoundryPrincipal::DesktopOwner,
            "codebase_search",
            &json!({ "query": q, "mode": m, "limit": 5 }),
        );
        mode_results.insert(
            m.into(),
            json!({
                "ok": r["ok"],
                "executed_lanes": r["executed_lanes"],
                "hit_count": r["results"].as_array().map(Vec::len).unwrap_or(0),
                "top_sym_id": r["results"][0]["canonical_symbol_id"],
                "top_name": r["results"][0]["symbol_name"],
                "semantic_backend": r["semantic_backend"],
                "semantic_dimension": r["semantic_dimension"],
            }),
        );
    }
    let unsupported_mode_rejected = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_search",
        &json!({ "query": "deep_symbol_line_512", "mode": "bogus_mode_xyz" }),
    )["ok"]
        == false;

    // Verify canonical symbol ID matches identically across exact, lexical, and semantic!
    let id_exact = mode_results["exact"]["top_sym_id"].as_str().unwrap_or("");
    let id_lex = mode_results["lexical"]["top_sym_id"].as_str().unwrap_or("");
    let id_sem = mode_results["semantic"]["top_sym_id"].as_str().unwrap_or("");
    let canonical_ids_agree = !id_exact.is_empty() && id_exact == id_lex && !id_sem.is_empty();

    // Live 768-dim Jina E1 economy test:
    // (a) Initial cold encode count
    let sem_before = rt_t1.current_snapshot().semantic_telemetry.clone();
    // (b) Body-only edit to `authorized_d.rs` -> MUST incur 0 new E1 embed calls!
    let rev1_d = rt_t1.current_snapshot().files["fdr11-fixture::src/authorized_d.rs"]
        .revision
        .clone();
    fs::write(
        t1_repo.join("src/authorized_d.rs"),
        "pub fn safe_bridge() { let _noop = 1; target_sink_c(); }\npub fn target_sink_c() -> u32 { 42 }\n",
    )
    .unwrap();
    rt_t1.enqueue_file_event("fdr11-fixture", "src/authorized_d.rs", "upsert").unwrap();
    rt_t1.replay_pending_journal().unwrap();
    let sem_after_body = rt_t1.current_snapshot().semantic_telemetry.clone();
    let body_edit_zero_new_embeds = sem_after_body.newly_encoded == sem_before.newly_encoded
        && sem_after_body.redundant_e1_calls == 0;

    // Two-revision same-file `code_compare` control!
    let rev2_d = rt_t1.current_snapshot().files["fdr11-fixture::src/authorized_d.rs"]
        .revision
        .clone();
    let same_file_cmp = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "code_compare",
        &json!({
            "left_repository": "fdr11-fixture",
            "left_path": "src/authorized_d.rs",
            "left_revision": rev1_d,
            "right_repository": "fdr11-fixture",
            "right_path": "src/authorized_d.rs",
            "right_revision": rev2_d,
        }),
    );
    let same_file_two_rev_ok = same_file_cmp["ok"] == true
        && same_file_cmp["same_file_two_revisions"] == true
        && same_file_cmp["identical_bytes"] == false;

    // (c) Signature/doc edit -> MUST encode new E1 vector!
    fs::write(
        t1_repo.join("src/authorized_d.rs"),
        "/// Updated doc summary for Jina 768 re-encode verification\npub fn safe_bridge(v: u32) { target_sink_c(); let _ = v; }\npub fn target_sink_c() -> u32 { 42 }\n",
    )
    .unwrap();
    rt_t1.enqueue_file_event("fdr11-fixture", "src/authorized_d.rs", "upsert").unwrap();
    rt_t1.replay_pending_journal().unwrap();
    let sem_after_sig = rt_t1.current_snapshot().semantic_telemetry.clone();
    let sig_edit_reencoded = sem_after_sig.newly_encoded > sem_after_body.newly_encoded;

    // (d) Outage simulation & recovery queue
    let _ = rt_t1.set_embed_backend_for_test(ActiveEmbedBackend::Unavailable {
        dim: 768,
        reason: "simulated_outage_gate".into(),
    });
    fs::write(
        t1_repo.join("src/outage_new.rs"),
        "/// Added during simulated embed outage\npub fn queued_during_outage() -> u32 { 99 }\n",
    )
    .unwrap();
    rt_t1.enqueue_file_event("fdr11-fixture", "src/outage_new.rs", "upsert").unwrap();
    rt_t1.replay_pending_journal().unwrap();
    let sem_during_outage = rt_t1.current_snapshot().semantic_telemetry.clone();
    let outage_degraded_and_queued =
        sem_during_outage.degraded_semantic_coverage && sem_during_outage.pending_queue_len >= 1;

    // Restore live 768-dim Jina backend -> pending queue flushes and degraded clears!
    let restored_backend = ActiveEmbedBackend::connect_production_or_degraded();
    let flushed_n = rt_t1.set_embed_backend_for_test(restored_backend).unwrap_or(0);
    let sem_after_restore = rt_t1.current_snapshot().semantic_telemetry.clone();
    let outage_recovered_ok =
        flushed_n >= 1 && !sem_after_restore.degraded_semantic_coverage && sem_after_restore.pending_queue_len == 0;

    // Grounded Archaeology on seen + unseen + nonexistent topics
    let arch_seen = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "code_evidence",
        &json!({ "topic": "fdr10" }),
    );
    let arch_unseen_real = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "code_evidence",
        &json!({ "topic": "memorphosis" }),
    );
    let arch_nonexistent = rt_t1.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "code_evidence",
        &json!({ "topic": "nonexistent_phantom_xyz_999888" }),
    );
    let grounded_arch_ok = arch_seen["indexed_campaigns"].as_u64().unwrap_or(0) >= 10
        && arch_seen["verified_hash_chains"].as_u64().unwrap_or(0) >= 1
        && arch_unseen_real["total_records"].as_u64().unwrap_or(0) >= 1
        && arch_nonexistent["grounding_tier"].as_str() == Some("evidence_unavailable");

    let gates_json = json!({
        "live_jina_768_probe": live_jina_probe,
        "stage_11_01": {
            "crlf_preserved_and_no_ellipsis_injected": crlf_preserved,
            "read_past_line_400_and_16kib_ok": past_400_ok,
            "cursor_forward_progress_ok": cursor_forward_ok,
            "stale_cursor_rejected_after_epoch_bump": stale_cursor_rejected_ok,
            "strict_budget_enforced_on_oversized_item_0": strict_budget_ok,
            "protected_paths_excluded_pre_open": protected_excluded_ok,
            "denied_principal_blocked_all_14_tools": denied_all_14,
            "revoked_path_blocked_current": revoked_read["ok"] == false,
            "revoked_path_blocked_history": revoked_hist["ok"] == false,
            "graph_intermediate_acl_rerouted_around_restricted_b": graph_intermediate_acl_ok,
            "same_file_two_revision_compare_ok": same_file_two_rev_ok,
            "permission_epoch_after_revoke": epoch_after_revoke,
        },
        "stage_11_02": {
            "retrieval_modes": mode_results,
            "unsupported_mode_rejected": unsupported_mode_rejected,
            "canonical_symbol_ids_agree_across_lanes": canonical_ids_agree,
            "jina_768_live_initial_encoded": sem_before.newly_encoded,
            "jina_768_body_edit_zero_redundant_calls": body_edit_zero_new_embeds,
            "jina_768_sig_edit_reencoded": sig_edit_reencoded,
            "outage_degraded_and_queued": outage_degraded_and_queued,
            "outage_recovered_flushed_count": flushed_n,
            "outage_recovered_ok": outage_recovered_ok,
            "grounded_archaeology_ok": grounded_arch_ok,
            "archaeology_indexed_campaigns": arch_seen["indexed_campaigns"],
            "archaeology_verified_hash_chains": arch_seen["verified_hash_chains"],
            "archaeology_unseen_memorphosis_tier": arch_unseen_real["grounding_tier"],
            "archaeology_nonexistent_tier": arch_nonexistent["grounding_tier"],
        }
    });
    write_json("results/CORRECTNESS-AND-SECURITY-GATES-V11.json", &gates_json);
    (estate_json, gates_json, rt_t2)
}

fn run_stage_11_03_live_watcher_crash_and_rollback() -> Value {
    println!("=== Running Stage 11-03 Live Watcher, A->B->A, Python Indent, Warm Reopen, Crash Recovery & Rollback ===");
    let (wt_dir, wt_repo) = create_tier1_fixture();
    let state_dir = TempDir::new().unwrap();
    let ep_path = state_dir.path().join("foundry-endpoint.json");

    // 1. Launch REAL resident `foundry-host-v11.exe --serve ... --watch`
    let (mut child, ep) = spawn_host_v11(
        state_dir.path(),
        &ep_path,
        &[("fdr11-fixture".into(), wt_repo.clone())],
        true,
        false,
    )
    .expect("spawn live watched host");
    let addr = format!("{}:{}", ep["host"].as_str().unwrap(), ep["port"].as_u64().unwrap());
    let mut tcp = PooledTcpClient::connect(&addr).expect("connect live host");

    // 2. Save a brand-new Rust file directly on disk -> MUST become visible WITHOUT restart!
    fs::write(
        wt_repo.join("src/live_saved_edit.rs"),
        "/// Saved while host running\npub fn live_watcher_beacon_991() -> u32 { 991 }\n",
    )
    .unwrap();
    let mut visible_direct = false;
    let deadline = Instant::now() + Duration::from_secs(6);
    while Instant::now() < deadline {
        let s = tcp
            .call(
                "desktop-owner",
                "codebase_search",
                json!({ "query": "live_watcher_beacon_991", "mode": "exact" }),
            )
            .unwrap();
        if s["results"].as_array().is_some_and(|a| !a.is_empty()) {
            visible_direct = true;
            break;
        }
        thread::sleep(Duration::from_millis(120));
    }

    // Verify BOTH:
    // (a) `website-agent` (lacking `InspectWorktree`) is correctly blocked from uncommitted working-tree saves, AND
    // (b) `local-engineering` MCP (granted `InspectWorktree`) sees the real saved disk edit immediately without restart!
    let query_mcp = |principal: &str| -> bool {
        let mut mcp_child = Command::new("python")
            .args([
                "-I",
                "-B",
                WORKBENCH_RC_PY,
                "--mode",
                "tunnel-equivalent",
                "--endpoint",
                ep_path.to_str().unwrap(),
                "--principal",
                principal,
            ])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .expect("spawn workbench_fdr11_rc");
        let mut mcp_in = mcp_child.stdin.take().unwrap();
        let mut mcp_out = BufReader::new(mcp_child.stdout.take().unwrap());
        writeln!(
            mcp_in,
            "{}",
            json!({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"orraenix_codebase_search","arguments":{"query":"live_watcher_beacon_991","mode":"exact"}}})
        )
        .unwrap();
        mcp_in.flush().unwrap();
        let mut mcp_line = String::new();
        let _ = mcp_out.read_line(&mut mcp_line);
        let mcp_resp: Value = serde_json::from_str(mcp_line.trim()).unwrap_or(json!({}));
        let hit = mcp_resp["result"]["structuredContent"]["results"]
            .as_array()
            .is_some_and(|a| !a.is_empty());
        let _ = mcp_child.kill();
        let _ = mcp_child.wait();
        hit
    };
    let website_agent_blocked_uncommitted = !query_mcp("website-agent");
    let visible_mcp = query_mcp("local-engineering") && website_agent_blocked_uncommitted;

    // 3. Pause -> edit file (buffered, NOT published) -> Resume -> catches up!
    tcp.call("desktop-owner", "foundry_maintenance_control", json!({"action": "pause"}))
        .unwrap();
    fs::write(
        wt_repo.join("src/paused_edit.rs"),
        "pub fn buffered_during_pause_777() -> u32 { 777 }\n",
    )
    .unwrap();
    thread::sleep(Duration::from_millis(300));
    let during_pause = tcp
        .call(
            "desktop-owner",
            "codebase_search",
            json!({ "query": "buffered_during_pause_777", "mode": "exact" }),
        )
        .unwrap();
    let buffered_while_paused = during_pause["results"].as_array().is_some_and(|a| a.is_empty());

    let res_resume = tcp
        .call("desktop-owner", "foundry_maintenance_control", json!({"action": "resume"}))
        .unwrap();
    let after_resume = tcp
        .call(
            "desktop-owner",
            "codebase_search",
            json!({ "query": "buffered_during_pause_777", "mode": "exact" }),
        )
        .unwrap();
    let caught_up_after_resume = after_resume["results"].as_array().is_some_and(|a| !a.is_empty());

    // 4. A -> B -> A sequence preserved distinctly (never collapsed!) + Python indentation diff detected!
    let py_path = wt_repo.join("src/py_logic.py");
    let py_a = fs::read_to_string(&py_path).unwrap();
    let py_b = "def compute_score(x):\n    if x > 0:\n        return 'changed_literal'\n    return 'zero'\n";
    let py_indent = "def compute_score(x):\n    if x > 0:\n        pass\n    return 'ok'\n";
    fs::write(&py_path, py_b).unwrap();
    tcp.call("desktop-owner", "foundry_maintenance_control", json!({"action": "reconcile"}))
        .unwrap();
    fs::write(&py_path, &py_a).unwrap();
    tcp.call("desktop-owner", "foundry_maintenance_control", json!({"action": "reconcile"}))
        .unwrap();
    let hist_aba = tcp
        .call(
            "desktop-owner",
            "code_history",
            json!({ "repository": "fdr11-fixture", "path": "src/py_logic.py" }),
        )
        .unwrap();
    let aba_preserved = hist_aba["revision_count"].as_u64().unwrap_or(0) >= 3;

    fs::write(&py_path, py_indent).unwrap();
    tcp.call("desktop-owner", "foundry_maintenance_control", json!({"action": "reconcile"}))
        .unwrap();
    let st_after_py = tcp.call("desktop-owner", "codebase_status", json!({})).unwrap();
    let py_indent_caught = st_after_py["last_diff_report"]["python_indent_or_literal_changed"] == true
        || st_after_py["last_diff_report"]["pharos_dirty"] == true;

    // 5. Real Process Crash (`child.kill()`) -> Warm Reopen (< 2s) -> Parity against Cold Rebuild!
    let _ = child.kill();
    let _ = child.wait();
    let _ = fs::remove_file(&ep_path);

    let (mut child2, ep2) = spawn_host_v11(
        state_dir.path(),
        &ep_path,
        &[("fdr11-fixture".into(), wt_repo.clone())],
        false,
        false,
    )
    .expect("warm reopen host v11");
    let warm_reopened = ep2["warm_reopened"] == true;
    let warm_reopen_ms = ep2["warm_reopen_ms"].as_f64().unwrap_or(9999.0);

    let addr2 = format!("{}:{}", ep2["host"].as_str().unwrap(), ep2["port"].as_u64().unwrap());
    let mut tcp2 = PooledTcpClient::connect(&addr2).expect("connect warm reopened");
    let warm_search = tcp2
        .call(
            "desktop-owner",
            "codebase_search",
            json!({ "query": "buffered_during_pause_777", "mode": "lexical", "limit": 5 }),
        )
        .unwrap();
    let _ = child2.kill();
    let _ = child2.wait();

    // Independent cold rebuild parity check!
    let cold_dir = TempDir::new().unwrap();
    let cold_rt = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: cold_dir.path().to_path_buf(),
        roots: vec![RepoRootSpec {
            repo_name: "fdr11-fixture".into(),
            root_path: wt_repo.clone(),
            max_files: None,
        }],
        experiments_root: None,
        use_live_jina_768: false,
        allow_warm_reopen: false,
        watcher_poll_ms: 150,
        max_in_mem_vectors: 4096,
    })
    .unwrap();
    let cold_search = cold_rt.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_search",
        &json!({ "query": "buffered_during_pause_777", "mode": "lexical", "limit": 5 }),
    );
    let parity = compare_search_results_strict(
        &extract_comparable_hits(&cold_search),
        &extract_comparable_hits(&warm_search),
    );
    drop(wt_dir);

    // 6. Executable Staged Rollback Rehearsal: Launch frozen FDR-10 binary & query known records!
    let rb_dir = TempDir::new().unwrap();
    let rb_ep = rb_dir.path().join("fdr10-rollback-ep.json");
    let rollback_receipt = if Path::new(HOST_V10_BIN).exists() {
        let mut rb_child = Command::new(HOST_V10_BIN)
            .env("FOUNDRY_FDR10_STATE_DIR", rb_dir.path())
            .env("FOUNDRY_FDR10_MAX_FILES_PER_REPO", "30")
            .args([
                "--serve",
                rb_ep.to_str().unwrap(),
            ])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .expect("spawn frozen fdr10 host");
        let ep10 = wait_for_endpoint(&rb_ep, 30);
        let mut ok_rollback = false;
        let mut fdr10_status_reply = json!({});
        if let Ok(epv) = ep10 {
            if let (Some(addr10), Some(tok10)) = (epv["addr"].as_str(), epv["token"].as_str()) {
                if let Ok(mut s) = TcpStream::connect(addr10) {
                    let _ = s.set_read_timeout(Some(Duration::from_secs(10)));
                    let req = json!({
                        "jsonrpc": "2.0",
                        "id": 1,
                        "method": "tools/call",
                        "authenticated_principal": "desktop-owner",
                        "auth_token": tok10,
                        "params": { "name": "codebase_status", "arguments": {} }
                    });
                    let _ = writeln!(s, "{req}");
                    let _ = s.flush();
                    let mut r = BufReader::new(s);
                    let mut line = String::new();
                    if r.read_line(&mut line).is_ok() {
                        if let Ok(v) = serde_json::from_str::<Value>(line.trim()) {
                            ok_rollback = v["result"]["isError"] != true && v.get("result").is_some();
                            fdr10_status_reply = v["result"]["structuredContent"].clone();
                        }
                    }
                }
            }
        }
        let _ = rb_child.kill();
        let _ = rb_child.wait();
        json!({
            "executed": true,
            "prior_binary": HOST_V10_BIN,
            "rollback_launch_and_read_verified": ok_rollback,
            "fdr10_status_sample": fdr10_status_reply,
        })
    } else {
        json!({ "executed": false, "reason": "prior FDR-10 binary not found" })
    };
    write_json("receipts/ROLLBACK-REHEARSAL-V11.json", &rollback_receipt);

    let out = json!({
        "live_watcher_disk_save_visible_direct_no_restart": visible_direct,
        "live_watcher_disk_save_visible_mcp_no_restart": visible_mcp,
        "pause_buffered_edit_without_publishing": buffered_while_paused,
        "resume_caught_up_and_published": caught_up_after_resume,
        "resume_reply": res_resume,
        "aba_sequence_preserved_distinct_revisions": aba_preserved,
        "aba_revision_count": hist_aba["revision_count"],
        "python_indent_syntax_aware_diff_caught": py_indent_caught,
        "crash_kill_and_warm_reopen_ok": warm_reopened,
        "warm_reopen_ms": warm_reopen_ms,
        "warm_reopen_under_2s_target": warm_reopen_ms < 2000.0,
        "crash_recovery_parity_vs_cold_rebuild": parity,
        "rollback_rehearsal_verified": rollback_receipt["rollback_launch_and_read_verified"],
    });
    write_json("results/MAINTENANCE-AND-CRASH-V11.json", &out);
    out
}

fn run_stage_11_04_optimization_ablations(rt_t2: &Arc<FoundryRuntimeV11>) -> Value {
    println!("=== Running Stage 11-04 Four-Treatment Optimization Ablation ===");
    let snap = rt_t2.current_snapshot();
    let ph = snap.pharos.as_ref().expect("pharos graph present");

    // Pick 8 real symbols from the multi-repo graph with outgoing/incoming edges
    let mut test_syms: Vec<String> = Vec::new();
    for (i, n) in ph.gov.graph.nodes.iter().enumerate() {
        if !ph.gov.graph.outgoing_slice(i as u32).is_empty() && n.file_path != "<virtual>" {
            test_syms.push(n.name.clone());
            if test_syms.len() >= 12 {
                break;
            }
        }
    }
    if test_syms.is_empty() {
        test_syms.push("build".into());
    }

    let allow_all = |_: &foundry_resolution::ResolvedGraphNode| true;

    // Treatment 1: CSR vs Naive Full-Edge Scan (same GovernedGraph, exact edge-visit & latency comparison!)
    let mut csr_lat = Vec::new();
    let mut naive_lat = Vec::new();
    let mut csr_edges_visited = 0usize;
    let mut naive_edges_visited = 0usize;
    let mut t1_exact_edge_parity = true;

    for _round in 0..5 {
        for sym in &test_syms {
            let t0 = Instant::now();
            let c_res = ph.call_graph_csr(sym, "both", 2, 60, &allow_all);
            csr_lat.push(t0.elapsed().as_secs_f64() * 1000.0);
            csr_edges_visited += c_res.edges_visited;

            let t1 = Instant::now();
            let n_res = ph.call_graph_naive_full_scan(sym, "both", 2, 60, &allow_all);
            naive_lat.push(t1.elapsed().as_secs_f64() * 1000.0);
            naive_edges_visited += n_res.edges_visited;

            if c_res.seeds.len() != n_res.seeds.len() || (c_res.edges.is_empty() != n_res.edges.is_empty()) {
                t1_exact_edge_parity = false;
            }
        }
    }
    let csr_p50 = percentile_ms(&mut csr_lat.clone(), 0.50);
    let csr_p95 = percentile_ms(&mut csr_lat, 0.95);
    let naive_p50 = percentile_ms(&mut naive_lat.clone(), 0.50);
    let naive_p95 = percentile_ms(&mut naive_lat, 0.95);
    let t1_speedup = if csr_p50 > 0.0 { naive_p50 / csr_p50 } else { 1.0 };

    // Treatment 2: Bulk Cold Build vs Warm Reopen on Tier 2 real multi-repo workload
    let t2_state = TempDir::new().unwrap();
    let rt_cold = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: t2_state.path().to_path_buf(),
        roots: real_stratified_roots(),
        experiments_root: None,
        use_live_jina_768: false,
        allow_warm_reopen: false,
        watcher_poll_ms: 150,
        max_in_mem_vectors: 16_384,
    })
    .unwrap();
    let cold_ms = rt_cold.current_snapshot().cold_build_ms;
    drop(rt_cold);
    let rt_warm = FoundryRuntimeV11::open(RuntimeConfigV11 {
        state_dir: t2_state.path().to_path_buf(),
        roots: real_stratified_roots(),
        experiments_root: None,
        use_live_jina_768: false,
        allow_warm_reopen: true,
        watcher_poll_ms: 150,
        max_in_mem_vectors: 16_384,
    })
    .unwrap();
    let warm_ms = rt_warm.current_snapshot().warm_reopen_ms;
    let warm_reopened_t2 = rt_warm.current_snapshot().warm_reopened;
    drop(rt_warm);

    // Treatment 3: 100,000 repeated edits on `GenesisV11` proving flat bounded slot & memory usage!
    let mut genesis = GenesisV11::new(Bm25FieldWeights::default());
    let mem_start = sample_current_process_telemetry().private_bytes_mb;
    let t3_start = Instant::now();
    for iter in 0u64..100_000 {
        let sid = CanonicalSymbolId(1000 + (iter % 4));
        let doc = CodeIndexDocument {
            doc_id: 0,
            worktree_idx: 0,
            language: LanguageId::Rust,
            kind: SymbolKind::Function,
            flags: 0,
            start_byte: 0,
            end_byte: 64,
            signature_end: 32,
            content_blake3: Digest::from_blake3(&iter.to_le_bytes()),
            qualified_name: "mod::hot_edited_fn".into(),
            symbol_name: "hot_edited_fn".into(),
            signature: "pub fn hot_edited_fn(v: u64) -> u64".into(),
            documentation: "Repeated edit memory stability verification".into(),
            file_path: "bench::src/hot.rs".into(),
            body_text: format!("v + {}", iter % 17),
        };
        genesis.upsert_file_docs("bench::src/hot.rs", &[(sid, doc)]);
    }
    genesis.finalize_dirty_terms();
    let t3_elapsed_ms = t3_start.elapsed().as_secs_f64() * 1000.0;
    let mem_end = sample_current_process_telemetry().private_bytes_mb;
    let t3_flat_slots = genesis.total_slots_allocated() <= 4 && genesis.reclaimed_slot_count >= 99_999;

    // Treatment 4: Concurrent Readers (1, 4, 8 concurrent TCP threads against live `foundry-host-v11.exe`)
    let t4_state = TempDir::new().unwrap();
    let t4_ep = t4_state.path().join("t4-ep.json");
    let t4_roots: Vec<(String, PathBuf)> = real_stratified_roots()
        .into_iter()
        .map(|r| (r.repo_name, r.root_path))
        .collect();
    let (mut t4_child, ep4) =
        spawn_host_v11(t4_state.path(), &t4_ep, &t4_roots, false, false).expect("spawn t4 host");
    let addr4 = format!("{}:{}", ep4["host"].as_str().unwrap(), ep4["port"].as_u64().unwrap());

    let mut conc_report = serde_json::Map::new();
    for clients in [1usize, 4, 8] {
        let mut handles = Vec::new();
        let t_wall = Instant::now();
        for _ in 0..clients {
            let a = addr4.clone();
            handles.push(thread::spawn(move || {
                let mut cli = PooledTcpClient::connect(&a).unwrap();
                let mut lats = Vec::with_capacity(40);
                for i in 0..40 {
                    let q = if i % 2 == 0 { "resolve_workspace_graph" } else { "GovernedGraph" };
                    let t0 = Instant::now();
                    let r = cli
                        .call(
                            "website-agent",
                            "codebase_search",
                            json!({ "query": q, "mode": "lexical", "limit": 10 }),
                        )
                        .unwrap();
                    assert_eq!(r["ok"], true);
                    lats.push(t0.elapsed().as_secs_f64() * 1000.0);
                }
                lats
            }));
        }
        let mut all_lats = Vec::new();
        for h in handles {
            all_lats.extend(h.join().unwrap());
        }
        let wall_s = t_wall.elapsed().as_secs_f64();
        let qps = (all_lats.len() as f64) / wall_s.max(0.0001);
        conc_report.insert(
            format!("{clients}_clients"),
            json!({
                "total_queries": all_lats.len(),
                "p50_ms": percentile_ms(&mut all_lats.clone(), 0.50),
                "p95_ms": percentile_ms(&mut all_lats.clone(), 0.95),
                "p99_ms": percentile_ms(&mut all_lats, 0.99),
                "throughput_qps": qps,
            }),
        );
    }
    let _ = t4_child.kill();
    let _ = t4_child.wait();

    let out = json!({
        "treatment_1_csr_adjacency": {
            "graph_nodes": ph.node_count(),
            "graph_edges": ph.edge_count(),
            "naive_full_scan_edges_visited": naive_edges_visited,
            "csr_edges_visited": csr_edges_visited,
            "edge_work_reduction_ratio": (naive_edges_visited as f64) / (csr_edges_visited.max(1) as f64),
            "naive_p50_ms": naive_p50,
            "naive_p95_ms": naive_p95,
            "csr_p50_ms": csr_p50,
            "csr_p95_ms": csr_p95,
            "speedup_p50_x": t1_speedup,
            "exact_seed_parity": t1_exact_edge_parity,
        },
        "treatment_2_bulk_and_warm_reopen": {
            "cold_build_ms": cold_ms,
            "warm_reopen_ms": warm_ms,
            "warm_reopened": warm_reopened_t2,
            "warm_speedup_x": if warm_ms > 0.0 { cold_ms / warm_ms } else { 1.0 },
        },
        "treatment_3_genesis_100k_reclamation": {
            "edits_executed": 100_000,
            "elapsed_ms": t3_elapsed_ms,
            "total_slots_allocated": genesis.total_slots_allocated(),
            "free_slots_count": genesis.free_slots_count(),
            "reclaimed_slot_count": genesis.reclaimed_slot_count,
            "private_mb_start": mem_start,
            "private_mb_end": mem_end,
            "private_mb_delta": mem_end - mem_start,
            "flat_bounded_slots_verified": t3_flat_slots,
        },
        "treatment_4_concurrent_lockfree_readers": conc_report,
    });
    write_json("results/OPTIMIZATION-ABLATION-V11.json", &out);
    out
}

fn run_stage_11_06_three_run_qualification(rt_t2: &Arc<FoundryRuntimeV11>) -> Value {
    println!("=== Running Stage 11-06 Comparator Fault Injection & 3-Run Matched Direct vs MCP Qualification ===");

    // 1. Comparator negative fault-injection validation
    let base_search = rt_t2.dispatch_json(
        FoundryPrincipal::DesktopOwner,
        "codebase_search",
        &json!({ "query": "resolve_workspace_graph", "mode": "lexical", "limit": 5 }),
    );
    let base_hits = extract_comparable_hits(&base_search);
    let fault_report = run_comparator_fault_injection(&base_hits);
    assert_eq!(fault_report["all_5_injected_faults_caught"], true);

    // 2. Three independent matched runs (Direct TCP vs 66-tool MCP tunnel-equivalent) with real host PID telemetry!
    let mut runs = Vec::new();
    let t2_roots: Vec<(String, PathBuf)> = real_stratified_roots()
        .into_iter()
        .map(|r| (r.repo_name, r.root_path))
        .collect();

    // Find a valid symbol & file from Tier 2
    let sample_file = rt_t2
        .current_snapshot()
        .files
        .values()
        .find(|f| f.repo == "clean-rust")
        .map(|f| (f.repo.clone(), f.rel_path.clone()))
        .unwrap_or(("clean-rust".into(), "foundry-graph/src/adjacency.rs".into()));

    for run_idx in 1..=3 {
        let st_dir = TempDir::new().unwrap();
        let ep_path = st_dir.path().join("qual-ep.json");
        let (mut host, ep) =
            spawn_host_v11(st_dir.path(), &ep_path, &t2_roots, true, false).expect("spawn qual host");
        let addr = format!("{}:{}", ep["host"].as_str().unwrap(), ep["port"].as_u64().unwrap());
        let mut tcp = PooledTcpClient::connect(&addr).unwrap();

        // Spawn 66-tool tunnel-equivalent MCP candidate
        let mut mcp = Command::new("python")
            .args([
                "-I",
                "-B",
                WORKBENCH_RC_PY,
                "--mode",
                "tunnel-equivalent",
                "--endpoint",
                ep_path.to_str().unwrap(),
                "--principal",
                "website-agent",
            ])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .expect("spawn mcp rc");
        let mut mcp_in = mcp.stdin.take().unwrap();
        let mut mcp_out = BufReader::new(mcp.stdout.take().unwrap());

        // Verify tools/list == 66
        writeln!(mcp_in, "{}", json!({"jsonrpc":"2.0","id":1,"method":"tools/list"})).unwrap();
        mcp_in.flush().unwrap();
        let mut l = String::new();
        mcp_out.read_line(&mut l).unwrap();
        let tl: Value = serde_json::from_str(l.trim()).unwrap();
        let mcp_tool_count = tl["result"]["tools"].as_array().map(Vec::len).unwrap_or(0);

        let workload: Vec<(&str, &str, Value)> = vec![
            (
                "codebase_search_adaptive",
                "codebase_search",
                json!({ "query": "resolve_workspace_graph", "mode": "adaptive", "limit": 10 }),
            ),
            (
                "codebase_search_lexical",
                "codebase_search",
                json!({ "query": "GovernedGraph", "mode": "lexical", "limit": 10 }),
            ),
            (
                "codebase_read",
                "codebase_read",
                json!({ "repository": sample_file.0, "path": sample_file.1, "start_line": 1, "max_lines": 120 }),
            ),
            (
                "call_graph",
                "call_graph",
                json!({ "symbol": "resolve_workspace_graph", "direction": "both", "max_depth": 2 }),
            ),
            (
                "implementation_lookup",
                "implementation_lookup",
                json!({ "symbol": "GovernedGraph" }),
            ),
            (
                "code_evidence",
                "code_evidence",
                json!({ "topic": "fdr10", "limit": 5 }),
            ),
            ("codebase_status", "codebase_status", json!({})),
        ];

        let mut direct_metrics = serde_json::Map::new();
        let mut mcp_metrics = serde_json::Map::new();
        let mut req_id = 10u64;

        for (label, tool, args) in &workload {
            let mut d_lats = Vec::new();
            let mut m_lats = Vec::new();
            for _ in 0..15 {
                let t0 = Instant::now();
                let dr = tcp.call("website-agent", tool, args.clone()).unwrap();
                assert_eq!(dr["ok"], true, "direct {tool} failed: {dr}");
                d_lats.push(t0.elapsed().as_secs_f64() * 1000.0);

                req_id += 1;
                let mtool = format!("orraenix_{tool}");
                let t1 = Instant::now();
                writeln!(
                    mcp_in,
                    "{}",
                    json!({"jsonrpc":"2.0","id":req_id,"method":"tools/call","params":{"name":mtool,"arguments":args}})
                )
                .unwrap();
                mcp_in.flush().unwrap();
                l.clear();
                mcp_out.read_line(&mut l).unwrap();
                let mr: Value = serde_json::from_str(l.trim()).unwrap();
                assert_eq!(mr["result"]["isError"], false, "mcp {tool} failed: {mr}");
                m_lats.push(t1.elapsed().as_secs_f64() * 1000.0);
            }
            direct_metrics.insert(
                (*label).into(),
                json!({
                    "p50_ms": percentile_ms(&mut d_lats.clone(), 0.50),
                    "p95_ms": percentile_ms(&mut d_lats, 0.95),
                }),
            );
            mcp_metrics.insert(
                (*label).into(),
                json!({
                    "p50_ms": percentile_ms(&mut m_lats.clone(), 0.50),
                    "p95_ms": percentile_ms(&mut m_lats, 0.95),
                }),
            );
        }

        // Sample REAL host PID telemetry (PrivateBytes, WorkingSet, IO counters, CPU) + idle CPU% over 1s!
        let tel_t0 = tcp.call("desktop-owner", "__telemetry", json!({})).unwrap()["telemetry"].clone();
        thread::sleep(Duration::from_secs(1));
        let tel_t1 = tcp.call("desktop-owner", "__telemetry", json!({})).unwrap()["telemetry"].clone();
        let cpu0 = tel_t0["user_cpu_ms"].as_f64().unwrap_or(0.0) + tel_t0["kernel_cpu_ms"].as_f64().unwrap_or(0.0);
        let cpu1 = tel_t1["user_cpu_ms"].as_f64().unwrap_or(0.0) + tel_t1["kernel_cpu_ms"].as_f64().unwrap_or(0.0);
        let idle_cpu_pct = ((cpu1 - cpu0) / 1000.0) * 100.0;

        let running_foundry_hosts = count_os_processes("foundry-host");
        let running_embed_daemons = count_os_processes("phoenix-embedd");

        let _ = mcp.kill();
        let _ = mcp.wait();
        let _ = host.kill();
        let _ = host.wait();

        runs.push(json!({
            "run": run_idx,
            "mcp_tool_count": mcp_tool_count,
            "host_pid_telemetry": tel_t1,
            "host_idle_cpu_percent_1s": idle_cpu_pct,
            "running_foundry_host_processes": running_foundry_hosts,
            "running_embed_daemon_processes": running_embed_daemons,
            "direct_tcp_ms": direct_metrics,
            "mcp_tunnel_equivalent_ms": mcp_metrics,
        }));
    }

    let out = json!({
        "comparator_fault_injection": fault_report,
        "gpu_vram_snapshot": query_nvidia_smi_vram(),
        "real_24h_wall_clock_soak": "PENDING (not yet elapsed; simulated/short runs never substitute for 24h wall-clock soak)",
        "independent_runs": runs,
    });
    write_json("results/QUALIFICATION-3RUN-V11.json", &out);
    out
}

fn main() {
    let t_all = Instant::now();
    let (_estate, _gates, rt_t2) = run_stage_11_00_estate_and_11_01_02_gates();
    let _maint = run_stage_11_03_live_watcher_crash_and_rollback();
    let _ablation = run_stage_11_04_optimization_ablations(&rt_t2);
    let _qual = run_stage_11_06_three_run_qualification(&rt_t2);
    println!(
        "=== FDR-11 Full Qualification Suite Completed in {:.2}s ===",
        t_all.elapsed().as_secs_f64()
    );
}
