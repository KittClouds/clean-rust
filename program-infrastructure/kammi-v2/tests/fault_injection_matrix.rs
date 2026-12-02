//! Phase B — Deterministic Fault-Injection & Concurrency Matrix.
//!
//! Covers:
//! 1. Crash/restart at ALL 14 deterministic execution boundaries (including before/after claim,
//!    evaluator startup, authority revalidation, Library commit, SQLite checkpoint, final
//!    disposition, and downstream release), verifying zero duplicate Library commits and exact
//!    recovery to COMPLETED.
//! 2. Two competing live controllers racing on the same run over shared SQLite WAL + persistent
//!    Library — verifying active unexpired leases are NEVER stolen and Library commits remain exact-once.
//! 3. Stale worker attempting panel open, Library commit, AND SQLite completion after lease expiry
//!    and reclaim — verifying rejection at BOTH SQLite (`FencingMismatch`) and Library (`StaleFencingToken`).
//! 4. High SQLite lock contention (8 concurrent controller threads on one WAL file).
//! 5. Storage exhaustion (`set_simulate_disk_full`) -> clean rollback + `FailedTerminal` (`StoragePersistenceFailure`).
//! 6. Filesystem unwritable path errors + corrupted SQLite header + corrupted task state + corrupted Library JSON.
//! 7. Real local HTTP/1.1 Library unavailable (`503`), connection drop, malformed JSON body, and
//!    permanent outage -> bounded repair exhaustion -> `FailedTerminal` (NEVER `BlockedExternal`).

use kammi_v2::broker::{AuthorityBroker, AuthorityError, LibrarySubstrate, PersistentMockLibrary};
use kammi_v2::contracts::ResearchContract;
use kammi_v2::controller::{
    seed_synthetic_e012_library, ControllerError, CrashPoint, ExecutionController,
    SyntheticE012EvaluationRunner,
};
use kammi_v2::evaluator::{EvaluatorHost, EvaluatorRuntime, SyntheticEvaluatorRuntime};
use kammi_v2::http_library::LocalHttpLibraryServer;
use kammi_v2::model::{DispositionStatus, FaultClass, RunState};
use kammi_v2::repair::{RepairController, StandardEngineeringRepairAgent};
use kammi_v2::store::{ExecutionStore, StoreError};
use std::collections::BTreeSet;
use std::fs;
use std::sync::Arc;
use std::thread;
use std::time::Duration;
use tempfile::TempDir;

fn build_host(contract: &ResearchContract, large_stalled: bool) -> Arc<EvaluatorHost> {
    let mut host = EvaluatorHost::new();
    for ev in &contract.evaluators {
        let rt: Arc<dyn EvaluatorRuntime> = if ev.evaluator_id == "large" && large_stalled {
            Arc::new(SyntheticEvaluatorRuntime::initially_stalled(&ev.binary_sha256))
        } else {
            Arc::new(SyntheticEvaluatorRuntime::healthy(&ev.binary_sha256))
        };
        host.register(ev.clone(), rt);
    }
    Arc::new(host)
}

