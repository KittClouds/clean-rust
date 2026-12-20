use serde::{Deserialize, Serialize};

use crate::scheduler::BackpressureMode;

/// Section 6 / 09-10 telemetry JSON schema (`D09-07`).
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct OrganGenerationReport {
    pub source_gen: u64,
    pub structure_gen: u64,
    pub chrysalis_gen: u64,
    pub genesis_gen: u64,
    pub first_breath_gen: u64,
    pub pharos_gen: u64,
    pub permission_epoch: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct OrganQueueDepths {
    pub journal_pending: usize,
    pub scheduler_pending: usize,
    pub first_breath_offline_queue: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MaintenanceHealthSnapshot {
    pub schema_version: String,
    pub captured_ms: u64,
    pub generations: OrganGenerationReport,
    pub generation_lag: u64,
    pub queues: OrganQueueDepths,
    pub coalescing_ratio: f64,
    pub memory_working_set_mb: u64,
    pub backpressure_mode: BackpressureMode,
    pub degraded_semantic_coverage: bool,
    pub filtered_self_events: u64,
    pub quarantined_worktrees: Vec<String>,
    pub offline_worktrees: Vec<String>,
    pub last_full_parity_ok: bool,
    pub last_full_parity_ms: Option<u64>,
}
