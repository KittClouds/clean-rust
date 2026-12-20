//! Gate A (Staging Integration & Live Rollback Controller) and
//! Gate B (Out-of-Band Isolated Shadow Evaluation & Blinded Rank-Diff Sampler).
//!
//! Authorization basis:
//! `NEON_QPS_REVC_OWNER_REVIEW: STAGING_INTEGRATION_AND_SHADOW_APPROVED (Gates A & B) / LIVE_CANARY_SEPARATE_GATE (Gate C HOLD) / PRODUCTION_DEFAULT_UNCHANGED`
//!
//! Enforces the Owner's Three Deployment Boundaries and Scientist 1 & 2 Exit Checks:
//! - Default mode is strictly `RetrievalMode::IncumbentL0` (Gate C live traffic remains ON HOLD).
//! - Gate A: Atomic runtime mode switch (`IncumbentL0 -> OptInRevC -> IncumbentL0`) verified under
//!   concurrent multi-threaded queries with bit-for-bit restoration of `L0` rankings and zero leaked state.
//! - Boundary 1: Context expansion explicitly sets `establishes_documentary_completeness = false`.
//! - Boundary 2: `SourceHashMismatch` and `SourceMissing` fail closed identically under BOTH
//!   `IncumbentL0` and `OptInRevC`.
//! - Boundary 3 & Gate B: Out-of-band shadow execution with bounded concurrency (`max_inflight_shadow_tasks`),
//!   shedding on overload, and panic/error firewall (`catch_unwind`) so shadow work can never block or
//!   degrade the live `IncumbentL0` user path; plus blinded rank-diff stratum (`RevC_top10 != L0_top10`)
//!   sampling for high-power relevance evaluation across natural-language, identifier, negation, and
//!   version queries.

use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicU8, AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread;

use anyhow::Result;
use qps_alt_eval::FROZEN_K_LOCK;
use serde::{Deserialize, Serialize};

use crate::adapter::{
    AdapterSearchScratch, CandidateOriginRoute, PhoenixQpsRevCAdapter, PhoenixRetrievalConfig,
    PhoenixRetrievalResponse, RetrievalMode,
};
use crate::context_expansion::{
    expand_candidate_context, sha256_hex, ContextExpansionConfig, ContextExpansionError,
    ContextExpansionStatus, InMemorySourceStore,
};

const MODE_INCUMBENT_L0: u8 = 0;
const MODE_OPT_IN_REVC: u8 = 1;

/// Gate A lock-free runtime feature-flag and instant rollback controller.
/// Always initializes to `RetrievalMode::IncumbentL0` (production default unchanged).
pub struct LiveRollbackController {
    adapter: Arc<PhoenixQpsRevCAdapter>,
    mode_flag: AtomicU8,
    output_k: usize,
    transition_epoch: AtomicU64,
    rollback_count: AtomicU64,
    queries_served_l0: AtomicU64,
    queries_served_revc: AtomicU64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ControllerTelemetrySnapshot {
    pub active_mode: RetrievalMode,
    pub transition_epoch: u64,
    pub rollback_count: u64,
    pub queries_served_l0: u64,
    pub queries_served_revc: u64,
}

impl LiveRollbackController {
    pub fn new(adapter: Arc<PhoenixQpsRevCAdapter>, output_k: usize) -> Self {
        Self {
            adapter,
            mode_flag: AtomicU8::new(MODE_INCUMBENT_L0),
            output_k,
            transition_epoch: AtomicU64::new(0),
            rollback_count: AtomicU64::new(0),
            queries_served_l0: AtomicU64::new(0),
            queries_served_revc: AtomicU64::new(0),
        }
    }

    pub fn active_mode(&self) -> RetrievalMode {
        match self.mode_flag.load(Ordering::Acquire) {
            MODE_OPT_IN_REVC => RetrievalMode::OptInRevC,
            _ => RetrievalMode::IncumbentL0,
        }
    }

    /// Gate A staging toggle: enable `OptInRevC` (returns new transition epoch).
    pub fn enable_opt_in_revc(&self) -> u64 {
        self.mode_flag.store(MODE_OPT_IN_REVC, Ordering::Release);
        self.transition_epoch.fetch_add(1, Ordering::AcqRel) + 1
    }

    /// Gate A instant atomic rollback to `RetrievalMode::IncumbentL0` (returns new transition epoch).
    pub fn rollback_to_incumbent_l0(&self) -> u64 {
        let prev = self.mode_flag.swap(MODE_INCUMBENT_L0, Ordering::AcqRel);
        if prev == MODE_OPT_IN_REVC {
            self.rollback_count.fetch_add(1, Ordering::Relaxed);
        }
        self.transition_epoch.fetch_add(1, Ordering::AcqRel) + 1
    }

    pub fn snapshot(&self) -> ControllerTelemetrySnapshot {
        ControllerTelemetrySnapshot {
            active_mode: self.active_mode(),
            transition_epoch: self.transition_epoch.load(Ordering::Acquire),
            rollback_count: self.rollback_count.load(Ordering::Relaxed),
            queries_served_l0: self.queries_served_l0.load(Ordering::Relaxed),
            queries_served_revc: self.queries_served_revc.load(Ordering::Relaxed),
        }
    }

    pub fn adapter(&self) -> &Arc<PhoenixQpsRevCAdapter> {
        &self.adapter
    }