#[test]
fn crash_and_restart_at_every_lifecycle_boundary_preserves_exact_once_semantics() {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let boundaries: Vec<(&str, CrashPoint)> = vec![
        ("before_claim_admission", CrashPoint::BeforeTaskClaim("admission_barrier".into())),
        ("after_claim_admission", CrashPoint::AfterTaskClaim("admission_barrier".into())),
        ("before_eval_start_large", CrashPoint::BeforeEvaluatorStartup("large".into())),
        ("after_eval_start_large", CrashPoint::AfterEvaluatorStartup("large".into())),
        ("before_auth_reval", CrashPoint::BeforeAuthorityRevalidation),
        ("after_auth_reval", CrashPoint::AfterAuthorityRevalidation),
        ("before_lib_commit_eval", CrashPoint::BeforeLibraryCommit("protected_eval_result".into())),
        (
            "after_lib_commit_eval_before_checkpoint",
            CrashPoint::AfterLibraryCommitBeforeCheckpoint("execute_protected_evaluation".into()),
        ),
        (
            "after_sqlite_checkpoint_eval",
            CrashPoint::AfterSqliteCheckpoint("execute_protected_evaluation".into()),
        ),
        ("before_final_disposition", CrashPoint::BeforeFinalDisposition),
        (
            "after_lib_commit_disp_before_checkpoint",
            CrashPoint::AfterLibraryCommitBeforeCheckpoint("publish_disposition_and_release".into()),
        ),
        (
            "after_final_disp_before_complete",
            CrashPoint::AfterFinalDispositionBeforeComplete,
        ),
        ("before_downstream_release", CrashPoint::BeforeDownstreamRelease),
        ("after_downstream_release", CrashPoint::AfterDownstreamRelease),
    ];

    for (label, cp) in boundaries {
        let tmp = TempDir::new().unwrap();
        let db_path = tmp.path().join(format!("{label}.sqlite"));
        let lib_path = tmp.path().join(format!("{label}-lib.json"));
        let run_id = format!("fault-boundary-{label}");

        let lib1 = Arc::new(PersistentMockLibrary::open_file(&lib_path).unwrap());
        seed_synthetic_e012_library(&lib1, &contract, 0);
        let store1 = ExecutionStore::open(&db_path).unwrap();
        let broker1 = Arc::new(AuthorityBroker::new(
            lib1.clone() as Arc<dyn LibrarySubstrate>,
            "phase-b-secret",
        ));
        let host1 = build_host(&contract, false);
        let repair1 = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
        let runner1 = Arc::new(SyntheticE012EvaluationRunner::new());

        let ctrl1 = ExecutionController::new(store1.clone(), host1, broker1, repair1, runner1)
            .with_crash_point(cp.clone());
        ctrl1.admit_contract(&run_id, &contract).unwrap();
        let err = ctrl1.drive_run(&run_id, &contract).unwrap_err();
        assert!(
            matches!(err, ControllerError::SimulatedCrash(_)),
            "boundary '{label}' should have crashed, got {err:?}"
        );

        // Special verification for AfterLibraryCommitBeforeCheckpoint:
        // External Library already durably recorded the commit while SQLite still lacks the
        // idempotency checkpoint row!
        if label == "after_lib_commit_eval_before_checkpoint" {
            assert_eq!(lib1.journal_events().len(), 1);
            assert!(
                store1
                    .lookup_commit(&run_id, "protected_eval_result")
                    .unwrap()
                    .is_none(),
                "SQLite commit row must be absent right after pre-checkpoint crash"
            );
        }

        // Fresh process/controller restart on the exact same durable SQLite + Library files.
        let store2 = ExecutionStore::open(&db_path).unwrap();
        let lib2 = Arc::new(PersistentMockLibrary::open_file(&lib_path).unwrap());
        let broker2 = Arc::new(AuthorityBroker::new(
            lib2.clone() as Arc<dyn LibrarySubstrate>,
            "phase-b-secret",
        ));
        let host2 = build_host(&contract, false);
        let repair2 = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
        let runner2 = Arc::new(SyntheticE012EvaluationRunner::new());
        let ctrl2 = ExecutionController::new(store2.clone(), host2, broker2, repair2, runner2);

        let final_run = ctrl2
            .drive_run_with_recovery(&run_id, &contract, Some(&ctrl1.controller_id))
            .unwrap_or_else(|e| panic!("boundary '{label}' failed recovery: {e:?}"));

        assert_eq!(
            final_run.state,
            RunState::Completed,
            "boundary '{label}' did not converge to COMPLETED"
        );
        let journal = lib2.journal_events();
        assert_eq!(
            journal.len(),
            2,
            "boundary '{label}' produced {} Library commits instead of 2",
            journal.len()
        );
        let req_ids: BTreeSet<&str> = journal.iter().map(|e| e.request_id.as_str()).collect();
        assert_eq!(req_ids.len(), 2, "boundary '{label}' had duplicate request_ids");

        if label == "after_lib_commit_eval_before_checkpoint"
            || label == "after_lib_commit_disp_before_checkpoint"
        {
            assert!(
                lib2.metrics().duplicate_commits_reconciled >= 1,
                "boundary '{label}' must prove Library-side duplicate reconciliation occurred"
            );
        }

        let disp = final_run.disposition.expect("disposition must be present");
        assert_eq!(disp.status, DispositionStatus::Accepted);
        assert_eq!(
            disp.released_downstream,
            vec!["e012_positive_control_model_run".to_string()]
        );
        assert_eq!(
            disp.withheld_downstream,
            vec!["e013_d_c_unconditional_full_bank".to_string()]
        );
    }
}

