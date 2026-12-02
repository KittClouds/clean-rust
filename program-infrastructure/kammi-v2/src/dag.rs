//! Executable Dependency Graph (DAG) validation and scheduling.
//!
//! Replaces sequential script chains with an upfront validated graph where
//! independent lanes run concurrently and barriers enforce strict join preconditions.

use crate::model::{Lane, TaskKind, TaskRecord, TaskState};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet, VecDeque};
use thiserror::Error;

#[derive(Debug, Error, PartialEq, Eq)]
pub enum DagError {
    #[error("empty execution plan")]
    EmptyPlan,
    #[error("duplicate task key: {0}")]
    DuplicateTask(String),
    #[error("task '{task}' depends on unknown task '{missing}'")]
    MissingDependency { task: String, missing: String },
    #[error("task '{0}' cannot depend on itself")]
    SelfDependency(String),
    #[error("dependency cycle detected involving: {0:?}")]
    CycleDetected(Vec<String>),
}

/// Static node specification emitted by the Contract Compiler.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TaskSpec {
    pub task_key: String,
    pub lane: Lane,
    pub kind: TaskKind,
    pub depends_on: Vec<String>,
    pub max_attempts: u32,
    pub max_repairs: u32,
}

/// Validated executable DAG plan ready to persist into SQLite.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExecutionPlan {
    pub contract_id: String,
    pub contract_sha256: String,
    pub tasks: Vec<TaskSpec>,
    pub topological_order: Vec<String>,
}

impl ExecutionPlan {
    /// Validate acyclicity, uniqueness, and dependency closure via Kahn's algorithm.
    pub fn build(
        contract_id: impl Into<String>,
        contract_sha256: impl Into<String>,
        tasks: Vec<TaskSpec>,
    ) -> Result<Self, DagError> {
        if tasks.is_empty() {
            return Err(DagError::EmptyPlan);
        }

        let mut seen = BTreeSet::new();
        for t in &tasks {
            if !seen.insert(t.task_key.clone()) {
                return Err(DagError::DuplicateTask(t.task_key.clone()));
            }
        }

        let mut indegree: BTreeMap<String, usize> = BTreeMap::new();
        let mut dependents: BTreeMap<String, Vec<String>> = BTreeMap::new();

        for t in &tasks {
            indegree.insert(t.task_key.clone(), 0);
            dependents.entry(t.task_key.clone()).or_default();
        }

        for t in &tasks {
            let mut dedup_deps = BTreeSet::new();
            for dep in &t.depends_on {
                if dep == &t.task_key {
                    return Err(DagError::SelfDependency(t.task_key.clone()));
                }
                if !seen.contains(dep) {
                    return Err(DagError::MissingDependency {
                        task: t.task_key.clone(),
                        missing: dep.clone(),
                    });
                }
                if dedup_deps.insert(dep.clone()) {
                    *indegree.get_mut(&t.task_key).unwrap() += 1;
                    dependents
                        .get_mut(dep)
                        .unwrap()
                        .push(t.task_key.clone());
                }
            }
        }

        let mut queue: VecDeque<String> = indegree
            .iter()
            .filter_map(|(k, &deg)| if deg == 0 { Some(k.clone()) } else { None })
            .collect();

        let mut order = Vec::with_capacity(tasks.len());
        while let Some(node) = queue.pop_front() {
            order.push(node.clone());
            if let Some(children) = dependents.get(&node) {
                for child in children {
                    let deg = indegree.get_mut(child).unwrap();
                    *deg -= 1;
                    if *deg == 0 {
                        queue.push_back(child.clone());
                    }
                }
            }
        }

        if order.len() != tasks.len() {
            let cycle_nodes: Vec<String> = indegree
                .into_iter()
                .filter_map(|(k, deg)| if deg > 0 { Some(k) } else { None })
                .collect();
            return Err(DagError::CycleDetected(cycle_nodes));
        }

        Ok(Self {
            contract_id: contract_id.into(),
            contract_sha256: contract_sha256.into(),
            tasks,
            topological_order: order,
        })
    }
}

/// Compute which `Pending` tasks have all dependencies `Completed` and can become `Ready`.
pub fn newly_runnable_tasks(tasks: &[TaskRecord]) -> Vec<String> {
    let completed: BTreeSet<&str> = tasks
        .iter()
        .filter(|t| t.state == TaskState::Completed)
        .map(|t| t.task_key.as_str())
        .collect();

    tasks
        .iter()
        .filter(|t| t.state == TaskState::Pending)
        .filter(|t| t.depends_on.iter().all(|dep| completed.contains(dep.as_str())))
        .map(|t| t.task_key.clone())
        .collect()
}

/// Return all currently `Ready` tasks that may execute concurrently across lanes.
pub fn ready_batch(tasks: &[TaskRecord]) -> Vec<&TaskRecord> {
    tasks
        .iter()
        .filter(|t| t.state == TaskState::Ready)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn node(key: &str, deps: &[&str]) -> TaskSpec {
        TaskSpec {
            task_key: key.to_string(),
            lane: Lane::ContractVerify,
            kind: TaskKind::VerifyFrozenContract,
            depends_on: deps.iter().map(|s| s.to_string()).collect(),
            max_attempts: 3,
            max_repairs: 2,
        }
    }

    #[test]
    fn rejects_cycle_and_missing_dependency() {
        let err = ExecutionPlan::build("c", "00", vec![node("a", &["b"]), node("b", &["a"])])
            .unwrap_err();
        assert!(matches!(err, DagError::CycleDetected(_)));

        let err2 = ExecutionPlan::build("c", "00", vec![node("a", &["ghost"])]).unwrap_err();
        assert!(matches!(err2, DagError::MissingDependency { .. }));
    }

    #[test]
    fn computes_valid_topological_order_for_parallel_lanes() {
        let plan = ExecutionPlan::build(
            "e012",
            "abcd",
            vec![
                node("verify", &[]),
                node("eval_small", &["verify"]),
                node("eval_large", &["verify"]),
                node("authority", &["verify"]),
                node("barrier", &["eval_small", "eval_large", "authority"]),
            ],
        )
        .unwrap();
        assert_eq!(plan.topological_order[0], "verify");
        assert_eq!(plan.topological_order.last().unwrap(), "barrier");
    }
}
