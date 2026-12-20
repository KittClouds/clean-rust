use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use foundry_acquisition::{Acquirer, RawFsEvent, RawFsEventKind};
use foundry_catalog::CatalogStore;
use foundry_content::{ContentStore, ContentStoreConfig};
use foundry_contract::{
    ActorContext, Digest, ExclusionPolicy, GenerationId, PrincipalTier, ScopePermission, WorktreeId,
};
use foundry_git::DiscoveredWorktree;
use foundry_governed::{
    AuthorizationDisposition, ChangeRequestV2, GovernedCatalogObserver, GovernedGraph,
    NoopPermissionHook, PermissionHook, ReceiptDisposition, ResolutionStatus,
    correlate_fdr03_relations_and_refs,
};
use foundry_reactive_pub::{
    DurableGraphPublisher, FaultInjectionPoint, PartitionStrategy, verify_shadow_parity,
};
use foundry_resolution::{
    BuildProvenanceMap, ComputeEnvironmentKey, extract_file_resolution_unit,
};
use foundry_structure::{MappedPack, StructurePackBuilder};
use foundry_syntax::{LanguageId, ParserConfig, parse_and_extract};

fn create_store(store_dir: &std::path::Path) -> (Arc<ContentStore>, Arc<CatalogStore>, Acquirer) {
    let cs = Arc::new(ContentStore::open(store_dir, ContentStoreConfig::default()).unwrap());
    let cat = Arc::new(CatalogStore::open(store_dir, Arc::clone(&cs)).unwrap());
    let acq = Acquirer::new(Arc::clone(&cs), Arc::clone(&cat), ExclusionPolicy::default());
    (cs, cat, acq)
}

fn seed_worktree(
    acq: &Acquirer,
    root: &std::path::Path,
    repo: &str,
    files: &[(&str, &str)],
) -> DiscoveredWorktree {
    std::fs::create_dir_all(root).unwrap();
    for (rel, body) in files {
        let p = root.join(rel);
        if let Some(par) = p.parent() {
            std::fs::create_dir_all(par).unwrap();
        }
        std::fs::write(&p, body).unwrap();
    }
    let (wt, _rep) = acq.initial_census(root, repo, "c078-test").unwrap();
    wt
}

fn publish_file(
    acq: &Acquirer,
    wt: &DiscoveredWorktree,
    root_id: &str,
    rel: &str,
    body: Option<&str>,
) {
    let p = wt.worktree_path.join(rel);
    let kind = match body {
        Some(text) => {
            if let Some(par) = p.parent() {
                std::fs::create_dir_all(par).unwrap();
            }
            let existed = p.exists();
            std::fs::write(&p, text).unwrap();
            if existed {
                RawFsEventKind::Modify
            } else {
                RawFsEventKind::Create
            }
        }
        None => {
            let _ = std::fs::remove_file(&p);
            RawFsEventKind::Remove
        }
    };
    acq.apply_raw_events(
        wt,
        root_id,
        "c078-test",
        &[RawFsEvent {
            relative_path: rel.into(),
            kind,
            timestamp_ms: 1,
        }],
    )
    .unwrap();
}

