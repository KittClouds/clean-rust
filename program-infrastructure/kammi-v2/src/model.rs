//! Core domain types for Kammi V2: Research Execution Engine.
//!
//! Operational scheduling state lives in SQLite (`store`); authoritative
//! scientific evidence and lineage remain in frozen Kammi Library V1 (`broker`).

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::fmt;

/// Canonical V2 run lifecycle states.
///
/// Key invariants:
/// - `Repairing` can NEVER transition directly to `Completed`.
/// - `BlockedExternal` is reserved STRICTLY for genuine external authority /
///   approval / grant dependencies and must always carry a structured `ExternalBlocker`.
/// - Exhausted engineering repair budgets and scientific stops transition to
///   `FailedTerminal` with a structured `FaultRecord`, NEVER `BlockedExternal`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum RunState {
    Ready,
    Running,
    Repairing,
    WaitingDependency,
    BlockedExternal,
    Completed,
    FailedTerminal,
}

impl RunState {
    pub fn as_str(&self) -> &'static str {
        match self {
            RunState::Ready => "READY",
            RunState::Running => "RUNNING",
            RunState::Repairing => "REPAIRING",
            RunState::WaitingDependency => "WAITING_DEPENDENCY",
            RunState::BlockedExternal => "BLOCKED_EXTERNAL",
            RunState::Completed => "COMPLETED",
            RunState::FailedTerminal => "FAILED_TERMINAL",
        }
    }

    pub fn parse(s: &str) -> Result<Self, String> {
        match s {
            "READY" => Ok(RunState::Ready),
            "RUNNING" => Ok(RunState::Running),
            "REPAIRING" => Ok(RunState::Repairing),
            "WAITING_DEPENDENCY" => Ok(RunState::WaitingDependency),
            "BLOCKED_EXTERNAL" => Ok(RunState::BlockedExternal),
            "COMPLETED" => Ok(RunState::Completed),
            "FAILED_TERMINAL" => Ok(RunState::FailedTerminal),
            other => Err(format!("unknown RunState: {other}")),
        }
    }

    /// Guarded state machine transitions.
    /// Crucially forbids `Repairing -> Completed`.
    pub fn can_transition_to(self, next: RunState) -> bool {
        if self == next {
            return true;
        }
        match (self, next) {
            (RunState::Repairing, RunState::Completed) => false,
            (RunState::Completed, _) => false,
            (RunState::FailedTerminal, _) => false,
            (
                RunState::Ready,
                RunState::Running
                | RunState::WaitingDependency
                | RunState::BlockedExternal
                | RunState::FailedTerminal,
            ) => true,
            (
                RunState::Running,
                RunState::Ready
                | RunState::Repairing
                | RunState::WaitingDependency
                | RunState::BlockedExternal
                | RunState::Completed
                | RunState::FailedTerminal,
            ) => true,
            (
                RunState::Repairing,
                RunState::Ready
                | RunState::Running
                | RunState::WaitingDependency
                | RunState::BlockedExternal
                | RunState::FailedTerminal,
            ) => true,
            (
                RunState::WaitingDependency,
                RunState::Ready
                | RunState::Running
                | RunState::BlockedExternal
                | RunState::FailedTerminal,
            ) => true,
            (
                RunState::BlockedExternal,
                RunState::Ready | RunState::WaitingDependency | RunState::FailedTerminal,
            ) => true,
            _ => false,
        }
    }
}

impl fmt::Display for RunState {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

/// Per-task execution states inside the persisted DAG.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum TaskState {
    Pending,
    Ready,
    Running,
    Repairing,
    WaitingDependency,
    BlockedExternal,
    Completed,
    FailedTerminal,
}

