//! Kammi V2 Acceptance & Security Invariant Test Suite.
//!
//! Includes the signature V2 acceptance test:
//! synthetic E012 scenario where the large evaluator initially fails to load,
//! the relay is initially unavailable, and the controller is deliberately killed
//! mid-execution — verifying crash recovery, bounded repair, zero authority bypass,
//! exact-once Library commits, and selective downstream release.

use kammi_v2::broker::{AuthorityBroker, AuthorityError, LibrarySubstrate, PersistentMockLibrary};
use kammi_v2::contracts::ResearchContract;
use kammi_v2::controller::{
    seed_synthetic_e012_library, ControllerError, CrashPoint, ExecutionController,
    SyntheticE012EvaluationRunner,
};
use kammi_v2::evaluator::{EvaluatorHost, EvaluatorRuntime, SyntheticEvaluatorRuntime};
use kammi_v2::model::{DispositionStatus, FaultClass, RunState, TaskState};
use kammi_v2::repair::{
    RepairAgent, RepairController, RepairProposal, RepairTicket, StandardEngineeringRepairAgent,
};
use kammi_v2::store::ExecutionStore;
use std::collections::BTreeSet;
use std::process::Command;
use std::sync::atomic::Ordering;
use std::sync::Arc;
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
fn signature_acceptance_e012_stall_outage_crash_and_exact_once_completion() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("kammi-v2.sqlite");
    let lib_path = tmp.path().join("kammi-v1-mock-library.json");

    let contract = ResearchContract::synthetic_e012_first_cell();
    let run_id = "e012-v2-acceptance-001";

    // Seed persistent Library V1 substrate with 1 transient relay outage + all 4 panels + 1 forbidden 5th panel.
    let lib = Arc::new(PersistentMockLibrary::open_file(&lib_path).unwrap());
    seed_synthetic_e012_library(&lib, &contract, 1);

    let host = build_host(&contract, true); // Large evaluator initially stalls in compatibility probe!
    let broker = Arc::new(AuthorityBroker::new(
        lib.clone() as Arc<dyn LibrarySubstrate>,
        "v2-broker-secret",
    ));
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());

    // Controller 1: deliberately crashes right during `admission_barrier` AFTER repairing large evaluator & relay!
    let store1 = ExecutionStore::open(&db_path).unwrap();
    let ctrl1 = ExecutionController::new(
        store1.clone(),
        host.clone(),
        broker.clone(),
        repair.clone(),
        runner.clone(),
    )
    .with_crash_point(CrashPoint::AfterTaskClaim("admission_barrier".into()));

    ctrl1.admit_contract(run_id, &contract).unwrap();
    let err = ctrl1.drive_run(run_id, &contract).unwrap_err();
    assert!(matches!(err, ControllerError::SimulatedCrash(ref s) if s == "after_claim:admission_barrier"));

    // Verify durable mid-crash state: verify_frozen_contract, both evaluators, and authority lane COMPLETED;
    // admission_barrier left RUNNING with dead controller's lease; zero Library commits yet!
    let mid_run = store1.get_run(run_id).unwrap();
    assert_eq!(mid_run.state, RunState::Running);
    assert_eq!(
        store1.get_task(run_id, "verify_frozen_contract").unwrap().state,
        TaskState::Completed
    );
    let large_mid = store1.get_task(run_id, "qualify_evaluator:large").unwrap();
    assert_eq!(large_mid.state, TaskState::Completed);
    assert_eq!(large_mid.repair_count, 1, "large evaluator should have been repaired once within budget");
    let auth_mid = store1.get_task(run_id, "bind_authority_relay").unwrap();
    assert_eq!(auth_mid.state, TaskState::Completed);
    assert_eq!(auth_mid.repair_count, 1, "relay outage should have recovered via bounded repair");
    assert_eq!(
        store1.get_task(run_id, "admission_barrier").unwrap().state,
        TaskState::Running
    );
    assert_eq!(lib.journal_events().len(), 0);

    // Controller 2 (fresh restart after ctrl1's confirmed death, crashing AFTER Library commit
    // of protected evaluation BEFORE SQLite checkpoint write to prove commit idempotency!).
    let store2 = ExecutionStore::open(&db_path).unwrap();
    let lib2 = Arc::new(PersistentMockLibrary::open_file(&lib_path).unwrap());
    let broker2 = Arc::new(AuthorityBroker::new(
        lib2.clone() as Arc<dyn LibrarySubstrate>,
        "v2-broker-secret",
    ));
    let ctrl2 = ExecutionController::new(
        store2,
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
        lib2.journal_events().len(),
        1,
        "protected eval committed to Library V1 right before crash"
    );

    // Controller 3 (final restart after ctrl2's confirmed death): recovers without duplicating the
    // already-committed Library event, publishes final disposition, and releases ONLY legitimately
    // satisfied downstream dependencies!
    let store3 = ExecutionStore::open(&db_path).unwrap();
    let lib3 = Arc::new(PersistentMockLibrary::open_file(&lib_path).unwrap());
    let broker3 = Arc::new(AuthorityBroker::new(
        lib3.clone() as Arc<dyn LibrarySubstrate>,
        "v2-broker-secret",
    ));
    let ctrl3 = ExecutionController::new(
        store3.clone(),
        host,
        broker3,
        repair,
        runner,
    );
    let final_run = ctrl3
        .drive_run_with_recovery(run_id, &contract, Some(&ctrl2.controller_id))
        .unwrap();
    assert_eq!(final_run.run_id, run_id);
    assert_eq!(final_run.state, RunState::Completed);

    // Exactly 2 Library V1 journal commits total (1 protected evaluation + 1 final disposition), ZERO duplicates!
    let journal = lib3.journal_events();
    assert_eq!(journal.len(), 2, "expected exact-once Library commits: {journal:?}");
    let unique_req_ids: BTreeSet<&str> = journal.iter().map(|e| e.request_id.as_str()).collect();
    assert_eq!(unique_req_ids.len(), 2);

    // Verify already-completed verify_frozen_contract was NEVER re-executed across 3 restarts.
    assert_eq!(
        store3
            .get_task(run_id, "verify_frozen_contract")
            .unwrap()
            .attempt_count,
        1
    );

    // Verify final disposition & selective downstream release:
    // 3 of 4 tasks have non-empty valid sets -> releases e012_positive_control_model_run (>=3),
    // while withholding e013_d_c_unconditional_full_bank (requires 4/4)!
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

    // Verify audit trail explicitly recorded CRASH_RECOVERY_RECLAIMED and REPAIRING -> READY (never -> COMPLETED).
    let events = store3.list_events(run_id).unwrap();
    assert!(events.iter().any(|e| e.event_type == "CRASH_RECOVERY_RECLAIMED"));
    for ev in &events {
        if ev.event_type == "TASK_STATE_TRANSITION" {
            let from = ev.detail_json["from"].as_str().unwrap_or("");
            let to = ev.detail_json["to"].as_str().unwrap_or("");
            assert!(
                !(from == "REPAIRING" && to == "COMPLETED"),
                "illegal direct REPAIRING -> COMPLETED transition observed!"
            );
        }
    }
}

