use std::collections::{BTreeMap, BinaryHeap};
use std::cmp::Ordering;
use std::time::{Duration, Instant};

use foundry_contract::WorktreeId;
use serde::{Deserialize, Serialize};

/// Section 6 / 09-02 explicit maintenance priorities P0 (highest) .. P6 (lowest).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum MaintenancePriority {
    P0PermissionOrSecurity = 0,
    P1InteractiveQueryVerification = 1,
    P2ActiveWorktreeSourceAndStructure = 2,
    P3ChrysalisAndGenesisLexical = 3,
    P4PharosDifferentialGraph = 4,
    P5FirstBreathE1Embedding = 5,
    P6BackgroundReconciliationAndCompaction = 6,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BackpressureMode {
    Normal,
    ElevatedCoalescing,
    DeferredLowPriority,
    CircuitBreakerGpuOffline,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ResourceEnvelopeConfig {
    pub single_file_coalesce_ms: u64,
    pub burst_coalesce_ms: u64,
    pub max_pending_before_elevate: usize,
    pub max_pending_before_defer_p5_p6: usize,
    pub max_memory_mb: u64,
    pub max_cpu_utilization_pct: f64,
    pub gpu_circuit_breaker_failures: u32,
}

impl Default for ResourceEnvelopeConfig {
    fn default() -> Self {
        Self {
            single_file_coalesce_ms: 45,
            burst_coalesce_ms: 180,
            max_pending_before_elevate: 1_000,
            max_pending_before_defer_p5_p6: 5_000,
            max_memory_mb: 768,
            max_cpu_utilization_pct: 65.0,
            gpu_circuit_breaker_failures: 3,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ScheduledWorkItem {
    pub id: u64,
    pub priority: MaintenancePriority,
    pub worktree_id: WorktreeId,
    pub rel_path: String,
    pub batch_size: usize,
    pub enqueued_order: u64,
}

#[derive(Clone, Debug)]
struct HeapItem {
    item: ScheduledWorkItem,
}

impl PartialEq for HeapItem {
    fn eq(&self, other: &Self) -> bool {
        self.item.priority == other.item.priority && self.item.enqueued_order == other.item.enqueued_order
    }
}
impl Eq for HeapItem {}
impl PartialOrd for HeapItem {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for HeapItem {
    fn cmp(&self, other: &Self) -> Ordering {
        // Min-heap by priority number (0 is highest), then FIFO order
        other
            .item
            .priority
            .cmp(&self.item.priority)
            .then_with(|| other.item.enqueued_order.cmp(&self.item.enqueued_order))
    }
}

/// P0-P6 priority scheduler with adaptive burst coalescing, resource backpressure, and GPU circuit breaker.
pub struct PriorityScheduler {
    config: ResourceEnvelopeConfig,
    heap: BinaryHeap<HeapItem>,
    coalesced_keys: BTreeMap<(MaintenancePriority, String, String), usize>,
    next_order: u64,
    raw_enqueued: u64,
    collapsed_by_coalesce: u64,
    gpu_consecutive_failures: u32,
    gpu_circuit_open_until: Option<Instant>,
    last_memory_mb: u64,
    last_cpu_pct: f64,
}

impl PriorityScheduler {
    pub fn new(config: ResourceEnvelopeConfig) -> Self {
        Self {
            config,
            heap: BinaryHeap::new(),
            coalesced_keys: BTreeMap::new(),
            next_order: 1,
            raw_enqueued: 0,
            collapsed_by_coalesce: 0,
            gpu_consecutive_failures: 0,
            gpu_circuit_open_until: None,
            last_memory_mb: 0,
            last_cpu_pct: 0.0,
        }
    }

    pub fn enqueue(&mut self, priority: MaintenancePriority, worktree_id: WorktreeId, rel_path: String, batch_size: usize) {
        self.raw_enqueued += 1;
        let key = (priority, worktree_id.0.clone(), rel_path.clone());
        if let Some(count) = self.coalesced_keys.get_mut(&key) {
            *count += batch_size.max(1);
            self.collapsed_by_coalesce += 1;
            return;
        }
        self.coalesced_keys.insert(key, batch_size.max(1));
        let order = self.next_order;
        self.next_order += 1;
        self.heap.push(HeapItem {
            item: ScheduledWorkItem {
                id: order,
                priority,
                worktree_id,
                rel_path,
                batch_size,
                enqueued_order: order,
            },
        });
    }

    pub fn update_resource_telemetry(&mut self, memory_mb: u64, cpu_pct: f64) {
        self.last_memory_mb = memory_mb;
        self.last_cpu_pct = cpu_pct;
    }

    pub fn record_gpu_failure(&mut self) {
        self.gpu_consecutive_failures += 1;
        if self.gpu_consecutive_failures >= self.config.gpu_circuit_breaker_failures {
            self.gpu_circuit_open_until = Some(Instant::now() + Duration::from_secs(15));
        }
    }

    pub fn record_gpu_success(&mut self) {
        self.gpu_consecutive_failures = 0;
        self.gpu_circuit_open_until = None;
    }

    pub fn gpu_circuit_open(&self) -> bool {
        self.gpu_circuit_open_until
            .map(|until| Instant::now() < until)
            .unwrap_or(false)
    }

    pub fn mode(&self) -> BackpressureMode {
        if self.gpu_circuit_open() {
            return BackpressureMode::CircuitBreakerGpuOffline;
        }
        let pending = self.heap.len();
        if pending >= self.config.max_pending_before_defer_p5_p6
            || self.last_memory_mb >= self.config.max_memory_mb
            || self.last_cpu_pct >= self.config.max_cpu_utilization_pct
        {
            BackpressureMode::DeferredLowPriority
        } else if pending >= self.config.max_pending_before_elevate {
            BackpressureMode::ElevatedCoalescing
        } else {
            BackpressureMode::Normal
        }
    }

    pub fn effective_coalesce_window(&self) -> Duration {
        match self.mode() {
            BackpressureMode::Normal => Duration::from_millis(self.config.single_file_coalesce_ms),
            _ => Duration::from_millis(self.config.burst_coalesce_ms),
        }
    }

    /// Pops next eligible item honoring backpressure (defers P5/P6 when overloaded, never blocks P0/P1).
    pub fn pop_next_eligible(&mut self) -> Option<ScheduledWorkItem> {
        let defer_low = matches!(self.mode(), BackpressureMode::DeferredLowPriority);
        let top = self.heap.peek()?;
        if defer_low && top.item.priority >= MaintenancePriority::P5FirstBreathE1Embedding {
            return None;
        }
        let popped = self.heap.pop()?.item;
        let key = (popped.priority, popped.worktree_id.0.clone(), popped.rel_path.clone());
        let merged_count = self.coalesced_keys.remove(&key).unwrap_or(popped.batch_size);
        Some(ScheduledWorkItem {
            batch_size: merged_count,
            ..popped
        })
    }

    pub fn pending_len(&self) -> usize {
        self.heap.len()
    }

    pub fn coalescing_ratio(&self) -> f64 {
        if self.raw_enqueued == 0 {
            1.0
        } else {
            (self.raw_enqueued - self.collapsed_by_coalesce).max(1) as f64 / self.raw_enqueued as f64
        }
    }

    pub fn raw_enqueued(&self) -> u64 {
        self.raw_enqueued
    }

    pub fn collapsed_count(&self) -> u64 {
        self.collapsed_by_coalesce
    }
}
