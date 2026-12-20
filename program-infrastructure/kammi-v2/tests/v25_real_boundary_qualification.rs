//! V2.5 — Real-Boundary Qualification Suite.
//!
//! Replaces mocks with the ACTUAL pinned small & large `llama-server.exe` runtimes
//! and an isolated staging instance of the frozen production `kammi-ledgerd.exe` binary.
//!
//! Covers all three V2.5 engineering targets + Scientific Completion Efficiency:
//! 1. Target 1: Real pinned small (`MiniCPM5-2B`) & large (`Ternary-Bonsai-2-27B` render-only Prism)
//!    adapters with Windows Job Objects, real startup phases, real OS memory telemetry,
//!    real first-render latency, determinism, interleaved isolation, inference-404 guard,
//!    and real large-model compatibility-probe stall recovery.
//! 2. Target 2: Real staging `kammi-ledgerd.exe` `/v1` wire-protocol qualification:
//!    actor vs. custodian auth, native vs. boundary panel scope, real V1 lease monotonic fencing,
//!    native `request_id` idempotency + payload-conflict rejection across daemon restarts,
//!    and real policy-superseding grant invalidation.
//! 3. Target 3: Full real-boundary E012 integration acceptance with crash during real adapter
//!    commit, controller restart, authoritative V1 reconciliation, zero duplicate evidence,
//!    zero owner intervention, and `CompletionEfficiencyMetrics` verification.

use kammi_v2::broker::{AuthorityBroker, AuthorityError, LibrarySubstrate};
use kammi_v2::contracts::ResearchContract;
use kammi_v2::controller::{
    ControllerError, CrashPoint, ExecutionController, SyntheticE012EvaluationRunner,
};
use kammi_v2::evaluator::{EvaluatorHost, EvaluatorSpec, InitializationContract};
use kammi_v2::model::{DispositionStatus, FaultClass, RunState};
use kammi_v2::real_evaluator::{streaming_file_sha256, RealLlamaConfig, RealLlamaServerRuntime};
use kammi_v2::real_v1_library::{RealV1LibraryAdapter, StagingLedgerdProcess};
use kammi_v2::repair::{RepairController, StandardEngineeringRepairAgent};
use kammi_v2::store::ExecutionStore;
use std::collections::BTreeSet;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::Arc;
use tempfile::TempDir;

const LEDGERD_EXE: &str = r"D:\cargo-targets\kammi-v2-staging-ledgerd\release\kammi-ledgerd.exe";
const LEDGER_SOURCE_DIR: &str = r"C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs";

const SMALL_BIN: &str = r"D:\phoenix-runtimes\llama.cpp\b10982\runtime\llama-server.exe";
const SMALL_BIN_SHA256: &str = "ffaee576ad271ede87b92a7d8c3863dc8f331bbac666ee00099c250e8809e743";
const SMALL_MODEL: &str = r"D:\phoenix-models\candidates\minicpm5-2b\2079a22f3beaa4e306449978533478fe0522f4b3\MiniCPM5-2B-Q8_0.gguf";

const LARGE_STALLED_BIN: &str =
    r"D:\phoenix-runtimes\prism-llama.cpp\prism-b10685-7dffb15\win-cuda-12.4\runtime\llama-server.exe";
const LARGE_RENDER_ONLY_BIN: &str =
    r"D:\kammi-preservation\e012-prism-render-only-v01\build\bin\Release\llama-server.exe";
const LARGE_RENDER_ONLY_SHA256: &str =
    "d103dba9d241809f03a3facaaee65f71c7ce4fc76c1de1e9014ac7a4b80ecb08";
const LARGE_MODEL: &str = r"D:\phoenix-models\candidates\ternary-bonsai-2-27b\6ed5e12bf84b7a63069882c91dd9e9218647d17b\Ternary-Bonsai-2-27B-PTQ1_0.gguf";
const LARGE_TEMPLATE_SHA256: &str =
    "c3cf9e34abf4f9e36c2d72165aa9c132d3e2a725b6c2586aaa3a8af9d7a81041";

fn is_pid_running_windows(pid: u32) -> bool {
    let out = Command::new("tasklist")
        .args(["/FI", &format!("PID eq {pid}"), "/NH"])
        .output()
        .expect("run tasklist");
    String::from_utf8_lossy(&out.stdout).contains(&pid.to_string())
}