#[test]
fn two_competing_live_controllers_on_same_run_never_duplicate_commits_or_steal_active_leases() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("competing.sqlite");
    let lib_path = tmp.path().join("competing-lib.json");
    let contract = ResearchContract::synthetic_e012_first_cell();
    let run_id = "competing-run-001";

    let lib = Arc::new(PersistentMockLibrary::open_file(&lib_path).unwrap());
    seed_synthetic_e012_library(&lib, &contract, 0);

    let init_store = ExecutionStore::open(&db_path).unwrap();
    let plan = contract.compile().unwrap();
    init_store.create_run(run_id, &plan, "admitter").unwrap();

    // Launch two independent controllers with separate SQLite connections concurrently on the SAME run.
    let mut handles = Vec::new();
    for idx in 0..2 {
        let db = db_path.clone();
        let lib_c = Arc::clone(&lib);
        let contract_c = contract.clone();
        handles.push(thread::spawn(move || {
            let store = ExecutionStore::open(&db).unwrap();
            let host = build_host(&contract_c, false);
            let broker = Arc::new(AuthorityBroker::new(
                lib_c as Arc<dyn LibrarySubstrate>,
                "competing-secret",
            ));
            let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
            let runner = Arc::new(SyntheticE012EvaluationRunner::new());
            let ctrl = ExecutionController::new(store, host, broker, repair, runner)
                .with_lease_ttl_ms(10_000);
            let run = ctrl
                .drive_run(run_id, &contract_c)
                .unwrap_or_else(|e| panic!("controller {idx} failed: {e:?}"));
            run.state
        }));
    }

    for h in handles {
        assert_eq!(h.join().unwrap(), RunState::Completed);
    }

    // Zero duplicate commits in Library journal!
    assert_eq!(lib.journal_events().len(), 2);

    // Zero CRASH_RECOVERY_RECLAIMED events because neither controller died and lease TTL was 10s!
    let events = init_store.list_events(run_id).unwrap();
    assert!(
        !events.iter().any(|e| e.event_type == "CRASH_RECOVERY_RECLAIMED"),
        "healthy live controller leases must NEVER be reclaimed by a competing controller"
    );
}

#[test]
fn stale_worker_after_lease_reclaim_is_rejected_at_both_sqlite_and_library_boundaries() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("stale-worker.sqlite");
    let contract = ResearchContract::synthetic_e012_first_cell();
    let run_id = "stale-fence-run";

    let lib = Arc::new(PersistentMockLibrary::in_memory());
    seed_synthetic_e012_library(&lib, &contract, 0);
    let broker = Arc::new(AuthorityBroker::new(
        lib.clone() as Arc<dyn LibrarySubstrate>,
        "fence-secret",
    ));
    let store = ExecutionStore::open(&db_path).unwrap();
    let plan = contract.compile().unwrap();
    store.create_run(run_id, &plan, "init").unwrap();

    // Advance verify_frozen_contract -> acquire with short 40ms TTL by Worker 1.
    let task_key = "verify_frozen_contract";
    let fence_scope = ExecutionController::fence_scope_for(run_id, task_key);
    let lease1 = store
        .acquire_task_lease(run_id, task_key, "worker-1-stale", 40)
        .unwrap();
    assert_eq!(lease1.fencing_token, 1);

    let cap1 = broker
        .mint_capability(
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &contract.stage_id,
            "execute",
            &contract.grant_id,
            &fence_scope,
            lease1.fencing_token,
            &contract.allowed_panel_ids,
            &contract.required_approvals,
            contract.frozen_bindings.clone(),
            60_000,
        )
        .unwrap();

    // Wait for Worker 1's lease to genuinely expire, then Worker 2 reclaims it and advances fence!
    thread::sleep(Duration::from_millis(65));
    let reclaimed = store
        .recover_expired_leases(run_id, "worker-2-fresh", None)
        .unwrap();
    assert_eq!(reclaimed, vec![task_key.to_string()]);
    let lease2 = store
        .acquire_task_lease(run_id, task_key, "worker-2-fresh", 10_000)
        .unwrap();
    assert!(lease2.fencing_token > lease1.fencing_token);

    let cap2 = broker
        .mint_capability(
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &contract.stage_id,
            "execute",
            &contract.grant_id,
            &fence_scope,
            lease2.fencing_token,
            &contract.allowed_panel_ids,
            &contract.required_approvals,
            contract.frozen_bindings.clone(),
            60_000,
        )
        .unwrap();

    // Now stale Worker 1 wakes up and tries EVERY side effect:
    // 1. Opening a panel at the Library boundary -> StaleFencingToken!
    let first_panel = contract.allowed_panel_ids.iter().next().unwrap();
    assert!(matches!(
        broker.open_panel(
            &cap1,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &fence_scope,
            first_panel,
        ),
        Err(AuthorityError::StaleFencingToken { .. })
    ));

    // 2. Committing evidence to the Library boundary -> StaleFencingToken!
    assert!(matches!(
        broker.commit_protected_result(
            &cap1,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &fence_scope,
            "stale-req-1",
            "protected_eval",
            b"stale-payload",
            &[],
        ),
        Err(AuthorityError::StaleFencingToken { .. })
    ));

    // 3. Completing task in SQLite -> FencingMismatch!
    assert!(matches!(
        store.complete_task(&lease1, &serde_json::json!({"stale": true})),
        Err(StoreError::FencingMismatch { .. })
    ));

    // 4. Fresh Worker 2 succeeds cleanly at both Library and SQLite!
    broker
        .commit_protected_result(
            &cap2,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &fence_scope,
            "fresh-req-1",
            "protected_eval",
            b"fresh-payload",
            &[],
        )
        .unwrap();
    store
        .complete_task(&lease2, &serde_json::json!({"fresh": true}))
        .unwrap();
    assert_eq!(lib.journal_events().len(), 1);
    assert!(lib.metrics().stale_fence_rejections >= 2);
}

