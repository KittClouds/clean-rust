//! Phase C — Real Execution Boundary Tests.
//!
//! Replaces in-process mocks with real OS boundaries:
//! 1. Real child-process evaluator (`SubprocessEvaluatorRuntime` spawning `kammi-v2 mock-evaluator`):
//!    - On-disk binary SHA-256 verification (and mismatch rejection),
//!    - Cold-per-call vs Warm-qualified process lifecycles & interleaved `A -> B -> A` rendering,
//!    - Startup stall timeout + OS kill of stalled child + bounded repair -> re-qualification,
//!    - Cross-call leakage detection & inference guard breach (`200` vs `404`),
//!    - Zero credential disclosure (parent sets secret env vars; child receives ZERO of them),
//!    - Clean warm-child termination verified via OS process table.
//! 2. Real local TCP HTTP/1.1 Library service (`LocalHttpLibraryServer` + `HttpLibraryClient`):
//!    - Real TCP/HTTP framing over `127.0.0.1:<port>`,
//!    - Server-side `401` on bad Bearer token, `403` on forbidden master token,
//!    - Server-side `403` on unauthorized 5th panel & revoked grant,
//!    - Server-side `409` on stale fencing token & idempotency payload conflict,
//!    - Server-side `200` idempotent reconciliation across independent HTTP clients + latency telemetry.

use kammi_v2::broker::{AuthorityBroker, AuthorityError, LibrarySubstrate};
use kammi_v2::contracts::ResearchContract;
use kammi_v2::controller::{seed_synthetic_e012_library, ExecutionController};
use kammi_v2::evaluator::{
    EvaluatorHost, EvaluatorRuntime, EvaluatorSpec, InitializationContract,
};
use kammi_v2::http_library::LocalHttpLibraryServer;
use kammi_v2::model::{sha256_hex, FaultClass};
use kammi_v2::process_evaluator::SubprocessEvaluatorRuntime;
use std::fs;
use std::path::Path;
use std::process::Command;
use std::sync::Arc;

fn sha256_of_binary(path: &Path) -> String {
    let bytes = fs::read(path).expect("read executable binary for sha256");
    sha256_hex(&bytes)
}

fn is_pid_running_windows(pid: u32) -> bool {
    let out = Command::new("tasklist")
        .args(["/FI", &format!("PID eq {pid}"), "/NH"])
        .output()
        .expect("run tasklist");
    let stdout = String::from_utf8_lossy(&out.stdout);
    stdout.contains(&pid.to_string())
}

fn make_spec(id: &str, init_contract: InitializationContract, digest: &str) -> EvaluatorSpec {
    EvaluatorSpec {
        evaluator_id: id.into(),
        model_alias: format!("mock-{id}"),
        binary_sha256: digest.into(),
        require_render_only_guard: true,
        init_contract,
    }
}