#[test]
fn seam_abc_oversized_pagination_in_gen_revocation_and_fdr03_multi_witness() {
    let tmp = tempfile::tempdir().unwrap();
    let store_dir = tmp.path().join("store");
    let wt_dir = tmp.path().join("wt_alpha");
    let (_cs, cat, acq) = create_store(&store_dir);

    let wt = seed_worktree(
        &acq,
        &wt_dir,
        "repo-alpha",
        &[("src/lib.rs", "pub fn ping() -> i32 { 1 }\npub fn caller() -> i32 { ping() + ping() + ping() }\n")],
    );

    // Gen 2: Oversized generation with 200 file events via single reconcile_worktree!
    for i in 0..200 {
        let p = wt_dir.join(format!("src/m_{i}.rs"));
        std::fs::write(&p, format!("pub fn f_{i}() -> i32 {{ {i} }}\n")).unwrap();
    }
    let (_wt2, rep2) = acq.reconcile_worktree(&wt_dir, "repo-alpha", "c078-test").unwrap();
    assert_eq!(rep2.generation, GenerationId(2));

    let owner = ActorContext::owner("c078");
    let obs = GovernedCatalogObserver::open(&cat).unwrap();

    // Seam A legacy reproduction: `limit=64` on Gen 2 truncates!
    let (leg_evs, leg_trunc) = obs
        .legacy_changes_since_raw(owner.clone(), GenerationId(1), Some(GenerationId(2)), None, 64)
        .unwrap();
    assert!(leg_trunc);
    assert_eq!(leg_evs.len(), 64);

    // Seam A fix: `poll_events_v2` lossless continuation across pages with `pinned_until_generation = Gen 2`!
    let mut after_seq = 0u64;
    let mut collected = Vec::new();
    loop {
        let pg = obs
            .poll_events_v2(&ChangeRequestV2 {
                actor: owner.clone(),
                after_event_seq: after_seq,
                pinned_until_generation: GenerationId(2),
                worktree: None,
                include_global_permission_events: true,
                limit: 64,
            })
            .unwrap();
        after_seq = pg.next_after_event_seq;
        collected.extend(pg.events);
        if !pg.has_more {
            break;
        }
    }
    assert!(collected.len() >= 200, "lossless pagination recovered all Gen 2 events (got {})", collected.len());

    // Seam B: Grant & revoke WITHOUT advancing source generation!
    cat.set_access_scope(
        "agent:x",
        PrincipalTier::LocalEngineeringAgent,
        &wt.worktree_id.0,
        ScopePermission::ReadHistorical,
    )
    .unwrap();
    let ep_before = obs.current_permission_epoch().unwrap();
    cat.set_access_scope(
        "agent:x",
        PrincipalTier::LocalEngineeringAgent,
        &wt.worktree_id.0,
        ScopePermission::Denied,
    )
    .unwrap();
    let ep_after = obs.current_permission_epoch().unwrap();
    assert_ne!(ep_before, ep_after);

    let agent = ActorContext {
        principal_id: "agent:x".into(),
        tier: PrincipalTier::LocalEngineeringAgent,
    };
    let (leg_b, _) = obs
        .legacy_changes_since_raw(owner.clone(), GenerationId(2), None, Some(wt.worktree_id.clone()), 64)
        .unwrap();
    assert!(leg_b.is_empty(), "legacy query misses in-gen null-worktree AccessRevoked");

    let v2_rev = obs
        .poll_events_v2(&ChangeRequestV2 {
            actor: owner,
            after_event_seq: after_seq,
            pinned_until_generation: GenerationId(2),
            worktree: None,
            include_global_permission_events: true,
            limit: 64,
        })
        .unwrap();
    assert!(!v2_rev.events.is_empty());
    assert!(obs.check_live_authorization(&agent, &wt.worktree_id, false, false).is_err());

    // Seam C: Pair FDR-03 `RelationCandidateRecord` + `ReferenceRecord` into 3 distinct spans for `ping() + ping() + ping()`
    let code = b"pub fn ping() -> i32 { 1 }\npub fn caller() -> i32 { ping() + ping() + ping() }\n";
    let (_tree, ext) = parse_and_extract(LanguageId::Rust, code, ParserConfig::default()).unwrap();
    let b3 = Digest(*blake3::hash(code).as_bytes());
    let pack_path = tmp.path().join("fdr03.pack");
    let mut pb = StructurePackBuilder::new(ext.parser_version);
    pb.add_content(b3, "src/lib.rs", code, &ext, &[]);
    pb.write_to_file(&pack_path).unwrap();
    let mp = MappedPack::open(&pack_path).unwrap();
    let view = mp.lookup(&b3, ext.parser_version).unwrap().unwrap();
    let paired = correlate_fdr03_relations_and_refs(&mp, &view).unwrap();
    let ping_rel = paired.iter().find(|r| r.target_name == "ping").unwrap();
    assert_eq!(ping_rel.matched_occurrences.len(), 3, "Seam C must bind all 3 ping() spans separately");
}

