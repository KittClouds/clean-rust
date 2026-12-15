//! Contract Compiler: converts frozen scientific contracts (e.g., E012 Stage 5)
//! into a validated, typed executable DAG before launching any work.

use crate::dag::{DagError, ExecutionPlan, TaskSpec};
use crate::evaluator::{EvaluatorSpec, InitializationContract};
use crate::model::{sha256_hex, DownstreamDependency, EvidenceBinding, Lane, TaskKind};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

/// Frozen scientific contract compiled by V2 without altering scientific criteria.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ResearchContract {
    pub contract_id: String,
    pub experiment: String,
    pub run_scope_id: String,
    pub stage_id: String,
    pub worker_principal_id: String,
    pub grant_id: String,
    pub allowed_panel_ids: BTreeSet<String>,
    pub required_approvals: Vec<(String, String)>,
    pub frozen_bindings: Vec<EvidenceBinding>,
    pub evaluators: Vec<EvaluatorSpec>,
    pub allowed_runtime_fixes: BTreeSet<String>,
    pub downstream_dependencies: Vec<DownstreamDependency>,
    pub max_task_attempts: u32,
    pub max_repair_attempts: u32,
    pub capability_ttl_ms: i64,
}

impl ResearchContract {
    /// Deterministic SHA-256 identity over the canonical contract JSON.
    pub fn digest_sha256(&self) -> String {
        let bytes = serde_json::to_vec(self).expect("ResearchContract is serializable");
        sha256_hex(&bytes)
    }

    /// Compile this contract into a validated executable DAG:
    ///
    /// ```text
    ///                 verify_frozen_contract
    ///                   /        |         \
    ///   qualify_evaluator:small  qualify_evaluator:large  bind_authority_relay
    ///                   \        |         /
    ///                    admission_barrier  (revalidates live grants & hashes)
    ///                            |
    ///                execute_protected_evaluation
    ///                            |
    ///                publish_disposition_and_release
    /// ```
    pub fn compile(&self) -> Result<ExecutionPlan, DagError> {
        let mut tasks = Vec::new();
        let verify_key = "verify_frozen_contract".to_string();
        tasks.push(TaskSpec {
            task_key: verify_key.clone(),
            lane: Lane::ContractVerify,
            kind: TaskKind::VerifyFrozenContract,
            depends_on: vec![],
            max_attempts: self.max_task_attempts,
            max_repairs: 0, // Frozen contract integrity violations are NEVER repairable.
        });

        let mut barrier_deps = Vec::new();
        for ev in &self.evaluators {
            let key = format!("qualify_evaluator:{}", ev.evaluator_id);
            barrier_deps.push(key.clone());
            tasks.push(TaskSpec {
                task_key: key,
                lane: Lane::Evaluator,
                kind: TaskKind::QualifyEvaluator {
                    evaluator_id: ev.evaluator_id.clone(),
                },
                depends_on: vec![verify_key.clone()],
                max_attempts: self.max_task_attempts,
                max_repairs: self.max_repair_attempts,
            });
        }

        let auth_key = "bind_authority_relay".to_string();
        barrier_deps.push(auth_key.clone());
        tasks.push(TaskSpec {
            task_key: auth_key,
            lane: Lane::Authority,
            kind: TaskKind::BindAuthorityRelay,
            depends_on: vec![verify_key],
            max_attempts: self.max_task_attempts,
            max_repairs: self.max_repair_attempts,
        });

        let barrier_key = "admission_barrier".to_string();
        tasks.push(TaskSpec {
            task_key: barrier_key.clone(),
            lane: Lane::AdmissionBarrier,
            kind: TaskKind::AdmissionBarrier,
            depends_on: barrier_deps,
            max_attempts: self.max_task_attempts,
            max_repairs: 0,
        });

        let eval_key = "execute_protected_evaluation".to_string();
        tasks.push(TaskSpec {
            task_key: eval_key.clone(),
            lane: Lane::ProtectedEval,
            kind: TaskKind::ExecuteProtectedEvaluation,
            depends_on: vec![barrier_key],
            max_attempts: self.max_task_attempts,
            max_repairs: 0, // No candidate repair or substitution under protected evaluation.
        });

        tasks.push(TaskSpec {
            task_key: "publish_disposition_and_release".to_string(),
            lane: Lane::DownstreamRelease,
            kind: TaskKind::PublishDispositionAndRelease,
            depends_on: vec![eval_key],
            max_attempts: self.max_task_attempts,
            max_repairs: 0,
        });

        ExecutionPlan::build(&self.contract_id, self.digest_sha256(), tasks)
    }

