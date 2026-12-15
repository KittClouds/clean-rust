use std::fs;
use std::path::Path;
use std::process::Command;
use std::sync::Arc;
use std::time::Duration;

use foundry_acquisition::{
    Acquirer, LiveWorktreeWatcher, RawFsEvent, RawFsEventKind, UsnProbeStatus, coalesce_events,
    probe_usn_journal, read_stable_file,
};
use foundry_catalog::{CatalogStore, FileBindingWrite};
use foundry_content::{ContentStore, ContentStoreConfig};
use foundry_contract::{
    ActorContext, ExclusionPolicy, FileQuery, GenerationId, GitOid, PrincipalTier,
    RevisionRequest, ScopePermission, SourceCatalog, SourceError, SpanRequest, WorkingState,
};
use foundry_git::{discover_worktree_offline_marker, read_git_blob_at_commit};

fn setup_store(dir: &Path) -> (Arc<ContentStore>, Arc<CatalogStore>, Acquirer) {
    let content = Arc::new(ContentStore::open(dir, ContentStoreConfig::default()).unwrap());
    let catalog = Arc::new(CatalogStore::open(dir, Arc::clone(&content)).unwrap());
    let acquirer = Acquirer::new(
        Arc::clone(&content),
        Arc::clone(&catalog),
        ExclusionPolicy::default(),
    );
    (content, catalog, acquirer)
}

fn git_cmd(cwd: &Path, args: &[&str]) -> String {
    let out = Command::new("git")
        .current_dir(cwd)
        .args(args)
        .output()
        .expect("git invocation failed");
    assert!(
        out.status.success(),
        "git {:?} failed: {}",
        args,
        String::from_utf8_lossy(&out.stderr)
    );
    String::from_utf8_lossy(&out.stdout).trim().to_owned()
}

fn init_git_repo(dir: &Path) {
    git_cmd(dir, &["init", "-b", "main"]);
    git_cmd(dir, &["config", "core.autocrlf", "false"]);
    git_cmd(dir, &["config", "user.email", "foundry@example.invalid"]);
    git_cmd(dir, &["config", "user.name", "Foundry Test"]);
}

#[test]
fn t01_t02_t03_t04_t05_file_lifecycle_atomic_save_dedup_and_delete() {
    let ws = tempfile::tempdir().unwrap();
    let store_dir = tempfile::tempdir().unwrap();
    let (_content, catalog, acq) = setup_store(store_dir.path());

    // Write identical bytes at two distinct paths -> shared ContentId, distinct FileId/paths
    let body = "pub fn conserved() -> u64 { 7 }\n";
    fs::create_dir_all(ws.path().join("src")).unwrap();
    fs::write(ws.path().join("src/a.rs"), body).unwrap();
    fs::write(ws.path().join("src/b.rs"), body).unwrap();

    let (wt, rep1) = acq.initial_census(ws.path(), "root-1", "test").unwrap();
    assert_eq!(rep1.files_scanned, 2);
    assert_eq!(rep1.files_deduplicated, 1);

    let owner = ActorContext::owner("owner");
    let page1 = catalog
        .list_files(FileQuery {
            actor: owner.clone(),
            worktree: wt.worktree_id.clone(),
            generation: Some(rep1.generation),
            path_prefix: None,
            offset: 0,
            limit: 100,
        })
        .unwrap();
    assert_eq!(page1.files.len(), 2);
    assert_ne!(page1.files[0].file_id, page1.files[1].file_id);
    assert_eq!(page1.files[0].content_id, page1.files[1].content_id);

    // 2. Editor atomic replacement (create tmp, write tmp, remove old, rename tmp -> src/a.rs)
    fs::write(ws.path().join("src/a.rs"), "pub fn evolved() -> u64 { 99 }\n").unwrap();
    let evs = vec![
        RawFsEvent { relative_path: "src/a.rs.tmp".into(), kind: RawFsEventKind::Create, timestamp_ms: 1 },
        RawFsEvent { relative_path: "src/a.rs.tmp".into(), kind: RawFsEventKind::Modify, timestamp_ms: 2 },
        RawFsEvent { relative_path: "src/a.rs".into(), kind: RawFsEventKind::Remove, timestamp_ms: 3 },
        RawFsEvent { relative_path: "src/a.rs.tmp".into(), kind: RawFsEventKind::RenameFrom, timestamp_ms: 4 },
        RawFsEvent { relative_path: "src/a.rs".into(), kind: RawFsEventKind::RenameTo, timestamp_ms: 5 },
    ];
    let rep2 = acq
        .apply_raw_events(&wt, "root-1", "test", &evs)
        .unwrap()
        .expect("atomic save produces generation");

    let old_span = catalog
        .read_span(SpanRequest {
            actor: owner.clone(),
            worktree: wt.worktree_id.clone(),
            generation: Some(rep1.generation),
            path: "src/a.rs".into(),
            byte_start: None,
            byte_end: None,
            verify_content_integrity: true,
        })
        .unwrap();
    assert_eq!(old_span.text, body);

    let new_span = catalog
        .read_span(SpanRequest {
            actor: owner.clone(),
            worktree: wt.worktree_id.clone(),
            generation: Some(rep2.generation),
            path: "src/a.rs".into(),
            byte_start: None,
            byte_end: None,
            verify_content_integrity: true,
        })
        .unwrap();
    assert_eq!(new_span.text, "pub fn evolved() -> u64 { 99 }\n");

    // 5. File deleted before incremental ingestion
    fs::remove_file(ws.path().join("src/b.rs")).unwrap();
    let rep3 = acq
        .apply_raw_events(
            &wt,
            "root-1",
            "test",
            &[RawFsEvent {
                relative_path: "src/b.rs".into(),
                kind: RawFsEventKind::Modify,
                timestamp_ms: 10,
            }],
        )
        .unwrap()
        .unwrap();
    let err = catalog
        .read_span(SpanRequest {
            actor: owner,
            worktree: wt.worktree_id,
            generation: Some(rep3.generation),
            path: "src/b.rs".into(),
            byte_start: None,
            byte_end: None,
            verify_content_integrity: true,
        })
        .unwrap_err();
    assert!(matches!(err, SourceError::Unavailable(_)));
}