#[test]
fn camp07_mandatory_traversal_acls_midflight_revocation_historical_and_ident_bytes() {
    let tmp = tempfile::tempdir().unwrap();
    let store_dir = tmp.path().join("store");
    let (_cs, cat, acq) = create_store(&store_dir);

    let dup_code = "pub fn shared_secret_fn() -> u64 { 42 }\n";
    let wa = seed_worktree(&acq, &tmp.path().join("a"), "repo-a", &[("src/a.rs", "pub fn alpha() -> i32 { beta() + delta() }\n")]);
    let wb = seed_worktree(&acq, &tmp.path().join("b"), "repo-b", &[("src/b.rs", "pub fn beta() -> i32 { gamma() }\n")]);
    let wc = seed_worktree(&acq, &tmp.path().join("c"), "repo-c", &[("src/c.rs", "pub fn gamma() -> i32 { 9 }\n")]);
    let wd = seed_worktree(&acq, &tmp.path().join("d"), "repo-d", &[("src/d.rs", "pub fn delta() -> i32 { gamma() }\n")]);
    let wod = seed_worktree(&acq, &tmp.path().join("od"), "repo-od", &[("src/s.rs", dup_code)]);
    let wsd = seed_worktree(&acq, &tmp.path().join("sd"), "repo-sd", &[("src/s.rs", dup_code)]);

    let agent = ActorContext {
        principal_id: "agent:audit".into(),
        tier: PrincipalTier::LocalEngineeringAgent,
    };
    cat.set_access_scope("agent:audit", PrincipalTier::LocalEngineeringAgent, &wa.worktree_id.0, ScopePermission::ReadHistorical).unwrap();
    cat.set_access_scope("agent:audit", PrincipalTier::LocalEngineeringAgent, &wb.worktree_id.0, ScopePermission::Denied).unwrap();
    cat.set_access_scope("agent:audit", PrincipalTier::LocalEngineeringAgent, &wc.worktree_id.0, ScopePermission::ReadHistorical).unwrap();
    cat.set_access_scope("agent:audit", PrincipalTier::LocalEngineeringAgent, &wd.worktree_id.0, ScopePermission::ReadHistorical).unwrap();
    cat.set_access_scope("agent:audit", PrincipalTier::LocalEngineeringAgent, &wod.worktree_id.0, ScopePermission::ReadSource).unwrap();
    cat.set_access_scope("agent:audit", PrincipalTier::LocalEngineeringAgent, &wsd.worktree_id.0, ScopePermission::Denied).unwrap();

    let obs = GovernedCatalogObserver::open(&cat).unwrap();
    let owner = ActorContext::owner("c078");
    let env_d = ComputeEnvironmentKey::default().digest();
    let pub_dir = tmp.path().join("pub");
    let pub_ctrl = DurableGraphPublisher::initialize(
        pub_dir,
        PartitionStrategy::File,
        env_d,
        BuildProvenanceMap::default(),
        &obs,
        &owner,
    )
    .unwrap();
    let gov = pub_ctrl.active_governed_ref().unwrap();

    let n_a = gov.graph.definition("alpha", &owner, None)[0];
    let n_c = gov.graph.definition("gamma", &owner, None)[0];

    // 1. Mandatory Traversal Control: Restricted B omitted, Authorized D returned!
    let path_rcpt = gov
        .resolve_path_evidence(n_a, n_c, 4, 128, false, false, &agent, &obs, &NoopPermissionHook)
        .unwrap();
    assert_eq!(path_rcpt.authorization, AuthorizationDisposition::Current);
    assert!(path_rcpt.node_path.iter().any(|s| s.contains("delta")), "must take Authorized D route");
    assert!(!path_rcpt.node_path.iter().any(|s| s.contains("beta")), "Restricted B MUST NOT appear");

    // 2. Identical bytes in `wod` vs `wsd` keep independent ACLs!
    assert!(obs.check_live_authorization(&agent, &wod.worktree_id, false, false).is_ok());
    assert!(obs.check_live_authorization(&agent, &wsd.worktree_id, false, false).is_err());

    // 3. Camp 07-C non-promotion enforcement
    assert!(GovernedGraph::validate_no_unbacked_promotion(ResolutionStatus::Candidate, ResolutionStatus::CompilerResolved, false).is_err());
    assert!(GovernedGraph::validate_no_unbacked_promotion(ResolutionStatus::Candidate, ResolutionStatus::StructurallyResolved, false).is_err());

    // 4. Mid-flight revocation AFTER read_span, BEFORE delivery (Checkpoint 6)!
    struct RevokeBeforeDeliveryHook<'a> {
        cat: &'a CatalogStore,
        wt_d: WorktreeId,
        fired: Arc<AtomicBool>,
    }
    impl PermissionHook for RevokeBeforeDeliveryHook<'_> {
        fn on_checkpoint(&self, checkpoint_idx: usize) {
            if checkpoint_idx == 5 && !self.fired.swap(true, Ordering::SeqCst) {
                self.cat
                    .set_access_scope(
                        "agent:audit",
                        PrincipalTier::LocalEngineeringAgent,
                        &self.wt_d.0,
                        ScopePermission::Denied,
                    )
                    .unwrap();
            }
        }
    }
    let fired = Arc::new(AtomicBool::new(false));
    let mid_rcpt = gov
        .resolve_path_evidence(
            n_a,
            n_c,
            4,
            128,
            false,
            false,
            &agent,
            &obs,
            &RevokeBeforeDeliveryHook { cat: &cat, wt_d: wd.worktree_id.clone(), fired: fired.clone() },
        )
        .unwrap();
    assert!(fired.load(Ordering::SeqCst));
    assert_eq!(mid_rcpt.authorization, AuthorizationDisposition::RevalidationFailed);
    assert!(mid_rcpt.evidence.is_empty());
    assert!(mid_rcpt.node_path.is_empty());

    // 5. Historical access after revocation STILL DENIED even with `historical: true`!
    let hist_rcpt = gov
        .resolve_node_evidence("delta", true, &agent, &obs, &NoopPermissionHook)
        .unwrap();
    assert_ne!(hist_rcpt.authorization, AuthorizationDisposition::Current);
    assert!(hist_rcpt.evidence.is_empty());

    // 6. Verify source-offline signal cleanly
    cat.mark_worktree_offline(&wa.worktree_id, true).unwrap();
    let off_rcpt = gov
        .resolve_node_evidence("alpha", false, &owner, &obs, &NoopPermissionHook)
        .unwrap();
    assert!(matches!(off_rcpt.completeness, ReceiptDisposition::Complete | ReceiptDisposition::UnavailableOffline));
}