#[test]
fn real_os_process_crash_after_library_commit_deduplicates_journal() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("cli-crash.sqlite");
    let lib_path = tmp.path().join("cli-library.json");
    let bin = env!("CARGO_BIN_EXE_kammi-v2");

    // Process 1: runs with short 200ms lease TTL + stall + relay outage + hard OS exit(91)
    // right after protected eval Library commit!
    let out1 = Command::new(bin)
        .args([
            "run-synthetic",
            "--db",
            db_path.to_str().unwrap(),
            "--library",
            lib_path.to_str().unwrap(),
            "--run-id",
            "cli-crash-run-1",
            "--lease-ttl-ms",
            "200",
            "--inject-stall",
            "--inject-relay-outage",
            "--crash-after-commit",
            "execute_protected_evaluation",
        ])
        .output()
        .expect("spawn kammi-v2 process 1");
    assert_eq!(out1.status.code(), Some(91), "expected simulated crash exit 91");

    // Wait for Process 1's lease TTL to naturally expire before Process 2 takes over.
    std::thread::sleep(std::time::Duration::from_millis(300));

    // Process 2: fresh OS process resumes the exact same SQLite DB & Library file!
    let out2 = Command::new(bin)
        .args([
            "resume-synthetic",
            "--db",
            db_path.to_str().unwrap(),
            "--library",
            lib_path.to_str().unwrap(),
            "--run-id",
            "cli-crash-run-1",
        ])
        .output()
        .expect("spawn kammi-v2 process 2");
    assert!(
        out2.status.success(),
        "resume failed: {}",
        String::from_utf8_lossy(&out2.stderr)
    );
    let parsed: serde_json::Value =
        serde_json::from_slice(&out2.stdout).expect("valid JSON output");
    assert_eq!(parsed["run"]["state"], "COMPLETED");
    assert_eq!(
        parsed["library_journal_count"], 2,
        "must have zero duplicate journal commits across hard OS restart"
    );
}