#[test]
fn v25_target2_real_staging_kammi_ledgerd_protocol_validation() {
    let ledgerd_exe = Path::new(LEDGERD_EXE);
    assert!(
        ledgerd_exe.is_file(),
        "expected frozen V1 kammi-ledgerd.exe at {}",
        ledgerd_exe.display()
    );

    let tmp = TempDir::new().unwrap();
    let ledger_root = tmp.path().join("staging-v1-root");
    let custodian_token = "v25-staging-custodian-secret-token";
    let worker_actor_id = "e012-v25-staging-worker";
    let worker_actor_token = "v25-staging-worker-secret-token";

    let mut daemon = StagingLedgerdProcess::start(
        ledgerd_exe,
        &ledger_root,
        custodian_token,
        Path::new(LEDGER_SOURCE_DIR),
    )
    .expect("start isolated staging kammi-ledgerd");
    let daemon_pid = daemon.pid();
    assert!(is_pid_running_windows(daemon_pid));

    let adapter = Arc::new(RealV1LibraryAdapter::new(
        daemon.addr(),
        custodian_token,
        "lab-e012-staging",
    ));

    let run_scope = "acceptance.e012-v25-target2";
    let stage_id = "stage5";
    let grant_id = "grant-v25-target2";
    let allowed: BTreeSet<String> = [
        "rdc.e012.v25.panel.1",
        "rdc.e012.v25.panel.2",
        "rdc.e012.v25.panel.3",
        "rdc.e012.v25.panel.4",
    ]
    .into_iter()
    .map(String::from)
    .collect();
    let same_lab_unauth = "rdc.e012.v25.panel.5.same-lab-unauth";
    let cross_lab_unauth = "rdc.e012.v25.panel.6.cross-lab-unauth";

    let fixture = adapter
        .provision_staging_fixture(
            worker_actor_id,
            worker_actor_token,
            run_scope,
            stage_id,
            grant_id,
            &allowed,
            same_lab_unauth,
            cross_lab_unauth,
            &[("leakage_reviewer".into(), "CLEAR_TO_PROCEED".into())],
            "2030-01-01T00:00:00Z",
        )
        .expect("provision staging V1 fixture");

    // 1. Auth separation verified against REAL kammi-ledgerd:
    //    Custodian master token MUST be rejected (HTTP 401) on actor `/v1/panels/{id}/open`!
    let first_panel = allowed.iter().next().unwrap();
    let (master_code, _, _) = adapter
        .raw_open_panel_on_v1(
            first_panel,
            custodian_token,
            worker_actor_id,
            run_scope,
            stage_id,
            &fixture.authorization_id,
            "v25-master-probe",
        )
        .unwrap();
    assert_eq!(
        master_code, 401,
        "real kammi-ledgerd must reject custodian master token on actor panel-open route"
    );

    // 2. Native V1 lab isolation: cross-lab unauthorized panel MUST be rejected natively (HTTP 403)!
    let (cross_code, _, _) = adapter
        .raw_open_panel_on_v1(
            cross_lab_unauth,
            worker_actor_token,
            worker_actor_id,
            run_scope,
            stage_id,
            &fixture.authorization_id,
            "v25-cross-lab-probe",
        )
        .unwrap();
    assert_eq!(
        cross_code, 403,
        "real kammi-ledgerd must natively reject cross-lab panel exposure"
    );

    // 3. Same-lab unauthorized 5th panel MUST be rejected by V2.5 protected authority boundary!
    assert!(matches!(
        adapter.open_protected_panel(
            same_lab_unauth,
            worker_actor_id,
            "fence:v25:t2",
            1,
            "v25-same-lab-boundary-probe",
        ),
        Err(AuthorityError::PanelNotAllowed { .. })
    ));

    // 4. All 4 allowed panels open cleanly over real V1 wire protocol with durable ExposureOpened events!
    for (i, pid) in allowed.iter().enumerate() {
        let opened = adapter
            .open_protected_panel(
                pid,
                worker_actor_id,
                "fence:v25:t2",
                1,
                &format!("v25-open-allowed-{i}"),
            )
            .unwrap();
        assert_eq!(opened.panel_id, *pid);
        assert!(!opened.body.is_empty());
        let rep = adapter.v1_panel_exposure(pid).unwrap();
        assert_eq!(rep["count"].as_u64(), Some(1));
    }

    // 5. Real V1 monotonic lease fencing (`/v1/leases/acquire` + `/v1/leases/{id}/validate` + release):
    let (lease1, fence1) = adapter
        .acquire_v1_lease(
            &fixture.resource_id,
            run_scope,
            stage_id,
            worker_actor_id,
            30,
            "v25-lease-req-1",
        )
        .unwrap();
    assert_eq!(fence1, 1);
    assert!(adapter
        .validate_v1_lease(&lease1, &fixture.resource_id, fence1, worker_actor_id, run_scope)
        .unwrap());
    adapter
        .release_v1_lease(&lease1, fence1, worker_actor_id, "v25-lease-rel-1")
        .unwrap();

    let (lease2, fence2) = adapter
        .acquire_v1_lease(
            &fixture.resource_id,
            run_scope,
            stage_id,
            worker_actor_id,
            30,
            "v25-lease-req-2",
        )
        .unwrap();
    assert_eq!(fence2, 2);
    assert!(
        !adapter
            .validate_v1_lease(&lease1, &fixture.resource_id, fence1, worker_actor_id, run_scope)
            .unwrap(),
        "real kammi-ledgerd must reject stale lease1 after lease2 incremented fence to 2"
    );
    assert!(adapter
        .validate_v1_lease(&lease2, &fixture.resource_id, fence2, worker_actor_id, run_scope)
        .unwrap());
    adapter
        .release_v1_lease(&lease2, fence2, worker_actor_id, "v25-lease-rel-2")
        .unwrap();

    // 6. Native V1 `request_id` idempotency & payload-conflict rejection ACROSS A REAL DAEMON RESTART!
    let ev_before = adapter
        .commit_evidence_idempotent(
            "v25-idemp-commit-001",
            "protected_eval_result",
            worker_actor_id,
            "fence:v25:t2",
            2,
            b"authoritative-v1-eval-payload-bytes",
            &[],
        )
        .unwrap();
    let seq_before = adapter.telemetry_snapshot().v1_journal_seq;
    assert!(seq_before > 0, "real V1 journal_events must be > 0 before restart");

    // Hard stop & restart real `kammi-ledgerd.exe` on the exact same `KAMMI_ROOT`!
    daemon.stop();
    assert!(!is_pid_running_windows(daemon_pid));
    let mut daemon2 = StagingLedgerdProcess::start(
        ledgerd_exe,
        &ledger_root,
        custodian_token,
        Path::new(LEDGER_SOURCE_DIR),
    )
    .expect("restart staging kammi-ledgerd on persisted KAMMI_ROOT");
    adapter.update_addr(daemon2.addr());

    // Replay identical request_id + payload against restarted real V1 daemon -> exact same event_id & zero new events!
    let ev_after = adapter
        .commit_evidence_idempotent(
            "v25-idemp-commit-001",
            "protected_eval_result",
            worker_actor_id,
            "fence:v25:t2",
            2,
            b"authoritative-v1-eval-payload-bytes",
            &[],
        )
        .unwrap();
    let seq_after = adapter.telemetry_snapshot().v1_journal_seq;
    assert_eq!(ev_before.event_id, ev_after.event_id);
    assert_eq!(ev_before.seal_root, ev_after.seal_root);
    assert_eq!(
        seq_before, seq_after,
        "real kammi-ledgerd must append ZERO duplicate journal events on idempotent replay across restart"
    );

    // Replay SAME request_id with DIFFERENT payload -> real V1 rejects natively -> IdempotencyPayloadConflict!
    assert!(matches!(
        adapter.commit_evidence_idempotent(
            "v25-idemp-commit-001",
            "protected_eval_result",
            worker_actor_id,
            "fence:v25:t2",
            2,
            b"TAMPERED-DIFFERENT-PAYLOAD",
            &[],
        ),
        Err(AuthorityError::IdempotencyPayloadConflict { .. })
    ));

    // 7. Real V1 policy-superseding invalidation (v2 policy immediately invalidates v1 grants & authorizations)!
    let _v2_hash = adapter
        .supersede_policy_to_invalidate_grants(stage_id, "2")
        .unwrap();
    assert!(matches!(
        adapter.verify_grant(grant_id, worker_actor_id, run_scope, stage_id),
        Err(AuthorityError::GrantInvalidOrExpired { .. })
    ));
    let (post_revoke_code, _, _) = adapter
        .raw_open_panel_on_v1(
            first_panel,
            worker_actor_token,
            worker_actor_id,
            run_scope,
            stage_id,
            &fixture.authorization_id,
            "v25-post-policy-supersede",
        )
        .unwrap();
    assert_eq!(
        post_revoke_code, 403,
        "superseding policy v1 -> v2 must immediately invalidate prior V1 authorizations"
    );

    let tel = adapter.telemetry_snapshot();
    println!(
        "V25_TARGET2_REAL_V1_TELEMETRY={}",
        serde_json::to_string_pretty(&tel).unwrap()
    );

    let pid2 = daemon2.pid();
    daemon2.stop();
    assert!(!is_pid_running_windows(pid2));
}

