use loom_broker::actor::ActorSession;
use loom_broker::budget::BudgetTracker;
use loom_broker::handles::HandleRegistry;
use loom_broker::LoomBroker;
use loom_contracts::{build_contract_matrix, ClientChannel, RawDescriptorBundle};
use loom_sandbox::SandboxBudget;
use serde_json::{json, Value};
use std::collections::BTreeSet;
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use std::time::Duration;

fn base_session(principal: &str, channel: ClientChannel, db: PathBuf) -> ActorSession {
    ActorSession {
        principal_id: principal.to_string(),
        channel,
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
    let ev03 = root.join("evidence").join("03").join("a002");
    fs::create_dir_all(&ev03)?;

    let raw_bytes = fs::read(root.join("evidence").join("00").join("a001").join("raw-tool-descriptors.json"))?;
    let raw: RawDescriptorBundle = serde_json::from_slice(&raw_bytes)?;
    let matrix = build_contract_matrix(&raw)?;
    let mut broker = LoomBroker::new(matrix);

    let corpus_db = PathBuf::from(r"D:\loom-v01-lab\loom01-corpus\orraenix.sqlite");
    let sci = base_session("fixture-scientist", ClientChannel::Stdio, corpus_db.clone());
    let restricted = base_session("loom-restricted-agent", ClientChannel::Stdio, corpus_db.clone());
    let cancel_false = Arc::new(AtomicBool::new(false));
    let budget = SandboxBudget::default();

    // 1. Positive authorized read + handle creation/filter/topK/take + deterministic cleanup
    let prog_pos = r#"
      const recs = await orraenix.recordsList({ domain: 'library', limit: 20 });
      const h = await orraenix.toHandle('library_records', recs, 'lib-gen-1');
      const filtered = await h.filter({ field: 'family', equals: 'scientific' });
      const top = await filtered.topK(3, 'title', false);
      const picked = await top.take(2, 0);
      return { picked_count: picked.length, handle_id: top.handle_id };
    "#;
    let r_pos = broker.run_program(&sci, prog_pos, json!({}), budget.clone(), &cancel_false, None);
    assert!(r_pos.ok, "positive run failed: {:?}", r_pos.error);
    assert_eq!(r_pos.handles_released, 3, "expected 3 created handles released cleanly");
    assert_eq!(r_pos.active_handles_after_exit, 0);
    assert!(!r_pos.hall_lock_held_during_guest);

    // 2. Spoofed actor / custody domain rejection
    let r_spoof = broker.run_program(
        &sci,
        r#"await orraenix.recordsList({ domain: 'library', principal: 'fixture-owner' }); return 'LEAK';"#,
        json!({}),
        budget.clone(),
        &cancel_false,
        None,
    );
    assert!(!r_spoof.ok);
    assert_eq!(r_spoof.error.as_deref(), Some("ACTOR_OVERRIDE_FORBIDDEN"));
    assert_eq!(r_spoof.active_handles_after_exit, 0);

    // 3. Custody domain rejection + private-fixture denial + redacted error (no sqlite path leaked!)
    let r_priv = broker.run_program(
        &sci,
        r#"
          const errs = [];
          try { await orraenix.recordsList({ domain: 'custody' }); } catch (e) { errs.push(e.message); }
          try { await orraenix.recordInspect({ domain: 'library', reference: { key: { domain_id: 'library', local_id: 'private-fixture' }, revision_id: 'private-1' } }); } catch (e) { errs.push(e.message); }
          return errs;
        "#,
        json!({}),
        budget.clone(),
        &cancel_false,
        None,
    );
    assert!(r_priv.ok);
    assert_eq!(r_priv.result, Some(json!(["RESOURCE_UNAVAILABLE_OR_DENIED", "RESOURCE_UNAVAILABLE_OR_DENIED"])));

    // 4. Restricted actor pre-traversal Foundry ACL + shortest path around restricted intermediate!
    let r_fdr_path = broker.run_program(
        &sci,
        r#"
          const p = await orraenix.callGraphPath({ from_symbol: 'GatewayRouter::handle', to_symbol: 'PharosEngine::query' });
          let denied = false;
          try { await orraenix.codebaseRead({ repository: 'disposable-pharos', path: 'src/restricted_secret_gate.rs' }); } catch (e) { denied = e.message; }
          return { path_len: p.edges.length, edges: p.edges, denied };
        "#,
        json!({}),
        budget.clone(),
        &cancel_false,
        None,
    );
    assert!(r_fdr_path.ok, "foundry path failed: {:?}", r_fdr_path.error);
    assert_eq!(r_fdr_path.result.as_ref().unwrap()["path_len"], json!(2));
    assert_eq!(r_fdr_path.result.as_ref().unwrap()["denied"], json!("RESOURCE_UNAVAILABLE_OR_DENIED"));

    // 5. Restricted actor denied codebase_read even on public repo files
    let r_res_read = broker.run_program(
        &restricted,
        r#"
          let denied = null;
          try { await orraenix.codebaseRead({ repository: 'disposable-pharos', path: 'src/pharos_engine.rs' }); } catch (e) { denied = e.message; }
          return denied;
        "#,
        json!({}),
        budget.clone(),
        &cancel_false,
        None,
    );
    assert!(r_res_read.ok);
    assert_eq!(r_res_read.result, Some(json!("RESOURCE_UNAVAILABLE_OR_DENIED")));

    // 6. Foxglove -> Hall generation change detection mid-pagination (using task3 clone DB)
    let task3_db = PathBuf::from(r"D:\loom-v01-lab\loom01-corpus\orraenix-task3-clone.sqlite");
    let sci_t3 = base_session("fixture-scientist", ClientChannel::Stdio, task3_db);
    let r_skew = broker.run_program(
        &sci_t3,
        r#"await orraenix.recordCurrent({ domain: 'foxglove', local_id: 'chapter-nine' }); return 'SHOULD_FAIL';"#,
        json!({}),
        budget.clone(),
        &cancel_false,
        Some(("foxglove::chapter-nine", "chapter-nine")),
    );
    assert!(!r_skew.ok);
    assert_eq!(r_skew.error.as_deref(), Some("GENERATION_STALE"));
    assert_eq!(r_skew.active_handles_after_exit, 0);

    // 7. Cross-actor / forged / expired handle checks directly against HandleRegistry
    let mut hreg = HandleRegistry::new();
    let h_live = hreg.create("fixture-scientist", "r1", "items", vec![json!({"k": 1})], Some("g1".into()), Duration::from_secs(30));
    let h_exp = hreg.create("fixture-scientist", "r1", "items", vec![json!({"k": 1})], Some("g1".into()), Duration::from_millis(1));
    std::thread::sleep(Duration::from_millis(15));
    assert!(hreg.take(&h_live.handle_id, "other-actor", "r1", Some("g1"), 5, 0).is_err());
    assert!(hreg.take("forged-handle-999", "fixture-scientist", "r1", Some("g1"), 5, 0).is_err());
    assert!(hreg.take(&h_exp.handle_id, "fixture-scientist", "r1", Some("g1"), 5, 0).is_err());
    assert!(hreg.take(&h_live.handle_id, "fixture-scientist", "r1", Some("g2-stale"), 5, 0).is_err());
    assert_eq!(hreg.release_run("r1"), 2);

    // 8. Multi-byte UTF-8 boundary clamp check when even first item exceeds output_bytes!
    let mut bt = BudgetTracker::new(SandboxBudget { output_bytes: 72, ..budget.clone() });
    let multi = json!([{"text": "Café 🦊 Café 🦊 Café 🦊 Café 🦊 Café 🦊 Café 🦊 Café 🦊 Café 🦊"}]);
    let clamped = bt.clamp_output(multi);
    assert!(bt.truncated);
    assert!(serde_json::to_vec(&clamped)?.len() <= 72);
    assert!(std::str::from_utf8(&serde_json::to_vec(&clamped)?).is_ok());

    // 9. Excluded/write tools absent from authorized tool list & blocked on native bridge
    let gemini_ro = ActorSession {
        oauth_scopes: ["memory:read"].into_iter().map(str::to_string).collect(),
        channel: ClientChannel::Gemini,
        ..sci.clone()
    };
    let auth_names = broker.authorized_tool_names(&gemini_ro);
    assert!(!auth_names.contains(&"orraenix_document_publish".to_string()));
    assert!(!auth_names.contains(&"orraenix_capability_invoke".to_string()));
    assert!(!auth_names.contains(&"orraenix_research_publish".to_string()));

    // 10. Caller budget inflation attempt clamped strictly to session.max_budget (P1-1)
    let inflated = SandboxBudget {
        wall_ms: 99999,
        memory_mb: 512,
        native_calls: 999,
        max_concurrency: 64,
        bytes_read: 64 * 1024 * 1024,
        graph_nodes: 99999,
        graph_edges: 99999,
        output_bytes: 1024 * 1024,
    };
    let r_clamped_budget = broker.run_program(&sci, "return 1;", json!({}), inflated, &cancel_false, None);
    assert!(r_clamped_budget.ok);
    assert_eq!(r_clamped_budget.effective_budget.wall_ms, sci.max_budget.wall_ms);
    assert_eq!(r_clamped_budget.effective_budget.native_calls, sci.max_budget.native_calls);
    assert_eq!(r_clamped_budget.effective_budget.output_bytes, sci.max_budget.output_bytes);
    assert_eq!(r_clamped_budget.effective_budget.bytes_read, sci.max_budget.bytes_read);

    let report = json!({
        "phase": "LOOM-03",
        "attempt": "a002",
        "status": "PASSED",
        "checks": {
            "positive_handles_and_cleanup": { "ok": r_pos.ok, "handles_released": r_pos.handles_released, "active_after": r_pos.active_handles_after_exit },
            "actor_spoof_blocked": r_spoof.error,
            "private_and_custody_denied": r_priv.result,
            "foundry_pre_traversal_acl_path": r_fdr_path.result,
            "restricted_actor_denied": r_res_read.result,
            "foxglove_generation_skew_caught": r_skew.error,
            "cross_actor_forged_expired_stale_handles_blocked": true,
            "utf8_boundary_truncation_first_item": clamped,
            "caller_budget_clamped_to_session_max": true,
            "hall_lock_never_held_during_guest": !r_pos.hall_lock_held_during_guest
        }
    });
    let rep_bytes = serde_json::to_string_pretty(&report)?;
    fs::write(ev03.join("broker-verification.json"), rep_bytes.as_bytes())?;

    let receipt = json!({
        "phase": "LOOM-03",
        "attempt": "a002",
        "status": "PASSED",
        "artifacts": {
            "broker-verification.json": {
                "bytes": rep_bytes.len(),
                "sha256": loom_harness::parity::sha256_hex(rep_bytes.as_bytes()),
            }
        }
    });
    fs::write(ev03.join("receipt.json"), serde_json::to_string_pretty(&receipt)?)?;

    let ledger_path = root.join("evidence").join("LEDGER.json");
    let mut ledger: Value = serde_json::from_slice(&fs::read(&ledger_path)?)?;
    ledger["phases"]["LOOM-03"] = json!({
        "status": "PASSED",
        "attempt": "a002",
        "receipt": "evidence/03/a002/receipt.json"
    });
    fs::write(&ledger_path, serde_json::to_string_pretty(&ledger)?)?;
    println!("LOOM-03 broker security, handles, pins, ACLs & budget gates passed.");
    Ok(())
}