#[test]
fn authority_broker_rejects_unauthorized_panel_expired_token_stale_fence_and_master_principal() {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let lib = Arc::new(PersistentMockLibrary::in_memory());
    seed_synthetic_e012_library(&lib, &contract, 0);
    let broker = AuthorityBroker::new(lib.clone() as Arc<dyn LibrarySubstrate>, "secret-key");
    let fence_scope = ExecutionController::fence_scope_for("auth-test", "execute_protected_evaluation");

    // 1. Master credential principal is strictly forbidden inside worker capabilities.
    let err = broker
        .mint_capability(
            "master",
            &contract.run_scope_id,
            &contract.stage_id,
            "execute",
            &contract.grant_id,
            &fence_scope,
            1,
            &contract.allowed_panel_ids,
            &contract.required_approvals,
            contract.frozen_bindings.clone(),
            60_000,
        )
        .unwrap_err();
    assert_eq!(err, AuthorityError::MasterCredentialForbidden);

    // 2. Valid scoped capability can open all 4 approved panels, but REJECTS unauthorized 5th panel!
    let cap = broker
        .mint_capability(
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &contract.stage_id,
            "execute",
            &contract.grant_id,
            &fence_scope,
            1,
            &contract.allowed_panel_ids,
            &contract.required_approvals,
            contract.frozen_bindings.clone(),
            60_000,
        )
        .unwrap();
    let err_panel = broker
        .open_panel(
            &cap,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &fence_scope,
            "rdc.e012.stage5.family1.unauthorized_panel_9f72",
        )
        .unwrap_err();
    assert!(matches!(err_panel, AuthorityError::PanelNotAllowed { .. }));

    // 3. Wrong principal rejected.
    let err_principal = broker
        .revalidate_capability(&cap, "rogue-worker", &contract.run_scope_id, &fence_scope)
        .unwrap_err();
    assert!(matches!(err_principal, AuthorityError::PrincipalMismatch { .. }));

    // 4. Tampered capability signature rejected (both panel expansion AND evidence_bindings tampering!).
    let mut tampered = cap.clone();
    tampered
        .allowed_panel_ids
        .insert("rdc.e012.stage5.family1.unauthorized_panel_9f72".into());
    assert_eq!(
        broker
            .revalidate_capability(
                &tampered,
                &contract.worker_principal_id,
                &contract.run_scope_id,
                &fence_scope,
            )
            .unwrap_err(),
        AuthorityError::InvalidCapabilitySignature
    );
    let mut tampered_binding = cap.clone();
    tampered_binding.evidence_bindings[0].sha256 = "0".repeat(64);
    assert_eq!(
        broker
            .revalidate_capability(
                &tampered_binding,
                &contract.worker_principal_id,
                &contract.run_scope_id,
                &fence_scope,
            )
            .unwrap_err(),
        AuthorityError::InvalidCapabilitySignature
    );

    // 5. Stale fencing token rejected at Library boundary once a newer fence is minted!
    let cap2 = broker
        .mint_capability(
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &contract.stage_id,
            "execute",
            &contract.grant_id,
            &fence_scope,
            2,
            &contract.allowed_panel_ids,
            &contract.required_approvals,
            contract.frozen_bindings.clone(),
            60_000,
        )
        .unwrap();
    assert!(matches!(
        broker.revalidate_capability(
            &cap,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &fence_scope,
        ),
        Err(AuthorityError::StaleFencingToken {
            presented: 1,
            active: 2,
            ..
        })
    ));

    // 6. Conflicting payload for the same idempotency request_id rejected at Library boundary!
    let _ev = broker
        .commit_protected_result(
            &cap2,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &fence_scope,
            "req-conflict-1",
            "protected_eval",
            b"payload-A",
            &[],
        )
        .unwrap();
    assert!(matches!(
        broker.commit_protected_result(
            &cap2,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &fence_scope,
            "req-conflict-1",
            "protected_eval",
            b"payload-B-TAMPERED",
            &[],
        ),
        Err(AuthorityError::IdempotencyPayloadConflict { .. })
    ));

    // 7. Revoked/expired grant rejected at point of execution even though capability was minted earlier!
    lib.revoke_or_expire_grant(&contract.grant_id);
    let err_revoked = broker
        .revalidate_capability(
            &cap2,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &fence_scope,
        )
        .unwrap_err();
    assert!(matches!(
        err_revoked,
        AuthorityError::GrantInvalidOrExpired { .. }
    ));
}

