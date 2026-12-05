//! V2.5 Final Integration Qualification Suite:
//!
//! Verifies the three tightly bounded final V2.5 integration changes:
//! 1. Out-of-process isolated Authority Proxy (`kammi-v2 authority-proxy` OS process bound to a
//!    Windows Job Object): custodian & actor credentials live strictly inside the separate OS
//!    process; worker/controller hold only a narrow proxy session token and cannot bypass the
//!    proxy to contact `kammi-ledgerd` with privileged credentials.
//! 2. Supervised lease heartbeats (`ExecutionStore::renew_task_lease` + `LeaseHeartbeatSupervisor`):
//!    long-running tasks (e.g. 50-130s GGUF loads) stay alive with tight lease TTLs, competing
//!    controllers cannot steal active heartbeated leases, stale owners are rejected with
//!    `FencingMismatch`, and crashed workers expire promptly.
//! 3. Real production `/v1/authorize` admission contract (`KAMMI_ACCEPTANCE_MODE=0`):
//!    verifies `423 LOCKED` before `kammi-ledgerd accept`, verifies `/v1/acceptance/stages/authorize`
//!    stays `423 LOCKED` under production mode, opens `flight_gate == "OPEN"` via real
//!    `kammi-ledgerd accept`, binds all 5 strict `KAMMI_POLICY_V1` predicates (`scientific_spec`,
//!    `execution_spec`, `predecessor_seal`, `actor`, `resource.gpu`), authorizes via real
//!    `POST /v1/authorize`, and completes a crash-recovered synthetic E012 run end-to-end.
//! 4. Refined completion metrics splitting `repair_decision_elapsed_ms` vs `total_recovery_wall_ms`.

use kammi_v2::authority_proxy::{
    AuthorityProxyBootstrap, AuthorityProxyProcess, ProxyGrantConfig,
};
use kammi_v2::broker::{
    AuthorityBroker, AuthorityError, IndependentApproval, LibrarySubstrate, PersistentMockLibrary,
};
use kammi_v2::contracts::ResearchContract;
use kammi_v2::controller::{
    seed_synthetic_e012_library, ControllerError, CrashPoint, ExecutionController,
    SyntheticE012EvaluationRunner,
};
use kammi_v2::evaluator::{
    EvaluatorError, EvaluatorHost, EvaluatorRuntime, PhaseTelemetry, RenderOutput,
    SyntheticEvaluatorRuntime,
};
use kammi_v2::model::{now_ms, DispositionStatus, RunState};
use kammi_v2::real_v1_library::{RealV1LibraryAdapter, StagingLedgerdProcess};
use kammi_v2::repair::{RepairController, StandardEngineeringRepairAgent};
use kammi_v2::store::{ExecutionStore, StoreError};
use std::collections::BTreeSet;
use std::io::{Read, Write};
use std::net::TcpStream;
use std::path::Path;
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;
use tempfile::TempDir;

const LEDGERD_EXE: &str = r"D:\cargo-targets\kammi-v2-staging-ledgerd\release\kammi-ledgerd.exe";
const LEDGER_SOURCE_DIR: &str = r"C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs";

fn is_pid_running_windows(pid: u32) -> bool {
    let out = Command::new("tasklist")
        .args(["/FI", &format!("PID eq {pid}"), "/NH"])
        .output()
        .expect("run tasklist");
    String::from_utf8_lossy(&out.stdout).contains(&pid.to_string())
}

/// Slow evaluator runtime that simulates a multi-second GGUF load (exceeding tight lease TTL)
/// plus an optional initial compatibility-probe stall to verify `total_recovery_wall_ms` vs
/// `repair_decision_elapsed_ms`.
struct SlowInitializingRuntime {
    sha: String,
    init_delay_ms: u64,
    stalled: Mutex<bool>,
}

