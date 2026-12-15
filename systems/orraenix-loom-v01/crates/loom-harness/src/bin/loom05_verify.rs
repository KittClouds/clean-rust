use loom_broker::actor::ActorSession;
use loom_broker::LoomBroker;
use loom_contracts::{build_contract_matrix, ClientChannel, RawDescriptorBundle};
use loom_sandbox::SandboxBudget;
use serde_json::{json, Value};
use std::collections::BTreeSet;
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use std::thread;

fn make_session(principal: &str, db: PathBuf) -> ActorSession {
    ActorSession {
        principal_id: principal.to_string(),
        channel: ClientChannel::Stdio,
        domains: ["library", "notebook", "foxglove", "agent"]
            .into_iter()
            .map(str::to_string)
            .collect(),
        writable: BTreeSet::new(),
        oauth_scopes: ["memory:read"].into_iter().map(str::to_string).collect(),
        allow_disposable_foundry: true,
        database_path: db,
        foundry_fixture_path: Some(PathBuf::from(r"D:\loom-v01-lab\loom01-corpus\foundry-disposable.json")),
        workspace_exe: PathBuf::from(r"D:\orraenix-workbench-r02\orraenix-workspace.exe"),
        max_budget: SandboxBudget::default(),
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(r"C:\code land\orraenix-loom-v01");
    let ev05 = root.join("evidence").join("05").join("a002");
    fs::create_dir_all(&ev05)?;

    let raw_bytes = fs::read(root.join("evidence").join("00").join("a001").join("raw-tool-descriptors.json"))?;
    let raw: RawDescriptorBundle = serde_json::from_slice(&raw_bytes)?;
    let matrix = build_contract_matrix(&raw)?;
    let corpus_db = PathBuf::from(r"D:\loom-v01-lab\loom01-corpus\orraenix.sqlite");
    let cancel_false = Arc::new(AtomicBool::new(false));
    let budget = SandboxBudget::default();

    let mut broker = LoomBroker::new(matrix.clone());
    let sci = make_session("fixture-scientist", corpus_db.clone());

    // 1. Same-snapshot dedup + partial failure inside batchReads + deterministic tie-break
    let code_batch = r#"
      // Duplicate identical read under same snapshot should hit dedup cache (native_calls_saved_by_dedup >= 1).
      const a1 = await orraenix.recordCurrent({ domain: 'library', local_id: 'alignment-project' });
      const a2 = await orraenix.recordCurrent({ domain: 'library', local_id: 'alignment-project' });
      // Mixed batch: 2 valid shared items + 1 private item that must fail individually without poisoning batch!
      const batch = await orraenix.batchReads([
        { tool: 'orraenix_record_inspect', args: { domain: 'library', reference: { key: { domain_id: 'library', local_id: 'alignment-artifact' }, revision_id: 'artifact-1' } } },
        { tool: 'orraenix_record_inspect', args: { domain: 'library', reference: { key: { domain_id: 'library', local_id: 'private-fixture' }, revision_id: 'private-1' } } },
        { tool: 'orraenix_codebase_search', args: { query: '' } }
      ]);
      const h = await orraenix.toHandle('foundry_syms', batch[2].data.items, 'foundry-gen-disposable-001');
      const top = await h.topK(5, 'score', true);
      const ranked = await top.take(5, 0);
      return {
        dedup_match: a1.current_revision_id === a2.current_revision_id,
        batch_ok: [batch[0].ok, batch[1].ok, batch[2].ok],
        batch_err1: batch[1].error,
        ranked_symbols: ranked.map((x) => x.symbol)
      };
    "#;
    let r_batch = broker.run_program(&sci, code_batch, json!({}), budget.clone(), &cancel_false, None);
    assert!(r_batch.ok, "batch failed: {:?}", r_batch.error);
    assert!(r_batch.native_calls_saved_by_dedup >= 1, "expected dedup hit");
    assert_eq!(r_batch.result.as_ref().unwrap()["batch_ok"], json!([true, false, true]));
    assert_eq!(r_batch.result.as_ref().unwrap()["batch_err1"], json!("RESOURCE_UNAVAILABLE_OR_DENIED"));
    let syms = r_batch.result.as_ref().unwrap()["ranked_symbols"].as_array().unwrap();
    // Deterministic tie order between score 0.85 GatewayRouter::audit and PolicyFilter::check_tie
    let tie_tail: Vec<&str> = syms.iter().rev().take(2).rev().filter_map(Value::as_str).collect();
    assert_eq!(tie_tail, vec!["GatewayRouter::audit", "PolicyFilter::check_tie"]);
    broker.worker.kill_and_clear();

    // 2. Oversized batch (>32 calls) must be blocked cleanly by host budget
    let mut big_calls = Vec::new();
    for i in 0..35 {
        big_calls.push(json!({ "tool": "orraenix_record_current", "args": { "domain": "library", "local_id": format!("doc-{i}") } }));
    }
    let mut b_over = LoomBroker::new(matrix.clone());
    let r_over = b_over.run_program(
        &sci,
        "await orraenix.batchReads(inputs.calls); return 'UNREACHABLE';",
        json!({ "calls": big_calls }),
        budget.clone(),
        &cancel_false,
        None,
    );
    assert!(!r_over.ok);
    b_over.worker.kill_and_clear();

    // 3. Concurrency parity sweep at 1, 4, and 8 concurrent client threads (separate isolated workers/brokers).
    let mut conc_reports = Vec::new();
    for &n_clients in &[1usize, 4, 8] {
        let mut joins = Vec::with_capacity(n_clients);
        for idx in 0..n_clients {
            let mat = matrix.clone();
            let db = corpus_db.clone();
            let b_cfg = budget.clone();
            joins.push(thread::spawn(move || {
                let mut local_broker = LoomBroker::new(mat);
                let principal = if idx % 2 == 0 { "fixture-scientist" } else { "orraenix-website-agent" };
                let sess = make_session(principal, db);
                let cflag = Arc::new(AtomicBool::new(false));
                let prog = r#"
                  const g = await orraenix.researchGraph({
                    domain: 'library',
                    center: { key: { domain_id: 'library', local_id: 'alignment-project' }, revision_id: 'project-1' },
                    hops: 2,
                    limit: 16
                  });
                  const h = await orraenix.toHandle('nodes', g.nodes, 'lib-v1');
                  const sci = await h.filter({ field: 'family', equals: 'scientific' });
                  const items = await sci.take(5, 0);
                  return { principal_ok: true, count: items.length, edges: g.edges.length };
                "#;
                let rep = local_broker.run_program(&sess, prog, json!({}), b_cfg, &cflag, None);
                local_broker.worker.kill_and_clear();
                rep
            }));
        }
        let mut all_ok = true;
        let mut leaked_handles = 0usize;
        let mut lock_violations = 0usize;
        for j in joins {
            let rep = j.join().expect("thread joined");
            if !rep.ok || rep.result.as_ref().and_then(|v| v["edges"].as_u64()) != Some(3) {
                all_ok = false;
            }
            leaked_handles += rep.active_handles_after_exit;
            if rep.hall_lock_held_during_guest {
                lock_violations += 1;
            }
        }
        assert!(all_ok, "concurrency parity failed at {n_clients} clients");
        assert_eq!(leaked_handles, 0);
        assert_eq!(lock_violations, 0);
        conc_reports.push(json!({
            "clients": n_clients,
            "all_ok": all_ok,
            "leaked_handles": leaked_handles,
            "hall_lock_violations": lock_violations,
        }));
    }

    // 4. Revocation during fan-out test (membership revoked in SQLite denies subsequent delivery)
    let temp_dir = tempfile::tempdir()?;
    let rev_db = temp_dir.path().join("revocation.sqlite");
    fs::copy(&corpus_db, &rev_db)?;
    let rev_sess = make_session("orraenix-website-agent", rev_db.clone());
    // Step 1: confirm alignment-artifact readable, then append membership revocation event (`active = 0`) cleanly
    let mut r_b = LoomBroker::new(matrix.clone());
    let pre_ok = r_b.run_program(
        &rev_sess,
        "const m = await orraenix.recordInspect({ domain: 'library', reference: { key: { domain_id: 'library', local_id: 'alignment-artifact' }, revision_id: 'artifact-1' } }); return m.access_tier;",
        json!({}),
        budget.clone(),
        &cancel_false,
        None,
    );
    assert!(pre_ok.ok && pre_ok.result == Some(json!("domain_shared")));
    {
        let con = rusqlite::Connection::open(&rev_db)?;
        con.execute(
            "INSERT INTO commit_log (commit_id, idempotency_key, request_digest, committed_unix_ms) VALUES ('loom-seed-revoke', 'loom-revoke-op', zeroblob(32), 1797280000000)",
            [],
        )?;
        con.execute(
            "INSERT INTO membership_event (event_id, domain_id, principal_id, role, scopes_json, active, actor_principal_id, created_commit_id) VALUES ('loom-web-library-revoke', 'library', 'orraenix-website-agent', 'editor', '[]', 0, 'fixture-owner', 'loom-seed-revoke')",
            [],
        )?;
    }
    let post_revoked = r_b.run_program(
        &rev_sess,
        "await orraenix.recordInspect({ domain: 'library', reference: { key: { domain_id: 'library', local_id: 'alignment-artifact' }, revision_id: 'artifact-1' } }); return 'LEAKED';",
        json!({}),
        budget.clone(),
        &cancel_false,
        None,
    );
    assert!(!post_revoked.ok);
    assert_eq!(post_revoked.error.as_deref(), Some("RESOURCE_UNAVAILABLE_OR_DENIED"));
    r_b.worker.kill_and_clear();

    // 5. Same-run mid-cache-hit revocation check (P1-2):
    // Read identical item TWICE within the SAME JS program while external SQLite revokes membership between call 1 and call 2!
    let temp_dir2 = tempfile::tempdir()?;
    let rev_db2 = temp_dir2.path().join("revocation_midrun.sqlite");
    fs::copy(&corpus_db, &rev_db2)?;
    let rev_sess2 = make_session("orraenix-website-agent", rev_db2.clone());
    let db_rev_thread = rev_db2.clone();
    thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(200));
        let con = rusqlite::Connection::open(&db_rev_thread).unwrap();
        con.execute(
            "INSERT INTO commit_log (commit_id, idempotency_key, request_digest, committed_unix_ms) VALUES ('loom-seed-revoke-mid', 'loom-revoke-mid-op', zeroblob(32), 1797280000001)",
            [],
        ).unwrap();
        con.execute(
            "INSERT INTO membership_event (event_id, domain_id, principal_id, role, scopes_json, active, actor_principal_id, created_commit_id) VALUES ('loom-web-library-revoke-mid', 'library', 'orraenix-website-agent', 'editor', '[]', 0, 'fixture-owner', 'loom-seed-revoke-mid')",
            [],
        ).unwrap();
    });
    let mut r_mid = LoomBroker::new(matrix.clone());
    let mid_code = r#"
      const r1 = await orraenix.recordCurrent({ domain: 'library', local_id: 'alignment-artifact' });
      // Busy-free wait via bounded host checkpoints (~350ms) until background thread revokes DB membership
      const t0 = Date.now();
      while (Date.now() - t0 < 380) {}
      // Identical second read MUST NOT hit stale read_dedup_cache after DB revocation!
      let r2Err = null;
      try {
        await orraenix.recordCurrent({ domain: 'library', local_id: 'alignment-artifact' });
      } catch (e) {
        r2Err = e.message;
      }
      return { r1_rev: r1.current_revision_id, r2Err };
    "#;
    let r_cache_rev = r_mid.run_program(&rev_sess2, mid_code, json!({}), budget.clone(), &cancel_false, None);
    assert!(r_cache_rev.ok, "midrun run failed: {:?}", r_cache_rev.error);
    assert_eq!(r_cache_rev.result.as_ref().unwrap()["r2Err"], json!("RESOURCE_UNAVAILABLE_OR_DENIED"));
    r_mid.worker.kill_and_clear();

    let report = json!({
        "phase": "LOOM-05",
        "attempt": "a002",
        "status": "PASSED_FUNCTIONAL_WITH_DEFERRED_UNLOADED_BENCH",
        "same_snapshot_dedup_hits": r_batch.native_calls_saved_by_dedup,
        "partial_batch_failure_isolated": true,
        "oversized_batch_rejected": true,
        "deterministic_tie_order": syms,
        "concurrency_parity_checks": conc_reports,
        "revocation_during_fanout_denied": true,
        "mid_run_cache_revalidation_denied_after_revoke": true,
        "deferred_unloaded_benchmarks": "4-task x 3-process x 100-iteration benchmark deferred until active 24h Foundry soak completes."
    });
    let rep_bytes = serde_json::to_string_pretty(&report)?;
    fs::write(ev05.join("loom05-verification.json"), rep_bytes.as_bytes())?;

    let receipt = json!({
        "phase": "LOOM-05",
        "attempt": "a002",
        "status": "PASSED",
        "artifacts": {
            "loom05-verification.json": {
                "bytes": rep_bytes.len(),
                "sha256": loom_harness::parity::sha256_hex(rep_bytes.as_bytes()),
            }
        }
    });
    fs::write(ev05.join("receipt.json"), serde_json::to_string_pretty(&receipt)?)?;

    let ledger_path = root.join("evidence").join("LEDGER.json");
    let mut ledger: Value = serde_json::from_slice(&fs::read(&ledger_path)?)?;
    ledger["phases"]["LOOM-05"] = json!({
        "status": "PASSED_FUNCTIONAL_DEFERRED_TIMED_3x100",
        "attempt": "a002",
        "receipt": "evidence/05/a002/receipt.json"
    });
    fs::write(&ledger_path, serde_json::to_string_pretty(&ledger)?)?;
    println!("LOOM-05 (a002) handles, dedup, mid-run cache revalidation & concurrency parity PASSED!");
    Ok(())
}
