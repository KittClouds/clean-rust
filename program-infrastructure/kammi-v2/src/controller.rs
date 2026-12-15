//! Kammi Execution Controller V2: durable supervisor loop, concurrent lane execution,
//! crash recovery, point-of-execution authority revalidation, monotonic fencing at both
//! SQLite and Library boundaries, bounded repair, and exactly-once commits.

use crate::broker::{AuthorityBroker, AuthorityError, ScopedCapability};
use crate::contracts::ResearchContract;
use crate::dag::ready_batch;
use crate::evaluator::EvaluatorHost;
use crate::model::{
    sha256_hex, DispositionStatus, ExternalBlocker, FaultClass, FaultRecord, FinalDisposition,
    RunRecord, RunState, TaskKind, TaskRecord, TaskState,
};
use crate::repair::{RepairController, RepairOutcome, RepairTicket};
use crate::store::{ExecutionStore, IdempotencyCommit, StoreError, TaskLease};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::time::Duration;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum ControllerError {
    #[error("store error: {0}")]
    Store(#[from] StoreError),
    #[error("dag error: {0}")]
    Dag(#[from] crate::dag::DagError),
    #[error("simulated controller crash injected at stage '{0}'")]
    SimulatedCrash(String),
}

/// Output produced by a protected evaluation worker executing through a `ScopedCapability`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProtectedEvaluationResult {
    pub valid_sets: BTreeMap<String, Vec<u64>>,
    pub checks_verified: usize,
    pub reference_passed: bool,
    pub two_copy_agreed: bool,
    pub opened_panel_digests: BTreeMap<String, String>,
}

/// Pluggable protected evaluation executor (runs strictly with a `ScopedCapability`,
/// NEVER with master credentials).
pub trait ProtectedEvaluationRunner: Send + Sync {
    fn execute(
        &self,
        contract: &ResearchContract,
        capability: &ScopedCapability,
        fence_scope: &str,
        broker: &AuthorityBroker,
    ) -> Result<ProtectedEvaluationResult, FaultRecord>;
}

/// Deterministic synthetic E012 protected evaluation runner that opens ONLY the
/// contract's 4 approved panels through the broker, verifies their digests, and
/// derives synthetic valid sets spanning empty, single, double, and triple valid outcomes.
pub struct SyntheticE012EvaluationRunner {
    pub execution_count: AtomicUsize,
}

impl SyntheticE012EvaluationRunner {
    pub fn new() -> Self {
        Self {
            execution_count: AtomicUsize::new(0),
        }
    }
}

impl Default for SyntheticE012EvaluationRunner {
    fn default() -> Self {
        Self::new()
    }
}

impl ProtectedEvaluationRunner for SyntheticE012EvaluationRunner {
    fn execute(
        &self,
        contract: &ResearchContract,
        capability: &ScopedCapability,
        fence_scope: &str,
        broker: &AuthorityBroker,
    ) -> Result<ProtectedEvaluationResult, FaultRecord> {
        self.execution_count.fetch_add(1, Ordering::SeqCst);
        let mut opened = BTreeMap::new();
        for panel_id in &contract.allowed_panel_ids {
            let payload = broker
                .open_panel(
                    capability,
                    &contract.worker_principal_id,
                    &contract.run_scope_id,
                    fence_scope,
                    panel_id,
                )
                .map_err(|e| e.to_fault_record())?;
            opened.insert(panel_id.clone(), payload.sha256);
        }

        // Deterministic synthetic outcomes across the 4 E012 tasks:
        // empty, single, double, and triple valid sets (3 non-empty out of 4).
        let mut valid_sets = BTreeMap::new();
        let outcomes: [&[u64]; 4] = [&[], &[1101], &[2101, 2102], &[3101, 3102, 3103]];
        for (idx, panel_id) in contract.allowed_panel_ids.iter().enumerate() {
            let task_id = panel_id.rsplit('.').next().unwrap_or(panel_id).to_string();
            let set = outcomes.get(idx).copied().unwrap_or(&[]).to_vec();
            valid_sets.insert(task_id, set);
        }

        Ok(ProtectedEvaluationResult {
            valid_sets,
            checks_verified: 80,
            reference_passed: true,
            two_copy_agreed: true,
            opened_panel_digests: opened,
        })
    }
}

/// Deterministic fault/crash-injection boundaries covering Phase B's full fault matrix.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CrashPoint {
    BeforeTaskClaim(String),
    AfterTaskClaim(String),
    BeforeEvaluatorStartup(String),
    AfterEvaluatorStartup(String),
    BeforeAuthorityRevalidation,
    AfterAuthorityRevalidation,
    BeforeLibraryCommit(String),
    AfterLibraryCommitBeforeCheckpoint(String),
    AfterSqliteCheckpoint(String),
    BeforeFinalDisposition,
    AfterFinalDispositionBeforeComplete,
    BeforeDownstreamRelease,
    AfterDownstreamRelease,
}

/// Supervised background lease-heartbeat registry for active tasks inside `drive_run`.
///
/// Uses ONE lightweight thread per `drive_run` (woken cleanly via `Condvar` on drop),
/// adding zero per-task thread overhead while renewing long-running tasks (such as 50–130s
/// GGUF cold model loads) before TTL expiry and immediately evicting any lease whose
/// fencing token was superseded (`StoreError::FencingMismatch`).
struct ActiveLeaseState {
    stop: bool,
    leases: Vec<TaskLease>,
}

struct LeaseHeartbeatSupervisor {
    shared: Arc<(Mutex<ActiveLeaseState>, Condvar)>,
    handle: Option<std::thread::JoinHandle<()>>,
}

struct ActiveLeaseGuard {
    shared: Arc<(Mutex<ActiveLeaseState>, Condvar)>,
    task_key: String,
    fencing_token: u64,
}