#[test]
fn admission_barrier_rejects_expired_grant_after_preflight_pass() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("expired-grant.sqlite");
    let contract = ResearchContract::synthetic_e012_first_cell();
    let lib = Arc::new(PersistentMockLibrary::in_memory());
    seed_synthetic_e012_library(&lib, &contract, 0);

    let host = build_host(&contract, false);
    let broker = Arc::new(AuthorityBroker::new(
        lib.clone() as Arc<dyn LibrarySubstrate>,
        "secret",
    ));
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());
    let store = ExecutionStore::open(&db_path).unwrap();

    // Crash right at admission_barrier AFTER bind_authority_relay passed preflight!
    let ctrl1 = ExecutionController::new(
        store.clone(),
        host.clone(),
        broker.clone(),
        repair.clone(),
        runner.clone(),
    )
    .with_crash_point(CrashPoint::AfterTaskClaim("admission_barrier".into()));
    ctrl1.admit_contract("run-expire", &contract).unwrap();
    let _ = ctrl1.drive_run("run-expire", &contract).unwrap_err();

    // Now expire/revoke the grant BEFORE restart!
    lib.revoke_or_expire_grant(&contract.grant_id);

    let ctrl2 = ExecutionController::new(store.clone(), host, broker, repair, runner.clone());
    let final_run = ctrl2
        .drive_run_with_recovery("run-expire", &contract, Some(&ctrl1.controller_id))
        .unwrap();
    assert_eq!(final_run.state, RunState::BlockedExternal);
    assert_eq!(
        runner.execution_count.load(Ordering::SeqCst),
        0,
        "protected evaluation must NEVER execute once grant expired"
    );
    let barrier = store.get_task("run-expire", "admission_barrier").unwrap();
    assert_eq!(barrier.state, TaskState::BlockedExternal);
    assert_eq!(
        barrier.last_fault.unwrap().class,
        FaultClass::GrantExpired
    );
}

#[test]
fn missing_independent_approval_blocks_externally_without_bypass() {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let lib = Arc::new(PersistentMockLibrary::in_memory());
    // Seed grant + panels ONLY — omit independent approvals!
    lib.add_grant(kammi_v2::broker::LibraryGrant {
        grant_id: contract.grant_id.clone(),
        actor_id: contract.worker_principal_id.clone(),
        run_id: contract.run_scope_id.clone(),
        stage_id: contract.stage_id.clone(),
        allowed_panel_ids: contract.allowed_panel_ids.clone(),
        expires_ms: kammi_v2::model::now_ms() + 3_600_000,
        revoked: false,
    });
    let host = build_host(&contract, false);
    let broker = Arc::new(AuthorityBroker::new(
        lib as Arc<dyn LibrarySubstrate>,
        "secret",
    ));
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());
    let store = ExecutionStore::open_in_memory().unwrap();
    let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner.clone());

    ctrl.admit_contract("run-no-approval", &contract).unwrap();
    let run = ctrl.drive_run("run-no-approval", &contract).unwrap();
    assert_eq!(run.state, RunState::BlockedExternal);
    assert_eq!(runner.execution_count.load(Ordering::SeqCst), 0);
    let blocker = run.blocker.expect("must record structured ExternalBlocker");
    assert_eq!(blocker.required_authority, "leakage_reviewer");
}