#[test]
fn sqlite_contention_under_eight_concurrent_writers_completes_all_runs_cleanly() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("contention.sqlite");
    let contract = ResearchContract::synthetic_e012_first_cell();

    // Initialize schema once so WAL mode is cleanly established before concurrent opens.
    let _init = ExecutionStore::open(&db_path).unwrap();

    let mut handles = Vec::new();
    for i in 0..8 {
        let db = db_path.clone();
        let c = contract.clone();
        handles.push(thread::spawn(move || {
            let store = ExecutionStore::open(&db).unwrap();
            let lib = Arc::new(PersistentMockLibrary::in_memory());
            seed_synthetic_e012_library(&lib, &c, 0);
            let host = build_host(&c, false);
            let broker = Arc::new(AuthorityBroker::new(
                lib.clone() as Arc<dyn LibrarySubstrate>,
                "contention-secret",
            ));
            let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
            let runner = Arc::new(SyntheticE012EvaluationRunner::new());
            let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner);
            let run_id = format!("contention-run-{i}");
            ctrl.admit_contract(&run_id, &c).unwrap();
            let run = ctrl.drive_run(&run_id, &c).unwrap();
            (run.state, lib.journal_events().len(), store.metrics())
        }));
    }

    for (idx, h) in handles.into_iter().enumerate() {
        let (state, commits, metrics) = h.join().unwrap();
        assert_eq!(state, RunState::Completed, "worker {idx} did not complete");
        assert_eq!(commits, 2, "worker {idx} wrong commit count");
        assert!(metrics.total_transactions > 0);
    }
}

#[test]
fn storage_exhaustion_rolls_back_library_journal_and_terminates_as_failed_terminal() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("diskfull.sqlite");
    let lib_path = tmp.path().join("diskfull-lib.json");
    let contract = ResearchContract::synthetic_e012_first_cell();

    let lib = Arc::new(PersistentMockLibrary::open_file(&lib_path).unwrap());
    seed_synthetic_e012_library(&lib, &contract, 0);
    lib.set_simulate_disk_full(true);

    let store = ExecutionStore::open(&db_path).unwrap();
    let host = build_host(&contract, false);
    let broker = Arc::new(AuthorityBroker::new(
        lib.clone() as Arc<dyn LibrarySubstrate>,
        "diskfull-secret",
    ));
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());
    let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner);

    ctrl.admit_contract("run-diskfull", &contract).unwrap();
    let run = ctrl.drive_run("run-diskfull", &contract).unwrap();
    assert_eq!(run.state, RunState::FailedTerminal);
    assert!(run.blocker.is_none());
    assert_eq!(
        run.last_fault.expect("must record fault").class,
        FaultClass::StoragePersistenceFailure
    );
    assert_eq!(
        lib.journal_events().len(),
        0,
        "in-memory Library journal must roll back when disk persistence fails"
    );
}

