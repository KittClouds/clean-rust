//! Phase E — End-to-End Real-Boundary Synthetic E012 Acceptance Test.
//!
//! Combines ALL hardened V2 components in a single full-stack scenario:
//! - Real SQLite WAL (`synchronous = FULL`) on disk
//! - Real local TCP HTTP/1.1 Library server (`LocalHttpLibraryServer` + `HttpLibraryClient`)
//!   backed by persistent JSON on disk, with an injected HTTP 503 relay outage
//! - Real OS child-process evaluators (`SubprocessEvaluatorRuntime` spawning `kammi-v2 mock-evaluator`)
//!   with pinned on-disk binary SHA-256:
//!   * `small` in `ColdPerCall` mode (healthy)
//!   * `large` in `WarmQualified` mode (initially stalled -> timeout kill -> bounded repair -> warm pass)
//! - Concurrent lane execution (`small`, `large`, `bind_authority_relay`)
//! - Two injected controller crashes (1: after claim of `admission_barrier`; 2: after HTTP Library
//!   commit of `execute_protected_evaluation` BEFORE SQLite checkpoint) + full restart recovery
//! - Security checks on the live HTTP server & child processes (master token 403, unauthorized 5th
//!   panel 403, stale fence 409, zero env-secret disclosure to evaluator children, clean PID teardown)
//! - Exact-once Library commits + selective downstream release.

use kammi_v2::broker::{AuthorityBroker, AuthorityError, LibrarySubstrate};
use kammi_v2::contracts::ResearchContract;
use kammi_v2::controller::{
    seed_synthetic_e012_library, ControllerError, CrashPoint, ExecutionController,
    SyntheticE012EvaluationRunner,
};
use kammi_v2::evaluator::{EvaluatorHost, InitializationContract};
use kammi_v2::http_library::LocalHttpLibraryServer;
use kammi_v2::model::{sha256_hex, DispositionStatus, RunState};
use kammi_v2::process_evaluator::SubprocessEvaluatorRuntime;
use kammi_v2::repair::{RepairController, StandardEngineeringRepairAgent};
use kammi_v2::store::ExecutionStore;
use std::collections::BTreeSet;
use std::fs;
use std::path::Path;
use std::process::Command;
use std::sync::Arc;
use tempfile::TempDir;

fn is_pid_running_windows(pid: u32) -> bool {
    let out = Command::new("tasklist")
        .args(["/FI", &format!("PID eq {pid}"), "/NH"])
        .output()
        .expect("run tasklist");
    String::from_utf8_lossy(&out.stdout).contains(&pid.to_string())
}

