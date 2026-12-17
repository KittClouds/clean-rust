use loom_broker::actor::ActorSession;
use loom_broker::proposals::{preview_notebook_proposal, sha256_bytes_hex, submit_notebook_proposal};
use loom_contracts::ClientChannel;
use loom_sandbox::SandboxError;
use serde_json::json;
use std::collections::BTreeSet;
use std::fs;
use std::path::PathBuf;

fn make_session(principal: &str, channel: ClientChannel, can_write: bool, db: PathBuf) -> ActorSession {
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
        allow_disposable_foundry: false,
        database_path: db,
        foundry_fixture_path: None,
        workspace_exe: PathBuf::from(r"D:\orraenix-workbench-r02\orraenix-workspace.exe"),
        max_budget: loom_sandbox::SandboxBudget::default(),
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(r"C:\code land\orraenix-loom-v01");
    let ev07 = root.join("evidence").join("07").join("a002");
    fs::create_dir_all(&ev07)?;

    let temp_dir = tempfile::tempdir()?;
    let lab_db = temp_dir.path().join("loom07.sqlite");
    fs::copy(r"D:\loom-v01-lab\loom01-corpus\orraenix.sqlite", &lab_db)?;

    let ro_gem = make_session("orraenix-gemini-agent", ClientChannel::Gemini, false, lab_db.clone());
    let writer = make_session("fixture-scientist", ClientChannel::Stdio, true, lab_db.clone());

    let shared_ev = vec![json!({
        "key": { "domain_id": "library", "local_id": "alignment-artifact" },
        "revision_id": "artifact-1"
    })];
    let priv_ev = vec![json!({
        "key": { "domain_id": "library", "local_id": "private-fixture" },
        "revision_id": "private-1"
    })];

    let target_id = "loom-proposal-synthesis-001";
    let text_v1 = "# Loom Synthesis v1\nEvidence: alignment-artifact@artifact-1\nStatus: proposed\n";

    // 1. Read-only OAuth actor without notebook:write must be denied
    let deny_scope = preview_notebook_proposal(&ro_gem, target_id, "Synthesis", text_v1, &shared_ev);
    assert!(matches!(deny_scope, Err(SandboxError::HostCallRejected(ref m)) if m.contains("WRITE_SCOPE_REQUIRED")));

    // 2. Private evidence reference must be rejected cleanly during preview
    let deny_priv = preview_notebook_proposal(&writer, target_id, "Synthesis", text_v1, &priv_ev);
    assert!(matches!(deny_priv, Err(SandboxError::HostCallRejected(ref m)) if m.contains("RESOURCE_UNAVAILABLE_OR_DENIED")));

    // 3. Valid preview + v1 governed submit
    let preview_v1 = preview_notebook_proposal(&writer, target_id, "Loom Synthesis Proposal", text_v1, &shared_ev)?;
    assert!(preview_v1.prior_revision_id.is_none());
    assert_eq!(preview_v1.proposed_sha256, sha256_bytes_hex(text_v1.as_bytes()));

    let sub_v1 = submit_notebook_proposal(&writer, &preview_v1, text_v1, "loom07-op-v1", true)?;
    let rev_v1 = sub_v1["reference"]["revision_id"].as_str().unwrap().to_string();
    assert_eq!(sub_v1["receipt"]["replayed"], json!(false));

    // 4. Replay exact same operation_id + args -> idempotent recovery (replayed == true, same revision!)
    let replay_v1 = submit_notebook_proposal(&writer, &preview_v1, text_v1, "loom07-op-v1", true)?;
    assert_eq!(replay_v1["receipt"]["replayed"], json!(true));
    assert_eq!(replay_v1["reference"]["revision_id"].as_str().unwrap(), rev_v1);

    // 5. Concurrent-edit CAS protection: stale preview_v1 (prior_revision_id=None) with fresh text + fresh op must fail!
    let text_v2 = "# Loom Synthesis v2\nEvidence: alignment-artifact@artifact-1\nUpdated cleanly via CAS.\n";
    let cas_fail = submit_notebook_proposal(&writer, &preview_v1, text_v2, "loom07-op-stale", true);
    assert!(cas_fail.is_err(), "stale CAS update unexpectedly succeeded");

    // 6. Fresh preview reads rev_v1 and submits v2 cleanly!
    let preview_v2 = preview_notebook_proposal(&writer, target_id, "Loom Synthesis Proposal", text_v2, &shared_ev)?;
    assert_eq!(preview_v2.prior_revision_id.as_deref(), Some(rev_v1.as_str()));
    let sub_v2 = submit_notebook_proposal(&writer, &preview_v2, text_v2, "loom07-op-v2", true)?;
    let rev_v2 = sub_v2["reference"]["revision_id"].as_str().unwrap().to_string();
    assert_ne!(rev_v2, rev_v1);

    let report = json!({
        "phase": "LOOM-07-PROPOSALS",
        "status": "PASSED",
        "read_only_actor_blocked": true,
        "private_evidence_blocked": true,
        "preview_v1": preview_v1,
        "submit_v1_revision": rev_v1,
        "idempotent_replay_verified": true,
        "stale_cas_rejected": true,
        "preview_v2_diff": preview_v2.diff_summary,
        "submit_v2_revision": rev_v2,
    });
    fs::write(ev07.join("governed-proposals.json"), serde_json::to_string_pretty(&report)?)?;
    println!("LOOM-07 governed Notebook proposal preview, CAS & idempotent replay PASSED!");
    Ok(())
}
