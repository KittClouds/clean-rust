//! Minimal default-OFF Phoenix Native staging & shadow integration for `It3_RevC`
//! (`phoenix-qps-revc-adapter`) inside `phoenix-memory-coordinator`.
//!
//! Preserves unchanged `phoenix-lexical-qps` V2.01 and default incumbent recall behavior:
//! - Default config (`QpsRevCStagingConfig::default()`): `staging_installed = false`,
//!   `initial_mode = QpsRevCStagingMode::DisabledIncumbentL0`. Zero RevC build or query work.
//! - Live atomic mode switch (`QpsRevCStagingControl`): supports live runtime toggling
//!   (`DisabledIncumbentL0 -> OptInStagingRevC -> DisabledIncumbentL0`) and instant rollback
//!   without restarting the coordinator or republishing the generation.
//! - Out-of-band shadow mode (`QpsRevCStagingMode::ShadowOutOfBand`): executes on a dedicated
//!   background worker thread behind a bounded `sync_channel` (`try_send` sheds on queue full)
//!   and `catch_unwind` fault isolation after authoritative `ContextPacket` has already been
//!   sent to the caller.
//! - Fail-closed provenance verification (`verify_context_item_provenance`): verifies source
//!   SHA-256 and byte-offset bounds for any `ContextItem` identically under both
//!   `DisabledIncumbentL0` and `OptInStagingRevC`, enforcing `establishes_documentary_completeness = false`.

use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, AtomicUsize, AtomicU8, Ordering};
use std::sync::mpsc::{self, Receiver, SyncSender, TrySendError};
use std::sync::{Arc, Mutex, RwLock};
use std::thread::{self, JoinHandle};

use phoenix_qps_revc_adapter::{
    expand_candidate_context, sha256_hex, AdapterSearchScratch, CandidateOriginRoute,
    ChunkProvenance, ChunkingConfig, ContextExpansionConfig, ContextExpansionError,
    ContextExpansionStatus, ExpandedCandidateContext, PhoenixQpsRevCAdapter,
    PhoenixRetrievalConfig, RetrievalMode, RetrievedCandidate, SourceByteReader, SourceDocument,
};

use crate::ContextItem;

pub const QPS_REVC_SHADOW_PATH: &str = "phoenix.lexical.qps_revc_shadow/v1";

const MODE_DISABLED_L0: u8 = 0;
const MODE_SHADOW_OUT_OF_BAND: u8 = 1;
const MODE_OPT_IN_STAGING_REVC: u8 = 2;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum QpsRevCStagingMode {
    /// Default incumbent QPS V2.01 literal recall (RevC disabled).
    #[default]
    DisabledIncumbentL0,
    /// Authoritative recall remains incumbent L0; RevC executes out-of-band on the shadow worker.
    ShadowOutOfBand,
    /// Opt-in staging mode: merges guarded `It3_RevC` alternates behind `M1_LockTopP(k_lock=8, scale=0.50)`.
    OptInStagingRevC,
}

impl QpsRevCStagingMode {
    const fn to_u8(self) -> u8 {
        match self {
            Self::DisabledIncumbentL0 => MODE_DISABLED_L0,
            Self::ShadowOutOfBand => MODE_SHADOW_OUT_OF_BAND,
            Self::OptInStagingRevC => MODE_OPT_IN_STAGING_REVC,
        }
    }