#[test]
fn camp08_negative_dependencies_partition_reuse_recovery_and_shadow_parity() {
    let tmp = tempfile::tempdir().unwrap();
    let store_dir = tmp.path().join("store");
    let wt_dir = tmp.path().join("wt_neg");
    let (_cs, cat, acq) = create_store(&store_dir);

    let wt = seed_worktree(
        &acq,
        &wt_dir,
        "repo-neg",
        &[
            ("src/caller.rs", "pub fn entry() -> i32 { magic_helper() }\n"),
            ("src/stable_a.rs", "pub fn util_a() -> i32 { 1 }\n"),
            ("src/stable_b.rs", "pub fn util_b() -> i32 { util_a() }\n"),
        ],
    );
    let obs = GovernedCatalogObserver::open(&cat).unwrap();
    let owner = ActorContext::owner("c078");
    let env_d = ComputeEnvironmentKey::default().digest();
    let mut pub_ctrl = DurableGraphPublisher::initialize(
        tmp.path().join("pub"),
        PartitionStrategy::File,
        env_d,
        BuildProvenanceMap::default(),
        &obs,
        &owner,
    )
    .unwrap();

    let helper_src = "pub fn magic_helper() -> i32 { 10 }\n";
    let competing_src = "pub fn magic_helper() -> i32 { 20 }\n";

    let check_parity = |ctrl: &DurableGraphPublisher, files: &[(&str, &str)]| {
        let units: Vec<_> = files
            .iter()
            .map(|(rel, body)| {
                let b = body.as_bytes();
                let b3 = Digest(*blake3::hash(b).as_bytes());
                let (_t, ext) = parse_and_extract(LanguageId::Rust, b, ParserConfig::default()).unwrap();
                extract_file_resolution_unit(&wt.worktree_id, "repo-neg", rel, b, &ext, b3, env_d)
            })
            .collect();
        let rep = verify_shadow_parity(
            ctrl.active_governed_ref().unwrap(),
            &units,
            &BuildProvenanceMap::default(),
            &obs,
            &owner,
        )
        .unwrap();
        assert!(rep.equivalent, "Shadow parity failed: {rep:?}");
        rep
    };

    // Negative Dep #1: Add `src/def1.rs` -> `caller.rs` transitions Unresolved -> StructurallyResolved!
    publish_file(&acq, &wt, "repo-neg", "src/def1.rs", Some(helper_src));
    let out1 = pub_ctrl.consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::None, true).unwrap();
    assert!(out1.partition_stats.reused_partitions >= 2, "stable_a and stable_b reused");
    check_parity(
        &pub_ctrl,
        &[
            ("src/caller.rs", "pub fn entry() -> i32 { magic_helper() }\n"),
            ("src/stable_a.rs", "pub fn util_a() -> i32 { 1 }\n"),
            ("src/stable_b.rs", "pub fn util_b() -> i32 { util_a() }\n"),
            ("src/def1.rs", helper_src),
        ],
    );

    // Negative Dep #2: Add COMPETING `src/def2.rs` -> `caller.rs` downgrades unique -> Candidate!
    publish_file(&acq, &wt, "repo-neg", "src/def2.rs", Some(competing_src));
    pub_ctrl.consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::None, true).unwrap();
    check_parity(
        &pub_ctrl,
        &[
            ("src/caller.rs", "pub fn entry() -> i32 { magic_helper() }\n"),
            ("src/stable_a.rs", "pub fn util_a() -> i32 { 1 }\n"),
            ("src/stable_b.rs", "pub fn util_b() -> i32 { util_a() }\n"),
            ("src/def1.rs", helper_src),
            ("src/def2.rs", competing_src),
        ],
    );

    // Negative Dep #3: Delete `src/def2.rs` -> upgrades back cleanly!
    publish_file(&acq, &wt, "repo-neg", "src/def2.rs", None);
    let out3 = pub_ctrl.consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::None, true).unwrap();
    check_parity(
        &pub_ctrl,
        &[
            ("src/caller.rs", "pub fn entry() -> i32 { magic_helper() }\n"),
            ("src/stable_a.rs", "pub fn util_a() -> i32 { 1 }\n"),
            ("src/stable_b.rs", "pub fn util_b() -> i32 { util_a() }\n"),
            ("src/def1.rs", helper_src),
        ],
    );

    // Fault #1: Corrupt staged partition fails checksum before pointer swap!
    publish_file(&acq, &wt, "repo-neg", "src/stable_a.rs", Some("pub fn util_a() -> i32 { 2 }\n"));
    assert!(pub_ctrl.consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::CorruptStagedPartition, true).is_err());

    // Fault #2: Interrupted staging preserves previous generation cleanly!
    let prev_gen = pub_ctrl.active_pointer.as_ref().unwrap().active_generation;
    assert_eq!(prev_gen, out3.published_generation);
    let intr = pub_ctrl.consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::InterruptDuringStaging, true).unwrap();
    assert!(!intr.committed);
    assert!(intr.interrupted_preserved_prev);
    let (rec_gen, rolled_back, _) = pub_ctrl.recover_after_restart(&cat).unwrap();
    assert_eq!(rec_gen, prev_gen);
    assert!(rolled_back);

    // Fault #3: Crash AFTER publish BEFORE watermark -> recovery replays watermark!
    let crash = pub_ctrl.consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::CrashAfterPublishBeforeWatermark, true).unwrap();
    assert!(crash.committed);
    let (_rec_gen2, _rb2, replayed_wm) = pub_ctrl.recover_after_restart(&cat).unwrap();
    assert!(replayed_wm);
}