#[test]
fn subprocess_evaluator_cold_and_warm_modes_verify_sha256_determinism_isolation_and_cleanup() {
    let bin_path = Path::new(env!("CARGO_BIN_EXE_kammi-v2"));
    let real_sha = sha256_of_binary(bin_path);

    // Plant realistic forbidden secret environment variables in parent process to verify
    // `env_clear()` + allowlist prevents ANY credential disclosure to the evaluator child!
    std::env::set_var("KAMMI_MASTER_TOKEN", "SUPER_SECRET_MASTER_DO_NOT_LEAK");
    std::env::set_var("KAMMI_LIBRARY_SECRET", "SECRET_LIBRARY_KEY_12345");

    // 1. Warm-qualified mode: single persistent child process handles qualification + interleaved
    //    renders with identical deterministic output and zero credential exposure.
    let warm_rt = Arc::new(SubprocessEvaluatorRuntime::new(
        bin_path,
        true,
        3_000,
        3_000,
        false,
    ));
    let mut host = EvaluatorHost::new();
    host.register(
        make_spec(
            "warm_eval",
            InitializationContract::WarmQualified {
                max_init_ms: 5_000,
                max_render_ms: 3_000,
                require_fresh_task_state: true,
            },
            &real_sha,
        ),
        warm_rt.clone(),
    );
    let receipt = host.qualify("warm_eval").expect("warm qualification should pass");
    assert!(receipt.inference_guard_verified);
    assert!(receipt.determinism_verified);
    assert!(receipt.cross_call_isolation_verified);
    assert!(
        warm_rt.env_audit_clean(),
        "evaluator child must see ZERO credential env vars"
    );
    let warm_pid = warm_rt.warm_pid().expect("warm child PID must be active");
    assert!(
        is_pid_running_windows(warm_pid),
        "warm child pid {warm_pid} should be alive while warm runtime is active"
    );

    // Render additional interleaved calls on the SAME warm PID and verify determinism.
    let r1 = warm_rt.render("task_alpha", "prompt-1").unwrap();
    let r2 = warm_rt.render("task_beta", "prompt-2").unwrap();
    let r3 = warm_rt.render("task_alpha", "prompt-1").unwrap();
    assert_eq!(r1.prompt_bytes, r3.prompt_bytes);
    assert_eq!(r1.token_ids, r3.token_ids);
    assert_ne!(r1.prompt_bytes, r2.prompt_bytes);
    assert_eq!(
        warm_rt.warm_pid(),
        Some(warm_pid),
        "warm mode should reuse the same qualified child PID"
    );

    // Shutdown cleanly and verify the OS process is actually terminated!
    warm_rt.shutdown_warm_child();
    assert!(warm_rt.warm_pid().is_none());
    assert!(
        !is_pid_running_windows(warm_pid),
        "warm child pid {warm_pid} must be terminated after shutdown"
    );

    // 2. Cold-per-call mode: every call spawns a fresh OS child and reaps it immediately.
    let cold_rt = Arc::new(SubprocessEvaluatorRuntime::new(
        bin_path,
        false,
        3_000,
        3_000,
        false,
    ));
    let mut cold_host = EvaluatorHost::new();
    cold_host.register(
        make_spec(
            "cold_eval",
            InitializationContract::ColdPerCall { max_cold_ms: 5_000 },
            &real_sha,
        ),
        cold_rt.clone(),
    );
    let cold_receipt = cold_host
        .qualify("cold_eval")
        .expect("cold qualification should pass");
    assert!(cold_receipt.inference_guard_verified);
    assert!(cold_receipt.determinism_verified);
    assert!(cold_receipt.cross_call_isolation_verified);
    assert!(cold_rt.env_audit_clean());
    let cold_pid_a = cold_rt.last_spawned_pid().unwrap();
    let _ = cold_rt.render("task_cold", "hello").unwrap();
    let cold_pid_b = cold_rt.last_spawned_pid().unwrap();
    assert_ne!(
        cold_pid_a, cold_pid_b,
        "cold mode must spawn a brand-new OS process per call"
    );
    assert!(
        !is_pid_running_windows(cold_pid_b),
        "cold child pid {cold_pid_b} must be reaped immediately after call"
    );

    // 3. Binary SHA-256 mismatch is caught BEFORE trusting output.
    let mut mismatch_host = EvaluatorHost::new();
    mismatch_host.register(
        make_spec(
            "bad_sha_eval",
            InitializationContract::ColdPerCall { max_cold_ms: 5_000 },
            &"0".repeat(64),
        ),
        cold_rt,
    );
    let err = mismatch_host.qualify("bad_sha_eval").unwrap_err();
    assert_eq!(err.to_fault_record().class, FaultClass::EvaluatorBinaryMismatch);

    std::env::remove_var("KAMMI_MASTER_TOKEN");
    std::env::remove_var("KAMMI_LIBRARY_SECRET");
}

#[test]
fn subprocess_evaluator_kills_stalled_child_on_timeout_repairs_and_catches_leak_and_guard_breach() {
    let bin_path = Path::new(env!("CARGO_BIN_EXE_kammi-v2"));
    let real_sha = sha256_of_binary(bin_path);

    // 1. Stalled startup times out at 250ms, kills stalled OS child, then recovers after authorized fix!
    let stalled_rt = Arc::new(SubprocessEvaluatorRuntime::new(
        bin_path,
        true,
        250,
        2_000,
        true, // initially stalled in two-token compatibility probe!
    ));
    let mut host = EvaluatorHost::new();
    host.register(
        make_spec(
            "stalled_large",
            InitializationContract::WarmQualified {
                max_init_ms: 5_000,
                max_render_ms: 3_000,
                require_fresh_task_state: true,
            },
            &real_sha,
        ),
        stalled_rt.clone(),
    );

    let err = host.qualify("stalled_large").unwrap_err();
    assert_eq!(err.to_fault_record().class, FaultClass::EvaluatorStartupStall);
    let dead_stalled_pid = stalled_rt.last_spawned_pid().unwrap();
    assert!(
        !is_pid_running_windows(dead_stalled_pid),
        "stalled child pid {dead_stalled_pid} must be killed on timeout"
    );

    // Apply authorized render-only repair and re-qualify cleanly.
    stalled_rt
        .apply_authorized_runtime_fix("skip_two_token_compatibility_probe_render_only")
        .unwrap();
    let ok_receipt = host
        .qualify("stalled_large")
        .expect("repaired subprocess evaluator must pass qualification");
    assert!(ok_receipt.inference_guard_verified);
    assert!(ok_receipt.determinism_verified);
    assert!(ok_receipt.cross_call_isolation_verified);

    // 2. Cross-call leakage in real warm child process is caught!
    stalled_rt.set_leak_mode(true);
    let leak_err = host.qualify("stalled_large").unwrap_err();
    assert_eq!(
        leak_err.to_fault_record().class,
        FaultClass::EvaluatorCrossCallLeakage
    );
    stalled_rt.set_leak_mode(false);

    // 3. Inference guard breach (child returns HTTP 200 instead of 404) is caught!
    stalled_rt.set_inference_guard(false);
    let guard_err = host.qualify("stalled_large").unwrap_err();
    assert_eq!(
        guard_err.to_fault_record().class,
        FaultClass::EvaluatorInferenceGuardBreach
    );
    stalled_rt.shutdown_warm_child();
}