impl TaskState {
    pub fn as_str(&self) -> &'static str {
        match self {
            TaskState::Pending => "PENDING",
            TaskState::Ready => "READY",
            TaskState::Running => "RUNNING",
            TaskState::Repairing => "REPAIRING",
            TaskState::WaitingDependency => "WAITING_DEPENDENCY",
            TaskState::BlockedExternal => "BLOCKED_EXTERNAL",
            TaskState::Completed => "COMPLETED",
            TaskState::FailedTerminal => "FAILED_TERMINAL",
        }
    }

    pub fn parse(s: &str) -> Result<Self, String> {
        match s {
            "PENDING" => Ok(TaskState::Pending),
            "READY" => Ok(TaskState::Ready),
            "RUNNING" => Ok(TaskState::Running),
            "REPAIRING" => Ok(TaskState::Repairing),
            "WAITING_DEPENDENCY" => Ok(TaskState::WaitingDependency),
            "BLOCKED_EXTERNAL" => Ok(TaskState::BlockedExternal),
            "COMPLETED" => Ok(TaskState::Completed),
            "FAILED_TERMINAL" => Ok(TaskState::FailedTerminal),
            other => Err(format!("unknown TaskState: {other}")),
        }
    }

    /// Guarded task transitions: `Repairing` can NEVER transition directly to `Completed`.
    pub fn can_transition_to(self, next: TaskState) -> bool {
        if self == next {
            return true;
        }
        match (self, next) {
            (TaskState::Repairing, TaskState::Completed) => false,
            (TaskState::Completed, _) => false,
            (TaskState::FailedTerminal, _) => false,
            (
                TaskState::Pending,
                TaskState::Ready | TaskState::BlockedExternal | TaskState::FailedTerminal,
            ) => true,
            (
                TaskState::Ready,
                TaskState::Running
                | TaskState::WaitingDependency
                | TaskState::BlockedExternal
                | TaskState::FailedTerminal,
            ) => true,
            (
                TaskState::Running,
                TaskState::Ready
                | TaskState::Repairing
                | TaskState::WaitingDependency
                | TaskState::BlockedExternal
                | TaskState::Completed
                | TaskState::FailedTerminal,
            ) => true,
            (
                TaskState::Repairing,
                TaskState::Ready
                | TaskState::WaitingDependency
                | TaskState::BlockedExternal
                | TaskState::FailedTerminal,
            ) => true,
            (
                TaskState::WaitingDependency,
                TaskState::Ready | TaskState::BlockedExternal | TaskState::FailedTerminal,
            ) => true,
            (
                TaskState::BlockedExternal,
                TaskState::Ready | TaskState::WaitingDependency | TaskState::FailedTerminal,
            ) => true,
            _ => false,
        }
    }
}

/// Execution lane ownership for concurrent DAG scheduling.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Lane {
    ContractVerify,
    Evaluator,
    Authority,
    AdmissionBarrier,
    ProtectedEval,
    DownstreamRelease,
}

impl Lane {
    pub fn as_str(&self) -> &'static str {
        match self {
            Lane::ContractVerify => "contract_verify",
            Lane::Evaluator => "evaluator",
            Lane::Authority => "authority",
            Lane::AdmissionBarrier => "admission_barrier",
            Lane::ProtectedEval => "protected_eval",
            Lane::DownstreamRelease => "downstream_release",
        }
    }

    pub fn parse(s: &str) -> Result<Self, String> {
        match s {
            "contract_verify" => Ok(Lane::ContractVerify),
            "evaluator" => Ok(Lane::Evaluator),
            "authority" => Ok(Lane::Authority),
            "admission_barrier" => Ok(Lane::AdmissionBarrier),
            "protected_eval" => Ok(Lane::ProtectedEval),
            "downstream_release" => Ok(Lane::DownstreamRelease),
            other => Err(format!("unknown Lane: {other}")),
        }
    }
}

/// Typed executable task kinds compiled from a research contract.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum TaskKind {
    VerifyFrozenContract,
    QualifyEvaluator { evaluator_id: String },
    BindAuthorityRelay,
    AdmissionBarrier,
    ExecuteProtectedEvaluation,
    PublishDispositionAndRelease,
    /// Synthetic DAG step used for dependency-heavy / parallel benchmark topologies.
    SyntheticStep { step_id: String },
}

/// Classification of operational vs scientific vs external faults.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FaultClass {
    /// Engineering fault inside delegated repair scope (e.g., evaluator startup stall).
    EvaluatorStartupStall,
    EvaluatorRenderNonDeterminism,
    EvaluatorCrossCallLeakage,
    EvaluatorInferenceGuardBreach,
    EvaluatorBinaryMismatch,
    /// Transient infrastructure/relay unavailability eligible for bounded retry/repair.
    RelayUnavailable,
    /// Authority / permission fault that MUST NOT be repaired by expanding permissions.
    AuthorityDenied,
    GrantExpired,
    MissingIndependentApproval,
    /// Stale fencing token rejected at protected Library boundary.
    StaleFencingToken,
    /// Idempotency replay conflicted with a different payload digest.
    IdempotencyConflict,
    /// Local storage / filesystem persistence failure.
    StoragePersistenceFailure,
    /// Hard scientific stop conditions (no repair or candidate substitution permitted).
    ReferenceCheckFailed,
    NondeterministicExecution,
    ContractIntegrityViolation,
    /// Engineering repair budget exhausted (NOT an external authority block!).
    RepairBudgetExhausted,
    /// Repair agent attempted a forbidden action (mutate frozen criteria / expand scope).
    RepairGuardrailViolation,
}

