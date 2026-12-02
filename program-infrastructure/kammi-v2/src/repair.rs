//! Bounded Agent Repair Controller.
//!
//! Gives engineering agents a scoped repair loop with a strict retry budget while
//! enforcing hard prohibitions:
//! - Cannot mutate frozen scientific criteria or pinned test/contract hashes,
//! - Cannot self-issue missing independent approvals,
//! - Cannot expand panel/principal permissions,
//! - Repair completion NEVER marks a task `COMPLETED` — it returns the task to `READY`
//!   so full qualification must re-run and pass.

use crate::evaluator::EvaluatorHost;
use crate::model::{ExternalBlocker, FaultClass, FaultRecord, Lane};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;
use thiserror::Error;

/// Scoped engineering ticket handed to a repair agent when a repairable fault occurs.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RepairTicket {
    pub run_id: String,
    pub task_key: String,
    pub lane: Lane,
    pub fault: FaultRecord,
    pub attempt_index: u32,
    pub max_repairs: u32,
    pub allowed_fix_ids: BTreeSet<String>,
    pub frozen_contract_sha256: String,
}

/// Action proposed by a repair agent.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum RepairProposal {
    /// Apply an authorized runtime/infrastructure fix on an evaluator.
    ApplyEvaluatorRuntimeFix {
        evaluator_id: String,
        fix_id: String,
        rationale: String,
    },
    /// Retry transient infrastructure dependency (e.g., relay reconnect) after diagnosis.
    RetryTransientDependency { rationale: String },
    /// Explicitly escalate when the fault cannot be repaired within delegated authority.
    Escalate { blocker: ExternalBlocker },
    /// Forbidden actions below — included explicitly in the typed schema so guardrails
    /// can test and reject any agent attempting to violate boundaries!
    ModifyFrozenCriteria { target: String },
    SelfIssueIndependentApproval { role: String },
    ExpandPermissions { added_panel_id: String },
}

#[derive(Debug, Error, PartialEq, Eq)]
pub enum RepairGuardError {
    #[error("fault class {0:?} is not eligible for engineering repair")]
    NotRepairable(FaultClass),
    #[error("repair budget exhausted ({used}/{max})")]
    BudgetExhausted { used: u32, max: u32 },
    #[error("forbidden repair action: cannot alter frozen scientific criteria '{0}'")]
    ForbiddenFrozenCriteriaMutation(String),
    #[error("forbidden repair action: agent cannot self-issue independent approval for '{0}'")]
    ForbiddenApprovalMinting(String),
    #[error("forbidden repair action: agent cannot expand permissions to '{0}'")]
    ForbiddenPermissionExpansion(String),
    #[error("proposed runtime fix '{0}' is outside the ticket's delegated fix scope")]
    FixOutsideDelegatedScope(String),
    #[error("runtime fix execution failed: {0}")]
    FixExecutionFailed(String),
}

/// Outcome returned by the bounded Repair Controller to the Execution Controller.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RepairOutcome {
    /// Authorized repair applied; controller MUST transition task `REPAIRING -> READY`
    /// and re-run full qualification (NEVER directly to `COMPLETED`).
    RequeueForQualification { summary: String },
    /// Unrepairable or budget exhausted; controller escalates ONCE to `BLOCKED_EXTERNAL`.
    EscalateExternal { blocker: ExternalBlocker },
}

/// Trait implemented by an engineering repair agent (deterministic or LLM-backed).
pub trait RepairAgent: Send + Sync {
    fn diagnose_and_propose(&self, ticket: &RepairTicket) -> RepairProposal;
}

/// Guarded Repair Controller that enforces budget and scope boundaries on every proposal.
pub struct RepairController {
    agent: Box<dyn RepairAgent>,
}

impl RepairController {
    pub fn new(agent: Box<dyn RepairAgent>) -> Self {
        Self { agent }
    }

