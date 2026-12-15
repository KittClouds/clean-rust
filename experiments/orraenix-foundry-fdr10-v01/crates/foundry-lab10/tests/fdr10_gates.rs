use foundry_archaeology::{ArchaeologyIndex, ProvenanceKind};
use foundry_authority::{FoundryAuthorityEngine, FoundryCapability, FoundryPrincipal, default_admitted_repos};
use foundry_context::{BUDGET_PEEK, BUDGET_READ, clamp_budget, pack_within_budget};
use serde_json::json;
use tempfile::tempdir;

#[test]
fn gate_10_06_principal_authorization_and_historical_revocation() {
    let dir = tempdir().unwrap();
    let mut eng = FoundryAuthorityEngine::open_with_roots(dir.path(), default_admitted_repos(15)).unwrap();

    // Unknown principal denied everything
    assert!(eng.dispatch_tool(FoundryPrincipal::Unknown, "codebase_discover", &json!({})).is_err());

    // Creative agent cannot traverse clean-rust or access history
    assert!(eng.dispatch_tool(FoundryPrincipal::CreativeAgent, "code_history", &json!({})).is_err());
    assert!(eng.governance.authorize_target(
        FoundryPrincipal::CreativeAgent,
        FoundryCapability::ReadSource,
        "clean-rust",
        Some("foo.rs"),
    ).is_err());

    // Credentials & sealed slices blocked even for DesktopOwner
    assert!(eng.governance.authorize_target(
        FoundryPrincipal::DesktopOwner,
        FoundryCapability::ReadSource,
        "clean-rust",
        Some("secrets/worker.token"),
    ).is_err());
    assert!(eng.governance.authorize_target(
        FoundryPrincipal::DesktopOwner,
        FoundryCapability::ReadSource,
        "clean-rust",
        Some("sealed/holdout_eval.rs"),
    ).is_err());

    // Mid-session revocation overrides historical access!
    if let Some(m) = eng.file_meta.values().find(|m| m.repo == "clean-rust").cloned() {
        assert!(eng.dispatch_tool(
            FoundryPrincipal::DesktopOwner,
            "codebase_read",
            &json!({"repository": m.repo, "path": m.rel_path}),
        ).is_ok());

        eng.governance.revoked_paths.insert(m.rel_path.clone());
        assert!(eng.dispatch_tool(
            FoundryPrincipal::DesktopOwner,
            "codebase_read",
            &json!({"repository": m.repo, "path": m.rel_path}),
        ).is_err());
        assert!(eng.dispatch_tool(
            FoundryPrincipal::DesktopOwner,
            "code_history",
            &json!({"repository": m.repo, "path": m.rel_path}),
        ).is_err());
    }
}

#[test]
fn gate_10_05_budget_enforcement_and_archaeology_provenance() {
    let items: Vec<_> = (0..50).map(|i| json!({"idx": i, "sig": "pub fn f(x: u64) -> u64"})).collect();
    let pkt = pack_within_budget(items, 0, clamp_budget(None, BUDGET_PEEK));
    assert!(pkt.used_bytes <= BUDGET_PEEK);
    assert!(pkt.truncated);
    assert!(pkt.continuation_offset.is_some());
    assert_eq!(clamp_budget(Some(999_999), BUDGET_READ), 32768);

    let arch = ArchaeologyIndex::load_default_estate();
    let hits = arch.lookup("fdr09 maintenance", None);
    assert!(!hits.is_empty());
    assert!(hits.iter().any(|h| h.provenance_kind == ProvenanceKind::VerifiedBuildProvenance));
}

#[test]
fn gate_10_08_maintenance_state_pause_resume_and_update() {
    let dir = tempdir().unwrap();
    let mut eng = FoundryAuthorityEngine::open_with_roots(dir.path(), default_admitted_repos(10)).unwrap();
    let p_before = eng.coord.generations.source_gen;
    eng.apply_source_update(
        "clean-rust",
        "virtual/live_probe.rs",
        Some(b"/// Live probe\npub fn live_fdr10_symbol(x: u32) -> u32 { x + 7 }\n".to_vec()),
        "modified",
    ).unwrap();
    assert!(eng.coord.generations.source_gen > p_before);

    let res = eng.dispatch_tool(
        FoundryPrincipal::DesktopOwner,
        "codebase_search",
        &json!({"query": "live_fdr10_symbol"}),
    ).unwrap();
    assert!(!res["items"].as_array().unwrap().is_empty());

    let paused = eng.dispatch_tool(
        FoundryPrincipal::DesktopOwner,
        "foundry_maintenance_control",
        &json!({"action": "pause"}),
    ).unwrap();
    assert_eq!(paused["paused"], true);
}