impl EvaluatorRuntime for SlowInitializingRuntime {
    fn binary_sha256(&self) -> String {
        self.sha.clone()
    }
    fn initialize(&self) -> Result<Vec<PhaseTelemetry>, EvaluatorError> {
        if *self.stalled.lock().unwrap() {
            return Err(EvaluatorError::StartupStall {
                phase: "two_token_compatibility_probe".into(),
                elapsed_ms: 150,
                detail: "simulated compatibility probe stall".into(),
                telemetry: vec![],
            });
        }
        thread::sleep(Duration::from_millis(self.init_delay_ms));
        Ok(vec![PhaseTelemetry {
            phase: "slow_gguf_load".into(),
            elapsed_ms: self.init_delay_ms,
            peak_memory_bytes: 128 * 1024 * 1024,
            cpu_ms: 10,
            note: Some("renewed under lease heartbeat".into()),
        }])
    }
    fn render(&self, task_id: &str, payload: &str) -> Result<RenderOutput, EvaluatorError> {
        let p = format!("[SLOW:{task_id}] {payload}");
        let toks = p.bytes().take(12).map(|b| b as u32 + 100).collect();
        Ok(RenderOutput {
            task_id: task_id.into(),
            prompt_bytes: p.into_bytes(),
            token_ids: toks,
            elapsed_ms: 1,
            fresh_task_state_confirmed: true,
        })
    }
    fn probe_inference_endpoint(&self) -> u16 {
        404
    }
    fn apply_authorized_runtime_fix(&self, fix_id: &str) -> Result<(), String> {
        if fix_id == "skip_two_token_compatibility_probe_render_only" {
            *self.stalled.lock().unwrap() = false;
            Ok(())
        } else {
            Err(format!("unsupported fix: {fix_id}"))
        }
    }
}