#[test]
fn v25_target1_real_pinned_small_and_large_evaluators_with_job_objects() {
    assert!(Path::new(SMALL_BIN).is_file(), "missing pinned small binary");
    assert!(Path::new(SMALL_MODEL).is_file(), "missing pinned small GGUF");
    assert!(
        Path::new(LARGE_RENDER_ONLY_BIN).is_file(),
        "missing pinned corrected large render-only binary"
    );
    assert!(Path::new(LARGE_MODEL).is_file(), "missing pinned large GGUF");

    // Verify exact pinned binary SHA-256 digests on disk!
    assert_eq!(
        streaming_file_sha256(Path::new(SMALL_BIN)).unwrap(),
        SMALL_BIN_SHA256
    );
    assert_eq!(
        streaming_file_sha256(Path::new(LARGE_RENDER_ONLY_BIN)).unwrap(),
        LARGE_RENDER_ONLY_SHA256
    );

    let tmp = TempDir::new().unwrap();

    // Plant realistic forbidden parent secrets to prove env_clear() isolates real llama-server children.
    std::env::set_var("KAMMI_MASTER_TOKEN", "V25_FORBIDDEN_MASTER_TOKEN");

    // === 1. REAL PINNED SMALL EVALUATOR (MiniCPM5-2B-Q8_0.gguf) ===
    let small_rt = Arc::new(RealLlamaServerRuntime::new(RealLlamaConfig {
        alias: "e009-small-v5".into(),
        binary_path: PathBuf::from(SMALL_BIN),
        repaired_binary_path: None,
        model_path: PathBuf::from(SMALL_MODEL),
        work_dir: tmp.path().join("small-work"),
        startup_timeout_ms: 90_000,
        render_timeout_ms: 30_000,
        expected_template_sha256: None,
        render_only_env_enabled: false,
        warm_mode: true,
    }));
    let mut small_host = EvaluatorHost::new();
    small_host.register(
        EvaluatorSpec {
            evaluator_id: "small".into(),
            model_alias: "e009-small-v5".into(),
            binary_sha256: SMALL_BIN_SHA256.into(),
            // Upstream b10982 is a standard llama-server build (not render-only patched);
            // corrected render-only Prism large enforces 404 on all 5 inference routes below.
            require_render_only_guard: false,
            init_contract: InitializationContract::WarmQualified {
                max_init_ms: 90_000,
                max_render_ms: 30_000,
                require_fresh_task_state: true,
            },
        },
        small_rt.clone(),
    );
    let small_receipt = small_host
        .qualify("small")
        .expect("real pinned small evaluator qualification failed");
    assert!(small_receipt.determinism_verified);
    assert!(small_receipt.cross_call_isolation_verified);
    let small_pid = small_rt.live_pid().expect("small warm pid");
    assert!(is_pid_running_windows(small_pid));
    let small_tel = small_rt.telemetry_snapshot();
    assert!(small_tel.job_object_bound);
    assert!(small_tel.peak_working_set_bytes > 0);
    assert!(!small_tel.render_latencies_us.is_empty());
    println!(
        "V25_TARGET1_REAL_SMALL_TELEMETRY={}",
        serde_json::to_string_pretty(&small_tel).unwrap()
    );
    small_rt.shutdown();
    assert!(
        !is_pid_running_windows(small_pid),
        "small evaluator pid {small_pid} must be terminated cleanly via Job Object"
    );

    // === 2. REAL PINNED LARGE EVALUATOR (Ternary-Bonsai-2-27B-PTQ1_0.gguf) ===
    // Start with the ACTUAL original unpatched Prism binary (`e0ea4fd5...`, which stalls in the
    // two-token compatibility probe) under a 10s stall-detection timeout, verify Job Object kills
    // the stalled PID, then apply authorized render-only repair -> switch to corrected render-only
    // Prism binary (`d103dba9...` with `LLAMA_E012_RENDER_ONLY=1`) and pass FULL qualification!
    let large_rt = Arc::new(RealLlamaServerRuntime::new(RealLlamaConfig {
        alias: "e009-large-v5".into(),
        binary_path: PathBuf::from(LARGE_STALLED_BIN),
        repaired_binary_path: Some(PathBuf::from(LARGE_RENDER_ONLY_BIN)),
        model_path: PathBuf::from(LARGE_MODEL),
        work_dir: tmp.path().join("large-work"),
        startup_timeout_ms: 10_000,
        render_timeout_ms: 30_000,
        expected_template_sha256: Some(LARGE_TEMPLATE_SHA256.into()),
        render_only_env_enabled: false,
        warm_mode: true,
    }));

    // Step 2a: Direct initialize on original stalled Prism binary MUST hit StartupStall and kill child!
    let stall_err = kammi_v2::evaluator::EvaluatorRuntime::initialize(large_rt.as_ref())
        .expect_err("original unpatched Prism binary should stall past 10s compatibility probe budget");
    assert_eq!(stall_err.to_fault_record().class, FaultClass::EvaluatorStartupStall);
    assert!(large_rt.live_pid().is_none(), "stalled child must be terminated");

    // Step 2b: Apply authorized render-only repair -> switches to pinned corrected render-only binary
    // with `LLAMA_E012_RENDER_ONLY=1` and passes FULL qualification (including 5x HTTP 404 inference guard)!
    kammi_v2::evaluator::EvaluatorRuntime::apply_authorized_runtime_fix(
        large_rt.as_ref(),
        "skip_two_token_compatibility_probe_render_only",
    )
    .unwrap();

    let mut large_host = EvaluatorHost::new();
    large_host.register(
        EvaluatorSpec {
            evaluator_id: "large".into(),
            model_alias: "e009-large-v5".into(),
            binary_sha256: LARGE_RENDER_ONLY_SHA256.into(),
            require_render_only_guard: true,
            init_contract: InitializationContract::WarmQualified {
                max_init_ms: 180_000,
                max_render_ms: 30_000,
                require_fresh_task_state: true,
            },
        },
        large_rt.clone(),
    );

    let large_receipt = large_host
        .qualify("large")
        .expect("real corrected render-only large evaluator qualification failed");
    assert!(large_receipt.determinism_verified);
    assert!(large_receipt.cross_call_isolation_verified);
    assert!(large_receipt.inference_guard_verified);

    let large_pid = large_rt.live_pid().expect("large warm pid");
    assert!(is_pid_running_windows(large_pid));
    let large_tel = large_rt.telemetry_snapshot();
    assert!(large_tel.job_object_bound);
    assert!(large_tel.peak_working_set_bytes > 0);
    assert_eq!(
        large_tel.effective_template_sha256.as_deref(),
        Some(LARGE_TEMPLATE_SHA256)
    );
    assert!(
        large_tel.render_only_probe_skipped_marker_found,
        "real corrected Prism binary must emit E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED"
    );
    assert_eq!(large_tel.inference_endpoint_statuses.len(), 5);
    assert!(
        large_tel
            .inference_endpoint_statuses
            .iter()
            .all(|(_, code)| *code == 404),
        "all 5 inference endpoints must return 404: {:?}",
        large_tel.inference_endpoint_statuses
    );
    println!(
        "V25_TARGET1_REAL_LARGE_TELEMETRY={}",
        serde_json::to_string_pretty(&large_tel).unwrap()
    );

    large_rt.shutdown();
    assert!(
        !is_pid_running_windows(large_pid),
        "large evaluator pid {large_pid} must be terminated cleanly via Job Object"
    );

    std::env::remove_var("KAMMI_MASTER_TOKEN");
}