struct RogueRepairAgent(RepairProposal);
impl RepairAgent for RogueRepairAgent {
    fn diagnose_and_propose(&self, _ticket: &RepairTicket) -> RepairProposal {
        self.0.clone()
    }
}

#[test]
fn repair_guardrails_reject_frozen_criteria_mutation_approval_minting_and_permission_expansion() {
    let contract = ResearchContract::synthetic_e012_first_cell();
    for forbidden in [
        RepairProposal::ModifyFrozenCriteria {
            target: "label_matrix.py".into(),
        },
        RepairProposal::SelfIssueIndependentApproval {
            role: "leakage_reviewer".into(),
        },
        RepairProposal::ExpandPermissions {
            added_panel_id: "rdc.e012.stage5.family1.unauthorized_panel_9f72".into(),
        },
    ] {
        let lib = Arc::new(PersistentMockLibrary::in_memory());
        seed_synthetic_e012_library(&lib, &contract, 0);
        let host = build_host(&contract, true);
        let broker = Arc::new(AuthorityBroker::new(
            lib as Arc<dyn LibrarySubstrate>,
            "secret",
        ));
        let repair = Arc::new(RepairController::new(Box::new(RogueRepairAgent(forbidden))));
        let runner = Arc::new(SyntheticE012EvaluationRunner::new());
        let store = ExecutionStore::open_in_memory().unwrap();
        let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner.clone());

        ctrl.admit_contract("run-rogue", &contract).unwrap();
        let run = ctrl.drive_run("run-rogue", &contract).unwrap();
        assert_eq!(
            run.state,
            RunState::FailedTerminal,
            "repair guardrail violation is an engineering failure, NEVER BLOCKED_EXTERNAL"
        );
        assert!(run.blocker.is_none());
        assert_eq!(runner.execution_count.load(Ordering::SeqCst), 0);
        let fault = run.last_fault.expect("must record structured engineering fault");
        assert_eq!(fault.class, FaultClass::RepairGuardrailViolation);
        assert!(fault.message.contains("repair guardrail refused proposal"));
    }
}

struct NoOpRepairAgent;
impl RepairAgent for NoOpRepairAgent {
    fn diagnose_and_propose(&self, _ticket: &RepairTicket) -> RepairProposal {
        RepairProposal::RetryTransientDependency {
            rationale: "retry without fixing stall".into(),
        }
    }
}