impl Drop for ActiveLeaseGuard {
    fn drop(&mut self) {
        let (lock, _) = &*self.shared;
        let mut st = lock.lock().unwrap();
        st.leases
            .retain(|l| !(l.task_key == self.task_key && l.fencing_token == self.fencing_token));
    }
}

impl LeaseHeartbeatSupervisor {
    fn start(
        store: ExecutionStore,
        lease_ttl_ms: i64,
        renewal_counter: Arc<AtomicU64>,
        stale_evictions: Arc<AtomicU64>,
    ) -> Self {
        let shared = Arc::new((
            Mutex::new(ActiveLeaseState {
                stop: false,
                leases: Vec::new(),
            }),
            Condvar::new(),
        ));
        let interval_ms = ((lease_ttl_ms / 3).max(50).min(5_000)) as u64;
        let shared_bg = Arc::clone(&shared);
        let handle = std::thread::spawn(move || {
            let (lock, cvar) = &*shared_bg;
            let mut st = lock.lock().unwrap();
            loop {
                if st.stop {
                    break;
                }
                let (guard, _) = cvar
                    .wait_timeout(st, Duration::from_millis(interval_ms))
                    .unwrap();
                st = guard;
                if st.stop {
                    break;
                }
                if st.leases.is_empty() {
                    continue;
                }
                let snapshot = st.leases.clone();
                drop(st);
                let mut evicted: Vec<(String, u64)> = Vec::new();
                for lease in snapshot {
                    match store.renew_task_lease(&lease, lease_ttl_ms) {
                        Ok(_) => {
                            renewal_counter.fetch_add(1, Ordering::Relaxed);
                        }
                        Err(StoreError::FencingMismatch { .. })
                        | Err(StoreError::TaskNotFound { .. }) => {
                            stale_evictions.fetch_add(1, Ordering::Relaxed);
                            evicted.push((lease.task_key, lease.fencing_token));
                        }
                        Err(_) => {}
                    }
                }
                st = lock.lock().unwrap();
                if !evicted.is_empty() {
                    st.leases.retain(|l| {
                        !evicted
                            .iter()
                            .any(|(k, f)| k == &l.task_key && *f == l.fencing_token)
                    });
                }
            }
        });
        Self {
            shared,
            handle: Some(handle),
        }
    }

    fn register(&self, lease: &TaskLease) -> ActiveLeaseGuard {
        let (lock, _) = &*self.shared;
        lock.lock().unwrap().leases.push(lease.clone());
        ActiveLeaseGuard {
            shared: Arc::clone(&self.shared),
            task_key: lease.task_key.clone(),
            fencing_token: lease.fencing_token,
        }
    }
}

impl Drop for LeaseHeartbeatSupervisor {
    fn drop(&mut self) {
        let (lock, cvar) = &*self.shared;
        {
            let mut st = lock.lock().unwrap();
            st.stop = true;
            st.leases.clear();
            cvar.notify_all();
        }
        if let Some(h) = self.handle.take() {
            let _ = h.join();
        }
    }
}

/// Kammi Execution Controller V2.
pub struct ExecutionController {
    pub controller_id: String,
    pub store: ExecutionStore,
    pub evaluator_host: Arc<EvaluatorHost>,
    pub broker: Arc<AuthorityBroker>,
    pub repair: Arc<RepairController>,
    pub eval_runner: Arc<dyn ProtectedEvaluationRunner>,
    pub lease_ttl_ms: i64,
    pub lease_heartbeat_enabled: bool,
    pub crash_point: Option<CrashPoint>,
    heartbeat_renewals: Arc<AtomicU64>,
    heartbeat_stale_evictions: Arc<AtomicU64>,
    heartbeat_active: Arc<AtomicBool>,
}

impl ExecutionController {
    pub fn new(
        store: ExecutionStore,
        evaluator_host: Arc<EvaluatorHost>,
        broker: Arc<AuthorityBroker>,
        repair: Arc<RepairController>,
        eval_runner: Arc<dyn ProtectedEvaluationRunner>,
    ) -> Self {
        Self {
            controller_id: format!("kammi-v2-ctrl-{}", uuid::Uuid::new_v4()),
            store,
            evaluator_host,
            broker,
            repair,
            eval_runner,
            lease_ttl_ms: 60_000,
            lease_heartbeat_enabled: true,
            crash_point: None,
            heartbeat_renewals: Arc::new(AtomicU64::new(0)),
            heartbeat_stale_evictions: Arc::new(AtomicU64::new(0)),
            heartbeat_active: Arc::new(AtomicBool::new(false)),
        }
    }

    pub fn with_crash_point(mut self, point: CrashPoint) -> Self {
        self.crash_point = Some(point);
        self
    }

    pub fn with_lease_ttl_ms(mut self, ttl_ms: i64) -> Self {
        self.lease_ttl_ms = ttl_ms;
        self
    }

    pub fn with_lease_heartbeat(mut self, enabled: bool) -> Self {
        self.lease_heartbeat_enabled = enabled;
        self
    }

    pub fn heartbeat_renewals(&self) -> u64 {
        self.heartbeat_renewals.load(Ordering::Relaxed)
    }

    pub fn heartbeat_stale_evictions(&self) -> u64 {
        self.heartbeat_stale_evictions.load(Ordering::Relaxed)
    }

    pub fn fence_scope_for(run_id: &str, task_key: &str) -> String {
        format!("fence:{run_id}:{task_key}")
    }

    /// Compile a `ResearchContract` into a durable run in SQLite.
    pub fn admit_contract(
        &self,
        run_id: &str,
        contract: &ResearchContract,
    ) -> Result<RunRecord, ControllerError> {
        let plan = contract.compile()?;
        let run = self.store.create_run(run_id, &plan, &self.controller_id)?;
        Ok(run)
    }