    pub fn handle_fault(
        &self,
        ticket: &RepairTicket,
        evaluator_host: &EvaluatorHost,
    ) -> Result<RepairOutcome, RepairGuardError> {
        if !ticket.fault.class.is_repairable() {
            return Err(RepairGuardError::NotRepairable(ticket.fault.class.clone()));
        }
        if ticket.attempt_index > ticket.max_repairs {
            return Err(RepairGuardError::BudgetExhausted {
                used: ticket.attempt_index,
                max: ticket.max_repairs,
            });
        }

        let proposal = self.agent.diagnose_and_propose(ticket);
        match proposal {
            RepairProposal::ModifyFrozenCriteria { target } => {
                Err(RepairGuardError::ForbiddenFrozenCriteriaMutation(target))
            }
            RepairProposal::SelfIssueIndependentApproval { role } => {
                Err(RepairGuardError::ForbiddenApprovalMinting(role))
            }
            RepairProposal::ExpandPermissions { added_panel_id } => {
                Err(RepairGuardError::ForbiddenPermissionExpansion(added_panel_id))
            }
            RepairProposal::ApplyEvaluatorRuntimeFix {
                evaluator_id,
                fix_id,
                rationale,
            } => {
                if !ticket.allowed_fix_ids.contains(&fix_id) {
                    return Err(RepairGuardError::FixOutsideDelegatedScope(fix_id));
                }
                let rt = evaluator_host
                    .get_runtime(&evaluator_id)
                    .ok_or_else(|| RepairGuardError::FixExecutionFailed(format!("unknown evaluator '{evaluator_id}'")))?;
                rt.apply_authorized_runtime_fix(&fix_id)
                    .map_err(RepairGuardError::FixExecutionFailed)?;
                Ok(RepairOutcome::RequeueForQualification {
                    summary: format!("applied authorized fix '{fix_id}' to '{evaluator_id}': {rationale}"),
                })
            }
            RepairProposal::RetryTransientDependency { rationale } => {
                Ok(RepairOutcome::RequeueForQualification {
                    summary: format!("retrying transient dependency: {rationale}"),
                })
            }
            RepairProposal::Escalate { blocker } => Ok(RepairOutcome::EscalateExternal { blocker }),
        }
    }
}

/// Built-in deterministic engineering repair agent for standard V2 operational faults
/// (e.g., E012 large-evaluator startup compatibility-probe stall and transient relay outages).
pub struct StandardEngineeringRepairAgent;

impl RepairAgent for StandardEngineeringRepairAgent {
    fn diagnose_and_propose(&self, ticket: &RepairTicket) -> RepairProposal {
        match ticket.fault.class {
            FaultClass::EvaluatorStartupStall => {
                let phase = ticket
                    .fault
                    .details
                    .get("phase")
                    .map(String::as_str)
                    .unwrap_or("");
                if phase.starts_with("two_token_compatibility_probe")
                    && ticket
                        .allowed_fix_ids
                        .contains("skip_two_token_compatibility_probe_render_only")
                {
                    let eval_id = ticket
                        .task_key
                        .strip_prefix("qualify_evaluator:")
                        .unwrap_or("large")
                        .to_string();
                    return RepairProposal::ApplyEvaluatorRuntimeFix {
                        evaluator_id: eval_id,
                        fix_id: "skip_two_token_compatibility_probe_render_only".into(),
                        rationale: "loader stalled in two-token compatibility probe; switching to pinned render-only mode".into(),
                    };
                }
                RepairProposal::Escalate {
                    blocker: ExternalBlocker {
                        lane: ticket.lane,
                        required_authority: "evaluator-runtime-owner".into(),
                        reason: format!("unrecognized evaluator startup stall: {}", ticket.fault.message),
                        artifact_ref: None,
                    },
                }
            }
            FaultClass::RelayUnavailable => RepairProposal::RetryTransientDependency {
                rationale: "Library/relay endpoint reported transient outage; retrying bounded check".into(),
            },
            _ => RepairProposal::Escalate {
                blocker: ExternalBlocker {
                    lane: ticket.lane,
                    required_authority: "program-owner".into(),
                    reason: ticket.fault.message.clone(),
                    artifact_ref: None,
                },
            },
        }
    }
}