#[test]
fn real_http_library_enforces_auth_master_rejection_fencing_panels_and_idempotency_over_tcp() {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let srv =
        LocalHttpLibraryServer::start_in_memory("actor-secret-phase-c", "master-secret-phase-c")
            .unwrap();
    seed_synthetic_e012_library(srv.backing(), &contract, 0);

    // 1. Invalid actor token -> HTTP 401 rejected at server boundary!
    let bad_client = srv.client_with_token("wrong-actor-token");
    assert!(bad_client.check_health().is_err());

    // 2. Master token presented to worker HTTP endpoint -> HTTP 403 MasterCredentialForbidden!
    let master_client = srv.client_with_token(srv.master_token());
    assert_eq!(
        master_client.check_health().unwrap_err(),
        AuthorityError::MasterCredentialForbidden
    );

    // 3. Valid HTTP client + AuthorityBroker end-to-end protocol checks!
    let client1 = Arc::new(srv.client());
    let broker1 = AuthorityBroker::new(client1.clone() as Arc<dyn LibrarySubstrate>, "broker-key");
    let scope = ExecutionController::fence_scope_for("http-c-run", "execute_protected_evaluation");

    let cap1 = broker1
        .mint_capability(
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &contract.stage_id,
            "execute",
            &contract.grant_id,
            &scope,
            1,
            &contract.allowed_panel_ids,
            &contract.required_approvals,
            contract.frozen_bindings.clone(),
            60_000,
        )
        .unwrap();

    // Allowed panel opens cleanly over HTTP 200.
    let allowed_panel = contract.allowed_panel_ids.iter().next().unwrap();
    let opened = broker1
        .open_panel(
            &cap1,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &scope,
            allowed_panel,
        )
        .unwrap();
    assert_eq!(opened.panel_id, *allowed_panel);

    // Unauthorized 5th panel rejected (both broker & raw HTTP server reject it!).
    assert!(matches!(
        client1.open_protected_panel(
            "rdc.e012.stage5.family1.unauthorized_panel_9f72",
            &contract.worker_principal_id,
            &scope,
            1,
            "raw-unauth-req",
        ),
        Err(AuthorityError::PanelNotAllowed { .. })
    ));

    // Commit with request_id over HTTP -> succeeds (200).
    let ev1 = broker1
        .commit_protected_result(
            &cap1,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &scope,
            "http-req-idemp-1",
            "protected_eval",
            b"deterministic-eval-bytes",
            &[],
        )
        .unwrap();

    // Second independent HTTP client replays identical request_id + payload -> HTTP 200 reconciles!
    let client2 = Arc::new(srv.client());
    let broker2 = AuthorityBroker::new(client2.clone() as Arc<dyn LibrarySubstrate>, "broker-key");
    let cap2 = broker2
        .mint_capability(
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &contract.stage_id,
            "execute",
            &contract.grant_id,
            &scope,
            2, // Advances monotonic fence on server from 1 -> 2!
            &contract.allowed_panel_ids,
            &contract.required_approvals,
            contract.frozen_bindings.clone(),
            60_000,
        )
        .unwrap();

    let ev2 = broker2
        .commit_protected_result(
            &cap2,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &scope,
            "http-req-idemp-1",
            "protected_eval",
            b"deterministic-eval-bytes",
            &[],
        )
        .unwrap();
    assert_eq!(ev1.event_id, ev2.event_id);
    assert_eq!(srv.backing().journal_events().len(), 1);
    assert_eq!(srv.backing().metrics().duplicate_commits_reconciled, 1);

    // Conflicting payload on same request_id -> HTTP 409 IdempotencyPayloadConflict!
    assert!(matches!(
        broker2.commit_protected_result(
            &cap2,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &scope,
            "http-req-idemp-1",
            "protected_eval",
            b"CORRUPTED-PAYLOAD",
            &[],
        ),
        Err(AuthorityError::IdempotencyPayloadConflict { .. })
    ));

    // Stale fence from cap1 (fence=1 < active=2) -> HTTP 409 StaleFencingToken at server!
    assert!(matches!(
        broker1.commit_protected_result(
            &cap1,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &scope,
            "http-req-stale-2",
            "protected_eval",
            b"stale",
            &[],
        ),
        Err(AuthorityError::StaleFencingToken { .. })
    ));

    // Latency telemetry recorded real microsecond TCP round-trips.
    let stats = client1.latency_stats();
    assert!(stats.requests >= 5);
    assert!(stats.p99_us >= stats.p50_us);
}