    const fn from_u8(v: u8) -> Self {
        match v {
            MODE_SHADOW_OUT_OF_BAND => Self::ShadowOutOfBand,
            MODE_OPT_IN_STAGING_REVC => Self::OptInStagingRevC,
            _ => Self::DisabledIncumbentL0,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct QpsRevCStagingConfig {
    /// Master installation switch (default: `false`). When `false`, no RevC adapter or worker is built.
    pub staging_installed: bool,
    /// Initial mode when installed (default: `QpsRevCStagingMode::DisabledIncumbentL0`).
    pub initial_mode: QpsRevCStagingMode,
    /// Bounded queue capacity for the out-of-band shadow worker (excess shadow jobs are shed).
    pub shadow_queue_capacity: usize,
    /// Deterministic shadow sampling denominator (`1` = 100%, `10` = 10%).
    pub shadow_sample_denominator: u32,
}

impl Default for QpsRevCStagingConfig {
    fn default() -> Self {
        Self {
            staging_installed: false,
            initial_mode: QpsRevCStagingMode::DisabledIncumbentL0,
            shadow_queue_capacity: 4,
            shadow_sample_denominator: 1,
        }
    }
}

impl QpsRevCStagingConfig {
    /// Enable the staging adapter & shadow worker while keeping `DisabledIncumbentL0` as initial mode.
    pub fn staging_ready_default_off() -> Self {
        Self {
            staging_installed: true,
            initial_mode: QpsRevCStagingMode::DisabledIncumbentL0,
            shadow_queue_capacity: 8,
            shadow_sample_denominator: 1,
        }
    }

    /// Controlled 10% out-of-band shadow configuration (`sample_denominator = 10`, concurrency/queue cap `8`).
    pub fn shadow_10pct_controlled() -> Self {
        Self {
            staging_installed: true,
            initial_mode: QpsRevCStagingMode::ShadowOutOfBand,
            shadow_queue_capacity: 8,
            shadow_sample_denominator: 10,
        }
    }

    pub(crate) const fn is_valid(self) -> bool {
        !self.staging_installed
            || (self.shadow_queue_capacity > 0 && self.shadow_sample_denominator > 0)
    }
}

#[derive(Clone, Debug)]
pub struct ShadowOrganicTelemetryEvent {
    pub query: String,
    pub revc_triggered: bool,
    pub l0_len: usize,
    pub top1_idf_cov: f32,
    pub guard_candidates_checked: usize,
    pub guard_rejected_total: usize,
    pub top8_identical: bool,
    pub top10_differs: bool,
    pub top20_differs: bool,
    pub top100_differs: bool,
    pub delta_unique_sources_top8: isize,
    pub delta_unique_sources_top10: isize,
    pub shadow_l0_us: f64,
    pub shadow_revc_us: f64,
    pub l0_top100_chunk_ids: Vec<u64>,
    pub revc_top100_chunk_ids: Vec<u64>,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct QpsRevCStagingRuntimeSnapshot {
    pub staging_installed: bool,
    pub active_mode: QpsRevCStagingMode,
    pub transition_epoch: u64,
    pub rollback_count: u64,
    pub incumbent_l0_recalls: u64,
    pub opt_in_revc_recalls: u64,
    pub opt_in_revc_triggered: u64,
    pub shadow_submitted: u64,
    pub shadow_completed: u64,
    pub shadow_triggered: u64,
    pub shadow_top8_identical: u64,
    pub shadow_top10_diffs: u64,
    pub shadow_top20_diffs: u64,
    pub shadow_top100_diffs: u64,
    pub shadow_shed_queue_full: u64,
    pub shadow_errors_isolated: u64,
    pub shadow_max_inflight_observed: usize,
    pub last_delta_unique_sources_top8: i64,
    pub last_delta_unique_sources_top10: i64,
}

/// Shared atomic runtime control & telemetry for Gate A live toggling and Gate B shadow monitoring.
pub struct QpsRevCStagingControl {
    staging_installed: bool,
    shadow_cap: usize,
    mode: AtomicU8,
    transition_epoch: AtomicU64,
    rollback_count: AtomicU64,
    incumbent_l0_recalls: AtomicU64,
    opt_in_revc_recalls: AtomicU64,
    opt_in_revc_triggered: AtomicU64,
    shadow_submitted: AtomicU64,
    shadow_completed: AtomicU64,
    shadow_triggered: AtomicU64,
    shadow_top8_identical: AtomicU64,
    shadow_top10_diffs: AtomicU64,
    shadow_top20_diffs: AtomicU64,
    shadow_top100_diffs: AtomicU64,
    shadow_shed_queue_full: AtomicU64,
    shadow_errors_isolated: AtomicU64,
    shadow_inflight_permits: AtomicUsize,
    shadow_max_inflight_observed: AtomicUsize,
    last_delta_unique_sources_top8: AtomicI64,
    last_delta_unique_sources_top10: AtomicI64,
    inject_shadow_fault: AtomicBool,
    pause_shadow_worker: AtomicBool,
    organic_events: Mutex<Vec<ShadowOrganicTelemetryEvent>>,
}

impl QpsRevCStagingControl {
    pub fn new(config: QpsRevCStagingConfig) -> Self {
        let initial = if config.staging_installed {
            config.initial_mode
        } else {
            QpsRevCStagingMode::DisabledIncumbentL0
        };
        Self {
            staging_installed: config.staging_installed,
            shadow_cap: config.shadow_queue_capacity.max(1),
            mode: AtomicU8::new(initial.to_u8()),
            transition_epoch: AtomicU64::new(0),
            rollback_count: AtomicU64::new(0),
            incumbent_l0_recalls: AtomicU64::new(0),
            opt_in_revc_recalls: AtomicU64::new(0),
            opt_in_revc_triggered: AtomicU64::new(0),
            shadow_submitted: AtomicU64::new(0),
            shadow_completed: AtomicU64::new(0),
            shadow_triggered: AtomicU64::new(0),
            shadow_top8_identical: AtomicU64::new(0),
            shadow_top10_diffs: AtomicU64::new(0),
            shadow_top20_diffs: AtomicU64::new(0),
            shadow_top100_diffs: AtomicU64::new(0),
            shadow_shed_queue_full: AtomicU64::new(0),
            shadow_errors_isolated: AtomicU64::new(0),
            shadow_inflight_permits: AtomicUsize::new(0),
            shadow_max_inflight_observed: AtomicUsize::new(0),
            last_delta_unique_sources_top8: AtomicI64::new(0),
            last_delta_unique_sources_top10: AtomicI64::new(0),
            inject_shadow_fault: AtomicBool::new(false),
            pause_shadow_worker: AtomicBool::new(false),
            organic_events: Mutex::new(Vec::new()),
        }
    }

    pub fn active_mode(&self) -> QpsRevCStagingMode {
        if !self.staging_installed {
            return QpsRevCStagingMode::DisabledIncumbentL0;
        }
        QpsRevCStagingMode::from_u8(self.mode.load(Ordering::Acquire))
    }

    pub fn set_mode(&self, next: QpsRevCStagingMode) -> u64 {
        if !self.staging_installed {
            return self.transition_epoch.load(Ordering::Acquire);
        }
        let prev = QpsRevCStagingMode::from_u8(self.mode.swap(next.to_u8(), Ordering::AcqRel));
        if prev == QpsRevCStagingMode::OptInStagingRevC
            && next == QpsRevCStagingMode::DisabledIncumbentL0
        {
            self.rollback_count.fetch_add(1, Ordering::Relaxed);
        }
        self.transition_epoch.fetch_add(1, Ordering::AcqRel) + 1
    }

    /// Gate A instant atomic rollback to `DisabledIncumbentL0`.
    pub fn rollback_to_incumbent_l0(&self) -> u64 {
        self.set_mode(QpsRevCStagingMode::DisabledIncumbentL0)
    }

    pub fn set_inject_shadow_fault(&self, inject: bool) {
        self.inject_shadow_fault.store(inject, Ordering::Release);
    }

    pub fn set_pause_shadow_worker(&self, pause: bool) {
        self.pause_shadow_worker.store(pause, Ordering::Release);
    }

    pub(crate) fn record_incumbent_l0_recall(&self) {
        self.incumbent_l0_recalls.fetch_add(1, Ordering::Relaxed);
    }

    pub(crate) fn record_opt_in_revc_recall(&self, triggered: bool) {
        self.opt_in_revc_recalls.fetch_add(1, Ordering::Relaxed);
        if triggered {
            self.opt_in_revc_triggered.fetch_add(1, Ordering::Relaxed);
        }
    }

    pub fn drain_organic_events(&self) -> Vec<ShadowOrganicTelemetryEvent> {
        self.organic_events
            .lock()
            .map(|mut g| std::mem::take(&mut *g))
            .unwrap_or_default()
    }

    pub fn snapshot(&self) -> QpsRevCStagingRuntimeSnapshot {
        QpsRevCStagingRuntimeSnapshot {
            staging_installed: self.staging_installed,
            active_mode: self.active_mode(),
            transition_epoch: self.transition_epoch.load(Ordering::Acquire),
            rollback_count: self.rollback_count.load(Ordering::Relaxed),
            incumbent_l0_recalls: self.incumbent_l0_recalls.load(Ordering::Relaxed),
            opt_in_revc_recalls: self.opt_in_revc_recalls.load(Ordering::Relaxed),
            opt_in_revc_triggered: self.opt_in_revc_triggered.load(Ordering::Relaxed),
            shadow_submitted: self.shadow_submitted.load(Ordering::Relaxed),
            shadow_completed: self.shadow_completed.load(Ordering::Relaxed),
            shadow_triggered: self.shadow_triggered.load(Ordering::Relaxed),
            shadow_top8_identical: self.shadow_top8_identical.load(Ordering::Relaxed),
            shadow_top10_diffs: self.shadow_top10_diffs.load(Ordering::Relaxed),
            shadow_top20_diffs: self.shadow_top20_diffs.load(Ordering::Relaxed),
            shadow_top100_diffs: self.shadow_top100_diffs.load(Ordering::Relaxed),
            shadow_shed_queue_full: self.shadow_shed_queue_full.load(Ordering::Relaxed),
            shadow_errors_isolated: self.shadow_errors_isolated.load(Ordering::Relaxed),
            shadow_max_inflight_observed: self.shadow_max_inflight_observed.load(Ordering::Relaxed),
            last_delta_unique_sources_top8: self
                .last_delta_unique_sources_top8
                .load(Ordering::Relaxed),
            last_delta_unique_sources_top10: self
                .last_delta_unique_sources_top10
                .load(Ordering::Relaxed),
        }
    }
}

enum ShadowJob {
    Evaluate { query: Arc<str> },
    Shutdown,
}

#[derive(Clone)]
pub(crate) struct QpsRevCShadowHandle {
    config: QpsRevCStagingConfig,
    control: Arc<QpsRevCStagingControl>,
    resident_adapter: Arc<RwLock<Option<Arc<PhoenixQpsRevCAdapter>>>>,
    sender: Option<SyncSender<ShadowJob>>,
    sample_counter: Arc<AtomicU64>,
}

impl QpsRevCShadowHandle {
    pub fn install_adapter(&self, adapter: Option<Arc<PhoenixQpsRevCAdapter>>) {
        if !self.config.staging_installed {
            return;
        }
        if let Ok(mut guard) = self.resident_adapter.write() {
            *guard = adapter;
        }
    }

    pub fn submit_if_shadow_active(&self, query: Arc<str>, _top_k: usize) {
        if !self.config.staging_installed
            || self.control.active_mode() != QpsRevCStagingMode::ShadowOutOfBand
        {
            return;
        }
        let seq = self.sample_counter.fetch_add(1, Ordering::Relaxed);
        let denom = u64::from(self.config.shadow_sample_denominator.max(1));
        if (seq % denom) != 0 {
            return;
        }
        self.control
            .shadow_submitted
            .fetch_add(1, Ordering::Relaxed);
        let Some(sender) = &self.sender else {
            return;
        };
        // Enforce bounded concurrency cap (`shadow_cap`) + bounded queue shedding
        let mut cur = self.control.shadow_inflight_permits.load(Ordering::Acquire);
        loop {
            if cur >= self.control.shadow_cap {
                self.control
                    .shadow_shed_queue_full
                    .fetch_add(1, Ordering::Relaxed);
                return;
            }
            match self.control.shadow_inflight_permits.compare_exchange_weak(
                cur,
                cur + 1,
                Ordering::AcqRel,
                Ordering::Acquire,
            ) {
                Ok(_) => {
                    self.control
                        .shadow_max_inflight_observed
                        .fetch_max(cur + 1, Ordering::AcqRel);
                    break;
                }
                Err(actual) => cur = actual,
            }
        }
        match sender.try_send(ShadowJob::Evaluate { query }) {
            Ok(()) => {}
            Err(TrySendError::Full(_)) | Err(TrySendError::Disconnected(_)) => {
                self.control
                    .shadow_inflight_permits
                    .fetch_sub(1, Ordering::AcqRel);
                self.control
                    .shadow_shed_queue_full
                    .fetch_add(1, Ordering::Relaxed);
            }
        }
    }

    pub fn control(&self) -> &Arc<QpsRevCStagingControl> {
        &self.control
    }
}

pub(crate) struct QpsRevCStagingController {
    handle: QpsRevCShadowHandle,
    worker: Option<JoinHandle<()>>,
}

impl QpsRevCStagingController {
    pub fn start(config: QpsRevCStagingConfig) -> Self {
        let control = Arc::new(QpsRevCStagingControl::new(config));
        let resident_adapter = Arc::new(RwLock::new(None));
        let sample_counter = Arc::new(AtomicU64::new(0));

        if !config.staging_installed {
            return Self {
                handle: QpsRevCShadowHandle {
                    config,
                    control,
                    resident_adapter,
                    sender: None,
                    sample_counter,
                },
                worker: None,
            };
        }

        let (sender, receiver) = mpsc::sync_channel(config.shadow_queue_capacity.max(1));
        let worker_control = Arc::clone(&control);
        let worker_adapter = Arc::clone(&resident_adapter);
        let worker = thread::Builder::new()
            .name("phoenix-qps-revc-shadow".to_owned())
            .spawn(move || run_shadow_worker(receiver, worker_control, worker_adapter))
            .ok();

        Self {
            handle: QpsRevCShadowHandle {
                config,
                control,
                resident_adapter,
                sender: Some(sender),
                sample_counter,
            },
            worker,
        }
    }

    pub fn handle(&self) -> QpsRevCShadowHandle {
        self.handle.clone()
    }

    pub fn control(&self) -> &Arc<QpsRevCStagingControl> {
        &self.handle.control
    }

    pub fn stop(&mut self) {
        self.handle
            .control
            .set_pause_shadow_worker(false);
        if let Some(sender) = self.handle.sender.take() {
            let _ = sender.send(ShadowJob::Shutdown);
        }
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}

fn run_shadow_worker(
    receiver: Receiver<ShadowJob>,
    control: Arc<QpsRevCStagingControl>,
    resident_adapter: Arc<RwLock<Option<Arc<PhoenixQpsRevCAdapter>>>>,
) {
    while let Ok(job) = receiver.recv() {
        while control.pause_shadow_worker.load(Ordering::Acquire) {
            thread::yield_now();
        }
        let ShadowJob::Evaluate { query } = job else {
            break;
        };

        let adapter_opt = resident_adapter.read().ok().and_then(|g| g.clone());
        let Some(adapter) = adapter_opt else {
            control
                .shadow_inflight_permits
                .fetch_sub(1, Ordering::AcqRel);
            continue;
        };

        let inject_fault = control.inject_shadow_fault.load(Ordering::Acquire);
        let outcome = catch_unwind(AssertUnwindSafe(|| {
            if inject_fault {
                panic!("Simulated shadow OptInRevC fault inside phoenix-memory-coordinator");
            }
            let mut sc = AdapterSearchScratch::for_adapter(&adapter);
            let cfg_l0 = PhoenixRetrievalConfig {
                mode: RetrievalMode::IncumbentL0,
                output_k: 100,
                ..Default::default()
            };
            let cfg_revc = PhoenixRetrievalConfig {
                mode: RetrievalMode::OptInRevC,
                output_k: 100,
                ..Default::default()
            };
            let l0_resp = adapter.search(&query, &cfg_l0, &mut sc).ok()?;
            let revc_resp = adapter.search(&query, &cfg_revc, &mut sc).ok()?;
            Some((l0_resp, revc_resp))
        }));
        control
            .shadow_inflight_permits
            .fetch_sub(1, Ordering::AcqRel);

        match outcome {
            Ok(Some((l0_resp, revc_resp))) => {
                control.shadow_completed.fetch_add(1, Ordering::Relaxed);
                if revc_resp.trigger.triggered {
                    control.shadow_triggered.fetch_add(1, Ordering::Relaxed);
                }
                let l0_ids: Vec<u64> = l0_resp
                    .candidates
                    .iter()
                    .map(|c| c.candidate_chunk_id)
                    .collect();
                let revc_ids: Vec<u64> = revc_resp
                    .candidates
                    .iter()
                    .map(|c| c.candidate_chunk_id)
                    .collect();
                let slice_eq = |a: &[u64], b: &[u64], k: usize| -> bool {
                    a.iter().take(k).eq(b.iter().take(k))
                };
                let top8_eq = slice_eq(&l0_ids, &revc_ids, 8);
                let top10_diff = !slice_eq(&l0_ids, &revc_ids, 10);
                let top20_diff = !slice_eq(&l0_ids, &revc_ids, 20);
                let top100_diff = l0_ids != revc_ids;
                if top8_eq {
                    control
                        .shadow_top8_identical
                        .fetch_add(1, Ordering::Relaxed);
                }
                if top10_diff {
                    control.shadow_top10_diffs.fetch_add(1, Ordering::Relaxed);
                }
                if top20_diff {
                    control.shadow_top20_diffs.fetch_add(1, Ordering::Relaxed);
                }
                if top100_diff {
                    control.shadow_top100_diffs.fetch_add(1, Ordering::Relaxed);
                }
                control.last_delta_unique_sources_top8.store(
                    revc_resp.source_diversity.delta_unique_sources_in_top8 as i64,
                    Ordering::Relaxed,
                );
                control.last_delta_unique_sources_top10.store(
                    revc_resp.source_diversity.delta_unique_sources_in_top10 as i64,
                    Ordering::Relaxed,
                );
                if let Ok(mut guard) = control.organic_events.lock() {
                    if guard.len() < 4096 {
                        guard.push(ShadowOrganicTelemetryEvent {
                            query: query.to_string(),
                            revc_triggered: revc_resp.trigger.triggered,
                            l0_len: revc_resp.trigger.l0_len,
                            top1_idf_cov: revc_resp.trigger.top1_idf_cov,
                            guard_candidates_checked: revc_resp.guard.candidates_checked,
                            guard_rejected_total: revc_resp.guard.rejected_total,
                            top8_identical: top8_eq,
                            top10_differs: top10_diff,
                            top20_differs: top20_diff,
                            top100_differs: top100_diff,
                            delta_unique_sources_top8: revc_resp
                                .source_diversity
                                .delta_unique_sources_in_top8,
                            delta_unique_sources_top10: revc_resp
                                .source_diversity
                                .delta_unique_sources_in_top10,
                            shadow_l0_us: l0_resp.latency_us.total_us,
                            shadow_revc_us: revc_resp.latency_us.total_us,
                            l0_top100_chunk_ids: l0_ids,
                            revc_top100_chunk_ids: revc_ids,
                        });
                    }
                }
            }
            Ok(None) | Err(_) => {
                control
                    .shadow_errors_isolated
                    .fetch_add(1, Ordering::Relaxed);
            }
        }
    }
}

/// Build an embedded `PhoenixQpsRevCAdapter` over the exact `LexicalRecallIndex` rows
/// (1-to-1 row index mapping, using single-chunk pass-through so row IDs match `0..rows.len()`).
pub(crate) fn build_staging_adapter_for_rows(
    row_sources: &[(String, String, String)],
) -> Option<Arc<PhoenixQpsRevCAdapter>> {
    if row_sources.is_empty() {
        return None;
    }
    let mut docs = Vec::with_capacity(row_sources.len());
    let mut max_len = 32 * 1024usize;
    for (idx, (src_id, src_uri, text)) in row_sources.iter().enumerate() {
        max_len = max_len.max(text.len() + 64);
        docs.push(SourceDocument {
            source_id: src_id.clone(),
            source_uri: src_uri.clone(),
            source_sha256: sha256_hex(text.as_bytes()),
            title: format!("row-{idx}"),
            body: text.clone(),
        });
    }
    // Keep 1-to-1 correspondence between LexicalRecallIndex CorpusRow index and adapter chunk ID
    // (chunks in `LexicalRecallIndex` are already pre-chunked structural document slices or turns).
    let chunk_cfg = ChunkingConfig {
        max_chunk_bytes: max_len,
        max_chunk_segments: 4_000,
    };
    PhoenixQpsRevCAdapter::build(&docs, chunk_cfg)
        .ok()
        .map(Arc::new)
}

/// Fail-closed provenance & adjacent-context verification for a `ContextItem` returned by
/// `DualFaceIngestionCoordinator::try_recall` (Boundary 1 & Boundary 2).
///
/// Behaves identically whether the item was retrieved under `DisabledIncumbentL0` or
/// `OptInStagingRevC`. Also verifies that the extracted byte slice matches `item.content_hash`
/// (`blake3`), failing closed on any source SHA-256 drift, missing source, or slice mismatch.
pub fn verify_context_item_provenance(
    item: &ContextItem,
    source_uri: &str,
    expected_source_sha256: &str,
    was_chunked: bool,
    store: &dyn SourceByteReader,
    cfg: ContextExpansionConfig,
) -> ExpandedCandidateContext {
    let cand = RetrievedCandidate {
        candidate_chunk_id: item.content_id,
        rank: (item.ordinal as usize) + 1,
        l0_rank: Some((item.ordinal as usize) + 1),
        l0_score: Some((item.score_micros as f32) / 1_000_000.0),
        origin_route: CandidateOriginRoute::L0Incumbent,
        source_provenance: ChunkProvenance {
            chunk_external_id: item.content_id,
            source_id: format!("source-{}", item.source_id.0),
            source_uri: source_uri.to_string(),
            source_sha256: expected_source_sha256.to_string(),
            chunk_index: item.ordinal as usize,
            total_chunks: if was_chunked { 2 } else { 1 },
            byte_start: item.source_start as usize,
            byte_end: item.source_end as usize,
            was_chunked,
        },
    };
    let mut exp = expand_candidate_context(&cand, store, cfg);
    if exp.is_verified_and_interpretable() {
        let actual_blake3 = *blake3::hash(exp.chunk_text.as_bytes()).as_bytes();
        if actual_blake3 != item.content_hash {
            exp.status = ContextExpansionStatus::RefusedIncomplete(
                ContextExpansionError::SourceHashMismatch {
                    expected: format!("blake3:{:02x?}", &item.content_hash[..4]),
                    actual: format!("blake3:{:02x?}", &actual_blake3[..4]),
                },
            );
            exp.source_sha256_verified = false;
            exp.leading_context.clear();
            exp.chunk_text.clear();
            exp.trailing_context.clear();
        }
    }
    exp
}