    /// Canonical synthetic E012 Stage 5 first-cell contract matching the real four-panel
    /// `repo_0 x PC x family_0` structure (using synthetic panel/binary pins).
    pub fn synthetic_e012_first_cell() -> Self {
        let mut panels = BTreeSet::new();
        panels.insert("rdc.e012.stage5.family0.bea451c31f077e5d130a969af322d7cd".into());
        panels.insert("rdc.e012.stage5.family0.945b957329a25fd9f17c88d0475f3ea1".into());
        panels.insert("rdc.e012.stage5.family0.0853c564a8856a6a2aec1abf73c663a0".into());
        panels.insert("rdc.e012.stage5.family0.e746771b06dcc6b36232b3bcafd215a6".into());

        let mut fixes = BTreeSet::new();
        fixes.insert("skip_two_token_compatibility_probe_render_only".into());

        Self {
            contract_id: "e012.pc.family0.stage5.synthetic.v2".into(),
            experiment: "E012".into(),
            run_scope_id: "rdc.e012.pc.family0.stage5.v1".into(),
            stage_id: "rdc.e012.pc.family0.stage5.production.v1".into(),
            worker_principal_id: "rdc.e012.family0.stage5.relay.v1".into(),
            grant_id: "e012-family0-stage5-grant-v1".into(),
            allowed_panel_ids: panels,
            required_approvals: vec![
                ("leakage_reviewer".into(), "CLEARED".into()),
                ("independent_writer_appointment".into(), "APPOINTED".into()),
            ],
            frozen_bindings: vec![
                EvidenceBinding {
                    name: "E012-POSITIVE-CONTROL-BANK-CONSTRUCTION-SPEC-v1.3.md".into(),
                    sha256: "7d4be952441f9619c876a2080d19d0d1d7ce57bf52d59f7f12a84a4ac7a3b254".into(),
                    kind: "scientific_spec".into(),
                },
                EvidenceBinding {
                    name: "label_matrix.py".into(),
                    sha256: "db319f36f02377d24cd341374cf29756ebbecd0c8e9b80b7d8d2a2ed6335b977".into(),
                    kind: "frozen_matrix_runner".into(),
                },
            ],
            evaluators: vec![
                EvaluatorSpec {
                    evaluator_id: "small".into(),
                    model_alias: "e012-small-render-only".into(),
                    binary_sha256: sha256_hex(b"pinned-e012-small-evaluator-v1"),
                    require_render_only_guard: true,
                    init_contract: InitializationContract::WarmQualified {
                        max_init_ms: 5_000,
                        max_render_ms: 1_000,
                        require_fresh_task_state: true,
                    },
                },
                EvaluatorSpec {
                    evaluator_id: "large".into(),
                    model_alias: "e012-large-render-only".into(),
                    binary_sha256: sha256_hex(b"pinned-e012-large-evaluator-v1"),
                    require_render_only_guard: true,
                    init_contract: InitializationContract::WarmQualified {
                        max_init_ms: 5_000,
                        max_render_ms: 1_000,
                        require_fresh_task_state: true,
                    },
                },
            ],
            allowed_runtime_fixes: fixes,
            downstream_dependencies: vec![
                DownstreamDependency {
                    dependency_id: "e012_positive_control_model_run".into(),
                    description: "Release qualified family_0 positive-control bank to model run".into(),
                    require_accepted_disposition: true,
                    required_min_valid_tasks: 3,
                },
                DownstreamDependency {
                    dependency_id: "e013_d_c_unconditional_full_bank".into(),
                    description: "Requires all 4 tasks to have non-empty valid sets (should stay withheld if 1 task has empty valid set)".into(),
                    require_accepted_disposition: true,
                    required_min_valid_tasks: 4,
                },
            ],
            max_task_attempts: 4,
            max_repair_attempts: 2,
            capability_ttl_ms: 300_000,
        }
    }
}