    /// Drive a run from its current durable state until it reaches a stable state.
    ///
    /// Pass `dead_controller_id = Some(id)` ONLY when a process supervisor confirmed that
    /// `id` crashed; otherwise only expired leases (`lease_expires_ms <= now`) are reclaimed,
    /// protecting active leases held by competing live controllers.
    pub fn drive_run(
        &self,
        run_id: &str,
        contract: &ResearchContract,
    ) -> Result<RunRecord, ControllerError> {
        self.drive_run_with_recovery(run_id, contract, None)
    }

    pub fn drive_run_with_recovery(
        &self,
        run_id: &str,
        contract: &ResearchContract,
        dead_controller_id: Option<&str>,
    ) -> Result<RunRecord, ControllerError> {
        // 1. Safely reclaim ONLY expired leases (or explicitly confirmed dead controller leases).
        let _recovered =
            self.store
                .recover_expired_leases(run_id, &self.controller_id, dead_controller_id)?;

        let run = self.store.get_run(run_id)?;
        if matches!(
            run.state,
            RunState::Completed | RunState::FailedTerminal | RunState::BlockedExternal
        ) {
            return Ok(run);
        }

        if run.state != RunState::Running {
            let _ = self.store.transition_run_state(
                run_id,
                RunState::Running,
                None,
                None,
                None,
                &[],
                &self.controller_id,
                "controller_loop_started",
            );
        }

        // Promote any tasks that might have been left PENDING before a crash/restart once on entry;
        // during normal ticks `complete_task` atomically promotes newly-unblocked dependents in-tx!
        let _ = self
            .store
            .promote_runnable_tasks(run_id, &self.controller_id)?;

        // Start supervised lease heartbeat loop for the lifetime of this `drive_run` call.
        let heartbeat = if self.lease_heartbeat_enabled && self.lease_ttl_ms >= 150 {
            self.heartbeat_active.store(true, Ordering::Relaxed);
            Some(LeaseHeartbeatSupervisor::start(
                self.store.clone(),
                self.lease_ttl_ms,
                Arc::clone(&self.heartbeat_renewals),
                Arc::clone(&self.heartbeat_stale_evictions),
            ))
        } else {
            None
        };

        let initial_tasks = self.store.list_tasks(run_id)?;
        let max_ticks = (initial_tasks.len() * 16).max(128);
        let requires_authoritative_commits = initial_tasks
            .iter()
            .any(|t| matches!(t.kind, TaskKind::ExecuteProtectedEvaluation));

        for tick in 0..max_ticks {
            // Only probe for expired leases on ticks after tick 0 (tick 0 already ran recovery above).
            if tick > 0 {
                let _ = self
                    .store
                    .recover_expired_leases(run_id, &self.controller_id, None)?;
            }
            let tasks = self.store.list_tasks(run_id)?;

            // Check completion — verified at DB layer against acknowledged authoritative commits!
            if tasks.iter().all(|t| t.state == TaskState::Completed) {
                if self.crash_point == Some(CrashPoint::AfterFinalDispositionBeforeComplete) {
                    return Err(ControllerError::SimulatedCrash(
                        "after_final_disposition_before_complete".into(),
                    ));
                }
                let final_pub = tasks
                    .iter()
                    .find(|t| matches!(t.kind, TaskKind::PublishDispositionAndRelease))
                    .and_then(|t| t.output_json.as_ref())
                    .and_then(|v| serde_json::from_value::<FinalDisposition>(v.clone()).ok());
                let req_commits: &[&str] = if requires_authoritative_commits {
                    &["protected_eval_result", "final_disposition"]
                } else {
                    &[]
                };
                match self.store.transition_run_state(
                    run_id,
                    RunState::Completed,
                    None,
                    None,
                    final_pub.as_ref(),
                    req_commits,
                    &self.controller_id,
                    "all_dag_tasks_completed",
                ) {
                    Ok(()) => {}
                    // If a competing controller already marked it COMPLETED, accept cleanly.
                    Err(StoreError::IllegalRunTransition {
                        from: RunState::Completed,
                        to: RunState::Completed,
                    }) => {}
                    Err(e) => return Err(e.into()),
                }
                return Ok(self.store.get_run(run_id)?);
            }

            if let Some(failed) = tasks.iter().find(|t| t.state == TaskState::FailedTerminal) {
                let _ = self.store.transition_run_state(
                    run_id,
                    RunState::FailedTerminal,
                    None,
                    failed.last_fault.as_ref(),
                    None,
                    &[],
                    &self.controller_id,
                    &format!("terminal_failure_in_{}", failed.task_key),
                );
                return Ok(self.store.get_run(run_id)?);
            }

            let ready: Vec<TaskRecord> = ready_batch(&tasks).into_iter().cloned().collect();
            if ready.is_empty() {
                // If another live controller currently holds unexpired leases, wait briefly or yield.
                if tasks.iter().any(|t| t.state == TaskState::Running) {
                    std::thread::sleep(std::time::Duration::from_millis(5));
                    continue;
                }
                if let Some(blocked) = tasks
                    .iter()
                    .find(|t| t.state == TaskState::BlockedExternal)
                {
                    let blocker = blocked.blocker.clone().unwrap_or_else(|| ExternalBlocker {
                        lane: blocked.lane,
                        required_authority: "program-owner".into(),
                        reason: "task blocked externally".into(),
                        artifact_ref: None,
                    });
                    let _ = self.store.transition_run_state(
                        run_id,
                        RunState::BlockedExternal,
                        Some(&blocker),
                        blocked.last_fault.as_ref(),
                        None,
                        &[],
                        &self.controller_id,
                        &format!("blocked_on_{}", blocked.task_key),
                    );
                    return Ok(self.store.get_run(run_id)?);
                }
                if tasks
                    .iter()
                    .any(|t| t.state == TaskState::WaitingDependency)
                {
                    let _ = self.store.transition_run_state(
                        run_id,
                        RunState::WaitingDependency,
                        None,
                        None,
                        None,
                        &[],
                        &self.controller_id,
                        "waiting_on_external_lane",
                    );
                    return Ok(self.store.get_run(run_id)?);
                }
                break;
            }

            // Execute independent READY tasks concurrently, capping lane worker threads at 8
            // to prevent SQLite mutex pile-up on wide fan-out DAGs while preserving lane parallelism.
            let mut results: Vec<Result<(), ControllerError>> = Vec::with_capacity(ready.len());
            if ready.len() == 1 {
                results.push(self.execute_one_task(run_id, contract, &ready[0], heartbeat.as_ref()));
            } else {
                let worker_count = ready.len().min(8);
                let next_idx = AtomicUsize::new(0);
                let ready_ref = &ready;
                let hb_ref = heartbeat.as_ref();
                std::thread::scope(|scope| {
                    let mut handles = Vec::with_capacity(worker_count);
                    for _ in 0..worker_count {
                        handles.push(scope.spawn(|| {
                            let mut local_res = Vec::new();
                            loop {
                                let idx = next_idx.fetch_add(1, Ordering::Relaxed);
                                if idx >= ready_ref.len() {
                                    break;
                                }
                                local_res.push(self.execute_one_task(
                                    run_id,
                                    contract,
                                    &ready_ref[idx],
                                    hb_ref,
                                ));
                            }
                            local_res
                        }));
                    }
                    for h in handles {
                        results.extend(h.join().expect("lane worker thread panicked"));
                    }
                });
            }

            for res in results {
                res?;
            }
        }

        drop(heartbeat);
        self.heartbeat_active.store(false, Ordering::Relaxed);
        Ok(self.store.get_run(run_id)?)
    }