    /// Execute search under the currently active atomic mode flag with caller-owned thread scratch.
    pub fn search_live(
        &self,
        query_text: &str,
        scratch: &mut AdapterSearchScratch,
    ) -> Result<PhoenixRetrievalResponse> {
        let mode = self.active_mode();
        let cfg = PhoenixRetrievalConfig {
            mode,
            output_k: self.output_k,
            ..Default::default()
        };
        let resp = self.adapter.search(query_text, &cfg, scratch)?;
        match resp.mode_executed {
            RetrievalMode::IncumbentL0 => {
                self.queries_served_l0.fetch_add(1, Ordering::Relaxed);
            }
            RetrievalMode::OptInRevC => {
                self.queries_served_revc.fetch_add(1, Ordering::Relaxed);
            }
        }
        Ok(resp)
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GateALiveToggleReceipt {
    pub default_initial_mode_is_incumbent_l0: bool,
    pub worker_threads: usize,
    pub queries_per_phase: usize,
    pub total_concurrent_queries_executed: usize,
    pub phase1_l0_baseline_queries: usize,
    pub phase2_revc_active_queries: usize,
    pub phase2_revc_triggered_queries: usize,
    pub phase2_revc_vs_reference_mismatches: usize,
    pub phase2_top8_lock_invariance_violations: usize,
    pub phase3_post_rollback_l0_queries: usize,
    pub phase3_bit_for_bit_l0_restoration_mismatches: usize,
    pub boundary1_documentary_completeness_always_false: bool,
    pub boundary2_l0_tamper_refused_closed: bool,
    pub boundary2_revc_tamper_refused_closed: bool,
    pub boundary2_l0_missing_refused_closed: bool,
    pub boundary2_revc_missing_refused_closed: bool,
    pub boundary2_mode_independent_refusal_verified: bool,
    pub controller_final_snapshot: ControllerTelemetrySnapshot,
}

/// Gate A Exit Check #1 + Boundary 1 & Boundary 2 verification:
/// Runs concurrent reader threads across `IncumbentL0 -> OptInRevC -> IncumbentL0`, verifying:
/// 1. Bit-for-bit restoration of `IncumbentL0` rankings, scores, origin routes, and diversity after rollback.
/// 2. Zero race conditions or leaked state in `AdapterSearchScratch` across mode transitions.
/// 3. Mathematical invariance: `delta_unique_sources_in_top8 == 0` for every query with `l0_len >= 8`.
/// 4. Boundary 1 & Boundary 2: fail-closed `SourceHashMismatch` and `SourceMissing` refusal behaves
///    identically under both `IncumbentL0` and `OptInRevC`, and `establishes_documentary_completeness`
///    is always `false`.
pub fn verify_gate_a_live_rollback_and_boundaries(
    adapter: Arc<PhoenixQpsRevCAdapter>,
    queries: &[&str],
    worker_threads: usize,
) -> Result<GateALiveToggleReceipt> {
    let ctrl = Arc::new(LiveRollbackController::new(Arc::clone(&adapter), 100));
    let initial_is_l0 = ctrl.active_mode() == RetrievalMode::IncumbentL0;
    assert!(initial_is_l0, "Controller must start in IncumbentL0 mode");

    // Precompute deterministic single-threaded reference outputs for both modes
    let mut ref_scratch = AdapterSearchScratch::for_adapter(&adapter);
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

    let mut ref_l0: Vec<PhoenixRetrievalResponse> = Vec::with_capacity(queries.len());
    let mut ref_revc: Vec<PhoenixRetrievalResponse> = Vec::with_capacity(queries.len());
    for q in queries {
        ref_l0.push(adapter.search(q, &cfg_l0, &mut ref_scratch)?);
        ref_revc.push(adapter.search(q, &cfg_revc, &mut ref_scratch)?);
    }
    let ref_l0 = Arc::new(ref_l0);
    let ref_revc = Arc::new(ref_revc);
    let queries_owned: Arc<Vec<String>> =
        Arc::new(queries.iter().map(|s| (*s).to_string()).collect());

    // Phase 1: Concurrent execution under default `IncumbentL0`
    let mut p1_handles = Vec::with_capacity(worker_threads);
    for _ in 0..worker_threads {
        let c = Arc::clone(&ctrl);
        let qs = Arc::clone(&queries_owned);
        let rl0 = Arc::clone(&ref_l0);
        p1_handles.push(thread::spawn(move || -> usize {
            let mut sc = AdapterSearchScratch::for_adapter(c.adapter());
            let mut mis = 0usize;
            for (i, q) in qs.iter().enumerate() {
                let got = c.search_live(q, &mut sc).unwrap();
                if !responses_bit_identical(&got, &rl0[i]) {
                    mis += 1;
                }
            }
            mis
        }));
    }
    let mut p1_mis = 0usize;
    for h in p1_handles {
        p1_mis += h.join().unwrap();
    }
    assert_eq!(p1_mis, 0, "Phase 1 IncumbentL0 baseline mismatch");

    // Phase 2: Live atomic toggle -> `OptInRevC`
    ctrl.enable_opt_in_revc();
    assert_eq!(ctrl.active_mode(), RetrievalMode::OptInRevC);

    let mut p2_handles = Vec::with_capacity(worker_threads);
    for _ in 0..worker_threads {
        let c = Arc::clone(&ctrl);
        let qs = Arc::clone(&queries_owned);
        let rrevc = Arc::clone(&ref_revc);
        let rl0 = Arc::clone(&ref_l0);
        p2_handles.push(thread::spawn(move || -> (usize, usize, usize) {
            let mut sc = AdapterSearchScratch::for_adapter(c.adapter());
            let mut mis = 0usize;
            let mut top8_viol = 0usize;
            let mut trig = 0usize;
            for (i, q) in qs.iter().enumerate() {
                let got = c.search_live(q, &mut sc).unwrap();
                if got.trigger.triggered {
                    trig += 1;
                }
                if !responses_bit_identical(&got, &rrevc[i]) {
                    mis += 1;
                }
                if got.trigger.l0_len >= FROZEN_K_LOCK {
                    let l0_top8: Vec<u64> = rl0[i]
                        .candidates
                        .iter()
                        .take(FROZEN_K_LOCK)
                        .map(|x| x.candidate_chunk_id)
                        .collect();
                    let revc_top8: Vec<u64> = got
                        .candidates
                        .iter()
                        .take(FROZEN_K_LOCK)
                        .map(|x| x.candidate_chunk_id)
                        .collect();
                    if l0_top8 != revc_top8
                        || got.source_diversity.delta_unique_sources_in_top8 != 0
                        || got.source_diversity.unique_sources_in_top8
                            != rl0[i].source_diversity.unique_sources_in_top8
                        || got.source_diversity.max_single_source_slots_in_top8
                            != rl0[i].source_diversity.max_single_source_slots_in_top8
                    {
                        top8_viol += 1;
                    }
                }
            }
            (mis, top8_viol, trig)
        }));
    }
    let mut p2_mis = 0usize;
    let mut p2_top8_viol = 0usize;
    let mut p2_trig_total = 0usize;
    for h in p2_handles {
        let (m, v, t) = h.join().unwrap();
        p2_mis += m;
        p2_top8_viol += v;
        p2_trig_total += t;
    }

    // Phase 3: Live atomic rollback -> `IncumbentL0` (MORE workers reusing scratch across transition!)
    ctrl.rollback_to_incumbent_l0();
    assert_eq!(ctrl.active_mode(), RetrievalMode::IncumbentL0);

    let mut p3_handles = Vec::with_capacity(worker_threads);
    for _ in 0..worker_threads {
        let c = Arc::clone(&ctrl);
        let qs = Arc::clone(&queries_owned);
        let rl0 = Arc::clone(&ref_l0);
        p3_handles.push(thread::spawn(move || -> usize {
            let mut sc = AdapterSearchScratch::for_adapter(c.adapter());
            // First execute one OptInRevC call on this scratch to dirty all buffers, then verify live L0 rollback
            let _ = c.adapter().search(
                &qs[0],
                &PhoenixRetrievalConfig {
                    mode: RetrievalMode::OptInRevC,
                    output_k: 100,
                    ..Default::default()
                },
                &mut sc,
            );
            let mut mis = 0usize;
            for (i, q) in qs.iter().enumerate() {
                let got = c.search_live(q, &mut sc).unwrap();
                if !responses_bit_identical(&got, &rl0[i]) {
                    mis += 1;
                }
            }
            mis
        }));
    }
    let mut p3_mis = 0usize;
    for h in p3_handles {
        p3_mis += h.join().unwrap();
    }

    // Boundary 1 & Boundary 2 verification across BOTH IncumbentL0 and OptInRevC
    let sample_l0 = &ref_l0[0].candidates[0];
    let sample_revc = &ref_revc[0].candidates[0];
    let doc_id = sample_l0.candidate_chunk_id as usize;
    let intact_body = adapter.chunk_texts()[doc_id].1.as_bytes().to_vec();

    // Intact store -> Boundary 1 check (`establishes_documentary_completeness == false`)
    let mut intact_store = InMemorySourceStore::new();
    intact_store.insert(
        sample_l0.source_provenance.source_uri.clone(),
        intact_body.clone(),
    );
    let exp_intact_l0 =
        expand_candidate_context(sample_l0, &intact_store, ContextExpansionConfig::default());
    let exp_intact_revc = expand_candidate_context(
        sample_revc,
        &intact_store,
        ContextExpansionConfig::default(),
    );
    let boundary1_ok = !exp_intact_l0.establishes_documentary_completeness
        && !exp_intact_revc.establishes_documentary_completeness
        && !ref_l0[0]
            .downstream_boundary
            .establishes_documentary_completeness
        && !ref_revc[0]
            .downstream_boundary
            .establishes_documentary_completeness;

    // Tampered store -> Boundary 2 check (`SourceHashMismatch` refused identically in L0 and RevC)
    let mut tampered_store = InMemorySourceStore::new();
    let mut tampered_bytes = intact_body;
    if !tampered_bytes.is_empty() {
        tampered_bytes[0] ^= 0x01;
    } else {
        tampered_bytes.push(0xff);
    }
    tampered_store.insert(
        sample_l0.source_provenance.source_uri.clone(),
        tampered_bytes,
    );
    let exp_tamper_l0 = expand_candidate_context(
        sample_l0,
        &tampered_store,
        ContextExpansionConfig::default(),
    );
    let exp_tamper_revc = expand_candidate_context(
        sample_revc,
        &tampered_store,
        ContextExpansionConfig::default(),
    );

    let b2_l0_tamper = !exp_tamper_l0.is_verified_and_interpretable()
        && exp_tamper_l0.chunk_text.is_empty()
        && matches!(
            exp_tamper_l0.status,
            ContextExpansionStatus::RefusedIncomplete(
                ContextExpansionError::SourceHashMismatch { .. }
            )
        );
    let b2_revc_tamper = !exp_tamper_revc.is_verified_and_interpretable()
        && exp_tamper_revc.chunk_text.is_empty()
        && matches!(
            exp_tamper_revc.status,
            ContextExpansionStatus::RefusedIncomplete(
                ContextExpansionError::SourceHashMismatch { .. }
            )
        );

    // Missing store -> Boundary 2 check (`SourceMissing` refused identically in L0 and RevC)
    let empty_store = InMemorySourceStore::new();
    let exp_miss_l0 =
        expand_candidate_context(sample_l0, &empty_store, ContextExpansionConfig::default());
    let exp_miss_revc =
        expand_candidate_context(sample_revc, &empty_store, ContextExpansionConfig::default());

    let b2_l0_miss = !exp_miss_l0.is_verified_and_interpretable()
        && exp_miss_l0.chunk_text.is_empty()
        && matches!(
            exp_miss_l0.status,
            ContextExpansionStatus::RefusedIncomplete(ContextExpansionError::SourceMissing(_))
        );
    let b2_revc_miss = !exp_miss_revc.is_verified_and_interpretable()
        && exp_miss_revc.chunk_text.is_empty()
        && matches!(
            exp_miss_revc.status,
            ContextExpansionStatus::RefusedIncomplete(ContextExpansionError::SourceMissing(_))
        );

    let per_phase = worker_threads * queries.len();
    Ok(GateALiveToggleReceipt {
        default_initial_mode_is_incumbent_l0: initial_is_l0,
        worker_threads,
        queries_per_phase: per_phase,
        total_concurrent_queries_executed: per_phase * 3,
        phase1_l0_baseline_queries: per_phase,
        phase2_revc_active_queries: per_phase,
        phase2_revc_triggered_queries: p2_trig_total,
        phase2_revc_vs_reference_mismatches: p2_mis,
        phase2_top8_lock_invariance_violations: p2_top8_viol,
        phase3_post_rollback_l0_queries: per_phase,
        phase3_bit_for_bit_l0_restoration_mismatches: p3_mis,
        boundary1_documentary_completeness_always_false: boundary1_ok,
        boundary2_l0_tamper_refused_closed: b2_l0_tamper,
        boundary2_revc_tamper_refused_closed: b2_revc_tamper,
        boundary2_l0_missing_refused_closed: b2_l0_miss,
        boundary2_revc_missing_refused_closed: b2_revc_miss,
        boundary2_mode_independent_refusal_verified: b2_l0_tamper
            && b2_revc_tamper
            && b2_l0_miss
            && b2_revc_miss
            && exp_tamper_l0.status == exp_tamper_revc.status,
        controller_final_snapshot: ctrl.snapshot(),
    })
}

fn responses_bit_identical(a: &PhoenixRetrievalResponse, b: &PhoenixRetrievalResponse) -> bool {
    if a.mode_executed != b.mode_executed
        || a.candidate_id != b.candidate_id
        || a.trigger.triggered != b.trigger.triggered
        || a.trigger.l0_len != b.trigger.l0_len
        || a.source_diversity.unique_sources_in_top8 != b.source_diversity.unique_sources_in_top8
        || a.source_diversity.unique_sources_in_top10 != b.source_diversity.unique_sources_in_top10
        || a.source_diversity.max_single_source_slots_in_top8
            != b.source_diversity.max_single_source_slots_in_top8
        || a.source_diversity.delta_unique_sources_in_top8
            != b.source_diversity.delta_unique_sources_in_top8
        || a.source_diversity.delta_unique_sources_in_top10
            != b.source_diversity.delta_unique_sources_in_top10
        || a.candidates.len() != b.candidates.len()
    {
        return false;
    }
    for (ca, cb) in a.candidates.iter().zip(b.candidates.iter()) {
        if ca.candidate_chunk_id != cb.candidate_chunk_id
            || ca.rank != cb.rank
            || ca.l0_rank != cb.l0_rank
            || ca.origin_route != cb.origin_route
            || ca.source_provenance.source_id != cb.source_provenance.source_id
            || ca.source_provenance.byte_start != cb.source_provenance.byte_start
            || ca.source_provenance.byte_end != cb.source_provenance.byte_end
        {
            return false;
        }
        match (ca.l0_score, cb.l0_score) {
            (Some(sa), Some(sb)) => {
                if sa.to_bits() != sb.to_bits() {
                    return false;
                }
            }
            (None, None) => {}
            _ => return false,
        }
    }
    true
}

// ============================================================================
// Gate B: Out-of-Band Isolated Shadow Runner & Blinded Rank-Diff Sampler
// ============================================================================

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub struct ShadowRunnerConfig {
    /// Deterministic sampling interval (`1` = 100% shadow in staging; `10` = 10% shadow).
    pub sample_every_n: usize,
    /// Hard cap on concurrent in-flight shadow evaluations; excess shadow tasks are shed
    /// immediately so shadow load can NEVER queue unbounded memory or block live `IncumbentL0`.
    pub max_inflight_shadow_tasks: usize,
    pub output_k: usize,
}

impl Default for ShadowRunnerConfig {
    fn default() -> Self {
        Self {
            sample_every_n: 1,
            max_inflight_shadow_tasks: 4,
            output_k: 100,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ShadowComparisonRecord {
    pub query_id: String,
    pub query_category: String,
    pub query_text: String,
    pub l0_len: usize,
    pub revc_triggered: bool,
    pub top1_idf_cov: f32,
    pub alternates_generated_count: usize,
    pub guard_candidates_checked: usize,
    pub guard_rejected_total: usize,
    pub top8_identical: bool,
    pub top10_differs: bool,
    pub top20_differs: bool,
    pub top100_differs: bool,
    pub diff_ranks_in_top10: Vec<usize>,
    pub diff_ranks_in_top20: Vec<usize>,
    pub diff_ranks_in_top100: Vec<usize>,
    pub alt_admitted_in_top10: usize,
    pub alt_admitted_in_top20: usize,
    pub alt_admitted_in_top100: usize,
    pub l0_unique_sources_top8: usize,
    pub revc_unique_sources_top8: usize,
    pub delta_unique_sources_top8: isize,
    pub l0_unique_sources_top10: usize,
    pub revc_unique_sources_top10: usize,
    pub delta_unique_sources_top10: isize,
    pub live_l0_latency_us: f64,
    pub shadow_revc_latency_us: f64,
    pub l0_top10_chunk_ids: Vec<u64>,
    pub revc_top10_chunk_ids: Vec<u64>,
    pub l0_top20_chunk_ids: Vec<u64>,
    pub revc_top20_chunk_ids: Vec<u64>,
    pub l0_top100_chunk_ids: Vec<u64>,
    pub revc_top100_chunk_ids: Vec<u64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ShadowRunnerTelemetrySnapshot {
    pub live_queries_served: u64,
    pub shadow_queries_sampled: u64,
    pub shadow_queries_completed: u64,
    pub shadow_queries_shed_overload: u64,
    pub shadow_errors_isolated: u64,
    pub live_user_visible_errors: u64,
}

/// Gate B isolated shadow runner: user-visible requests ALWAYS execute and return
/// `RetrievalMode::IncumbentL0` immediately; shadow `OptInRevC` is concurrency-capped
/// and wrapped in a panic/error firewall (`catch_unwind`).
pub struct IsolatedShadowRunner {
    adapter: Arc<PhoenixQpsRevCAdapter>,
    cfg: ShadowRunnerConfig,
    inflight_shadow: AtomicUsize,
    inject_shadow_panic: AtomicBool,
    live_queries_served: AtomicU64,
    shadow_queries_sampled: AtomicU64,
    shadow_queries_completed: AtomicU64,
    shadow_queries_shed_overload: AtomicU64,
    shadow_errors_isolated: AtomicU64,
    live_user_visible_errors: AtomicU64,
}

impl IsolatedShadowRunner {
    pub fn new(adapter: Arc<PhoenixQpsRevCAdapter>, cfg: ShadowRunnerConfig) -> Self {
        Self {
            adapter,
            cfg,
            inflight_shadow: AtomicUsize::new(0),
            inject_shadow_panic: AtomicBool::new(false),
            live_queries_served: AtomicU64::new(0),
            shadow_queries_sampled: AtomicU64::new(0),
            shadow_queries_completed: AtomicU64::new(0),
            shadow_queries_shed_overload: AtomicU64::new(0),
            shadow_errors_isolated: AtomicU64::new(0),
            live_user_visible_errors: AtomicU64::new(0),
        }
    }

    pub fn set_inject_shadow_panic(&self, inject: bool) {
        self.inject_shadow_panic.store(inject, Ordering::Release);
    }

    /// Artificially saturate in-flight shadow permits (for testing overload shedding).
    pub fn force_inflight_permits_for_test(&self, count: usize) {
        self.inflight_shadow.store(count, Ordering::Release);
    }

    pub fn snapshot(&self) -> ShadowRunnerTelemetrySnapshot {
        ShadowRunnerTelemetrySnapshot {
            live_queries_served: self.live_queries_served.load(Ordering::Relaxed),
            shadow_queries_sampled: self.shadow_queries_sampled.load(Ordering::Relaxed),
            shadow_queries_completed: self.shadow_queries_completed.load(Ordering::Relaxed),
            shadow_queries_shed_overload: self.shadow_queries_shed_overload.load(Ordering::Relaxed),
            shadow_errors_isolated: self.shadow_errors_isolated.load(Ordering::Relaxed),
            live_user_visible_errors: self.live_user_visible_errors.load(Ordering::Relaxed),
        }
    }

    /// Execute live `IncumbentL0` (always returned to user) and isolated shadow `OptInRevC`.
    pub fn execute_live_with_isolated_shadow(
        &self,
        query_id: &str,
        query_category: &str,
        query_text: &str,
        live_scratch: &mut AdapterSearchScratch,
        shadow_scratch: &mut AdapterSearchScratch,
    ) -> Result<(PhoenixRetrievalResponse, Option<ShadowComparisonRecord>)> {
        let req_idx = self.live_queries_served.fetch_add(1, Ordering::Relaxed);
        let l0_cfg = PhoenixRetrievalConfig {
            mode: RetrievalMode::IncumbentL0,
            output_k: self.cfg.output_k,
            ..Default::default()
        };
        let live_resp = match self.adapter.search(query_text, &l0_cfg, live_scratch) {
            Ok(r) => r,
            Err(e) => {
                self.live_user_visible_errors
                    .fetch_add(1, Ordering::Relaxed);
                return Err(e);
            }
        };

        let sample_n = self.cfg.sample_every_n.max(1) as u64;
        if (req_idx % sample_n) != 0 {
            return Ok((live_resp, None));
        }
        self.shadow_queries_sampled.fetch_add(1, Ordering::Relaxed);

        // Acquire bounded shadow concurrency permit (shed immediately if full)
        let mut cur = self.inflight_shadow.load(Ordering::Acquire);
        loop {
            if cur >= self.cfg.max_inflight_shadow_tasks {
                self.shadow_queries_shed_overload
                    .fetch_add(1, Ordering::Relaxed);
                return Ok((live_resp, None));
            }
            match self.inflight_shadow.compare_exchange_weak(
                cur,
                cur + 1,
                Ordering::AcqRel,
                Ordering::Acquire,
            ) {
                Ok(_) => break,
                Err(actual) => cur = actual,
            }
        }

        // Firewall: catch any panic or error inside shadow execution so live_resp is never affected
        let inject_panic = self.inject_shadow_panic.load(Ordering::Acquire);
        let revc_cfg = PhoenixRetrievalConfig {
            mode: RetrievalMode::OptInRevC,
            output_k: self.cfg.output_k,
            ..Default::default()
        };
        let shadow_outcome =
            catch_unwind(AssertUnwindSafe(|| -> Result<PhoenixRetrievalResponse> {
                if inject_panic {
                    panic!("Simulated shadow OptInRevC fault for Gate B isolation test");
                }
                self.adapter.search(query_text, &revc_cfg, shadow_scratch)
            }));

        self.inflight_shadow.fetch_sub(1, Ordering::Release);

        let revc_resp = match shadow_outcome {
            Ok(Ok(r)) => {
                self.shadow_queries_completed
                    .fetch_add(1, Ordering::Relaxed);
                r
            }
            Ok(Err(_)) | Err(_) => {
                self.shadow_errors_isolated.fetch_add(1, Ordering::Relaxed);
                return Ok((live_resp, None));
            }
        };

        let rec = build_shadow_comparison_record(
            query_id,
            query_category,
            query_text,
            &live_resp,
            &revc_resp,
        );
        Ok((live_resp, Some(rec)))
    }
}

fn build_shadow_comparison_record(
    query_id: &str,
    query_category: &str,
    query_text: &str,
    l0: &PhoenixRetrievalResponse,
    revc: &PhoenixRetrievalResponse,
) -> ShadowComparisonRecord {
    let l0_ids: Vec<u64> = l0.candidates.iter().map(|c| c.candidate_chunk_id).collect();
    let revc_ids: Vec<u64> = revc
        .candidates
        .iter()
        .map(|c| c.candidate_chunk_id)
        .collect();

    let take_k = |v: &[u64], k: usize| -> Vec<u64> { v.iter().take(k).copied().collect() };

    let l0_8 = take_k(&l0_ids, 8);
    let revc_8 = take_k(&revc_ids, 8);
    let l0_10 = take_k(&l0_ids, 10);
    let revc_10 = take_k(&revc_ids, 10);
    let l0_20 = take_k(&l0_ids, 20);
    let revc_20 = take_k(&revc_ids, 20);

    let max10 = l0_10.len().max(revc_10.len());
    let mut diff_ranks_10 = Vec::new();
    for r in 0..max10 {
        if l0_10.get(r) != revc_10.get(r) {
            diff_ranks_10.push(r + 1);
        }
    }

    let max20 = l0_20.len().max(revc_20.len());
    let mut diff_ranks_20 = Vec::new();
    for r in 0..max20 {
        if l0_20.get(r) != revc_20.get(r) {
            diff_ranks_20.push(r + 1);
        }
    }

    let max100 = l0_ids.len().max(revc_ids.len());
    let mut diff_ranks_100 = Vec::new();
    for r in 0..max100 {
        if l0_ids.get(r) != revc_ids.get(r) {
            diff_ranks_100.push(r + 1);
        }
    }

    let alt_in = |k: usize| -> usize {
        revc.candidates
            .iter()
            .take(k)
            .filter(|c| c.origin_route == CandidateOriginRoute::AltAdmitted)
            .count()
    };

    ShadowComparisonRecord {
        query_id: query_id.to_string(),
        query_category: query_category.to_string(),
        query_text: query_text.to_string(),
        l0_len: l0.trigger.l0_len,
        revc_triggered: revc.trigger.triggered,
        top1_idf_cov: revc.trigger.top1_idf_cov,
        alternates_generated_count: revc.trigger.alternates_generated.len(),
        guard_candidates_checked: revc.guard.candidates_checked,
        guard_rejected_total: revc.guard.rejected_total,
        top8_identical: l0_8 == revc_8,
        top10_differs: l0_10 != revc_10,
        top20_differs: l0_20 != revc_20,
        top100_differs: l0_ids != revc_ids,
        diff_ranks_in_top10: diff_ranks_10,
        diff_ranks_in_top20: diff_ranks_20,
        diff_ranks_in_top100: diff_ranks_100,
        alt_admitted_in_top10: alt_in(10),
        alt_admitted_in_top20: alt_in(20),
        alt_admitted_in_top100: alt_in(100),
        l0_unique_sources_top8: l0.source_diversity.unique_sources_in_top8,
        revc_unique_sources_top8: revc.source_diversity.unique_sources_in_top8,
        delta_unique_sources_top8: revc.source_diversity.delta_unique_sources_in_top8,
        l0_unique_sources_top10: l0.source_diversity.unique_sources_in_top10,
        revc_unique_sources_top10: revc.source_diversity.unique_sources_in_top10,
        delta_unique_sources_top10: revc.source_diversity.delta_unique_sources_in_top10,
        live_l0_latency_us: l0.latency_us.total_us,
        shadow_revc_latency_us: revc.latency_us.total_us,
        l0_top10_chunk_ids: l0_10,
        revc_top10_chunk_ids: revc_10,
        l0_top20_chunk_ids: l0_20,
        revc_top20_chunk_ids: revc_20,
        l0_top100_chunk_ids: l0_ids,
        revc_top100_chunk_ids: revc_ids,
    }
}

/// Blinded slot entry inside a rank-diff evaluation card (stripped of `origin_route` and
/// `candidate_id` so the human or automated judge is strictly blinded to `L0` vs `RevC`).
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BlindedSlotEvidence {
    pub rank: usize,
    pub candidate_chunk_id: u64,
    pub source_id: String,
    pub source_uri: String,
    pub byte_start: usize,
    pub byte_end: usize,
    pub title: String,
    pub snippet_preview: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BlindedRankDiffCard {
    pub card_id: String,
    pub query_id: String,
    pub query_category: String,
    pub query_text: String,
    pub diff_stratum: &'static str,
    pub locked_prefix_ranks_identical: usize,
    pub differing_ranks: Vec<usize>,
    pub arm_a_differing_slots: Vec<BlindedSlotEvidence>,
    pub arm_b_differing_slots: Vec<BlindedSlotEvidence>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct UnblindingKeyEntry {
    pub card_id: String,
    pub query_id: String,
    pub arm_a_is_revc: bool,
    pub arm_a_label: &'static str,
    pub arm_b_label: &'static str,
}

/// Build a blinded rank-diff review packet (`RevC_top10 != L0_top10` primary stratum, plus
/// `top20_only` secondary stratum if requested) with a separate sealed unblinding key.
pub fn build_blinded_rank_diff_packet(
    adapter: &PhoenixQpsRevCAdapter,
    records: &[ShadowComparisonRecord],
    blinding_seed: &str,
    include_top20_secondary_stratum: bool,
) -> (Vec<BlindedRankDiffCard>, Vec<UnblindingKeyEntry>) {
    let mut cards = Vec::new();
    let mut keys = Vec::new();

    for rec in records {
        let (stratum, diff_ranks, l0_list, revc_list) = if rec.top10_differs {
            (
                "top10_rank_diff",
                rec.diff_ranks_in_top10.clone(),
                &rec.l0_top10_chunk_ids,
                &rec.revc_top10_chunk_ids,
            )
        } else if include_top20_secondary_stratum && rec.top20_differs {
            (
                "top20_rank_diff",
                rec.diff_ranks_in_top20.clone(),
                &rec.l0_top20_chunk_ids,
                &rec.revc_top20_chunk_ids,
            )
        } else if include_top20_secondary_stratum && rec.top100_differs {
            (
                "top100_rank_diff",
                rec.diff_ranks_in_top100.iter().take(10).copied().collect(),
                &rec.l0_top100_chunk_ids,
                &rec.revc_top100_chunk_ids,
            )
        } else {
            continue;
        };

        let card_id = format!("blind-card-{:03}", cards.len() + 1);
        let hash =
            sha256_hex(format!("{blinding_seed}:{}:{}", rec.query_id, rec.query_text).as_bytes());
        let first_nibble = u8::from_str_radix(&hash[0..2], 16).unwrap_or(0);
        let arm_a_is_revc = (first_nibble & 1) == 1;

        let build_slots = |ids: &[u64]| -> Vec<BlindedSlotEvidence> {
            let mut out = Vec::new();
            for &r in &diff_ranks {
                if let Some(&cid) = ids.get(r - 1) {
                    let idx = cid as usize;
                    let (ref title, ref body) = adapter.chunk_texts()[idx];
                    let prov = &adapter.chunk_provenance()[idx];
                    let preview: String = body.chars().take(220).collect();
                    out.push(BlindedSlotEvidence {
                        rank: r,
                        candidate_chunk_id: cid,
                        source_id: prov.source_id.clone(),
                        source_uri: prov.source_uri.clone(),
                        byte_start: prov.byte_start,
                        byte_end: prov.byte_end,
                        title: title.clone(),
                        snippet_preview: preview.replace('\n', " "),
                    });
                }
            }
            out
        };

        let l0_slots = build_slots(l0_list);
        let revc_slots = build_slots(revc_list);
        let (arm_a, arm_b) = if arm_a_is_revc {
            (revc_slots, l0_slots)
        } else {
            (l0_slots, revc_slots)
        };

        let locked_prefix = diff_ranks.first().map(|r| r.saturating_sub(1)).unwrap_or(8);

        cards.push(BlindedRankDiffCard {
            card_id: card_id.clone(),
            query_id: rec.query_id.clone(),
            query_category: rec.query_category.clone(),
            query_text: rec.query_text.clone(),
            diff_stratum: stratum,
            locked_prefix_ranks_identical: locked_prefix,
            differing_ranks: diff_ranks,
            arm_a_differing_slots: arm_a,
            arm_b_differing_slots: arm_b,
        });

        keys.push(UnblindingKeyEntry {
            card_id,
            query_id: rec.query_id.clone(),
            arm_a_is_revc,
            arm_a_label: if arm_a_is_revc {
                "OptInRevC"
            } else {
                "IncumbentL0"
            },
            arm_b_label: if arm_a_is_revc {
                "IncumbentL0"
            } else {
                "OptInRevC"
            },
        });
    }

    (cards, keys)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::chunker::{ChunkingConfig, SourceDocument};

    fn build_test_fixture_adapter() -> Arc<PhoenixQpsRevCAdapter> {
        let mut docs = Vec::new();
        // Doc 0: matches alternate 'OOM' + 'checkpoint_seal_v3' (recoverable by RevC!)
        docs.push(SourceDocument {
            source_id: "src-oom-target".into(),
            source_uri: "docs/oom_target.md".into(),
            source_sha256: sha256_hex(
                b"Worker checkpoint_seal_v3 exited with OOM during shard flush replay.",
            ),
            title: "OOM Target".into(),
            body: "Worker checkpoint_seal_v3 exited with OOM during shard flush replay.".into(),
        });
        // Docs 1..12: partial literal overlap so L0 returns >= 8 hits while RevC admits Doc 0 into top-10!
        for i in 1..=12 {
            let body = format!(
                "Shard flush diagnostics log entry {i} for worker memory status during flush."
            );
            docs.push(SourceDocument {
                source_id: format!("src-filler-{i:02}"),
                source_uri: format!("docs/filler_{i:02}.md"),
                source_sha256: sha256_hex(body.as_bytes()),
                title: format!("Filler {i}"),
                body,
            });
        }
        Arc::new(PhoenixQpsRevCAdapter::build(&docs, ChunkingConfig::default()).unwrap())
    }

    #[test]
    fn gate_a_live_rollback_toggle_restores_l0_bit_for_bit_and_enforces_boundaries() {
        let ad = build_test_fixture_adapter();
        let queries = [
            "why did checkpoint-seal-v3 run out of memory during flush",
            "shard flush diagnostics log entry for worker memory status",
        ];
        let receipt = verify_gate_a_live_rollback_and_boundaries(ad, &queries, 4).unwrap();
        assert!(receipt.default_initial_mode_is_incumbent_l0);
        assert_eq!(receipt.phase2_revc_vs_reference_mismatches, 0);
        assert_eq!(receipt.phase2_top8_lock_invariance_violations, 0);
        assert_eq!(receipt.phase3_bit_for_bit_l0_restoration_mismatches, 0);
        assert!(receipt.boundary1_documentary_completeness_always_false);
        assert!(receipt.boundary2_mode_independent_refusal_verified);
        assert_eq!(
            receipt.controller_final_snapshot.active_mode,
            RetrievalMode::IncumbentL0
        );
        assert_eq!(receipt.controller_final_snapshot.rollback_count, 1);
    }

    #[test]
    fn gate_b_shadow_runner_isolates_panics_and_overload_and_blinds_rank_diffs() {
        let ad = build_test_fixture_adapter();
        let runner = IsolatedShadowRunner::new(
            Arc::clone(&ad),
            ShadowRunnerConfig {
                sample_every_n: 1,
                max_inflight_shadow_tasks: 2,
                output_k: 10,
            },
        );
        let mut live_sc = AdapterSearchScratch::for_adapter(&ad);
        let mut shadow_sc = AdapterSearchScratch::for_adapter(&ad);
        let q = "why did checkpoint-seal-v3 run out of memory during flush";

        // 1. Normal shadow execution produces a rank-diff comparison record
        let (live1, rec1) = runner
            .execute_live_with_isolated_shadow(
                "q-1",
                "natural_language",
                q,
                &mut live_sc,
                &mut shadow_sc,
            )
            .unwrap();
        assert_eq!(live1.mode_executed, RetrievalMode::IncumbentL0);
        let rec1 = rec1.expect("shadow record must be produced");
        assert!(rec1.revc_triggered);
        assert!(rec1.top10_differs);

        // 2. Simulated shadow panic MUST be isolated without failing live L0
        runner.set_inject_shadow_panic(true);
        let (live2, rec2) = runner
            .execute_live_with_isolated_shadow(
                "q-2",
                "natural_language",
                q,
                &mut live_sc,
                &mut shadow_sc,
            )
            .unwrap();
        assert_eq!(live2.mode_executed, RetrievalMode::IncumbentL0);
        assert!(rec2.is_none());
        runner.set_inject_shadow_panic(false);

        // 3. Simulated shadow overload MUST shed shadow task immediately without blocking live L0
        runner.force_inflight_permits_for_test(2);
        let (live3, rec3) = runner
            .execute_live_with_isolated_shadow(
                "q-3",
                "natural_language",
                q,
                &mut live_sc,
                &mut shadow_sc,
            )
            .unwrap();
        assert_eq!(live3.mode_executed, RetrievalMode::IncumbentL0);
        assert!(rec3.is_none());
        runner.force_inflight_permits_for_test(0);

        let snap = runner.snapshot();
        assert_eq!(snap.live_queries_served, 3);
        assert_eq!(snap.live_user_visible_errors, 0);
        assert_eq!(snap.shadow_queries_completed, 1);
        assert_eq!(snap.shadow_errors_isolated, 1);
        assert_eq!(snap.shadow_queries_shed_overload, 1);

        // 4. Blinded rank-diff packet generation
        let (cards, keys) = build_blinded_rank_diff_packet(&ad, &[rec1], "neon-gate-b-seed", true);
        assert_eq!(cards.len(), 1);
        assert_eq!(keys.len(), 1);
        assert_eq!(cards[0].card_id, keys[0].card_id);
        assert!(!cards[0].differing_ranks.is_empty());
    }
}