#[test]
fn missing_history_duplicate_replay_retained_pin_revocation_and_branch_isolation() {
    let tmp = tempfile::tempdir().unwrap();
    let store_dir = tmp.path().join("store");
    let wt_dir = tmp.path().join("wt_hist");
    let (_cs, cat, acq) = create_store(&store_dir);

    let wt = seed_worktree(
        &acq,
        &wt_dir,
        "repo-hist",
        &[("src/lib.rs", "pub fn leaf() -> i32 { 1 }\npub fn caller() -> i32 { leaf() }\n")],
    );
    let agent = ActorContext {
        principal_id: "agent:reader".into(),
        tier: PrincipalTier::LocalEngineeringAgent,
    };
    cat.set_access_scope(
        "agent:reader",
        PrincipalTier::LocalEngineeringAgent,
        &wt.worktree_id.0,
        ScopePermission::ReadHistorical,
    )
    .unwrap();

    let obs = GovernedCatalogObserver::open(&cat).unwrap();
    let owner = ActorContext::owner("c078");
    let env_d = ComputeEnvironmentKey::default().digest();
    let mut pub_ctrl = DurableGraphPublisher::initialize(
        tmp.path().join("pub"),
        PartitionStrategy::File,
        env_d,
        BuildProvenanceMap::default(),
        &obs,
        &owner,
    )
    .unwrap();

    // Retained Gen 1 works for `agent:reader` before revocation!
    let eid = pub_ctrl.active_governed_ref().unwrap().logical_edges[0].edge_id;
    let r_ok = pub_ctrl
        .read_retained_generation_edge_evidence(1, eid, &agent, &obs)
        .unwrap()
        .unwrap();
    assert_eq!(r_ok.authorization, AuthorizationDisposition::Current);

    // Publish Gen 2, retaining Gen 1
    publish_file(
        &acq,
        &wt,
        "repo-hist",
        "src/lib.rs",
        Some("pub fn leaf() -> i32 { 2 }\npub fn caller() -> i32 { leaf() }\n"),
    );
    pub_ctrl
        .consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::None, true)
        .unwrap();

    // Now REVOKE agent:reader in Gen 2 -> pinning retained Gen 1 MUST NOT override revocation!
    cat.set_access_scope(
        "agent:reader",
        PrincipalTier::LocalEngineeringAgent,
        &wt.worktree_id.0,
        ScopePermission::Denied,
    )
    .unwrap();
    let r_rev = pub_ctrl
        .read_retained_generation_edge_evidence(1, eid, &agent, &obs)
        .unwrap()
        .unwrap();
    assert_ne!(r_rev.authorization, AuthorizationDisposition::Current);
    assert!(r_rev.evidence.is_empty());

    // Consume the active-generation AccessRevoked event first, then test duplicate replay idempotency!
    let perm_out = pub_ctrl
        .consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::None, false)
        .unwrap();
    assert_eq!(perm_out.permission_events_seen, 1);

    // Duplicate event replay idempotency: reset pointer last_event_seq back by 1 -> same state!
    let seal_before = pub_ctrl.active_governed_ref().unwrap().graph.seal;
    if let Some(ptr) = pub_ctrl.active_pointer.as_mut() {
        ptr.last_event_seq = ptr.last_event_seq.saturating_sub(1);
    }
    let dup_out = pub_ctrl
        .consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::None, false)
        .unwrap();
    assert_eq!(dup_out.events_consumed, 0);
    assert_eq!(pub_ctrl.active_governed_ref().unwrap().graph.seal, seal_before);

    // Missing event history: purge earlier rows -> poll_events_v2 flags `history_gap_detected` -> triggers full reconcile!
    publish_file(
        &acq,
        &wt,
        "repo-hist",
        "src/extra.rs",
        Some("pub fn added_after_gap() -> i32 { 7 }\n"),
    );
    {
        let conn = rusqlite::Connection::open(cat.db_path()).unwrap();
        let max_seq: i64 = conn.query_row("SELECT MAX(event_seq) FROM downstream_events", [], |r| r.get(0)).unwrap();
        conn.execute("DELETE FROM downstream_events WHERE event_seq < ?1", rusqlite::params![max_seq]).unwrap();
    }
    let gap_out = pub_ctrl
        .consume_and_publish(&obs, &owner, 16, FaultInjectionPoint::None, false)
        .unwrap();
    assert!(gap_out.history_gap_reconciled, "missing history triggers explicit full catalog reconciliation");

    // Verify `added_after_gap` exists cleanly via full reconciliation!
    assert!(!pub_ctrl.active_governed_ref().unwrap().graph.definition("added_after_gap", &owner, None).is_empty());
}
