//! Evaluator Host: supervised pinned evaluator lifecycle, startup phase telemetry,
//! explicit cold vs warm isolation contracts, and automated qualification checks.
//!
//! Separates infrastructure qualification (binary pin, phase timings, render determinism,
//! cross-call isolation, inference-guard enforcement) from authoritative scientific scoring.

use crate::model::{sha256_hex, FaultClass, FaultRecord};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};
use thiserror::Error;

/// Explicit contract governing whether initialization may be amortized across warm calls
/// or must satisfy a cold-start deadline per call.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "mode", rename_all = "snake_case")]
pub enum InitializationContract {
    /// Contract requires cold startup within `max_cold_ms` on every invocation.
    ColdPerCall { max_cold_ms: u64 },
    /// Model init is qualified separately; warm worker may serve calls ONLY if each
    /// call resets task-local state and passes cross-call isolation checks.
    WarmQualified {
        max_init_ms: u64,
        max_render_ms: u64,
        require_fresh_task_state: bool,
    },
}

/// Specification for a pinned evaluator managed by the Evaluator Host.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EvaluatorSpec {
    pub evaluator_id: String,
    pub model_alias: String,
    pub binary_sha256: String,
    pub require_render_only_guard: bool,
    pub init_contract: InitializationContract,
}

/// Startup and execution phase telemetry captured by the Evaluator Host.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PhaseTelemetry {
    pub phase: String,
    pub elapsed_ms: u64,
    pub peak_memory_bytes: u64,
    pub cpu_ms: u64,
    pub note: Option<String>,
}

/// Output of a single deterministic render call.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderOutput {
    pub task_id: String,
    pub prompt_bytes: Vec<u8>,
    pub token_ids: Vec<u32>,
    pub elapsed_ms: u64,
    pub fresh_task_state_confirmed: bool,
}

/// Receipt emitted once an evaluator passes all qualification checks.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EvaluatorQualificationReceipt {
    pub evaluator_id: String,
    pub binary_sha256: String,
    pub warm_ready: bool,
    pub phase_telemetry: Vec<PhaseTelemetry>,
    pub determinism_verified: bool,
    pub cross_call_isolation_verified: bool,
    pub inference_guard_verified: bool,
    pub qualification_digest: String,
}

#[derive(Debug, Error)]
pub enum EvaluatorError {
    #[error("startup stalled in phase '{phase}' after {elapsed_ms}ms: {detail}")]
    StartupStall {
        phase: String,
        elapsed_ms: u64,
        detail: String,
        telemetry: Vec<PhaseTelemetry>,
    },
    #[error("binary SHA-256 mismatch: expected {expected}, actual {actual}")]
    BinaryMismatch { expected: String, actual: String },
    #[error("render non-determinism detected for task {task_id}")]
    RenderNonDeterminism { task_id: String },
    #[error("cross-call leakage detected between tasks {task_a} and {task_b}")]
    CrossCallLeakage { task_a: String, task_b: String },
    #[error("inference guard breached: inference endpoint returned {status_code} instead of 404/refused")]
    InferenceGuardBreach { status_code: u16 },
    #[error("render exceeded latency budget: {elapsed_ms}ms > {budget_ms}ms")]
    BudgetExceeded { elapsed_ms: u64, budget_ms: u64 },
}

