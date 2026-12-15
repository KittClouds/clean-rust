use std::collections::BTreeSet;
use std::fs;

use foundry_catalog::WorktreeRegistration;
use foundry_contract::{Digest, RepositoryId, WorktreeId};
use foundry_maintenance::{
    ChangeClass, DeterministicEmbedBackend, MaintenancePriority, MaintenanceSupervisor,
    ResourceEnvelopeConfig, RootMountState, SingleWriterLock,
};
use foundry_publication::{
    ConsistencyPolicy, GenerationCoordinator, PublicationFaultPoint, run_all_15_failure_rehearsals,
    verify_full_reconstruction_parity,
};
use tempfile::tempdir;

#[test]
fn gate_g09_01_single_writer_lock_and_self_trigger_exclusion() {
    let dir = tempdir().unwrap();
    let watched = dir.path().join("watched");
    let inside = watched.join("cache");
    let outside = dir.path().join("outside_maint");
    fs::create_dir_all(&watched).unwrap();

    // Self-trigger check rejects maintenance root inside watched repo
    let mut bad_sup =
        MaintenanceSupervisor::open(&inside, ResourceEnvelopeConfig::default()).unwrap();
    let reg = WorktreeRegistration {
        root_id: "wt-g1".into(),
        root_path: watched.to_string_lossy().into_owned(),
        root_volume_identity: "VOL-G1".into(),
        estate: "test".into(),
        repository_id: RepositoryId("repo".into()),
        repository_kind: "git".into(),
        repository_anchor: watched.to_string_lossy().into_owned(),
        repository_name: "repo".into(),
        worktree_id: WorktreeId("wt-g1".into()),
        worktree_path: watched.to_string_lossy().into_owned(),
        worktree_volume_identity: "VOL-G1".into(),
        is_linked_worktree: false,
    };
    assert!(bad_sup.register_worktree(reg.clone(), false).is_err());
    drop(bad_sup);

    // Outside root succeeds and enforces single-writer lockfile
    let sup = MaintenanceSupervisor::open(&outside, ResourceEnvelopeConfig::default()).unwrap();
    assert!(SingleWriterLock::acquire(&outside).is_err());
    drop(sup);
    assert!(SingleWriterLock::acquire(&outside).is_ok());
}

#[test]
fn gate_g09_02_priority_backpressure_and_journal_idempotency() {
    let dir = tempdir().unwrap();
    let mut sup = MaintenanceSupervisor::open(dir.path(), ResourceEnvelopeConfig::default()).unwrap();
    let wt = WorktreeId("wt-g2".into());
    let dig = Digest::from_blake3(b"same-bytes");

    let o1 = sup
        .journal
        .ingest_event(&wt, "src/lib.rs", "fs_change", "sig", 1, 1, dig)
        .unwrap();
    let o2 = sup
        .journal
        .ingest_event(&wt, "src/lib.rs", "fs_change", "sig", 1, 1, dig)
        .unwrap();
    assert!(!o1.deduplicated);
    assert!(o2.deduplicated);
    assert_eq!(o1.seq, o2.seq);

    // Simulate memory pressure -> P5/P6 deferred while P0 still pops first
    sup.scheduler.update_resource_telemetry(1024, 10.0);
    sup.scheduler.enqueue(
        MaintenancePriority::P5FirstBreathE1Embedding,
        wt.clone(),
        "src/low.rs".into(),
        1,
    );
    sup.scheduler.enqueue(
        MaintenancePriority::P0PermissionOrSecurity,
        wt,
        "<acl>".into(),
        1,
    );
    let first = sup.scheduler.pop_next_eligible().unwrap();
    assert_eq!(first.priority, MaintenancePriority::P0PermissionOrSecurity);
    assert!(sup.scheduler.pop_next_eligible().is_none());
}