#[test]
fn v25_change2_supervised_lease_heartbeats_renew_long_task_and_reject_stale_owner() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("heartbeat.sqlite");
    let contract = ResearchContract::synthetic_e012_first_cell();
    let lib = Arc::new(PersistentMockLibrary::in_memory());
    seed_synthetic_e012_library(&lib, &contract, 0);

    // `large` initially stalls, repairs, then takes 1,500ms to load — 3x longer than the 500ms lease TTL!
    let mut host = EvaluatorHost::new();
    for ev in &contract.evaluators {
        let rt: Arc<dyn EvaluatorRuntime> = if ev.evaluator_id == "large" {
            Arc::new(SlowInitializingRuntime {
                sha: ev.binary_sha256.clone(),
                init_delay_ms: 1_500,
                stalled: Mutex::new(true),
            })
        } else {
            Arc::new(SyntheticEvaluatorRuntime::healthy(&ev.binary_sha256))
        };
        host.register(ev.clone(), rt);
    }

    let store = ExecutionStore::open(&db_path).unwrap();
    let broker = Arc::new(AuthorityBroker::new(
        lib.clone() as Arc<dyn LibrarySubstrate>,
        "hb-secret",
    ));
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());

    let ctrl = ExecutionController::new(store.clone(), Arc::new(host), broker, repair, runner)
        .with_lease_ttl_ms(500)
        .with_lease_heartbeat(true);
    let run_id = "hb-long-load-run";
    ctrl.admit_contract(run_id, &contract).unwrap();

    // Spawn a competing controller polling `recover_expired_leases` every 120ms during the 1.5s load!
    let done = Arc::new(AtomicBool::new(false));
    let stolen = Arc::new(AtomicU64::new(0));
    let done_bg = Arc::clone(&done);
    let stolen_bg = Arc::clone(&stolen);
    let db_bg = db_path.clone();
    let probe_handle = thread::spawn(move || {
        let competing_store = ExecutionStore::open(&db_bg).unwrap();
        while !done_bg.load(Ordering::Relaxed) {
            if let Ok(reclaimed) =
                competing_store.recover_expired_leases(run_id, "competing-controller", None)
            {
                stolen_bg.fetch_add(reclaimed.len() as u64, Ordering::Relaxed);
            }
            thread::sleep(Duration::from_millis(120));
        }
    });

    let final_run = ctrl.drive_run(run_id, &contract).unwrap();
    done.store(true, Ordering::Relaxed);
    probe_handle.join().unwrap();

    assert_eq!(final_run.state, RunState::Completed);
    assert_eq!(
        stolen.load(Ordering::Relaxed),
        0,
        "competing controller must NOT steal a lease kept alive by heartbeats"
    );
    assert!(
        ctrl.heartbeat_renewals() >= 3,
        "expected >= 3 lease heartbeat renewals during 1500ms load with 500ms TTL, got {}",
        ctrl.heartbeat_renewals()
    );
    assert_eq!(lib.journal_events().len(), 2);

    // Verify refined completion metrics separate `repair_decision_elapsed_ms` vs `total_recovery_wall_ms`!
    let eff = store.completion_efficiency_metrics().unwrap();
    assert_eq!(eff.experiments_submitted, 1);
    assert_eq!(eff.experiments_completed, 1);
    assert_eq!(eff.recoverable_failures_resolved_autonomously, 1);
    assert!(
        eff.total_recovery_wall_ms >= 1_400,
        "total_recovery_wall_ms ({}) must capture full 1500ms reload + requalification wall time",
        eff.total_recovery_wall_ms
    );
    assert!(
        eff.repair_decision_elapsed_ms < eff.total_recovery_wall_ms,
        "repair_decision_elapsed_ms ({}) must be tracked separately from total_recovery_wall_ms ({})",
        eff.repair_decision_elapsed_ms,
        eff.total_recovery_wall_ms
    );

    // Direct stale-owner renewal rejection test:
    let stale_run = "hb-stale-renewal";
    store
        .create_run(stale_run, &contract.compile().unwrap(), "init")
        .unwrap();
    let lease1 = store
        .acquire_task_lease(stale_run, "verify_frozen_contract", "worker-1", 40)
        .unwrap();
    thread::sleep(Duration::from_millis(65));
    let reclaimed = store
        .recover_expired_leases(stale_run, "worker-2", None)
        .unwrap();
    assert_eq!(reclaimed, vec!["verify_frozen_contract".to_string()]);
    let lease2 = store
        .acquire_task_lease(stale_run, "verify_frozen_contract", "worker-2", 5_000)
        .unwrap();
    assert!(lease2.fencing_token > lease1.fencing_token);
    assert!(
        matches!(
            store.renew_task_lease(&lease1, 5_000),
            Err(StoreError::FencingMismatch { .. })
        ),
        "stale worker-1 must NEVER be allowed to renew a reclaimed lease"
    );
    assert!(store.renew_task_lease(&lease2, 5_000).is_ok());

    // Fast crash expiry test: crashed controller stops heartbeats immediately -> tight 300ms lease
    // expires promptly without waiting 5 minutes!
    let crash_run = "hb-fast-crash-expiry";
    let mut host2 = EvaluatorHost::new();
    for ev in &contract.evaluators {
        host2.register(
            ev.clone(),
            Arc::new(SyntheticEvaluatorRuntime::healthy(&ev.binary_sha256)),
        );
    }
    let host2 = Arc::new(host2);
    let broker2 = Arc::new(AuthorityBroker::new(
        lib.clone() as Arc<dyn LibrarySubstrate>,
        "hb-secret",
    ));
    let repair2 = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner2 = Arc::new(SyntheticE012EvaluationRunner::new());
    let ctrl_crash = ExecutionController::new(
        store.clone(),
        host2.clone(),
        broker2.clone(),
        repair2.clone(),
        runner2.clone(),
    )
    .with_lease_ttl_ms(300)
    .with_lease_heartbeat(true)
    .with_crash_point(CrashPoint::AfterTaskClaim("admission_barrier".into()));
    ctrl_crash.admit_contract(crash_run, &contract).unwrap();
    assert!(matches!(
        ctrl_crash.drive_run(crash_run, &contract),
        Err(ControllerError::SimulatedCrash(_))
    ));
    thread::sleep(Duration::from_millis(380));
    let ctrl_resume = ExecutionController::new(store, host2, broker2, repair2, runner2)
        .with_lease_ttl_ms(500)
        .with_lease_heartbeat(true);
    let resumed = ctrl_resume.drive_run(crash_run, &contract).unwrap();
    assert_eq!(resumed.state, RunState::Completed);

    println!(
        "V25_CHANGE2_HEARTBEAT_METRICS={}",
        serde_json::to_string_pretty(&serde_json::json!({
            "heartbeat_renewals_during_1500ms_load": ctrl.heartbeat_renewals(),
            "stolen_leases": stolen.load(Ordering::Relaxed),
            "completion_metrics": eff,
        }))
        .unwrap()
    );
}