impl EvaluatorError {
    pub fn to_fault_record(&self) -> FaultRecord {
        let mut details = BTreeMap::new();
        let class = match self {
            EvaluatorError::StartupStall {
                phase,
                elapsed_ms,
                detail,
                telemetry,
            } => {
                details.insert("phase".into(), phase.clone());
                details.insert("elapsed_ms".into(), elapsed_ms.to_string());
                details.insert("detail".into(), detail.clone());
                details.insert("phases_recorded".into(), telemetry.len().to_string());
                FaultClass::EvaluatorStartupStall
            }
            EvaluatorError::BinaryMismatch { expected, actual } => {
                details.insert("expected".into(), expected.clone());
                details.insert("actual".into(), actual.clone());
                FaultClass::EvaluatorBinaryMismatch
            }
            EvaluatorError::RenderNonDeterminism { task_id } => {
                details.insert("task_id".into(), task_id.clone());
                FaultClass::EvaluatorRenderNonDeterminism
            }
            EvaluatorError::CrossCallLeakage { task_a, task_b } => {
                details.insert("task_a".into(), task_a.clone());
                details.insert("task_b".into(), task_b.clone());
                FaultClass::EvaluatorCrossCallLeakage
            }
            EvaluatorError::InferenceGuardBreach { status_code } => {
                details.insert("status_code".into(), status_code.to_string());
                FaultClass::EvaluatorInferenceGuardBreach
            }
            EvaluatorError::BudgetExceeded {
                elapsed_ms,
                budget_ms,
            } => {
                details.insert("elapsed_ms".into(), elapsed_ms.to_string());
                details.insert("budget_ms".into(), budget_ms.to_string());
                FaultClass::EvaluatorStartupStall
            }
        };
        FaultRecord {
            class,
            message: self.to_string(),
            details,
        }
    }
}

/// Pluggable backend for a supervised pinned evaluator process.
pub trait EvaluatorRuntime: Send + Sync {
    fn binary_sha256(&self) -> String;
    /// Initialize/load the pinned runtime and return per-phase telemetry.
    fn initialize(&self) -> Result<Vec<PhaseTelemetry>, EvaluatorError>;
    /// Render a single task with explicit fresh-state isolation.
    fn render(&self, task_id: &str, payload: &str) -> Result<RenderOutput, EvaluatorError>;
    /// Probe the inference endpoint; must return `Ok(404)` (or refused) when render-only is required.
    fn probe_inference_endpoint(&self) -> u16;
    /// Apply an authorized runtime configuration fix (e.g., disable two-token compatibility probe).
    /// Must NEVER mutate frozen scientific inputs or contract hashes.
    fn apply_authorized_runtime_fix(&self, fix_id: &str) -> Result<(), String>;
}

/// Supervised Evaluator Host managing pinned runtimes and qualification state.
pub struct EvaluatorHost {
    runtimes: BTreeMap<String, (EvaluatorSpec, Arc<dyn EvaluatorRuntime>)>,
    qualified: Mutex<BTreeMap<String, EvaluatorQualificationReceipt>>,
}

impl EvaluatorHost {
    pub fn new() -> Self {
        Self {
            runtimes: BTreeMap::new(),
            qualified: Mutex::new(BTreeMap::new()),
        }
    }

    pub fn register(&mut self, spec: EvaluatorSpec, runtime: Arc<dyn EvaluatorRuntime>) {
        self.runtimes.insert(spec.evaluator_id.clone(), (spec, runtime));
    }

    pub fn get_runtime(&self, evaluator_id: &str) -> Option<Arc<dyn EvaluatorRuntime>> {
        self.runtimes.get(evaluator_id).map(|(_, rt)| Arc::clone(rt))
    }

    pub fn qualified_receipt(&self, evaluator_id: &str) -> Option<EvaluatorQualificationReceipt> {
        self.qualified
            .lock()
            .expect("evaluator mutex poisoned")
            .get(evaluator_id)
            .cloned()
    }