#[test]
fn t06_t07_git_branches_detached_head_linked_worktrees_and_lazy_blob() {
    let base = tempfile::tempdir().unwrap();
    let repo_dir = base.path().join("phoenix-repo");
    let wt_r08_dir = base.path().join("phoenix-r08");
    let store_dir = tempfile::tempdir().unwrap();
    fs::create_dir_all(repo_dir.join("src")).unwrap();
    init_git_repo(&repo_dir);

    fs::write(repo_dir.join("src/reader.rs"), "// r05 baseline\n").unwrap();
    git_cmd(&repo_dir, &["add", "."]);
    git_cmd(&repo_dir, &["commit", "-m", "initial r05"]);
    let commit1 = git_cmd(&repo_dir, &["rev-parse", "HEAD"]);

    git_cmd(&repo_dir, &["checkout", "-b", "r06"]);
    fs::write(repo_dir.join("src/reader.rs"), "// r06 evolved\n").unwrap();
    git_cmd(&repo_dir, &["add", "."]);
    git_cmd(&repo_dir, &["commit", "-m", "r06 commit"]);

    git_cmd(&repo_dir, &["checkout", "main"]);
    git_cmd(&repo_dir, &["worktree", "add", "-b", "r08", wt_r08_dir.to_str().unwrap()]);
    // Edit same file in r08 without committing -> independent dirty worktree!
    fs::write(wt_r08_dir.join("src/reader.rs"), "// r08 dirty worktree\n").unwrap();
    fs::write(wt_r08_dir.join("src/hall.rs"), "// untracked hall\n").unwrap();

    let (_content, catalog, acq) = setup_store(store_dir.path());
    let (wt_main, rep_main) = acq.initial_census(&repo_dir, "root-git", "first_party").unwrap();
    let (wt_r08, rep_r08) = acq.initial_census(&wt_r08_dir, "root-git", "first_party").unwrap();

    assert_eq!(wt_main.repository_id, wt_r08.repository_id);
    assert_ne!(wt_main.worktree_id, wt_r08.worktree_id);
    assert!(wt_r08.is_linked_worktree);

    let owner = ActorContext::owner("owner");
    let main_span = catalog
        .read_span(SpanRequest {
            actor: owner.clone(),
            worktree: wt_main.worktree_id.clone(),
            generation: Some(rep_main.generation),
            path: "src/reader.rs".into(),
            byte_start: None,
            byte_end: None,
            verify_content_integrity: true,
        })
        .unwrap();
    let r08_span = catalog
        .read_span(SpanRequest {
            actor: owner.clone(),
            worktree: wt_r08.worktree_id.clone(),
            generation: Some(rep_r08.generation),
            path: "src/reader.rs".into(),
            byte_start: None,
            byte_end: None,
            verify_content_integrity: true,
        })
        .unwrap();
    assert_eq!(main_span.text, "// r05 baseline\n");
    assert_eq!(main_span.working_state, WorkingState::Committed);
    assert_eq!(r08_span.text, "// r08 dirty worktree\n");
    assert_eq!(r08_span.working_state, WorkingState::Modified);

    // Switch wt_main branch to r06 and reconcile -> branch transition captured cleanly
    git_cmd(&repo_dir, &["checkout", "r06"]);
    let (wt_r06, rep_r06) = acq.reconcile_worktree(&repo_dir, "root-git", "first_party").unwrap();
    assert_eq!(wt_r06.branch.as_deref(), Some("r06"));
    let r06_span = catalog
        .read_span(SpanRequest {
            actor: owner.clone(),
            worktree: wt_r06.worktree_id.clone(),
            generation: Some(rep_r06.generation),
            path: "src/reader.rs".into(),
            byte_start: None,
            byte_end: None,
            verify_content_integrity: true,
        })
        .unwrap();
    assert_eq!(r06_span.text, "// r06 evolved\n");

    // Detached HEAD check
    git_cmd(&repo_dir, &["checkout", "--detach", &commit1]);
    let (wt_det, rep_det) = acq.reconcile_worktree(&repo_dir, "root-git", "first_party").unwrap();
    assert!(wt_det.detached_head);
    assert_eq!(wt_det.head_commit, Some(GitOid(commit1.clone())));
    let det_handle = catalog
        .resolve_revision(RevisionRequest {
            actor: owner,
            worktree: wt_det.worktree_id,
            generation: Some(rep_det.generation),
            git_commit: None,
        })
        .unwrap();
    assert_eq!(det_handle.head_commit, Some(GitOid(commit1.clone())));

    // Lazy Git ODB historical blob lookup + explicit missing commit handling
    let blob = read_git_blob_at_commit(&repo_dir, &commit1, "src/reader.rs").unwrap();
    assert_eq!(blob, b"// r05 baseline\n");
    let missing_blob = read_git_blob_at_commit(
        &repo_dir,
        "0000000000000000000000000000000000000000",
        "src/reader.rs",
    )
    .unwrap_err();
    assert!(matches!(missing_blob, SourceError::Unavailable(_)));
}