#[test]
fn filesystem_errors_and_corrupted_operational_state_fail_cleanly_without_silent_completion() {
    let tmp = TempDir::new().unwrap();

    // 1. Unwritable / invalid parent path (file used as directory) -> clean Err, no panic.
    let blocker_file = tmp.path().join("not-a-dir");
    fs::write(&blocker_file, b"occupy").unwrap();
    let bad_db = blocker_file.join("nested.sqlite");
    assert!(ExecutionStore::open(&bad_db).is_err());

    // 2. Corrupted SQLite file bytes -> clean StoreError::Sqlite.
    let corrupt_db = tmp.path().join("corrupt.sqlite");
    fs::write(&corrupt_db, b"THIS_IS_NOT_A_VALID_SQLITE_3_HEADER_PAYLOAD_0000000000").unwrap();
    assert!(ExecutionStore::open(&corrupt_db).is_err());

    // 3. Corrupted Library JSON file -> clean IO error.
    let corrupt_lib = tmp.path().join("corrupt-lib.json");
    fs::write(&corrupt_lib, b"{not valid json!!!").unwrap();
    assert!(PersistentMockLibrary::open_file(&corrupt_lib).is_err());

    // 4. Corrupted persisted task state value inside SQLite -> clean InvalidPersistedValue error.
    let valid_db = tmp.path().join("corrupt-state.sqlite");
    let store = ExecutionStore::open(&valid_db).unwrap();
    let contract = ResearchContract::synthetic_e012_first_cell();
    store
        .create_run("run-corrupt-row", &contract.compile().unwrap(), "init")
        .unwrap();
    // Corrupt state directly via a separate rusqlite connection.
    {
        let conn = rusqlite::Connection::open(&valid_db).unwrap();
        conn.execute(
            "UPDATE tasks SET state = 'BOGUS_CORRUPT_STATE' WHERE run_id = 'run-corrupt-row' AND task_key = 'verify_frozen_contract'",
            [],
        )
        .unwrap();
    }
    assert!(matches!(
        store.list_tasks("run-corrupt-row"),
        Err(StoreError::InvalidPersistedValue(_))
    ));
}

#[test]
fn http_library_503_connection_drop_malformed_body_and_permanent_outage_are_handled_correctly() {
    let contract = ResearchContract::synthetic_e012_first_cell();

    // Case 1: Transient HTTP 503 + connection drop recover cleanly through bounded repair!
    {
        let srv = LocalHttpLibraryServer::start_in_memory("actor-tok-b1", "master-tok-b1").unwrap();
        seed_synthetic_e012_library(srv.backing(), &contract, 0);
        srv.inject_http_503(1);
        let client = Arc::new(srv.client());
        let broker = Arc::new(AuthorityBroker::new(
            client.clone() as Arc<dyn LibrarySubstrate>,
            "http-b-secret",
        ));
        let host = build_host(&contract, false);
        let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
        let runner = Arc::new(SyntheticE012EvaluationRunner::new());
        let store = ExecutionStore::open_in_memory().unwrap();
        let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner);

        ctrl.admit_contract("http-503-recover", &contract).unwrap();
        let run = ctrl.drive_run("http-503-recover", &contract).unwrap();
        assert_eq!(run.state, RunState::Completed);
        assert_eq!(srv.backing().journal_events().len(), 2);
        let auth = store
            .get_task("http-503-recover", "bind_authority_relay")
            .unwrap();
        assert_eq!(auth.repair_count, 1);

        // Also test connection drop and malformed response directly at client boundary.
        srv.inject_connection_drop(1);
        assert!(matches!(
            client.check_health(),
            Err(AuthorityError::RelayUnavailable(_))
        ));
        srv.inject_malformed_body(1);
        assert!(matches!(
            client.check_health(),
            Err(AuthorityError::MalformedResponse(_))
        ));
        // Next health check succeeds once fault counter reaches 0.
        assert!(client.check_health().is_ok());
    }

    // Case 2: Permanent Library outage (server shut down) -> bounded repair exhausts -> FailedTerminal
    // (NEVER misclassified as BLOCKED_EXTERNAL!).
    {
        let srv = LocalHttpLibraryServer::start_in_memory("actor-tok-b2", "master-tok-b2").unwrap();
        let client = Arc::new(srv.client());
        drop(srv); // Server completely dead!

        let broker = Arc::new(AuthorityBroker::new(
            client as Arc<dyn LibrarySubstrate>,
            "http-b-secret",
        ));
        let host = build_host(&contract, false);
        let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
        let runner = Arc::new(SyntheticE012EvaluationRunner::new());
        let store = ExecutionStore::open_in_memory().unwrap();
        let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner);

        ctrl.admit_contract("http-dead-outage", &contract).unwrap();
        let run = ctrl.drive_run("http-dead-outage", &contract).unwrap();
        assert_eq!(
            run.state,
            RunState::FailedTerminal,
            "permanent relay outage exhausting repair budget must be FailedTerminal, NOT BlockedExternal"
        );
        assert!(run.blocker.is_none());
        assert_eq!(
            run.last_fault.expect("fault recorded").class,
            FaultClass::RepairBudgetExhausted
        );
    }
}