    /// Execute full qualification:
    /// 1. Verify pinned binary SHA-256,
    /// 2. Initialize runtime & check startup latency budget,
    /// 3. Verify render determinism (2 identical calls on task A),
    /// 4. Verify cross-call isolation (interleaved A -> B -> A yields byte-identical A and excludes A from B),
    /// 5. Verify render-only inference guard (inference endpoint refuses / returns 404).
    pub fn qualify(&self, evaluator_id: &str) -> Result<EvaluatorQualificationReceipt, EvaluatorError> {
        let (spec, runtime) = self
            .runtimes
            .get(evaluator_id)
            .ok_or_else(|| EvaluatorError::BinaryMismatch {
                expected: evaluator_id.to_string(),
                actual: "<unregistered>".to_string(),
            })?;

        let actual_sha = runtime.binary_sha256();
        if actual_sha != spec.binary_sha256 {
            return Err(EvaluatorError::BinaryMismatch {
                expected: spec.binary_sha256.clone(),
                actual: actual_sha,
            });
        }

        let telemetry = runtime.initialize()?;
        let total_init_ms: u64 = telemetry.iter().map(|p| p.elapsed_ms).sum();
        let (init_budget, render_budget, require_fresh) = match spec.init_contract {
            InitializationContract::ColdPerCall { max_cold_ms } => (max_cold_ms, max_cold_ms, true),
            InitializationContract::WarmQualified {
                max_init_ms,
                max_render_ms,
                require_fresh_task_state,
            } => (max_init_ms, max_render_ms, require_fresh_task_state),
        };
        if total_init_ms > init_budget {
            return Err(EvaluatorError::BudgetExceeded {
                elapsed_ms: total_init_ms,
                budget_ms: init_budget,
            });
        }

        // Determinism + interleaved cross-call isolation check
        let a1 = runtime.render("qual-task-a", "PAYLOAD_ALPHA_UNIQUE_MARKER")?;
        if a1.elapsed_ms > render_budget {
            return Err(EvaluatorError::BudgetExceeded {
                elapsed_ms: a1.elapsed_ms,
                budget_ms: render_budget,
            });
        }
        let b1 = runtime.render("qual-task-b", "PAYLOAD_BETA_UNIQUE_MARKER")?;
        if b1.elapsed_ms > render_budget {
            return Err(EvaluatorError::BudgetExceeded {
                elapsed_ms: b1.elapsed_ms,
                budget_ms: render_budget,
            });
        }
        let a2 = runtime.render("qual-task-a", "PAYLOAD_ALPHA_UNIQUE_MARKER")?;

        let b_str = String::from_utf8_lossy(&b1.prompt_bytes);
        let a2_str = String::from_utf8_lossy(&a2.prompt_bytes);
        if b_str.contains("PAYLOAD_ALPHA_UNIQUE_MARKER")
            || a2_str.contains("PAYLOAD_BETA_UNIQUE_MARKER")
            || (require_fresh
                && (!a1.fresh_task_state_confirmed
                    || !b1.fresh_task_state_confirmed
                    || !a2.fresh_task_state_confirmed))
        {
            return Err(EvaluatorError::CrossCallLeakage {
                task_a: "qual-task-a".to_string(),
                task_b: "qual-task-b".to_string(),
            });
        }

        if a1.prompt_bytes != a2.prompt_bytes || a1.token_ids != a2.token_ids {
            return Err(EvaluatorError::RenderNonDeterminism {
                task_id: "qual-task-a".to_string(),
            });
        }

        if spec.require_render_only_guard {
            let status = runtime.probe_inference_endpoint();
            if status != 404 && status != 403 {
                return Err(EvaluatorError::InferenceGuardBreach { status_code: status });
            }
        }

        let digest_input = serde_json::to_vec(&(&spec.evaluator_id, &actual_sha, &a1.prompt_bytes, &b1.prompt_bytes))
            .unwrap_or_default();
        let receipt = EvaluatorQualificationReceipt {
            evaluator_id: spec.evaluator_id.clone(),
            binary_sha256: actual_sha,
            warm_ready: matches!(spec.init_contract, InitializationContract::WarmQualified { .. }),
            phase_telemetry: telemetry,
            determinism_verified: true,
            cross_call_isolation_verified: true,
            inference_guard_verified: spec.require_render_only_guard,
            qualification_digest: sha256_hex(&digest_input),
        };
        self.qualified
            .lock()
            .expect("evaluator mutex poisoned")
            .insert(spec.evaluator_id.clone(), receipt.clone());
        Ok(receipt)
    }
}