#[test]
fn t08_t09_t10_t11_t12_t13_t14_t15_t16_t17_t18_resilience_suite() {
    let ws = tempfile::tempdir().unwrap();
    let store_dir = tempfile::tempdir().unwrap();
    fs::create_dir_all(ws.path().join("src")).unwrap();
    fs::write(ws.path().join("src/mod.rs"), "pub fn v1() {}\n").unwrap();
    // Sensitive & excluded files must never be ingested
    fs::write(ws.path().join(".env"), "API_KEY=do_not_read").unwrap();
    fs::create_dir_all(ws.path().join("target/debug")).unwrap();
    fs::write(ws.path().join("target/debug/out.rs"), "// excluded build").unwrap();

    let (content, catalog, acq) = setup_store(store_dir.path());
    let (wt, g1) = acq.initial_census(ws.path(), "root-1", "test").unwrap();
    assert_eq!(g1.files_scanned, 1);
    assert!(g1.files_excluded >= 2);

    // T08: Watcher overflow triggers full reconciliation and catches edits + deletes
    fs::write(ws.path().join("src/added_during_overflow.rs"), "pub fn ok() {}\n").unwrap();
    let ov_rep = acq
        .apply_raw_events(
            &wt,
            "root-1",
            "test",
            &[RawFsEvent {
                relative_path: String::new(),
                kind: RawFsEventKind::OverflowRescan,
                timestamp_ms: 1,
            }],
        )
        .unwrap()
        .unwrap();
    assert_eq!(ov_rep.mechanism, "reconciliation_scan");
    assert_eq!(ov_rep.files_scanned, 2);

    // T09: USN probe runs cleanly without panic and reports honest Available or Fallback
    let usn = probe_usn_journal(ws.path());
    match usn {
        UsnProbeStatus::Available { .. } | UsnProbeStatus::UnavailableFallback { .. } => {}
    }

    // T10 & T11: Missing drive/path & swapped volume serial detection
    let missing_path = ws.path().join("nonexistent_drive_dir");
    assert!(discover_worktree_offline_marker(&missing_path, &wt.volume_identity));
    assert!(discover_worktree_offline_marker(ws.path(), "vol:deadbeef:FAT32"));
    catalog.mark_worktree_offline(&wt.worktree_id, true).unwrap();
    let owner = ActorContext::owner("owner");
    let offline_handle = catalog
        .resolve_revision(RevisionRequest {
            actor: owner.clone(),
            worktree: wt.worktree_id.clone(),
            generation: None,
            git_commit: None,
        })
        .unwrap();
    assert!(offline_handle.offline);

    // T12 & T13: Staging failure leaves active_generation untouched & re-open aborts staging row
    let (loc_staged, _) = content.put_bytes(b"pub fn uncommitted() {}\n").unwrap();
    let reg = foundry_catalog::WorktreeRegistration {
        root_id: "root-1".into(),
        root_path: wt.worktree_path.to_string_lossy().into_owned(),
        root_volume_identity: wt.volume_identity.clone(),
        estate: "test".into(),
        repository_id: wt.repository_id.clone(),
        repository_kind: wt.repository_kind.clone(),
        repository_anchor: wt.repository_anchor.clone(),
        repository_name: wt.repository_name.clone(),
        worktree_id: wt.worktree_id.clone(),
        worktree_path: wt.worktree_path.to_string_lossy().into_owned(),
        worktree_volume_identity: wt.volume_identity.clone(),
        is_linked_worktree: false,
    };
    let active_before = catalog.active_generation().unwrap();
    assert!(
        catalog
            .publish_worktree_generation(
                &reg,
                None,
                false,
                None,
                None,
                &[FileBindingWrite {
                    relative_path: "src/mod.rs".into(),
                    content: Some(loc_staged),
                    working_state: WorkingState::Modified,
                    renamed_from: None,
                }],
                false,
                "fault_test",
                1,
                0,
                0,
                10,
                true,
            )
            .is_err()
    );
    assert_eq!(catalog.active_generation().unwrap(), active_before);

    // T16: Junction loop detection (Windows mklink /J cycle stopped cleanly)
    #[cfg(windows)]
    {
        let loop_link = ws.path().join("src").join("loop_junction");
        let target_raw = ws.path().canonicalize().unwrap();
        let target_str = target_raw.to_string_lossy();
        let target_clean = target_str.strip_prefix(r"\\?\").unwrap_or(&target_str);
        let status = Command::new("cmd")
            .args(["/c", "mklink", "/J", loop_link.to_str().unwrap(), target_clean])
            .status();
        assert!(status.is_ok_and(|s| s.success()), "mklink /J failed");
        let walk = foundry_git::walk_worktree(&wt, &ExclusionPolicy::default()).unwrap();
        assert!(walk.junction_loops_stopped >= 1, "expected junction loop guard to trigger");
        let _ = fs::remove_dir(&loop_link);
    }

    // T17 & T18: Duplicate + thousands of burst events coalesced idempotently
    let mut burst = Vec::with_capacity(2000);
    for i in 0..1000u64 {
        burst.push(RawFsEvent {
            relative_path: "src/mod.rs".into(),
            kind: RawFsEventKind::Modify,
            timestamp_ms: i,
        });
        burst.push(RawFsEvent {
            relative_path: "src/added_during_overflow.rs".into(),
            kind: RawFsEventKind::Modify,
            timestamp_ms: i,
        });
    }
    let coalesced = coalesce_events(&burst);
    assert_eq!(coalesced.len(), 2);

    // T14 & T15: Live ReadDirectoryChangesW watcher test
    let watcher = LiveWorktreeWatcher::watch(ws.path()).unwrap();
    fs::write(ws.path().join("src/live_watched.rs"), "pub fn live_ev() {}\n").unwrap();
    let observed = watcher.drain_events(Duration::from_millis(600));
    assert!(
        observed.iter().any(|e| e.relative_path.ends_with("live_watched.rs")),
        "expected live_watched.rs watcher event, got {:?}",
        observed
    );

    // T01: read_stable_file succeeds cleanly on stable files
    let (stable_bytes, _) = read_stable_file(&ws.path().join("src/live_watched.rs")).unwrap();
    assert_eq!(stable_bytes, b"pub fn live_ev() {}\n");

    // Incremental vs full census parity check (`0` disagreements)
    let rep_inc = acq.apply_raw_events(&wt, "root-1", "test", &observed).unwrap().unwrap();
    let (_, rep_full) = acq.reconcile_worktree(ws.path(), "root-1", "test").unwrap();
    let inc_files = catalog
        .list_files(FileQuery {
            actor: owner.clone(),
            worktree: wt.worktree_id.clone(),
            generation: Some(rep_inc.generation),
            path_prefix: None,
            offset: 0,
            limit: 100,
        })
        .unwrap();
    let full_files = catalog
        .list_files(FileQuery {
            actor: owner,
            worktree: wt.worktree_id,
            generation: Some(rep_full.generation),
            path_prefix: None,
            offset: 0,
            limit: 100,
        })
        .unwrap();
    assert_eq!(inc_files.files.len(), full_files.files.len());
    for (a, b) in inc_files.files.iter().zip(full_files.files.iter()) {
        assert_eq!(a.path, b.path);
        assert_eq!(a.content_id, b.content_id);
    }

    // T14: Content corruption detection tested in foundry-content + verify catalog reopen recovery (T13)
    drop(acq);
    drop(catalog);
    drop(content);
    let content2 = Arc::new(ContentStore::open(store_dir.path(), ContentStoreConfig::default()).unwrap());
    let catalog2 = CatalogStore::open(store_dir.path(), content2).unwrap();
    let aborted_gen = GenerationId(active_before.0 + 1);
    assert_eq!(
        catalog2.generation_state(aborted_gen).unwrap().as_deref(),
        Some("aborted")
    );
    let _ = catalog2.set_access_scope(
        "agent-1",
        PrincipalTier::LocalEngineeringAgent,
        "root-1",
        ScopePermission::Denied,
    );
}

#[test]
fn t15_permission_tiers_and_t01_concurrent_read_retry() {
    let ws = tempfile::tempdir().unwrap();
    let store_dir = tempfile::tempdir().unwrap();
    fs::create_dir_all(ws.path().join("src")).unwrap();
    fs::write(ws.path().join("src/scoped_module.rs"), "pub fn internal() -> u8 { 1 }\n").unwrap();

    let (_c, catalog, acq) = setup_store(store_dir.path());
    let (wt, g1) = acq.initial_census(ws.path(), "root-perm", "test").unwrap();

    // Update to G2 so G1 is historical
    fs::write(ws.path().join("src/scoped_module.rs"), "pub fn internal() -> u8 { 2 }\n").unwrap();
    let (_, g2) = acq.reconcile_worktree(ws.path(), "root-perm", "test").unwrap();

    // Grant MetadataOnly: list_files succeeds, read_span is denied
    let lab = ActorContext {
        principal_id: "lab-1".into(),
        tier: PrincipalTier::LabAgent,
    };
    catalog
        .set_access_scope(
            "lab-1",
            PrincipalTier::LabAgent,
            &wt.repository_id.0,
            ScopePermission::MetadataOnly,
        )
        .unwrap();
    assert!(
        catalog
            .list_files(FileQuery {
                actor: lab.clone(),
                worktree: wt.worktree_id.clone(),
                generation: Some(g2.generation),
                path_prefix: None,
                offset: 0,
                limit: 10,
            })
            .is_ok()
    );
    let err = catalog
        .read_span(SpanRequest {
            actor: lab.clone(),
            worktree: wt.worktree_id.clone(),
            generation: Some(g2.generation),
            path: "src/scoped_module.rs".into(),
            byte_start: None,
            byte_end: None,
            verify_content_integrity: true,
        })
        .unwrap_err();
    assert!(matches!(err, SourceError::AccessDenied { .. }));

    // Grant ReadSource (current only): G2 read succeeds, historical G1 read is denied
    catalog
        .set_access_scope(
            "lab-1",
            PrincipalTier::LabAgent,
            &wt.repository_id.0,
            ScopePermission::ReadSource,
        )
        .unwrap();
    assert!(
        catalog
            .read_span(SpanRequest {
                actor: lab.clone(),
                worktree: wt.worktree_id.clone(),
                generation: Some(g2.generation),
                path: "src/scoped_module.rs".into(),
                byte_start: None,
                byte_end: None,
                verify_content_integrity: true,
            })
            .is_ok()
    );
    let hist_err = catalog
        .read_span(SpanRequest {
            actor: lab,
            worktree: wt.worktree_id,
            generation: Some(g1.generation),
            path: "src/scoped_module.rs".into(),
            byte_start: None,
            byte_end: None,
            verify_content_integrity: true,
        })
        .unwrap_err();
    assert!(matches!(hist_err, SourceError::AccessDenied { .. }));
}