    fn execute_one_task(
        &self,
        run_id: &str,
        contract: &ResearchContract,
        task: &TaskRecord,
        heartbeat: Option<&LeaseHeartbeatSupervisor>,
    ) -> Result<(), ControllerError> {
        if let Some(CrashPoint::BeforeTaskClaim(ref target)) = self.crash_point {
            if target == &task.task_key {
                return Err(ControllerError::SimulatedCrash(format!(
                    "before_claim:{target}"
                )));
            }
        }

        let lease = match self.store.acquire_task_lease(
            run_id,
            &task.task_key,
            &self.controller_id,
            self.lease_ttl_ms,
        ) {
            Ok(l) => l,
            // Under competing controllers, another worker legitimately claimed this READY task first.
            Err(StoreError::IllegalTaskTransition {
                from: TaskState::Running | TaskState::Completed,
                to: TaskState::Running,
                ..
            }) => return Ok(()),
            Err(e) => return Err(e.into()),
        };

        if let Some(CrashPoint::AfterTaskClaim(ref target)) = self.crash_point {
            if target == &task.task_key {
                return Err(ControllerError::SimulatedCrash(format!(
                    "after_claim:{target}"
                )));
            }
        }

        // Register active lease with supervised heartbeat loop; auto-deregistered on drop!
        let _lease_hb_guard = heartbeat.map(|hb| hb.register(&lease));

        let exec_result = match &task.kind {
            TaskKind::VerifyFrozenContract => Ok(self.exec_verify_frozen_contract(contract)),
            TaskKind::QualifyEvaluator { evaluator_id } => {
                self.exec_qualify_evaluator(evaluator_id)
            }
            TaskKind::BindAuthorityRelay => {
                Ok(self.exec_bind_authority(run_id, contract, &lease))
            }
            TaskKind::AdmissionBarrier => self.exec_admission_barrier(run_id, contract),
            TaskKind::ExecuteProtectedEvaluation => {
                self.exec_protected_evaluation(run_id, contract, &lease)
            }
            TaskKind::PublishDispositionAndRelease => {
                self.exec_publish_disposition(run_id, contract, &lease)
            }
            TaskKind::SyntheticStep { step_id } => Ok(Ok(serde_json::json!({
                "step_id": step_id,
                "fencing_token": lease.fencing_token,
                "ok": true,
            }))),
        }?;

        match exec_result {
            Ok(output_val) => {
                if let Some(CrashPoint::AfterLibraryCommitBeforeCheckpoint(ref target)) =
                    self.crash_point
                {
                    if target == &task.task_key {
                        return Err(ControllerError::SimulatedCrash(format!(
                            "after_commit_before_checkpoint:{target}"
                        )));
                    }
                }
                match self.store.complete_task(&lease, &output_val) {
                    Ok(_) => {}
                    // Stale worker whose lease was reclaimed while running: never overwrite newer fence!
                    Err(StoreError::FencingMismatch { .. }) => return Ok(()),
                    Err(e) => return Err(e.into()),
                }
                if let Some(CrashPoint::AfterSqliteCheckpoint(ref target)) = self.crash_point {
                    if target == &task.task_key {
                        return Err(ControllerError::SimulatedCrash(format!(
                            "after_sqlite_checkpoint:{target}"
                        )));
                    }
                }
                if self.crash_point == Some(CrashPoint::AfterDownstreamRelease)
                    && matches!(task.kind, TaskKind::PublishDispositionAndRelease)
                {
                    return Err(ControllerError::SimulatedCrash(
                        "after_downstream_release".into(),
                    ));
                }
                Ok(())
            }
            Err(fault) => self.handle_task_fault(run_id, contract, task, &lease, fault),
        }
    }