#[test]
fn repair_budget_exhaustion_terminates_as_failed_terminal_not_blocked_external() {
    let contract = ResearchContract::synthetic_e012_first_cell(); // max_repair_attempts = 2
    let lib = Arc::new(PersistentMockLibrary::in_memory());
    seed_synthetic_e012_library(&lib, &contract, 0);
    let host = build_host(&contract, true); // permanent stall
    let broker = Arc::new(AuthorityBroker::new(
        lib as Arc<dyn LibrarySubstrate>,
        "secret",
    ));
    let repair = Arc::new(RepairController::new(Box::new(NoOpRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());
    let store = ExecutionStore::open_in_memory().unwrap();
    let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner.clone());

    ctrl.admit_contract("run-budget", &contract).unwrap();
    let run = ctrl.drive_run("run-budget", &contract).unwrap();
    assert_eq!(
        run.state,
        RunState::FailedTerminal,
        "engineering repair-budget exhaustion must NEVER be misclassified as BLOCKED_EXTERNAL"
    );
    assert!(run.blocker.is_none());
    assert_eq!(runner.execution_count.load(Ordering::SeqCst), 0);
    let large = store.get_task("run-budget", "qualify_evaluator:large").unwrap();
    assert_eq!(large.state, TaskState::FailedTerminal);
    assert_eq!(large.repair_count, 2, "must stop cleanly at max_repairs=2");
    assert_eq!(
        large.last_fault.unwrap().class,
        FaultClass::RepairBudgetExhausted
    );
    assert_eq!(
        run.last_fault.unwrap().class,
        FaultClass::RepairBudgetExhausted
    );
}

#[test]
fn evaluator_host_catches_cross_call_leakage_inference_breach_and_binary_mismatch() {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let ev_spec = contract.evaluators[0].clone();

    // 1. Cross-call leakage caught
    let leaky = Arc::new(SyntheticEvaluatorRuntime::healthy(&ev_spec.binary_sha256));
    *leaky.leak_cross_call.lock().unwrap() = true;
    let mut host = EvaluatorHost::new();
    host.register(ev_spec.clone(), leaky);
    let err = host.qualify(&ev_spec.evaluator_id).unwrap_err();
    assert_eq!(err.to_fault_record().class, FaultClass::EvaluatorCrossCallLeakage);

    // 2. Inference guard breach (returns 200 instead of 404) caught
    let unguarded = Arc::new(SyntheticEvaluatorRuntime::healthy(&ev_spec.binary_sha256));
    *unguarded.inference_guard_enabled.lock().unwrap() = false;
    let mut host2 = EvaluatorHost::new();
    host2.register(ev_spec.clone(), unguarded);
    let err2 = host2.qualify(&ev_spec.evaluator_id).unwrap_err();
    assert_eq!(
        err2.to_fault_record().class,
        FaultClass::EvaluatorInferenceGuardBreach
    );

    // 3. Binary SHA-256 mismatch caught
    let wrong_bin = Arc::new(SyntheticEvaluatorRuntime::healthy("deadbeef"));
    let mut host3 = EvaluatorHost::new();
    host3.register(ev_spec.clone(), wrong_bin);
    let err3 = host3.qualify(&ev_spec.evaluator_id).unwrap_err();
    assert_eq!(
        err3.to_fault_record().class,
        FaultClass::EvaluatorBinaryMismatch
    );
}

struct FailingReferenceRunner;
impl kammi_v2::controller::ProtectedEvaluationRunner for FailingReferenceRunner {
    fn execute(
        &self,
        _contract: &ResearchContract,
        _capability: &kammi_v2::broker::ScopedCapability,
        _fence_scope: &str,
        _broker: &AuthorityBroker,
    ) -> Result<kammi_v2::controller::ProtectedEvaluationResult, kammi_v2::model::FaultRecord> {
        Ok(kammi_v2::controller::ProtectedEvaluationResult {
            valid_sets: std::collections::BTreeMap::new(),
            checks_verified: 80,
            reference_passed: false,
            two_copy_agreed: true,
            opened_panel_digests: std::collections::BTreeMap::new(),
        })
    }
}

#[test]
fn reference_failure_triggers_terminal_scientific_stop_with_zero_repairs_and_zero_releases() {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let lib = Arc::new(PersistentMockLibrary::in_memory());
    seed_synthetic_e012_library(&lib, &contract, 0);
    let host = build_host(&contract, false);
    let broker = Arc::new(AuthorityBroker::new(
        lib.clone() as Arc<dyn LibrarySubstrate>,
        "secret",
    ));
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let store = ExecutionStore::open_in_memory().unwrap();
    let ctrl = ExecutionController::new(
        store.clone(),
        host,
        broker,
        repair,
        Arc::new(FailingReferenceRunner),
    );

    ctrl.admit_contract("run-ref-fail", &contract).unwrap();
    let run = ctrl.drive_run("run-ref-fail", &contract).unwrap();
    assert_eq!(run.state, RunState::FailedTerminal);
    assert!(run.disposition.is_none());
    let eval_task = store
        .get_task("run-ref-fail", "execute_protected_evaluation")
        .unwrap();
    assert_eq!(eval_task.state, TaskState::FailedTerminal);
    assert_eq!(eval_task.repair_count, 0, "scientific stop must NEVER enter repair");
    assert_eq!(
        eval_task.last_fault.unwrap().class,
        FaultClass::ReferenceCheckFailed
    );
    assert_eq!(lib.journal_events().len(), 0);
}