#[test]
fn phase_e_full_real_boundary_synthetic_e012_acceptance() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("phase-e-e012.sqlite");
    let lib_path = tmp.path().join("phase-e-library.json");
    let bin_path = Path::new(env!("CARGO_BIN_EXE_kammi-v2"));
    let real_bin_sha = sha256_hex(&fs::read(bin_path).expect("read kammi-v2 executable"));

    // Plant realistic forbidden secret environment variables in parent to prove zero disclosure.
    std::env::set_var("KAMMI_MASTER_TOKEN", "PHASE_E_MASTER_SECRET_FORBIDDEN");
    std::env::set_var("KAMMI_RELAY_SECRET", "PHASE_E_RELAY_SECRET_FORBIDDEN");

    // Customize synthetic E012 contract to pin the real executable's SHA-256 on disk.
    let mut contract = ResearchContract::synthetic_e012_first_cell();
    for ev in &mut contract.evaluators {
        ev.binary_sha256 = real_bin_sha.clone();
        ev.init_contract = if ev.evaluator_id == "small" {
            InitializationContract::ColdPerCall { max_cold_ms: 5_000 }
        } else {
            InitializationContract::WarmQualified {
                max_init_ms: 5_000,
                max_render_ms: 3_000,
                require_fresh_task_state: true,
            }
        };
    }

    let run_id = "e012-phase-e-real-boundaries-001";

    // Start real TCP HTTP/1.1 Library server backed by persistent disk file + inject 1 HTTP 503 outage!
    let srv = LocalHttpLibraryServer::start_with_file(
        &lib_path,
        "phase-e-actor-token",
        "phase-e-master-token",
    )
    .expect("start local HTTP library server");
    seed_synthetic_e012_library(srv.backing(), &contract, 0);

    // Live boundary security assertions BEFORE injecting the relay outage:
    // 1. Master token rejected with HTTP 403 MasterCredentialForbidden.
    assert_eq!(
        srv.client_with_token(srv.master_token())
            .check_health()
            .unwrap_err(),
        AuthorityError::MasterCredentialForbidden
    );
    // 2. Unauthorized 5th panel rejected directly by the HTTP Library server (HTTP 403).
    assert!(matches!(
        srv.client().open_protected_panel(
            "rdc.e012.stage5.family1.unauthorized_panel_9f72",
            &contract.worker_principal_id,
            "fence:probe",
            1,
            "phase-e-unauth-probe",
        ),
        Err(AuthorityError::PanelNotAllowed { .. })
    ));

    // Now inject 1 transient HTTP 503 outage for the controller's authority lane to repair!
    srv.inject_http_503(1);

    // Build real subprocess evaluators:
    // - `small`: real OS child (ColdPerCall, healthy)
    // - `large`: real OS child (WarmQualified, initially stalled at 250ms timeout -> killed -> repaired!)
    let small_rt = Arc::new(SubprocessEvaluatorRuntime::new(
        bin_path, false, 3_000, 3_000, false,
    ));
    let large_rt = Arc::new(SubprocessEvaluatorRuntime::new(
        bin_path, true, 250, 3_000, true,
    ));

    let mut host_builder = EvaluatorHost::new();
    for ev in &contract.evaluators {
        if ev.evaluator_id == "small" {
            host_builder.register(ev.clone(), small_rt.clone());
        } else {
            host_builder.register(ev.clone(), large_rt.clone());
        }
    }
    let host = Arc::new(host_builder);
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());

    // === PHASE 1: Controller 1 repairs real stalled subprocess + real HTTP 503 outage,
    //              then crashes right after claiming `admission_barrier`! ===
    let store1 = ExecutionStore::open(&db_path).unwrap();
    let client1 = Arc::new(srv.client());
    let broker1 = Arc::new(AuthorityBroker::new(
        client1.clone() as Arc<dyn LibrarySubstrate>,
        "phase-e-broker-key",
    ));
    let ctrl1 = ExecutionController::new(
        store1.clone(),
        host.clone(),
        broker1,
        repair.clone(),
        runner.clone(),
    )
    .with_crash_point(CrashPoint::AfterTaskClaim("admission_barrier".into()));

    ctrl1.admit_contract(run_id, &contract).unwrap();
    let err1 = ctrl1.drive_run(run_id, &contract).unwrap_err();
    assert!(matches!(err1, ControllerError::SimulatedCrash(_)));

    // Verify both real subprocess evaluators passed env audit (ZERO leaked credentials!)
    // and both repairs happened within budget!
    assert!(small_rt.env_audit_clean());
    assert!(large_rt.env_audit_clean());
    assert_eq!(
        store1.get_task(run_id, "qualify_evaluator:large").unwrap().repair_count,
        1
    );
    assert_eq!(
        store1.get_task(run_id, "bind_authority_relay").unwrap().repair_count,
        1
    );
    assert_eq!(srv.backing().journal_events().len(), 0);

    // === PHASE 2: Controller 2 restarts over fresh SQLite + HTTP client, passes admission barrier,
    //              commits protected evaluation over HTTP, then crashes BEFORE SQLite checkpoint! ===
    let store2 = ExecutionStore::open(&db_path).unwrap();
    let client2 = Arc::new(srv.client());
    let broker2 = Arc::new(AuthorityBroker::new(
        client2.clone() as Arc<dyn LibrarySubstrate>,
        "phase-e-broker-key",
    ));
    let ctrl2 = ExecutionController::new(
        store2.clone(),
        host.clone(),
        broker2,
        repair.clone(),
        runner.clone(),
    )
    .with_crash_point(CrashPoint::AfterLibraryCommitBeforeCheckpoint(
        "execute_protected_evaluation".into(),
    ));
    let err2 = ctrl2
        .drive_run_with_recovery(run_id, &contract, Some(&ctrl1.controller_id))
        .unwrap_err();
    assert!(matches!(err2, ControllerError::SimulatedCrash(_)));
    assert_eq!(
        srv.backing().journal_events().len(),
        1,
        "HTTP Library must have persisted protected eval commit before crash"
    );
    assert!(
        store2
            .lookup_commit(run_id, "protected_eval_result")
            .unwrap()
            .is_none(),
        "SQLite checkpoint must still be absent before recovery"
    );

    // === PHASE 3: Controller 3 restarts (even across a fresh HTTP Library server restart loading
    //              the SAME persisted JSON file from disk!), reconciles idempotently, publishes
    //              final disposition, and performs selective downstream release! ===
    let eval_fence_scope =
        ExecutionController::fence_scope_for(run_id, "execute_protected_evaluation");
    drop(srv); // Restart the HTTP Library server itself from persisted disk JSON!
    let srv2 = LocalHttpLibraryServer::start_with_file(
        &lib_path,
        "phase-e-actor-token",
        "phase-e-master-token",
    )
    .expect("restart local HTTP library server from persisted JSON");

    let store3 = ExecutionStore::open(&db_path).unwrap();
    let client3 = Arc::new(srv2.client());
    let broker3 = Arc::new(AuthorityBroker::new(
        client3.clone() as Arc<dyn LibrarySubstrate>,
        "phase-e-broker-key",
    ));
    let ctrl3 = ExecutionController::new(store3.clone(), host, broker3, repair, runner);

    let final_run = ctrl3
        .drive_run_with_recovery(run_id, &contract, Some(&ctrl2.controller_id))
        .unwrap();

    // === VERIFY ALL 8 PHASE E ACCEPTANCE INVARIANTS ===
    // 1. Run completed cleanly.
    assert_eq!(final_run.state, RunState::Completed);

    // 2. Exact-once Library commits across BOTH crashes AND HTTP server restart!
    let journal = srv2.backing().journal_events();
    assert_eq!(journal.len(), 2, "must have exact-once 2 commits: {journal:?}");
    let unique_reqs: BTreeSet<&str> = journal.iter().map(|e| e.request_id.as_str()).collect();
    assert_eq!(unique_reqs.len(), 2);
    assert!(
        srv2.backing().metrics().duplicate_commits_reconciled >= 1,
        "restarted HTTP Library must have reconciled duplicate protected_eval commit"
    );

    // 3. Stale fencing token from pre-crash attempt (fence=1) is STILL rejected over HTTP (409)!
    assert!(matches!(
        client3.commit_evidence_idempotent(
            "stale-late-write-after-recovery",
            "protected_eval",
            &contract.worker_principal_id,
            &eval_fence_scope,
            1,
            b"late-stale-bytes",
            &[],
        ),
        Err(AuthorityError::StaleFencingToken { .. })
    ));

    // 4. Root task never re-executed across 3 controllers.
    assert_eq!(
        store3
            .get_task(run_id, "verify_frozen_contract")
            .unwrap()
            .attempt_count,
        1
    );

    // 5. Selective downstream release verified.
    let disp = final_run.disposition.expect("final disposition recorded");
    assert_eq!(disp.status, DispositionStatus::Accepted);
    assert_eq!(disp.checks_verified, 80);
    assert!(disp.reference_passed);
    assert_eq!(
        disp.released_downstream,
        vec!["e012_positive_control_model_run".to_string()]
    );
    assert_eq!(
        disp.withheld_downstream,
        vec!["e013_d_c_unconditional_full_bank".to_string()]
    );

    // 6. Durable SQLite audit trail confirms crash recovery + ZERO illegal REPAIRING -> COMPLETED!
    let events = store3.list_events(run_id).unwrap();
    assert!(events.iter().any(|e| e.event_type == "CRASH_RECOVERY_RECLAIMED"));
    assert!(events
        .iter()
        .any(|e| e.event_type == "RUN_RECOVERED_AFTER_RESTART"));
    for ev in &events {
        if ev.event_type == "TASK_STATE_TRANSITION" {
            let from = ev.detail_json["from"].as_str().unwrap_or("");
            let to = ev.detail_json["to"].as_str().unwrap_or("");
            assert!(
                !(from == "REPAIRING" && to == "COMPLETED"),
                "illegal direct REPAIRING -> COMPLETED transition!"
            );
        }
    }

    // 7. Real TCP HTTP latency telemetry recorded.
    let stats3 = client3.latency_stats();
    assert!(stats3.requests >= 5);

    // 8. Clean OS teardown of warm large evaluator child PID!
    let warm_pid = large_rt.warm_pid().expect("warm child should still be active");
    large_rt.shutdown_warm_child();
    assert!(
        !is_pid_running_windows(warm_pid),
        "warm large evaluator pid {warm_pid} must be terminated on shutdown"
    );

    std::env::remove_var("KAMMI_MASTER_TOKEN");
    std::env::remove_var("KAMMI_RELAY_SECRET");
}