#[test]
fn gate_g09_03_to_06_zero_waste_e1_and_differential_parity() {
    let dir = tempdir().unwrap();
    let mut backend = DeterministicEmbedBackend::new(256, true);
    let mut coord = GenerationCoordinator::initialize_empty(
        dir.path().join("pub"),
        WorktreeId("wt-g3".into()),
        "repo-g3",
        128,
    )
    .unwrap();

    let v0 = b"pub fn untouched() -> i32 { 1 }\n\n/// Kept signature and doc.\npub fn target_fn(x: i32) -> i32 {\n    x + 1\n}\n".to_vec();
    coord
        .apply_file_change("src/a.rs", Some(v0.clone()), false, &mut backend, None)
        .unwrap();
    let base_calls = backend.calls;

    // 1. Whitespace only -> zero rebuilds, zero embedding calls
    let mut v_ws = v0.clone();
    v_ws.extend_from_slice(b"\n   \n");
    let s_ws = coord
        .apply_file_change("src/a.rs", Some(v_ws), false, &mut backend, None)
        .unwrap();
    assert_eq!(s_ws.change_class, ChangeClass::WhitespaceOrFormattingOnly);
    assert_eq!(s_ws.e1_reembedded_units, 0);
    assert!(!s_ws.chrysalis_updated);
    assert_eq!(backend.calls, base_calls);

    // 2. Private body edit preserving signature & doc -> 0 E1 calls!
    let v_body = b"pub fn untouched() -> i32 { 1 }\n\n/// Kept signature and doc.\npub fn target_fn(x: i32) -> i32 {\n    let local = x * 2;\n    local + 9\n}\n".to_vec();
    let s_body = coord
        .apply_file_change("src/a.rs", Some(v_body), false, &mut backend, None)
        .unwrap();
    assert_eq!(s_body.change_class, ChangeClass::PrivateBodyOnly);
    assert_eq!(s_body.e1_reembedded_units, 0);
    assert_eq!(backend.calls, base_calls);

    // 3. Signature edit -> updates Chrysalis, GENESIS, E1, Pharos & preserves full cold parity!
    let v_sig = b"pub fn untouched() -> i32 { 1 }\n\n/// Kept signature and doc.\npub fn target_fn(x: i32, y: i32) -> i32 {\n    x + y\n}\n".to_vec();
    let s_sig = coord
        .apply_file_change("src/a.rs", Some(v_sig), false, &mut backend, None)
        .unwrap();
    assert_eq!(s_sig.change_class, ChangeClass::SignatureChange);
    assert!(s_sig.chrysalis_updated && s_sig.genesis_updated && s_sig.pharos_updated);
    assert!(s_sig.e1_reembedded_units > 0);

    let parity = verify_full_reconstruction_parity(&mut coord, &backend, &["target_fn", "untouched"]).unwrap();
    assert!(parity.equivalent, "parity mismatch: {:?}", parity.detail);
}

#[test]
fn gate_g09_07_consistency_policies_and_acl() {
    let dir = tempdir().unwrap();
    let mut backend = DeterministicEmbedBackend::new(256, true);
    let mut coord = GenerationCoordinator::initialize_empty(
        dir.path().join("pub"),
        WorktreeId("wt-g7".into()),
        "repo-g7",
        128,
    )
    .unwrap();
    coord
        .apply_file_change("src/public.rs", Some(b"pub fn pub_ok() {}".to_vec()), false, &mut backend, None)
        .unwrap();
    let c1 = coord.publish_coherent_cohort(PublicationFaultPoint::None).unwrap();
    coord.pin_cohort(c1.cohort_id);

    let mut revoked = BTreeSet::new();
    revoked.insert("src/public.rs".into());
    coord.update_permission_acl(revoked, None);
    let _c2 = coord.publish_coherent_cohort(PublicationFaultPoint::None).unwrap();

    assert!(coord.resolve_query_view(ConsistencyPolicy::StrictCurrent).admissible);
    assert!(coord.resolve_query_view(ConsistencyPolicy::PinnedRevision(c1.cohort_id)).admissible);
    // c1 is pinned (retained), while c2 is unpinned (< 99) so c2 retires cleanly
    assert_eq!(coord.retire_unpinned_before(99), 1);
    assert!(coord.resolve_query_view(ConsistencyPolicy::PinnedRevision(c1.cohort_id)).admissible);
    assert!(coord.acl_revoked_paths.contains("src/public.rs"));
}

#[test]
fn gate_g09_08_all_15_failure_recovery_classes_pass() {
    let rep = run_all_15_failure_rehearsals().unwrap();
    assert_eq!(rep.total_classes, 15);
    assert_eq!(rep.failed_classes, 0, "failed classes: {:?}", rep.outcomes);
}

#[test]
fn gate_g09_09_volume_identity_mismatch_quarantine() {
    let dir = tempdir().unwrap();
    let mut sup = MaintenanceSupervisor::open(dir.path().join("m"), ResourceEnvelopeConfig::default()).unwrap();
    let wt_dir = dir.path().join("drive");
    fs::create_dir_all(&wt_dir).unwrap();
    let wt_id = WorktreeId("wt-vol".into());
    let reg = WorktreeRegistration {
        root_id: "wt-vol".into(),
        root_path: wt_dir.to_string_lossy().into_owned(),
        root_volume_identity: "EXPECTED-VOL-123".into(),
        estate: "ext".into(),
        repository_id: RepositoryId("r".into()),
        repository_kind: "git".into(),
        repository_anchor: wt_dir.to_string_lossy().into_owned(),
        repository_name: "r".into(),
        worktree_id: wt_id.clone(),
        worktree_path: wt_dir.to_string_lossy().into_owned(),
        worktree_volume_identity: "EXPECTED-VOL-123".into(),
        is_linked_worktree: false,
    };
    sup.register_worktree(reg, false).unwrap();
    assert_eq!(sup.verify_volume_identity(&wt_id, None), RootMountState::OfflineDisconnected);
    assert_eq!(
        sup.verify_volume_identity(&wt_id, Some("WRONG-DISK-999")),
        RootMountState::VolumeMismatchQuarantined
    );
}
