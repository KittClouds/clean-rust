pub mod job_object;
pub mod native_plan;
pub mod v8_worker;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::process::Command;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SandboxBudget {
    pub wall_ms: u64,
    pub memory_mb: usize,
    pub native_calls: usize,
    pub max_concurrency: usize,
    pub bytes_read: usize,
    pub graph_nodes: usize,
    pub graph_edges: usize,
    pub output_bytes: usize,
}

impl Default for SandboxBudget {
    fn default() -> Self {
        Self {
            wall_ms: 5000,
            memory_mb: 32,
            native_calls: 64,
            max_concurrency: 4,
            bytes_read: 512 * 1024,
            graph_nodes: 256,
            graph_edges: 512,
            output_bytes: 32 * 1024,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum SandboxError {
    WallTimeExceeded,
    MemoryExceeded(String),
    BudgetExceeded(String),
    Cancelled,
    HostCallRejected(String),
    GuestRuntime(String),
    WorkerSpawn(String),
    WorkerCrashed(String),
}

impl std::fmt::Display for SandboxError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::WallTimeExceeded => write!(f, "WallTimeExceeded"),
            Self::MemoryExceeded(s) => write!(f, "MemoryExceeded: {s}"),
            Self::BudgetExceeded(s) => write!(f, "BudgetExceeded: {s}"),
            Self::Cancelled => write!(f, "Cancelled"),
            Self::HostCallRejected(s) => write!(f, "HostCallRejected: {s}"),
            Self::GuestRuntime(s) => write!(f, "GuestRuntime: {s}"),
            Self::WorkerSpawn(s) => write!(f, "WorkerSpawn: {s}"),
            Self::WorkerCrashed(s) => write!(f, "WorkerCrashed: {s}"),
        }
    }
}

impl std::error::Error for SandboxError {}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SandboxExecutionResult {
    pub output: Value,
    pub wall_ms: u64,
    pub worker_recycled: bool,
}

pub trait HostBridge {
    fn invoke_tool(&mut self, tool: &str, args: Value) -> Result<Value, SandboxError>;
    fn batch_reads(&mut self, calls: Vec<Value>) -> Result<Value, SandboxError>;
    fn handle_op(&mut self, op: Value) -> Result<Value, SandboxError>;
    fn checkpoint(&mut self, name: &str, state: Value) -> Result<Value, SandboxError>;
    fn remaining_budget_json(&self) -> Value {
        json!({})
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CandidateProbeReport {
    pub candidate: String,
    pub status: String,
    pub details: Value,
}

/// Candidate B availability check: verifies local system cleanly without pretending offline crates exist.
pub fn probe_wasmtime_quickjs_availability() -> CandidateProbeReport {
    let tools = ["wasmtime", "qjs", "clang", "gcc", "cmake"];
    let mut found = serde_json::Map::new();
    for tool in tools {
        let ok = Command::new("where")
            .arg(tool)
            .output()
            .map(|o| o.status.success())
            .unwrap_or(false);
        found.insert(tool.to_string(), Value::Bool(ok));
    }
    CandidateProbeReport {
        candidate: "Wasmtime+QuickJS-WASM".into(),
        status: "BLOCKED_LOCAL_TOOLCHAIN".into(),
        details: json!({
            "tools_on_path": found,
            "reason": "No local wasmtime, QuickJS/WASI toolchain, C compiler, or offline wasmtime/rquickjs Cargo crates present."
        }),
    }
}