    fn exec_verify_frozen_contract(
        &self,
        contract: &ResearchContract,
    ) -> Result<serde_json::Value, FaultRecord> {
        let digest = contract.digest_sha256();
        if contract.frozen_bindings.is_empty() || contract.allowed_panel_ids.is_empty() {
            return Err(FaultRecord {
                class: FaultClass::ContractIntegrityViolation,
                message: "frozen bindings or allowed panels cannot be empty".into(),
                details: BTreeMap::new(),
            });
        }
        for b in &contract.frozen_bindings {
            if b.sha256.len() != 64 || !b.sha256.chars().all(|c| c.is_ascii_hexdigit()) {
                return Err(FaultRecord {
                    class: FaultClass::ContractIntegrityViolation,
                    message: format!("invalid pinned SHA-256 on binding '{}'", b.name),
                    details: BTreeMap::new(),
                });
            }
        }
        Ok(serde_json::json!({
            "contract_id": contract.contract_id,
            "contract_sha256": digest,
            "frozen_binding_count": contract.frozen_bindings.len(),
            "allowed_panel_count": contract.allowed_panel_ids.len(),
            "verified": true,
        }))
    }

    fn exec_qualify_evaluator(
        &self,
        evaluator_id: &str,
    ) -> Result<Result<serde_json::Value, FaultRecord>, ControllerError> {
        if let Some(CrashPoint::BeforeEvaluatorStartup(ref id)) = self.crash_point {
            if id == evaluator_id {
                return Err(ControllerError::SimulatedCrash(format!(
                    "before_evaluator_startup:{id}"
                )));
            }
        }
        let res = self
            .evaluator_host
            .qualify(evaluator_id)
            .map(|r| serde_json::to_value(r).expect("receipt serializable"))
            .map_err(|e| e.to_fault_record());
        if res.is_ok() {
            if let Some(CrashPoint::AfterEvaluatorStartup(ref id)) = self.crash_point {
                if id == evaluator_id {
                    return Err(ControllerError::SimulatedCrash(format!(
                        "after_evaluator_startup:{id}"
                    )));
                }
            }
        }
        Ok(res)
    }

    fn exec_bind_authority(
        &self,
        run_id: &str,
        contract: &ResearchContract,
        lease: &TaskLease,
    ) -> Result<serde_json::Value, FaultRecord> {
        let fence_scope = Self::fence_scope_for(run_id, &lease.task_key);
        let cap = self
            .broker
            .mint_capability(
                &contract.worker_principal_id,
                &contract.run_scope_id,
                &contract.stage_id,
                "execute_protected_stage5",
                &contract.grant_id,
                &fence_scope,
                lease.fencing_token,
                &contract.allowed_panel_ids,
                &contract.required_approvals,
                contract.frozen_bindings.clone(),
                contract.capability_ttl_ms,
            )
            .map_err(|e| e.to_fault_record())?;
        Ok(serde_json::to_value(cap).expect("capability serializable"))
    }