fn raw_v1_http_status(addr: std::net::SocketAddr, path: &str, token: Option<&str>) -> u16 {
    let mut stream = TcpStream::connect_timeout(&addr, Duration::from_secs(3)).unwrap();
    let auth = match token {
        Some(t) => format!("Authorization: Bearer {t}\r\n"),
        None => String::new(),
    };
    let req = format!("GET {path} HTTP/1.1\r\nHost: {addr}\r\n{auth}Connection: close\r\n\r\n");
    stream.write_all(req.as_bytes()).unwrap();
    let mut raw = Vec::new();
    stream.read_to_end(&mut raw).unwrap();
    let s = String::from_utf8_lossy(&raw);
    s.lines()
        .next()
        .and_then(|l| l.split_whitespace().nth(1))
        .and_then(|c| c.parse().ok())
        .unwrap_or(0)
}

#[test]
fn v25_change1_and_change3_out_of_process_authority_proxy_and_production_authorize_contract() {
    let ledgerd_exe = Path::new(LEDGERD_EXE);
    let kammi_v2_exe = Path::new(env!("CARGO_BIN_EXE_kammi-v2"));
    assert!(ledgerd_exe.is_file(), "missing kammi-ledgerd.exe");
    assert!(kammi_v2_exe.is_file(), "missing kammi-v2.exe");

    let tmp = TempDir::new().unwrap();
    let ledger_root = tmp.path().join("prod-mode-v1-root");
    let evidence_dir = tmp.path().join("staging-accept-evidence");
    let proxy_state_file = tmp.path().join("authority-proxy-state.json");
    let db_path = tmp.path().join("v25-final-prod-auth.sqlite");

    let custodian_token = "v25-prod-custodian-secret-never-given-to-workers";
    let worker_actor_token = "v25-prod-worker-actor-secret";
    let proxy_session_token = "v25-narrow-proxy-session-token";
    let lab = "lab-e012-nonprotected-prod-qual";

    // === STEP A: Start real `kammi-ledgerd.exe` in PRODUCTION MODE (`KAMMI_ACCEPTANCE_MODE=0`)! ===
    let mut daemon_closed = StagingLedgerdProcess::start_with_mode(
        ledgerd_exe,
        &ledger_root,
        custodian_token,
        Path::new(LEDGER_SOURCE_DIR),
        false, // KAMMI_ACCEPTANCE_MODE=0!
    )
    .expect("start production-mode kammi-ledgerd");

    let admin_adapter = RealV1LibraryAdapter::new(daemon_closed.addr(), custodian_token, lab);
    let closed_status = admin_adapter.v1_status().unwrap();
    assert_eq!(
        closed_status["flight_gate"].as_str(),
        Some("CLOSED_PENDING_ACCEPTANCE"),
        "fresh store must start CLOSED_PENDING_ACCEPTANCE"
    );
    let initial_head = closed_status["journal_head"].as_str().unwrap().to_string();

    // Verify BEFORE `accept`:
    // 1. Real `/v1/authorize` returns HTTP 423 LOCKED!
    let (auth_closed_code, _) = admin_adapter
        .raw_authorize_on_v1(
            custodian_token,
            "any-actor",
            "nonprotected-run",
            "stage5",
            "2030-01-01T00:00:00Z",
            "req-closed-check",
        )
        .unwrap();
    assert_eq!(
        auth_closed_code, 423,
        "real /v1/authorize must return 423 LOCKED before LibraryAcceptanceV1"
    );
    // 2. Staging `/v1/acceptance/stages/authorize` returns HTTP 423 LOCKED when KAMMI_ACCEPTANCE_MODE=0!
    let (acc_disabled_code, _) = admin_adapter
        .raw_acceptance_authorize_on_v1(
            custodian_token,
            "any-actor",
            "acceptance.blocked",
            "stage5",
            "2030-01-01T00:00:00Z",
            "req-acc-disabled",
        )
        .unwrap();
    assert_eq!(
        acc_disabled_code, 423,
        "/v1/acceptance/stages/authorize must be 423 LOCKED in production mode"
    );

    // === STEP B: Stop daemon, run real `kammi-ledgerd.exe accept` on isolated staging store,
    //             then restart with `KAMMI_ACCEPTANCE_MODE=0` so `flight_gate == "OPEN"`! ===
    daemon_closed.stop();
    let accept_out = StagingLedgerdProcess::run_staging_accept_gate(
        ledgerd_exe,
        &ledger_root,
        Path::new(LEDGER_SOURCE_DIR),
        &initial_head,
        &evidence_dir,
    )
    .expect("run real kammi-ledgerd accept on isolated staging store");
    assert!(!accept_out.is_empty());

    let mut daemon_open = StagingLedgerdProcess::start_with_mode(
        ledgerd_exe,
        &ledger_root,
        custodian_token,
        Path::new(LEDGER_SOURCE_DIR),
        false, // STILL KAMMI_ACCEPTANCE_MODE=0!
    )
    .expect("restart production-mode kammi-ledgerd after accept");

    let admin_adapter = RealV1LibraryAdapter::new(daemon_open.addr(), custodian_token, lab);
    let open_status = admin_adapter.v1_status().unwrap();
    assert_eq!(
        open_status["flight_gate"].as_str(),
        Some("OPEN"),
        "store must be OPEN after kammi-ledgerd accept"
    );
    assert!(!open_status["acceptance_identity"].is_null());

    // Confirm `/v1/acceptance/stages/authorize` is STILL 423 LOCKED!
    let (acc_still_locked, _) = admin_adapter
        .raw_acceptance_authorize_on_v1(
            custodian_token,
            "any-actor",
            "acceptance.still-locked",
            "stage5",
            "2030-01-01T00:00:00Z",
            "req-acc-still-locked",
        )
        .unwrap();
    assert_eq!(acc_still_locked, 423);

    // === STEP C: Provision strict 5-predicate production `/v1/authorize` fixture (nonprotected)! ===
    let mut contract = ResearchContract::synthetic_e012_first_cell();
    // Notice: does NOT use `acceptance.` prefix — real production `/v1/authorize` accepts standard run IDs!
    contract.run_scope_id = "e012.nonprotected.prod-auth.v25".into();
    contract.stage_id = "stage5.prod.qual".into();
    contract.grant_id = "grant-v25-prod-auth".into();
    contract.worker_principal_id = "e012-v25-prod-worker".into();

    let same_lab_unauth = "rdc.e012.stage5.family1.unauthorized_panel_9f72";
    let cross_lab_unauth = "rdc.e012.stage5.other_lab.forbidden_panel";

    let fixture = admin_adapter
        .provision_production_authorize_fixture(
            &contract.worker_principal_id,
            worker_actor_token,
            &contract.run_scope_id,
            &contract.stage_id,
            &contract.grant_id,
            &contract.allowed_panel_ids,
            same_lab_unauth,
            cross_lab_unauth,
            &contract.required_approvals,
            "2030-01-01T00:00:00Z",
        )
        .expect("provision real /v1/authorize strict-policy fixture");

    // === STEP D: Launch separate OS process `kammi-v2 authority-proxy` (Windows Job Object)! ===
    let bootstrap = AuthorityProxyBootstrap {
        upstream_v1_addr: daemon_open.addr().to_string(),
        upstream_process: kammi_v2::upstream_peer::UpstreamProcessIdentity::capture(daemon_open.pid())
            .expect("bind accepted staging writer process"),
        custodian_token: custodian_token.to_string(),
        proxy_session_token: proxy_session_token.to_string(),
        lab: lab.to_string(),
        grants: vec![ProxyGrantConfig {
            grant_id: contract.grant_id.clone(),
            actor_id: contract.worker_principal_id.clone(),
            actor_token: worker_actor_token.to_string(),
            run_id: contract.run_scope_id.clone(),
            stage_id: contract.stage_id.clone(),
            authorization_id: fixture.authorization_id.clone(),
            resource_id: fixture.resource_id.clone(),
            allowed_panel_ids: contract.allowed_panel_ids.clone(),
            expires_ms: now_ms() + 3_600_000,
        }],
        approvals: contract
            .required_approvals
            .iter()
            .map(|(role, disp)| IndependentApproval {
                role: role.clone(),
                approver: format!("independent-{role}"),
                disposition: disp.clone(),
                seal_root: format!("sha256:{}", "a".repeat(64)),
                artifact_sha256: "b".repeat(64),
            })
            .collect(),
        state_file: proxy_state_file.clone(),
    };

    let mut proxy_proc = AuthorityProxyProcess::spawn(kammi_v2_exe, &bootstrap)
        .expect("spawn isolated authority-proxy OS process");
    let proxy_pid = proxy_proc.pid();
    assert_ne!(proxy_pid, std::process::id(), "proxy must be a separate OS process");
    assert!(is_pid_running_windows(proxy_pid));
    assert!(
        proxy_proc.dacl_hardened(),
        "authority-proxy must harden its own kernel process DACL before reading secrets"
    );
    #[cfg(windows)]
    assert!(
        proxy_proc
            .applied_sddl()
            .starts_with("D:P(A;;GA;;;SY)(A;;GA;;;S-1-5-"),
        "unexpected proxy process DACL SDDL: {}",
        proxy_proc.applied_sddl()
    );

    // Regression 1: Worker session token MUST NOT be able to redirect upstream (SSRF exfil route deleted -> 404)!
    {
        let mut s = TcpStream::connect_timeout(&proxy_proc.addr(), Duration::from_secs(3)).unwrap();
        let body = b"{\"upstream_v1_addr\":\"127.0.0.1:9999\"}";
        let req = format!(
            "POST /proxy/v1/admin/update-upstream HTTP/1.1\r\nHost: {}\r\nAuthorization: Bearer {}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            proxy_proc.addr(),
            proxy_session_token,
            body.len()
        );
        s.write_all(req.as_bytes()).unwrap();
        s.write_all(body).unwrap();
        let mut raw = Vec::new();
        s.read_to_end(&mut raw).unwrap();
        let status_line = String::from_utf8_lossy(&raw).lines().next().unwrap_or("").to_string();
        assert!(
            status_line.contains(" 404 "),
            "worker session token must get 404 on removed admin route, got: {status_line}"
        );
    }

    // Regression 2: Non-loopback upstream address MUST be rejected at proxy startup!
    {
        let mut bad_boot = bootstrap.clone();
        bad_boot.upstream_v1_addr = "192.0.2.1:8765".into();
        assert!(
            AuthorityProxyProcess::spawn(kammi_v2_exe, &bad_boot).is_err(),
            "authority-proxy must refuse non-loopback upstream addresses"
        );
    }

    // Regression 3: Colliding custodian & session tokens MUST be rejected at proxy startup!
    {
        let mut bad_boot = bootstrap.clone();
        bad_boot.proxy_session_token = bad_boot.custodian_token.clone();
        assert!(
            AuthorityProxyProcess::spawn(kammi_v2_exe, &bad_boot).is_err(),
            "authority-proxy must refuse colliding custodian & session tokens"
        );
    }

    // The expected writer may be alive while the configured TCP endpoint belongs to
    // a different process. That listener must receive zero HTTP bytes.
    {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let mut bad_boot = bootstrap.clone();
        bad_boot.upstream_v1_addr = listener.local_addr().unwrap().to_string();
        let fake_peer = thread::spawn(move || {
            let deadline = std::time::Instant::now() + Duration::from_secs(5);
            let mut stream = loop {
                match listener.accept() {
                    Ok((stream, _)) => break stream,
                    Err(err) if err.kind() == std::io::ErrorKind::WouldBlock
                        && std::time::Instant::now() < deadline =>
                    {
                        thread::sleep(Duration::from_millis(10));
                    }
                    Err(err) => panic!("fixture never received a connection: {err}"),
                }
            };
            stream.set_nonblocking(false).unwrap();
            stream.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
            let mut byte = [0u8; 1];
            assert_eq!(stream.read(&mut byte).unwrap(), 0, "unverified peer received HTTP bytes");
        });
        let mut proxy = AuthorityProxyProcess::spawn(kammi_v2_exe, &bad_boot)
            .expect("spawn proxy with valid writer identity");
        assert!(proxy.client().check_health().is_err());
        fake_peer.join().unwrap();
        proxy.stop();
    }

    {
        let mut bad_boot = bootstrap.clone();
        bad_boot.upstream_process.creation_filetime += 1;
        assert!(AuthorityProxyProcess::spawn(kammi_v2_exe, &bad_boot).is_err());
    }

    // Security assertions on the isolated out-of-process proxy + direct V1 bypass check:
    // 1. Rogue worker trying to hit `kammi-ledgerd` directly with proxy token gets HTTP 401!
    assert_eq!(
        raw_v1_http_status(daemon_open.addr(), "/v1/status", Some(proxy_session_token)),
        401,
        "worker proxy token must NOT be accepted directly by kammi-ledgerd custodian routes"
    );
    // 2. Presenting custodian master token to proxy returns HTTP 403 MasterCredentialForbidden!
    assert_eq!(
        proxy_proc
            .client_with_token(custodian_token)
            .check_health()
            .unwrap_err(),
        AuthorityError::MasterCredentialForbidden
    );
    // 3. Invalid token to proxy rejected (HTTP 401)!
    assert!(proxy_proc
        .client_with_token("wrong-session-token")
        .check_health()
        .is_err());

    let proxy_client = Arc::new(proxy_proc.client());

    // 4. Same-lab unauthorized 5th panel rejected inside isolated proxy process (HTTP 403)!
    assert!(matches!(
        proxy_client.open_protected_panel(
            same_lab_unauth,
            &contract.worker_principal_id,
            "fence:probe-proxy",
            1,
            "probe-unauth-same",
        ),
        Err(AuthorityError::PanelNotAllowed { .. })
    ));
    // 5. Cross-lab unauthorized panel rejected inside isolated proxy process (HTTP 403)!
    assert!(matches!(
        proxy_client.open_protected_panel(
            cross_lab_unauth,
            &contract.worker_principal_id,
            "fence:probe-proxy",
            1,
            "probe-unauth-cross",
        ),
        Err(AuthorityError::PanelNotAllowed { .. })
    ));
    // 6. Monotonic fencing enforced inside isolated proxy process (HTTP 409)!
    assert_eq!(proxy_client.advance_fence("fence:probe-proxy", 2).unwrap(), 2);
    assert!(matches!(
        proxy_client.advance_fence("fence:probe-proxy", 1),
        Err(AuthorityError::StaleFencingToken { .. })
    ));

    // === STEP E: Full synthetic E012 run through out-of-process `AuthorityProxyClient` +
    //     production `/v1/authorize` `kammi-ledgerd` + lease heartbeats + crash BEFORE SQLite
    //     checkpoint + FULL RESTART of BOTH `kammi-ledgerd` AND `authority-proxy`! ===
    let mut host_builder = EvaluatorHost::new();
    for ev in &contract.evaluators {
        let rt: Arc<dyn EvaluatorRuntime> = if ev.evaluator_id == "large" {
            Arc::new(SyntheticEvaluatorRuntime::initially_stalled(&ev.binary_sha256))
        } else {
            Arc::new(SyntheticEvaluatorRuntime::healthy(&ev.binary_sha256))
        };
        host_builder.register(ev.clone(), rt);
    }
    let host = Arc::new(host_builder);
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());
    let run_id = "e012-v25-final-proxy-prod-auth-001";

    let store1 = ExecutionStore::open(&db_path).unwrap();
    let broker1 = Arc::new(AuthorityBroker::new(
        proxy_client.clone() as Arc<dyn LibrarySubstrate>,
        "v25-final-broker-key",
    ));
    let ctrl1 = ExecutionController::new(
        store1.clone(),
        host.clone(),
        broker1,
        repair.clone(),
        runner.clone(),
    )
    .with_lease_ttl_ms(5_000)
    .with_lease_heartbeat(true)
    .with_crash_point(CrashPoint::AfterLibraryCommitBeforeCheckpoint(
        "execute_protected_evaluation".into(),
    ));

    ctrl1.admit_contract(run_id, &contract).unwrap();
    let err1 = ctrl1.drive_run(run_id, &contract).unwrap_err();
    assert!(matches!(err1, ControllerError::SimulatedCrash(_)));
    assert_eq!(proxy_client.journal_events().len(), 1);
    assert!(store1
        .lookup_commit(run_id, "protected_eval_result")
        .unwrap()
        .is_none());

    // Restart BOTH real `kammi-ledgerd.exe` (`KAMMI_ACCEPTANCE_MODE=0`) AND out-of-process `authority-proxy`!
    proxy_proc.stop();
    assert!(!is_pid_running_windows(proxy_pid));
    daemon_open.stop();

    let mut daemon_restarted = StagingLedgerdProcess::start_with_mode(
        ledgerd_exe,
        &ledger_root,
        custodian_token,
        Path::new(LEDGER_SOURCE_DIR),
        false,
    )
    .expect("restart production-mode kammi-ledgerd");
    let mut boot2 = bootstrap;
    boot2.upstream_v1_addr = daemon_restarted.addr().to_string();
    boot2.upstream_process =
        kammi_v2::upstream_peer::UpstreamProcessIdentity::capture(daemon_restarted.pid())
            .expect("bind restarted staging writer process");
    let mut proxy_proc2 = AuthorityProxyProcess::spawn(kammi_v2_exe, &boot2)
        .expect("restart isolated authority-proxy from persisted state");
    let proxy_pid2 = proxy_proc2.pid();
    let proxy_client2 = Arc::new(proxy_proc2.client());

    let store2 = ExecutionStore::open(&db_path).unwrap();
    let broker2 = Arc::new(AuthorityBroker::new(
        proxy_client2.clone() as Arc<dyn LibrarySubstrate>,
        "v25-final-broker-key",
    ));
    let ctrl2 = ExecutionController::new(store2.clone(), host, broker2, repair, runner)
        .with_lease_ttl_ms(5_000)
        .with_lease_heartbeat(true);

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

    // Exact-once commits reconciled across BOTH daemon + proxy restarts!
    let journal = proxy_client2.journal_events();
    assert_eq!(journal.len(), 2);
    let unique_reqs: BTreeSet<&str> = journal.iter().map(|e| e.request_id.as_str()).collect();
    assert_eq!(unique_reqs.len(), 2);
    assert!(proxy_client2.metrics().duplicate_commits_reconciled >= 1);

    let (px_reqs, px_p50, px_p99) = proxy_client2.proxy_stats();
    let admin_final = RealV1LibraryAdapter::new(daemon_restarted.addr(), custodian_token, lab);
    let final_v1_status = admin_final.v1_status().unwrap();
    println!(
        "V25_CHANGE1_AND_3_SUMMARY={}",
        serde_json::to_string_pretty(&serde_json::json!({
            "flight_gate": final_v1_status["flight_gate"],
            "v1_journal_events": final_v1_status["journal_events"],
            "proxy_pid_before_restart": proxy_pid,
            "proxy_pid_after_restart": proxy_pid2,
            "proxy_requests_post_restart": px_reqs,
            "proxy_req_p50_us": px_p50,
            "proxy_req_p99_us": px_p99,
            "duplicate_commits_reconciled": proxy_client2.metrics().duplicate_commits_reconciled,
            "completion_metrics": store2.completion_efficiency_metrics().unwrap(),
        }))
        .unwrap()
    );

    proxy_proc2.stop();
    assert!(!is_pid_running_windows(proxy_pid2));
    let d_pid = daemon_restarted.pid();
    daemon_restarted.stop();
    assert!(!is_pid_running_windows(d_pid));
}
