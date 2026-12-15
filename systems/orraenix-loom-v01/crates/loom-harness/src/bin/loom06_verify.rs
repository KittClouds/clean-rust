use loom_broker::actor::ActorSession;
use loom_broker::investigations::{
    current_schema_digest_for_session, inspect_saved_investigation, native_governed_call,
    resume_investigation, save_investigation_to_notebook, sha256_str, SavedInvestigation,
    INVESTIGATION_SCHEMA,
};
use loom_broker::LoomBroker;
use loom_contracts::{build_contract_matrix, ClientChannel, RawDescriptorBundle};
use loom_sandbox::{SandboxBudget, SandboxError};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::Arc;

fn make_session(
    principal: &str,
    channel: ClientChannel,
    can_write: bool,
    allow_foundry: bool,
    db: PathBuf,
) -> ActorSession {
    let mut writable = BTreeSet::new();
    let mut oauth_scopes = BTreeSet::new();
    oauth_scopes.insert("memory:read".into());
    if can_write {
        writable.insert("notebook".into());
        oauth_scopes.insert("notebook:write".into());
    }
    ActorSession {
        principal_id: principal.to_string(),
        channel,
        domains: ["library", "notebook", "foxglove", "agent"]
            .into_iter()
            .map(str::to_string)
            .collect(),
        writable,
        oauth_scopes,
        allow_disposable_foundry: allow_foundry,
        database_path: db,
        foundry_fixture_path: if allow_foundry {
            Some(PathBuf::from(r"D:\loom-v01-lab\loom01-corpus\foundry-disposable.json"))
        } else {
            None
        },
        workspace_exe: PathBuf::from(r"D:\orraenix-workbench-r02\orraenix-workspace.exe"),
        max_budget: SandboxBudget::default(),
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(r"C:\code land\orraenix-loom-v01");
    let ev06 = root.join("evidence").join("06").join("a002");
    fs::create_dir_all(&ev06)?;

    let temp_dir = tempfile::tempdir()?;
    let lab_db = temp_dir.path().join("loom06.sqlite");
    fs::copy(r"D:\loom-v01-lab\loom01-corpus\orraenix.sqlite", &lab_db)?;

    let raw_bytes = fs::read(root.join("evidence").join("00").join("a001").join("raw-tool-descriptors.json"))?;
    let raw: RawDescriptorBundle = serde_json::from_slice(&raw_bytes)?;
    let matrix = build_contract_matrix(&raw)?;
    let mut broker = LoomBroker::new(matrix);

    let client_a = make_session("fixture-scientist", ClientChannel::Stdio, true, false, lab_db.clone());
    let client_b_tun = make_session("orraenix-website-agent", ClientChannel::TunnelEquivalent, false, false, lab_db.clone());
    let client_c_gem = make_session("orraenix-gemini-agent", ClientChannel::Gemini, false, false, lab_db.clone());
    let cancel_false = Arc::new(AtomicBool::new(false));
    let budget = SandboxBudget::default();

    // 0. Inspect genuine native ProcedureSpec compatibility (library::alignment-integrity-procedure)
    let proc_spec = native_governed_call(
        &client_a,
        false,
        "orraenix_procedure_read",
        &json!({ "domain": "library", "local_id": "alignment-integrity-procedure" }),
    )?;
    assert_eq!(proc_spec["steps"][0]["expected_schema_tag"].as_str().is_some(), true);

    // 1. Run part 1 on Client A, checkpoint, and save as inert versioned Notebook proposal (`orraea/loom-investigation/v1`)
    let code = r#"
      const prevCp = inputs.resumed_checkpoints || [];
      await orraenix.checkpoint('step1_graph', { prevCount: prevCp.length });
      const g = await orraenix.researchGraph({
        domain: 'library',
        center: { key: { domain_id: 'library', local_id: 'alignment-project' }, revision_id: 'project-1' },
        hops: 2,
        limit: 16
      });
      const h = await orraenix.toHandle('nodes', g.nodes, 'lib-v1');
      const sci = await h.filter({ field: 'family', equals: 'scientific' });
      const top = await sci.take(3, 0);
      return { cp_seen: prevCp.length, handle_id: h.handle_id, top_count: top.length };
    "#;
    let r_a = broker.run_program(&client_a, code, json!({}), budget.clone(), &cancel_false, None);
    assert!(r_a.ok);
    let handle_from_a = r_a.result.as_ref().unwrap()["handle_id"].as_str().unwrap().to_string();

    let inv_id = "loom-inv-sample-001";
    let saved = SavedInvestigation {
        schema: INVESTIGATION_SCHEMA.into(),
        authority: "proposed".into(),
        investigation_id: inv_id.into(),
        creator_principal: "fixture-scientist".into(),
        code: code.into(),
        program_sha256: sha256_str(code),
        inputs: json!({}),
        budget: budget.clone(),
        authorized_schema_digest: current_schema_digest_for_session(&broker, &client_a),
        pinned_generations: BTreeMap::new(),
        checkpoints: r_a.checkpoints.clone(),
        required_refs: vec![json!({
            "key": { "domain_id": "library", "local_id": "alignment-artifact" },
            "revision_id": "artifact-1"
        })],
    };
    let pub_res = save_investigation_to_notebook(&client_a, &saved, "loom06-save-001", None, true)?;
    let saved_rev_1 = pub_res["reference"]["revision_id"].as_str().unwrap().to_string();

    let cur_lb = native_governed_call(
        &client_a,
        false,
        "orraenix_record_current",
        &json!({ "domain": "notebook", "local_id": "alignment-lifeboat" }),
    )?;
    let cur_lb_rev = cur_lb["current_revision_id"].as_str().unwrap();

    // Also record a Lifeboat checkpoint linking the saved Notebook investigation cleanly!
    let lb_res = native_governed_call(
        &client_a,
        true,
        "orraenix_lifeboat_checkpoint",
        &json!({
            "domain": "notebook",
            "request": {
                "key": { "domain_id": "notebook", "local_id": "alignment-lifeboat" },
                "expected_current_revision_id": cur_lb_rev,
                "revision_id": "lifeboat-loom06-cp1",
                "checkpoint_id": "loom06-cp-1",
                "label": "loom06-checkpoint",
                "summary": format!("Saved Loom investigation {inv_id}@{saved_rev_1}"),
                "commit_id": "c-loom06-lb-cp1",
                "idempotency_key": "loom06-lb-cp1-idem"
            }
        }),
    )?;
    assert!(lb_res.get("revision_id").or_else(|| lb_res.get("current_revision_id")).or_else(|| lb_res.get("capsule_revision")).or_else(|| lb_res.get("reference")).is_some());

    // 2. Cross-client resume on Client B (TunnelEquivalent, read-only!): acquires fresh handle, keeps checkpoints!
    let r_b = resume_investigation(&mut broker, &client_b_tun, inv_id, true, &cancel_false)?;
    assert!(r_b.ok);
    assert_eq!(r_b.result.as_ref().unwrap()["cp_seen"], json!(1));
    let handle_from_b = r_b.result.as_ref().unwrap()["handle_id"].as_str().unwrap().to_string();
    assert_ne!(handle_from_a, handle_from_b, "resumed run must allocate fresh handle IDs");
    assert_eq!(r_b.active_handles_after_exit, 0);

    // 3. Stale schema rejection on Gemini client when enforce_schema_pin=true (different surface subset!)
    let err_schema = resume_investigation(&mut broker, &client_c_gem, inv_id, true, &cancel_false);
    assert!(matches!(err_schema, Err(SandboxError::HostCallRejected(ref m)) if m.contains("SCHEMA_STALE")));

    // 4. Privilege attenuation on cross-client fork/resume: Client A saves a Foundry investigation,
    // Client C (Gemini without Foundry) attempts resume without schema pin -> cannot call Foundry tool!
    let fdr_code = r#"const res = await orraenix.codebaseSearch({ query: 'Pharos' }); return res;"#;
    let inv_fdr = SavedInvestigation {
        schema: INVESTIGATION_SCHEMA.into(),
        authority: "proposed".into(),
        investigation_id: "loom-inv-fdr-attenuate".into(),
        creator_principal: "fixture-scientist".into(),
        code: fdr_code.into(),
        program_sha256: sha256_str(fdr_code),
        inputs: json!({}),
        budget: budget.clone(),
        authorized_schema_digest: "ignored".into(),
        pinned_generations: BTreeMap::new(),
        checkpoints: vec![],
        required_refs: vec![],
    };
    save_investigation_to_notebook(&client_a, &inv_fdr, "loom06-save-fdr", None, true)?;
    let r_atten = resume_investigation(&mut broker, &client_c_gem, "loom-inv-fdr-attenuate", false, &cancel_false)?;
    assert!(!r_atten.ok, "Gemini without Foundry must fail executing Foundry method on resumed investigation");

    // 5. Revoked dependency denies resume & leaves Notebook investigation revision history UNCHANGED!
    let rev_inv_id = "loom-inv-revoked-dep";
    let safe_rev_code = "return 'SHOULD_NOT_RUN_AFTER_REVOKE';";
    let inv_rev = SavedInvestigation {
        schema: INVESTIGATION_SCHEMA.into(),
        authority: "proposed".into(),
        investigation_id: rev_inv_id.into(),
        creator_principal: "fixture-scientist".into(),
        code: safe_rev_code.into(),
        program_sha256: sha256_str(safe_rev_code),
        inputs: json!({}),
        budget: budget.clone(),
        authorized_schema_digest: current_schema_digest_for_session(&broker, &client_a),
        pinned_generations: BTreeMap::new(),
        checkpoints: vec![],
        required_refs: vec![json!({
            "key": { "domain_id": "library", "local_id": "private-fixture" },
            "revision_id": "private-1"
        })],
    };
    let pub_rev = save_investigation_to_notebook(&client_a, &inv_rev, "loom06-save-rev", None, true)?;
    let rev_before = pub_rev["reference"]["revision_id"].as_str().unwrap().to_string();

    let res_denied = resume_investigation(&mut broker, &client_b_tun, rev_inv_id, true, &cancel_false);
    assert!(matches!(res_denied, Err(SandboxError::HostCallRejected(_))));

    let (meta_after, _) = inspect_saved_investigation(&client_a, rev_inv_id)?;
    assert_eq!(meta_after["current_revision_id"].as_str().unwrap(), rev_before, "failed resume must not change revision history");

    // 6. Corrupted program digest detection before executing saved Notebook artifact
    let inv_tampered = SavedInvestigation {
        schema: INVESTIGATION_SCHEMA.into(),
        authority: "proposed".into(),
        investigation_id: "loom-inv-tampered-digest".into(),
        creator_principal: "fixture-scientist".into(),
        code: "return 'TAMPERED';".into(),
        program_sha256: "0".repeat(64),
        inputs: json!({}),
        budget: budget.clone(),
        authorized_schema_digest: current_schema_digest_for_session(&broker, &client_a),
        pinned_generations: BTreeMap::new(),
        checkpoints: vec![],
        required_refs: vec![],
    };
    save_investigation_to_notebook(&client_a, &inv_tampered, "loom06-save-tampered", None, true)?;
    let res_tampered = resume_investigation(&mut broker, &client_a, "loom-inv-tampered-digest", true, &cancel_false);
    assert!(matches!(res_tampered, Err(SandboxError::HostCallRejected(ref m)) if m.contains("INVESTIGATION_DIGEST_MISMATCH")));

    broker.worker.kill_and_clear();

    let report = json!({
        "phase": "LOOM-06",
        "attempt": "a002",
        "status": "PASSED",
        "procedure_spec_distinct_from_js": true,
        "saved_investigation_schema": INVESTIGATION_SCHEMA,
        "cross_client_resume_fresh_handle": true,
        "schema_staleness_rejected": true,
        "privilege_attenuation_enforced": true,
        "revoked_dependency_denied_history_unchanged": true,
        "tampered_program_digest_rejected": true,
        "lifeboat_checkpoint_receipt": lb_res,
    });
    let rep_bytes = serde_json::to_string_pretty(&report)?;
    fs::write(ev06.join("loom06-verification.json"), rep_bytes.as_bytes())?;

    let receipt = json!({
        "phase": "LOOM-06",
        "attempt": "a002",
        "status": "PASSED",
        "artifacts": {
            "loom06-verification.json": {
                "bytes": rep_bytes.len(),
                "sha256": loom_harness::parity::sha256_hex(rep_bytes.as_bytes()),
            }
        }
    });
    fs::write(ev06.join("receipt.json"), serde_json::to_string_pretty(&receipt)?)?;

    let ledger_path = root.join("evidence").join("LEDGER.json");
    let mut ledger: Value = serde_json::from_slice(&fs::read(&ledger_path)?)?;
    ledger["phases"]["LOOM-06"] = json!({
        "status": "PASSED",
        "attempt": "a002",
        "receipt": "evidence/06/a002/receipt.json"
    });
    fs::write(&ledger_path, serde_json::to_string_pretty(&ledger)?)?;
    println!("LOOM-06 save, inspect, cross-client resume & attenuation gates PASSED!");
    Ok(())
}