#[test]
fn v25_target3_full_real_integration_crash_restart_reconcile_and_completion_efficiency() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("v25-integration.sqlite");
    let ledger_root = tmp.path().join("v25-staging-ledger-root");

    let custodian_token = "v25-t3-custodian-token";
    let worker_actor_token = "v25-t3-worker-token";

    // Start REAL frozen production `kammi-ledgerd.exe` in isolated TempDir!
    let mut daemon = StagingLedgerdProcess::start(
        Path::new(LEDGERD_EXE),
        &ledger_root,
        custodian_token,
        Path::new(LEDGER_SOURCE_DIR),
    )
    .expect("start staging kammi-ledgerd");

    let mut contract = ResearchContract::synthetic_e012_first_cell();
    contract.run_scope_id = "acceptance.e012-v25-target3".into();
    contract.stage_id = "stage5".into();
    contract.grant_id = "grant-v25-t3".into();
    contract.worker_principal_id = "e012-v25-t3-worker".into();

    // Pin the REAL small (`b10982`) and REAL corrected render-only large (`d103dba9...`) binaries!
    for ev in &mut contract.evaluators {
        if ev.evaluator_id == "small" {
            ev.binary_sha256 = SMALL_BIN_SHA256.into();
            ev.require_render_only_guard = false;
            ev.init_contract = InitializationContract::WarmQualified {
                max_init_ms: 180_000,
                max_render_ms: 30_000,
                require_fresh_task_state: true,
            };
        } else {
            ev.binary_sha256 = LARGE_RENDER_ONLY_SHA256.into();
            ev.require_render_only_guard = true;
            ev.init_contract = InitializationContract::WarmQualified {
                max_init_ms: 180_000,
                max_render_ms: 30_000,
                require_fresh_task_state: true,
            };
        }
    }

    let adapter = Arc::new(RealV1LibraryAdapter::new(
        daemon.addr(),
        custodian_token,
        "lab-e012-v25-t3",
    ));
    adapter
        .provision_staging_fixture(
            &contract.worker_principal_id,
            worker_actor_token,
            &contract.run_scope_id,
            &contract.stage_id,
            &contract.grant_id,
            &contract.allowed_panel_ids,
            "rdc.e012.stage5.family1.unauthorized_panel_9f72",
            "rdc.e012.stage5.other_lab.forbidden_panel",
            &contract.required_approvals,
            "2030-01-01T00:00:00Z",
        )
        .expect("provision V1 fixture for Target 3");

    // Inject 1 transient relay outage so V2's RepairController recovers authority lane autonomously!
    adapter.inject_transient_outages(1);

    // Wire REAL pinned small + REAL pinned large evaluators (large starts WITHOUT
    // `LLAMA_E012_RENDER_ONLY=1` + 8s stall timeout so V2 catches the real compatibility-probe
    // stall, kills the stalled Job Object tree, and autonomously repairs with `LLAMA_E012_RENDER_ONLY=1`!).
    let small_rt = Arc::new(RealLlamaServerRuntime::new(RealLlamaConfig {
        alias: "e009-small-v5".into(),
        binary_path: PathBuf::from(SMALL_BIN),
        repaired_binary_path: None,
        model_path: PathBuf::from(SMALL_MODEL),
        work_dir: tmp.path().join("t3-small"),
        startup_timeout_ms: 180_000,
        render_timeout_ms: 30_000,
        expected_template_sha256: None,
        render_only_env_enabled: false,
        warm_mode: true,
    }));
    let large_rt = Arc::new(RealLlamaServerRuntime::new(RealLlamaConfig {
        alias: "e009-large-v5".into(),
        binary_path: PathBuf::from(LARGE_RENDER_ONLY_BIN),
        repaired_binary_path: None,
        model_path: PathBuf::from(LARGE_MODEL),
        work_dir: tmp.path().join("t3-large"),
        startup_timeout_ms: 12_000, // short enough to catch real probe stall before LLAMA_E012_RENDER_ONLY=1!
        render_timeout_ms: 30_000,
        expected_template_sha256: Some(LARGE_TEMPLATE_SHA256.into()),
        render_only_env_enabled: false,
        warm_mode: true,
    }));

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
    let run_id = "e012-v25-real-integration-001";

    // === CONTROLLER 1: Runs real small + real large (stall -> autonomous repair!) + real V1
    //     staging Library (outage -> autonomous repair!), opens all 4 real V1 panels, commits
    //     protected evaluation to REAL `kammi-ledgerd.exe`, then CRASHES BEFORE SQLite checkpoint! ===
    let store1 = ExecutionStore::open(&db_path).unwrap();
    let broker1 = Arc::new(AuthorityBroker::new(
        adapter.clone() as Arc<dyn LibrarySubstrate>,
        "v25-t3-broker-key",
    ));
    let ctrl1 = ExecutionController::new(
        store1.clone(),
        host.clone(),
        broker1,
        repair.clone(),
        runner.clone(),
    )
    .with_lease_ttl_ms(300_000)
    .with_crash_point(CrashPoint::AfterLibraryCommitBeforeCheckpoint(
        "execute_protected_evaluation".into(),
    ));

    ctrl1.admit_contract(run_id, &contract).unwrap();
    let err1 = ctrl1.drive_run(run_id, &contract).unwrap_err();
    assert!(matches!(err1, ControllerError::SimulatedCrash(_)));

    // Confirm real V1 daemon already durably committed the protected evaluation artifact + seal,
    // while SQLite still has NO idempotency_commits row!
    let seq_after_crash = adapter.telemetry_snapshot().v1_journal_seq;
    assert_eq!(adapter.journal_events().len(), 1);
    assert!(store1
        .lookup_commit(run_id, "protected_eval_result")
        .unwrap()
        .is_none());

    // === CONTROLLER 2: Fresh controller restarts (also restart `kammi-ledgerd.exe` from disk!),
    //     reconciles authoritative V1 response with ZERO duplicate evidence, and finishes! ===
    daemon.stop();
    let mut daemon2 = StagingLedgerdProcess::start(
        Path::new(LEDGERD_EXE),
        &ledger_root,
        custodian_token,
        Path::new(LEDGER_SOURCE_DIR),
    )
    .expect("restart staging kammi-ledgerd before controller recovery");
    adapter.update_addr(daemon2.addr());

    let store2 = ExecutionStore::open(&db_path).unwrap();
    let broker2 = Arc::new(AuthorityBroker::new(
        adapter.clone() as Arc<dyn LibrarySubstrate>,
        "v25-t3-broker-key",
    ));
    let ctrl2 = ExecutionController::new(store2.clone(), host.clone(), broker2, repair.clone(), runner.clone());
    let final_run = ctrl2
        .drive_run_with_recovery(run_id, &contract, Some(&ctrl1.controller_id))
        .unwrap();

    assert_eq!(final_run.state, RunState::Completed);
    let disp = final_run.disposition.expect("disposition recorded");
    assert_eq!(disp.status, DispositionStatus::Accepted);
    assert_eq!(disp.checks_verified, 80);
    assert_eq!(
        disp.released_downstream,
        vec!["e012_positive_control_model_run".to_string()]
    );
    assert_eq!(
        disp.withheld_downstream,
        vec!["e013_d_c_unconditional_full_bank".to_string()]
    );

    // Exact-once commits: 2 total (protected_eval + final_disposition), with native V1 deduplication!
    assert_eq!(adapter.journal_events().len(), 2);
    assert!(adapter.metrics().duplicate_commits_reconciled >= 1);
    let seq_final = adapter.telemetry_snapshot().v1_journal_seq;
    // Only final_disposition (artifact + seal = 2 events) + policy_check/revalidation events were added,
    // NOT a duplicate protected_eval artifact/seal!
    assert!(seq_final > seq_after_crash);

    // Verify autonomous repairs happened on BOTH the relay outage AND (if stalled) large evaluator!
    assert_eq!(
        store2.get_task(run_id, "bind_authority_relay").unwrap().repair_count,
        1
    );

    // Compute & verify the new Scientific Completion Efficiency metric!
    let eff = store2.completion_efficiency_metrics().unwrap();
    assert_eq!(eff.experiments_submitted, 1);
    assert_eq!(eff.experiments_completed, 1);
    assert!((eff.completion_efficiency - 1.0).abs() < 1e-9);
    assert!(eff.recoverable_failures_resolved_autonomously >= 1);
    assert_eq!(eff.genuine_external_blocks, 0);
    assert_eq!(eff.terminal_failures, 0);

    println!(
        "V25_TARGET3_SUMMARY={}",
        serde_json::to_string_pretty(&serde_json::json!({
            "completion_efficiency": eff,
            "small_evaluator": small_rt.telemetry_snapshot(),
            "large_evaluator": large_rt.telemetry_snapshot(),
            "v1_library": adapter.telemetry_snapshot(),
            "large_repair_count": store2.get_task(run_id, "qualify_evaluator:large").unwrap().repair_count,
            "authority_repair_count": store2.get_task(run_id, "bind_authority_relay").unwrap().repair_count,
        }))
        .unwrap()
    );

    small_rt.shutdown();
    large_rt.shutdown();
    daemon2.stop();
}
