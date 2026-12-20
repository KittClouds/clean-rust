use crate::{HostBridge, SandboxBudget, SandboxError, SandboxExecutionResult};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::time::Instant;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
pub enum NativePlanStep {
    CallTool {
        bind: String,
        tool: String,
        args: Value,
    },
    ToHandle {
        bind: String,
        from: String,
        kind: String,
        generation_pin: Option<String>,
    },
    FilterHandle {
        bind: String,
        handle_var: String,
        field: String,
        equals: Option<Value>,
        contains: Option<String>,
    },
    TopKHandle {
        bind: String,
        handle_var: String,
        k: usize,
        sort_by: String,
        descending: bool,
    },
    TakeHandle {
        bind: String,
        handle_var: String,
        limit: usize,
        offset: usize,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NativePlanProgram {
    pub steps: Vec<NativePlanStep>,
    pub return_var: String,
}

/// Candidate A: Declarative native bounded plan executor (non-Turing-complete control baseline).
pub fn execute_native_plan(
    plan: &NativePlanProgram,
    bridge: &mut dyn HostBridge,
    budget: &SandboxBudget,
) -> Result<SandboxExecutionResult, SandboxError> {
    let start = Instant::now();
    let mut env: BTreeMap<String, Value> = BTreeMap::new();

    for step in &plan.steps {
        if start.elapsed().as_millis() as u64 > budget.wall_ms {
            return Err(SandboxError::WallTimeExceeded);
        }
        match step {
            NativePlanStep::CallTool { bind, tool, args } => {
                let res = bridge.invoke_tool(tool, args.clone())?;
                env.insert(bind.clone(), res);
            }
            NativePlanStep::ToHandle {
                bind,
                from,
                kind,
                generation_pin,
            } => {
                let items = env
                    .get(from)
                    .cloned()
                    .ok_or_else(|| SandboxError::GuestRuntime(format!("missing binding {from}")))?;
                let res = bridge.handle_op(json!({
                    "op": "create",
                    "kind": kind,
                    "items": items,
                    "generation_pin": generation_pin,
                }))?;
                env.insert(bind.clone(), res);
            }
            NativePlanStep::FilterHandle {
                bind,
                handle_var,
                field,
                equals,
                contains,
            } => {
                let handle_id = env
                    .get(handle_var)
                    .and_then(|v| v.get("handle_id"))
                    .and_then(Value::as_str)
                    .ok_or_else(|| SandboxError::GuestRuntime(format!("missing handle {handle_var}")))?;
                let res = bridge.handle_op(json!({
                    "op": "filter",
                    "handle_id": handle_id,
                    "expr": { "field": field, "equals": equals, "contains": contains },
                }))?;
                env.insert(bind.clone(), res);
            }
            NativePlanStep::TopKHandle {
                bind,
                handle_var,
                k,
                sort_by,
                descending,
            } => {
                let handle_id = env
                    .get(handle_var)
                    .and_then(|v| v.get("handle_id"))
                    .and_then(Value::as_str)
                    .ok_or_else(|| SandboxError::GuestRuntime(format!("missing handle {handle_var}")))?;
                let res = bridge.handle_op(json!({
                    "op": "top_k",
                    "handle_id": handle_id,
                    "k": k,
                    "sortBy": sort_by,
                    "descending": descending,
                }))?;
                env.insert(bind.clone(), res);
            }
            NativePlanStep::TakeHandle {
                bind,
                handle_var,
                limit,
                offset,
            } => {
                let handle_id = env
                    .get(handle_var)
                    .and_then(|v| v.get("handle_id"))
                    .and_then(Value::as_str)
                    .ok_or_else(|| SandboxError::GuestRuntime(format!("missing handle {handle_var}")))?;
                let res = bridge.handle_op(json!({
                    "op": "take",
                    "handle_id": handle_id,
                    "limit": limit,
                    "offset": offset,
                }))?;
                env.insert(bind.clone(), res);
            }
        }
    }

    let output = env.get(&plan.return_var).cloned().unwrap_or(Value::Null);
    Ok(SandboxExecutionResult {
        output,
        wall_ms: start.elapsed().as_millis() as u64,
        worker_recycled: false,
    })
}