    fn exec_admission_barrier(
        &self,
        run_id: &str,
        contract: &ResearchContract,
    ) -> Result<Result<serde_json::Value, FaultRecord>, ControllerError> {
        if self.crash_point == Some(CrashPoint::BeforeAuthorityRevalidation) {
            return Err(ControllerError::SimulatedCrash(
                "before_authority_revalidation".into(),
            ));
        }

        let tasks = match self.store.list_tasks(run_id) {
            Ok(t) => t,
            Err(e) => {
                return Ok(Err(FaultRecord {
                    class: FaultClass::ContractIntegrityViolation,
                    message: e.to_string(),
                    details: BTreeMap::new(),
                }));
            }
        };

        let mut eval_digests = BTreeMap::new();
        for ev in &contract.evaluators {
            let key = format!("qualify_evaluator:{}", ev.evaluator_id);
            let rec = match tasks
                .iter()
                .find(|t| t.task_key == key && t.state == TaskState::Completed)
            {
                Some(r) => r,
                None => {
                    return Ok(Err(FaultRecord {
                        class: FaultClass::ContractIntegrityViolation,
                        message: format!("evaluator '{key}' not completed at admission barrier"),
                        details: BTreeMap::new(),
                    }));
                }
            };
            let q = rec
                .output_json
                .as_ref()
                .and_then(|v| v.get("qualification_digest"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            eval_digests.insert(ev.evaluator_id.clone(), q);
        }

        let auth_task = match tasks
            .iter()
            .find(|t| t.task_key == "bind_authority_relay" && t.state == TaskState::Completed)
        {
            Some(a) => a,
            None => {
                return Ok(Err(FaultRecord {
                    class: FaultClass::AuthorityDenied,
                    message: "authority lane not completed at admission barrier".into(),
                    details: BTreeMap::new(),
                }));
            }
        };
        let cap: ScopedCapability = match auth_task
            .output_json
            .clone()
            .ok_or_else(|| "missing capability output".to_string())
            .and_then(|v| serde_json::from_value(v).map_err(|e| e.to_string()))
        {
            Ok(c) => c,
            Err(msg) => {
                return Ok(Err(FaultRecord {
                    class: FaultClass::AuthorityDenied,
                    message: msg,
                    details: BTreeMap::new(),
                }));
            }
        };

        let fence_scope = Self::fence_scope_for(run_id, "bind_authority_relay");
        if let Err(e) = self.broker.revalidate_capability(
            &cap,
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &fence_scope,
        ) {
            return Ok(Err(e.to_fault_record()));
        }

        if self.crash_point == Some(CrashPoint::AfterAuthorityRevalidation) {
            return Err(ControllerError::SimulatedCrash(
                "after_authority_revalidation".into(),
            ));
        }

        Ok(Ok(serde_json::json!({
            "barrier": "ADMITTED",
            "capability_id": cap.capability_id,
            "grant_id": cap.grant_id,
            "evaluator_digests": eval_digests,
            "revalidated_live": true,
        })))
    }

    fn exec_protected_evaluation(
        &self,
        run_id: &str,
        contract: &ResearchContract,
        lease: &TaskLease,
    ) -> Result<Result<serde_json::Value, FaultRecord>, ControllerError> {
        let fence_scope = Self::fence_scope_for(run_id, &lease.task_key);

        // Mint a fresh capability bound to THIS attempt's monotonic fencing token so any
        // prior stale worker lease is cryptographically & server-side fenced out!
        let cap = match self.broker.mint_capability(
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &contract.stage_id,
            "execute_protected_stage5",
            &contract.grant_id,
            &fence_scope,
            lease.fencing_token,
            &contract.allowed_panel_ids,
            &contract.required_approvals,
            contract.frozen_bindings.clone(),
            contract.capability_ttl_ms,
        ) {
            Ok(c) => c,
            Err(e) => return Ok(Err(e.to_fault_record())),
        };

        let commit_key = "protected_eval_result";
        let request_id = format!("kammi-v2:{run_id}:{commit_key}");

        // Execute worker through the fenced capability (strictly 4 approved panels, never master).
        let eval_res = match self
            .eval_runner
            .execute(contract, &cap, &fence_scope, &self.broker)
        {
            Ok(r) => r,
            Err(fault) => return Ok(Err(fault)),
        };

        if !eval_res.reference_passed {
            return Ok(Err(FaultRecord {
                class: FaultClass::ReferenceCheckFailed,
                message: "reference check failed; scientific stop".into(),
                details: BTreeMap::new(),
            }));
        }
        if !eval_res.two_copy_agreed {
            return Ok(Err(FaultRecord {
                class: FaultClass::NondeterministicExecution,
                message: "two-copy repeat disagreement; scientific stop".into(),
                details: BTreeMap::new(),
            }));
        }

        let payload_bytes = serde_json::to_vec(&eval_res).expect("eval result serializable");
        let payload_sha = sha256_hex(&payload_bytes);

        if let Some(CrashPoint::BeforeLibraryCommit(ref target)) = self.crash_point {
            if target == commit_key {
                return Err(ControllerError::SimulatedCrash(format!(
                    "before_library_commit:{target}"
                )));
            }
        }

        // Verify local SQLite lease is STILL current right before committing external side effect.
        if let Err(StoreError::FencingMismatch {
            expected, actual, ..
        }) = self.store.verify_lease_current(lease)
        {
            return Ok(Err(AuthorityError::StaleFencingToken {
                scope: fence_scope,
                presented: actual,
                active: expected,
            }
            .to_fault_record()));
        }

        let lib_event = match self.store.lookup_commit(run_id, commit_key) {
            Ok(Some(existing)) => {
                if existing.payload_sha256 != payload_sha {
                    return Ok(Err(AuthorityError::IdempotencyPayloadConflict {
                        request_id,
                        existing_sha256: existing.payload_sha256,
                        incoming_sha256: payload_sha,
                    }
                    .to_fault_record()));
                }
                existing
            }
            Ok(None) => {
                let committed = match self.broker.commit_protected_result(
                    &cap,
                    &contract.worker_principal_id,
                    &contract.run_scope_id,
                    &fence_scope,
                    &request_id,
                    "e012-v2-protected-label-matrix",
                    &payload_bytes,
                    &[],
                ) {
                    Ok(ev) => ev,
                    Err(e) => return Ok(Err(e.to_fault_record())),
                };
                if let Some(CrashPoint::AfterLibraryCommitBeforeCheckpoint(ref target)) =
                    self.crash_point
                {
                    if target == &lease.task_key || target == commit_key {
                        return Err(ControllerError::SimulatedCrash(format!(
                            "after_commit_before_checkpoint:{target}"
                        )));
                    }
                }
                let rec = IdempotencyCommit {
                    run_id: run_id.to_string(),
                    commit_key: commit_key.to_string(),
                    request_id,
                    library_event_id: committed.event_id,
                    artifact_id: Some(committed.artifact_id),
                    payload_sha256: payload_sha,
                };
                // Propagate persistence errors (never swallow with `let _ =`)!
                if let Err(e) = self.store.record_commit(&rec) {
                    return Err(e.into());
                }
                rec
            }
            Err(e) => return Err(e.into()),
        };

        Ok(Ok(serde_json::json!({
            "evaluation": eval_res,
            "library_event_id": lib_event.library_event_id,
            "library_artifact_id": lib_event.artifact_id,
            "payload_sha256": lib_event.payload_sha256,
        })))
    }

    fn exec_publish_disposition(
        &self,
        run_id: &str,
        contract: &ResearchContract,
        lease: &TaskLease,
    ) -> Result<Result<serde_json::Value, FaultRecord>, ControllerError> {
        if self.crash_point == Some(CrashPoint::BeforeFinalDisposition) {
            return Err(ControllerError::SimulatedCrash(
                "before_final_disposition".into(),
            ));
        }

        let fence_scope = Self::fence_scope_for(run_id, &lease.task_key);
        let tasks = self.store.list_tasks(run_id)?;

        let cap = match self.broker.mint_capability(
            &contract.worker_principal_id,
            &contract.run_scope_id,
            &contract.stage_id,
            "publish_final_disposition",
            &contract.grant_id,
            &fence_scope,
            lease.fencing_token,
            &contract.allowed_panel_ids,
            &contract.required_approvals,
            contract.frozen_bindings.clone(),
            contract.capability_ttl_ms,
        ) {
            Ok(c) => c,
            Err(e) => return Ok(Err(e.to_fault_record())),
        };

        let eval_task = match tasks
            .iter()
            .find(|t| t.task_key == "execute_protected_evaluation")
            .and_then(|t| t.output_json.as_ref())
        {
            Some(v) => v,
            None => {
                return Ok(Err(FaultRecord {
                    class: FaultClass::ContractIntegrityViolation,
                    message: "missing protected evaluation output".into(),
                    details: BTreeMap::new(),
                }));
            }
        };
        let eval_res: ProtectedEvaluationResult = match serde_json::from_value(
            eval_task
                .get("evaluation")
                .cloned()
                .unwrap_or(serde_json::Value::Null),
        ) {
            Ok(r) => r,
            Err(e) => {
                return Ok(Err(FaultRecord {
                    class: FaultClass::ContractIntegrityViolation,
                    message: format!("invalid eval output: {e}"),
                    details: BTreeMap::new(),
                }));
            }
        };

        let mut evaluator_qualifications = BTreeMap::new();
        for ev in &contract.evaluators {
            let key = format!("qualify_evaluator:{}", ev.evaluator_id);
            if let Some(d) = tasks
                .iter()
                .find(|t| t.task_key == key)
                .and_then(|t| t.output_json.as_ref())
                .and_then(|v| v.get("qualification_digest"))
                .and_then(|v| v.as_str())
            {
                evaluator_qualifications.insert(ev.evaluator_id.clone(), d.to_string());
            }
        }

        if self.crash_point == Some(CrashPoint::BeforeDownstreamRelease) {
            return Err(ControllerError::SimulatedCrash(
                "before_downstream_release".into(),
            ));
        }

        // Release ONLY legitimately satisfied downstream dependencies!
        let non_empty_valid_tasks = eval_res
            .valid_sets
            .values()
            .filter(|v| !v.is_empty())
            .count();
        let accepted = eval_res.reference_passed && eval_res.two_copy_agreed;
        let mut released = Vec::new();
        let mut withheld = Vec::new();
        for dep in &contract.downstream_dependencies {
            let ok_disp = !dep.require_accepted_disposition || accepted;
            let ok_count = non_empty_valid_tasks >= dep.required_min_valid_tasks;
            if ok_disp && ok_count {
                released.push(dep.dependency_id.clone());
            } else {
                withheld.push(dep.dependency_id.clone());
            }
        }

        let commit_key = "final_disposition";
        let request_id = format!("kammi-v2:{run_id}:{commit_key}");
        let mut disposition = FinalDisposition {
            schema: "kammi.v2.final-disposition.v1".into(),
            run_id: run_id.to_string(),
            contract_id: contract.contract_id.clone(),
            status: if accepted {
                DispositionStatus::Accepted
            } else {
                DispositionStatus::RejectedScientificStop
            },
            valid_sets: eval_res.valid_sets,
            checks_verified: eval_res.checks_verified,
            reference_passed: eval_res.reference_passed,
            evaluator_qualifications,
            library_result_seal: String::new(),
            released_downstream: released,
            withheld_downstream: withheld,
        };

        let payload_bytes = serde_json::to_vec(&disposition).expect("disposition serializable");
        let payload_sha = sha256_hex(&payload_bytes);

        if let Some(CrashPoint::BeforeLibraryCommit(ref target)) = self.crash_point {
            if target == commit_key {
                return Err(ControllerError::SimulatedCrash(format!(
                    "before_library_commit:{target}"
                )));
            }
        }

        let commit = match self.store.lookup_commit(run_id, commit_key)? {
            Some(existing) => existing,
            None => {
                let ev = match self.broker.commit_protected_result(
                    &cap,
                    &contract.worker_principal_id,
                    &contract.run_scope_id,
                    &fence_scope,
                    &request_id,
                    "kammi-v2-final-disposition",
                    &payload_bytes,
                    &[],
                ) {
                    Ok(e) => e,
                    Err(e) => return Ok(Err(e.to_fault_record())),
                };
                if let Some(CrashPoint::AfterLibraryCommitBeforeCheckpoint(ref target)) =
                    self.crash_point
                {
                    if target == &lease.task_key || target == commit_key {
                        return Err(ControllerError::SimulatedCrash(format!(
                            "after_commit_before_checkpoint:{target}"
                        )));
                    }
                }
                let rec = IdempotencyCommit {
                    run_id: run_id.to_string(),
                    commit_key: commit_key.to_string(),
                    request_id,
                    library_event_id: ev.event_id,
                    artifact_id: ev.seal_root.or(Some(ev.artifact_id)),
                    payload_sha256: payload_sha,
                };
                self.store.record_commit(&rec)?;
                rec
            }
        };

        disposition.library_result_seal = commit
            .artifact_id
            .unwrap_or_else(|| format!("sha256:{}", commit.payload_sha256));
        Ok(Ok(serde_json::to_value(&disposition).expect("disposition json")))
    }

    fn handle_task_fault(
        &self,
        run_id: &str,
        contract: &ResearchContract,
        task: &TaskRecord,
        lease: &TaskLease,
        fault: FaultRecord,
    ) -> Result<(), ControllerError> {
        // 1. Stale fencing token: our lease was already reclaimed by a newer controller; yield cleanly!
        if fault.class == FaultClass::StaleFencingToken {
            return Ok(());
        }

        // 2. Scientific stop / integrity / storage / conflict faults are terminal (NEVER repair!).
        if matches!(
            fault.class,
            FaultClass::ReferenceCheckFailed
                | FaultClass::NondeterministicExecution
                | FaultClass::ContractIntegrityViolation
                | FaultClass::EvaluatorBinaryMismatch
                | FaultClass::IdempotencyConflict
                | FaultClass::StoragePersistenceFailure
        ) {
            self.store.transition_task_state(
                run_id,
                &task.task_key,
                TaskState::FailedTerminal,
                Some(lease.fencing_token),
                false,
                Some(&fault),
                None,
                &self.controller_id,
                "terminal_scientific_or_integrity_stop",
            )?;
            return Ok(());
        }

        // 3. Genuine external authority / approval / grant dependency -> BLOCKED_EXTERNAL.
        if fault.class.is_external_authority_block() {
            let blocker = ExternalBlocker {
                lane: task.lane,
                required_authority: match fault.class {
                    FaultClass::MissingIndependentApproval => fault
                        .details
                        .get("role")
                        .cloned()
                        .unwrap_or_else(|| "independent-reviewer".into()),
                    FaultClass::GrantExpired | FaultClass::AuthorityDenied => {
                        "kammi-library-custodian".into()
                    }
                    _ => "program-owner".into(),
                },
                reason: fault.message.clone(),
                artifact_ref: None,
            };
            self.store.transition_task_state(
                run_id,
                &task.task_key,
                TaskState::BlockedExternal,
                Some(lease.fencing_token),
                false,
                Some(&fault),
                Some(&blocker),
                &self.controller_id,
                "external_authority_required",
            )?;
            return Ok(());
        }

        // 4. Repairable engineering fault -> check bounded repair budget!
        //    CRITICAL INVARIANT (Phase A): Engineering repair-budget exhaustion transitions to
        //    FAILED_TERMINAL (with FaultClass::RepairBudgetExhausted), NEVER BLOCKED_EXTERNAL!
        let next_repair_attempt = task.repair_count + 1;
        if next_repair_attempt > task.max_repairs {
            let exhausted = FaultRecord {
                class: FaultClass::RepairBudgetExhausted,
                message: format!(
                    "engineering repair budget exhausted ({}/{}) on '{}': {}",
                    task.repair_count, task.max_repairs, task.task_key, fault.message
                ),
                details: fault.details.clone(),
            };
            self.store.transition_task_state(
                run_id,
                &task.task_key,
                TaskState::FailedTerminal,
                Some(lease.fencing_token),
                false,
                Some(&exhausted),
                None,
                &self.controller_id,
                "engineering_repair_budget_exhausted",
            )?;
            return Ok(());
        }

        self.store.transition_task_state(
            run_id,
            &task.task_key,
            TaskState::Repairing,
            Some(lease.fencing_token),
            true,
            Some(&fault),
            None,
            &self.controller_id,
            "entering_bounded_repair_loop",
        )?;
        let _ = self.store.transition_run_state(
            run_id,
            RunState::Repairing,
            None,
            None,
            None,
            &[],
            &self.controller_id,
            &format!("repairing_{}", task.task_key),
        );

        let ticket = RepairTicket {
            run_id: run_id.to_string(),
            task_key: task.task_key.clone(),
            lane: task.lane,
            fault: fault.clone(),
            attempt_index: next_repair_attempt,
            max_repairs: task.max_repairs,
            allowed_fix_ids: contract.allowed_runtime_fixes.clone(),
            frozen_contract_sha256: contract.digest_sha256(),
        };

        match self.repair.handle_fault(&ticket, &self.evaluator_host) {
            Ok(RepairOutcome::RequeueForQualification { summary }) => {
                // CRITICAL INVARIANT: REPAIRING -> READY (NEVER -> COMPLETED!)
                self.store.transition_task_state(
                    run_id,
                    &task.task_key,
                    TaskState::Ready,
                    None,
                    false,
                    None,
                    None,
                    &self.controller_id,
                    &summary,
                )?;
                let _ = self.store.transition_run_state(
                    run_id,
                    RunState::Running,
                    None,
                    None,
                    None,
                    &[],
                    &self.controller_id,
                    "repair_applied_requeuing_qualification",
                );
            }
            Ok(RepairOutcome::EscalateExternal { blocker }) => {
                self.store.transition_task_state(
                    run_id,
                    &task.task_key,
                    TaskState::BlockedExternal,
                    None,
                    false,
                    Some(&fault),
                    Some(&blocker),
                    &self.controller_id,
                    "repair_agent_escalated_external_authority",
                )?;
            }
            Err(guard_err) => {
                // Forbidden agent action (frozen criteria mutation / approval minting / scope expansion)
                // is a hard engineering/governance terminal stop, NOT a missing external dependency!
                let violation = FaultRecord {
                    class: FaultClass::RepairGuardrailViolation,
                    message: format!("repair guardrail refused proposal: {guard_err}"),
                    details: fault.details.clone(),
                };
                self.store.transition_task_state(
                    run_id,
                    &task.task_key,
                    TaskState::FailedTerminal,
                    None,
                    false,
                    Some(&violation),
                    None,
                    &self.controller_id,
                    "repair_guardrail_violation",
                )?;
            }
        }
        Ok(())
    }
}

/// Helper to seed a `PersistentMockLibrary` with all valid synthetic E012 grants,
/// independent approvals, and 4 panels for CLI/integration runs.
pub fn seed_synthetic_e012_library(
    lib: &crate::broker::PersistentMockLibrary,
    contract: &ResearchContract,
    initial_outages: u32,
) {
    lib.set_transient_outages(initial_outages);
    lib.add_grant(crate::broker::LibraryGrant {
        grant_id: contract.grant_id.clone(),
        actor_id: contract.worker_principal_id.clone(),
        run_id: contract.run_scope_id.clone(),
        stage_id: contract.stage_id.clone(),
        allowed_panel_ids: contract.allowed_panel_ids.clone(),
        expires_ms: crate::model::now_ms() + 3_600_000,
        revoked: false,
    });
    for (role, disp) in &contract.required_approvals {
        lib.add_approval(crate::broker::IndependentApproval {
            role: role.clone(),
            approver: format!("independent-{role}"),
            seal_root: format!("sha256:{}", sha256_hex(role.as_bytes())),
            artifact_sha256: sha256_hex(disp.as_bytes()),
            disposition: disp.clone(),
        });
    }
    for panel_id in &contract.allowed_panel_ids {
        lib.add_panel(
            panel_id.clone(),
            format!("// synthetic protected check for {panel_id}\n").into_bytes(),
        );
    }
    // Also add an UNAPPROVED 5th panel to prove the broker refuses unauthorized panel access.
    lib.add_panel(
        "rdc.e012.stage5.family1.unauthorized_panel_9f72",
        b"// forbidden out-of-scope panel\n".to_vec(),
    );
}