impl FaultClass {
    /// Only bounded engineering faults may enter `REPAIRING`.
    /// Scientific failures, stale fences, and missing independent approvals NEVER enter repair.
    pub fn is_repairable(&self) -> bool {
        matches!(
            self,
            FaultClass::EvaluatorStartupStall
                | FaultClass::EvaluatorRenderNonDeterminism
                | FaultClass::EvaluatorCrossCallLeakage
                | FaultClass::EvaluatorInferenceGuardBreach
                | FaultClass::RelayUnavailable
        )
    }

    /// True ONLY if this fault represents a genuine external authority/approval dependency.
    /// Engineering repair-budget exhaustion is explicitly NOT an external authority block!
    pub fn is_external_authority_block(&self) -> bool {
        matches!(
            self,
            FaultClass::AuthorityDenied
                | FaultClass::GrantExpired
                | FaultClass::MissingIndependentApproval
        )
    }
}

/// Structured fault record stored in checkpoints and audit logs.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FaultRecord {
    pub class: FaultClass,
    pub message: String,
    pub details: BTreeMap<String, String>,
}

/// Required payload whenever a run or task enters `BLOCKED_EXTERNAL`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExternalBlocker {
    pub lane: Lane,
    pub required_authority: String,
    pub reason: String,
    pub artifact_ref: Option<String>,
}

/// Immutable evidence binding pinned by SHA-256.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct EvidenceBinding {
    pub name: String,
    pub sha256: String,
    pub kind: String,
}

/// Downstream dependency that may ONLY be released when its gate conditions pass.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownstreamDependency {
    pub dependency_id: String,
    pub description: String,
    pub require_accepted_disposition: bool,
    pub required_min_valid_tasks: usize,
}

/// Final authoritative scientific disposition published to Kammi Library V1.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FinalDisposition {
    pub schema: String,
    pub run_id: String,
    pub contract_id: String,
    pub status: DispositionStatus,
    pub valid_sets: BTreeMap<String, Vec<u64>>,
    pub checks_verified: usize,
    pub reference_passed: bool,
    pub evaluator_qualifications: BTreeMap<String, String>,
    pub library_result_seal: String,
    pub released_downstream: Vec<String>,
    pub withheld_downstream: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum DispositionStatus {
    Accepted,
    RejectedScientificStop,
    BlockedExternal,
}

/// Persisted node in the executable DAG.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TaskRecord {
    pub run_id: String,
    pub task_key: String,
    pub lane: Lane,
    pub kind: TaskKind,
    pub state: TaskState,
    pub depends_on: Vec<String>,
    pub attempt_count: u32,
    pub max_attempts: u32,
    pub repair_count: u32,
    pub max_repairs: u32,
    pub fencing_token: u64,
    pub lease_owner: Option<String>,
    pub lease_expires_ms: Option<i64>,
    pub output_json: Option<serde_json::Value>,
    pub output_sha256: Option<String>,
    pub last_fault: Option<FaultRecord>,
    pub blocker: Option<ExternalBlocker>,
}

/// High-level persisted run record.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RunRecord {
    pub run_id: String,
    pub contract_id: String,
    pub contract_sha256: String,
    pub state: RunState,
    pub blocker: Option<ExternalBlocker>,
    pub last_fault: Option<FaultRecord>,
    pub disposition: Option<FinalDisposition>,
    pub created_ms: i64,
    pub updated_ms: i64,
}

/// Audit log entry in SQLite `run_events`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RunAuditEvent {
    pub seq: i64,
    pub run_id: String,
    pub task_key: Option<String>,
    pub event_type: String,
    pub actor: String,
    pub detail_json: serde_json::Value,
    pub timestamp_ms: i64,
}

/// Scientific completion efficiency and autonomous recovery telemetry across runs.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct CompletionEfficiencyMetrics {
    pub experiments_submitted: u64,
    pub experiments_completed: u64,
    pub completion_efficiency: f64,
    pub recoverable_failures_resolved_autonomously: u64,
    /// Time spent inside `REPAIRING` state deciding & applying authorized fixes.
    pub repair_decision_elapsed_ms: u64,
    /// Full wall time from initial fault entry into `REPAIRING` until the repaired task
    /// subsequently reaches `COMPLETED` (includes full re-qualification / GGUF reload time).
    pub total_recovery_wall_ms: u64,
    pub genuine_external_blocks: u64,
    pub terminal_failures: u64,
}

/// Deterministic lowercase hex SHA-256 helper.
pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    let digest = hasher.finalize();
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write as _;
        let _ = write!(&mut out, "{:02x}", b);
    }
    out
}

pub fn now_ms() -> i64 {
    use std::time::{SystemTime, UNIX_EPOCH};
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}