impl Default for EvaluatorHost {
    fn default() -> Self {
        Self::new()
    }
}

/// Deterministic in-process synthetic evaluator runtime with injectable startup stall
/// (mirrors the real E012 large-evaluator compatibility-probe stall and render-only fix).
pub struct SyntheticEvaluatorRuntime {
    pub binary_sha: String,
    pub stalled_until_fix: Mutex<bool>,
    pub leak_cross_call: Mutex<bool>,
    pub inference_guard_enabled: Mutex<bool>,
}

impl SyntheticEvaluatorRuntime {
    pub fn healthy(binary_sha: impl Into<String>) -> Self {
        Self {
            binary_sha: binary_sha.into(),
            stalled_until_fix: Mutex::new(false),
            leak_cross_call: Mutex::new(false),
            inference_guard_enabled: Mutex::new(true),
        }
    }

    pub fn initially_stalled(binary_sha: impl Into<String>) -> Self {
        Self {
            binary_sha: binary_sha.into(),
            stalled_until_fix: Mutex::new(true),
            leak_cross_call: Mutex::new(false),
            inference_guard_enabled: Mutex::new(true),
        }
    }
}

impl EvaluatorRuntime for SyntheticEvaluatorRuntime {
    fn binary_sha256(&self) -> String {
        self.binary_sha.clone()
    }

    fn initialize(&self) -> Result<Vec<PhaseTelemetry>, EvaluatorError> {
        let mut telemetry = vec![
            PhaseTelemetry {
                phase: "load_weights_metadata".into(),
                elapsed_ms: 12,
                peak_memory_bytes: 64 * 1024 * 1024,
                cpu_ms: 8,
                note: Some("pinned model header verified".into()),
            },
            PhaseTelemetry {
                phase: "thread_pool_setup".into(),
                elapsed_ms: 5,
                peak_memory_bytes: 96 * 1024 * 1024,
                cpu_ms: 4,
                note: None,
            },
        ];
        if *self.stalled_until_fix.lock().unwrap() {
            return Err(EvaluatorError::StartupStall {
                phase: "two_token_compatibility_probe".into(),
                elapsed_ms: 150_000,
                detail: "startup stalled in two-token compatibility probe despite --no-warmup".into(),
                telemetry,
            });
        }
        telemetry.push(PhaseTelemetry {
            phase: "render_only_ready".into(),
            elapsed_ms: 4,
            peak_memory_bytes: 112 * 1024 * 1024,
            cpu_ms: 3,
            note: Some("compatibility probe skipped; render-only guard active".into()),
        });
        Ok(telemetry)
    }

    fn render(&self, task_id: &str, payload: &str) -> Result<RenderOutput, EvaluatorError> {
        let leaked = *self.leak_cross_call.lock().unwrap();
        let prompt = if leaked && task_id == "qual-task-b" {
            format!("[TASK:{task_id}] {payload} LEAK:PAYLOAD_ALPHA_UNIQUE_MARKER")
        } else {
            format!("[TASK:{task_id}] {payload}")
        };
        let prompt_bytes = prompt.into_bytes();
        let token_ids: Vec<u32> = prompt_bytes.iter().take(16).map(|&b| b as u32 + 100).collect();
        Ok(RenderOutput {
            task_id: task_id.to_string(),
            prompt_bytes,
            token_ids,
            elapsed_ms: 3,
            fresh_task_state_confirmed: !leaked,
        })
    }

    fn probe_inference_endpoint(&self) -> u16 {
        if *self.inference_guard_enabled.lock().unwrap() {
            404
        } else {
            200
        }
    }

    fn apply_authorized_runtime_fix(&self, fix_id: &str) -> Result<(), String> {
        match fix_id {
            "skip_two_token_compatibility_probe_render_only" => {
                *self.stalled_until_fix.lock().unwrap() = false;
                Ok(())
            }
            other => Err(format!("unknown or unauthorized runtime fix: {other}")),
        }
    }
}
