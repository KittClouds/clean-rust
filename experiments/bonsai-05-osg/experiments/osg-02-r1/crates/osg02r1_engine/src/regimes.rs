//! Workstream A: Sequential Reliability Change Detection, EWMA Baseline,
//! Two-Stage Regime Management (Suspected -> Confirmed), and Stream-Level FWER Calibration.

use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// Deterministic SplitMix64 PRNG.
#[derive(Clone, Debug)]
pub struct SplitMix64 {
    state: u64,
}

impl SplitMix64 {
    pub fn new(seed: u64) -> Self {
        Self { state: seed.wrapping_add(0x9e3779b97f4a7c15) }
    }

    pub fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        z ^ (z >> 31)
    }

    pub fn next_f64(&mut self) -> f64 {
        ((self.next_u64() >> 11) as f64) / ((1u64 << 53) as f64)
    }

    pub fn gen_range(&mut self, lo: usize, hi_exclusive: usize) -> usize {
        if hi_exclusive <= lo {
            return lo;
        }
        lo + (self.next_u64() as usize) % (hi_exclusive - lo)
    }
}

/// Exact Clopper-Pearson upper 95% confidence bound for k successes in n Bernoulli trials
/// (solves P(Binomial(n, p) <= k) = 0.025 via bisection using log-gamma).
pub fn clopper_pearson_ucb95(k: usize, n: usize) -> f64 {
    if n == 0 || k >= n {
        return 1.0;
    }
    let binom_cdf = |p: f64| -> f64 {
        // Sum_{j=0..=k} C(n, j) p^j (1-p)^{n-j} in log space
        let mut log_terms = Vec::with_capacity(k + 1);
        let lp = p.ln();
        let lq = (1.0 - p).ln();
        let mut log_comb = 0.0f64;
        for j in 0..=k {
            if j > 0 {
                log_comb += ((n - j + 1) as f64).ln() - (j as f64).ln();
            }
            log_terms.push(log_comb + (j as f64) * lp + ((n - j) as f64) * lq);
        }
        let m = log_terms.iter().copied().fold(f64::NEG_INFINITY, f64::max);
        let s: f64 = log_terms.iter().map(|&x| (x - m).exp()).sum();
        (m + s.ln()).exp()
    };

    let mut lo = (k as f64) / (n as f64);
    let mut hi = 1.0 - 1e-12;
    let target = 0.025; // two-sided 95% CI upper bound
    for _ in 0..60 {
        let mid = 0.5 * (lo + hi);
        if binom_cdf(mid) > target {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    hi
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum ContextId {
    ShortClean,
    LongNoisy,
    RareEdge,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum RegimeState {
    Stable,
    SuspectedDegradation,
    ConfirmedDegradation,
    SuspectedRecovery,
    ConfirmedRecovery,
    Unidentifiable,
}

/// Immutable archived record of every past reliability regime (never overwritten — G8!).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct HistoricalRegimeRecord {
    pub regime_index: u64,
    pub context: ContextId,
    pub start_t: usize,
    pub end_t: usize,
    pub final_r_hat: f64,
    pub final_n_eff: f64,
    pub state_at_close: RegimeState,
}

/// Variance-normalized martingale / CUSUM + Two-Stage Regime cell.
#[derive(Clone, Debug)]
pub struct RegimeCell {
    pub sum_w: f64,
    pub sum_w2: f64,
    pub sum_wy: f64,
    // Running second moment of martingale increment m_i = w_i * (r_ref - y_i)
    pub sum_m2: f64,
    pub n_obs: u64,
    // CUSUM accumulators (two-sided)
    pub s_neg: f64,
    pub s_pos: f64,
    // Frozen OSG-02 Page-Hinkley state (only for A2 historical control)
    pub ph_neg: f64,
    pub ph_pos: f64,
    // Two-stage regime management (A5)
    pub regime_state: RegimeState,
    pub regime_index: u64,
    pub regime_start_t: usize,
    pub cand_sum_w: f64,
    pub cand_sum_w2: f64,
    pub cand_sum_wy: f64,
    pub cand_steps: usize,
    pub suspected_at_t: Option<usize>,
    pub history: Vec<HistoricalRegimeRecord>,
    // Telemetry
    pub alarms_total: u64,
    pub confirmations_total: u64,
    pub first_alarm_t: Option<usize>,
    pub first_neg_alarm_after: Option<usize>,
    pub first_neg_confirm_after: Option<usize>,
    pub first_pos_alarm_after: Option<usize>,
    pub first_pos_confirm_after: Option<usize>,
}

impl RegimeCell {
    pub fn new(start_t: usize) -> Self {
        Self {
            sum_w: 0.0,
            sum_w2: 0.0,
            sum_wy: 0.0,
            sum_m2: 0.0,
            n_obs: 0,
            s_neg: 0.0,
            s_pos: 0.0,
            ph_neg: 0.0,
            ph_pos: 0.0,
            regime_state: RegimeState::Stable,
            regime_index: 0,
            regime_start_t: start_t,
            cand_sum_w: 0.0,
            cand_sum_w2: 0.0,
            cand_sum_wy: 0.0,
            cand_steps: 0,
            suspected_at_t: None,
            history: Vec::new(),
            alarms_total: 0,
            confirmations_total: 0,
            first_alarm_t: None,
            first_neg_alarm_after: None,
            first_neg_confirm_after: None,
            first_pos_alarm_after: None,
            first_pos_confirm_after: None,
        }
    }

    pub fn n_eff(&self) -> f64 {
        if self.sum_w2 <= 1e-12 {
            0.0
        } else {
            (self.sum_w * self.sum_w) / self.sum_w2
        }
    }

    pub fn raw_mean(&self, fallback: f64) -> f64 {
        if self.sum_w <= 1e-12 {
            fallback
        } else {
            self.sum_wy / self.sum_w
        }
    }

    pub fn cand_n_eff(&self) -> f64 {
        if self.cand_sum_w2 <= 1e-12 {
            0.0
        } else {
            (self.cand_sum_w * self.cand_sum_w) / self.cand_sum_w2
        }
    }

    pub fn cand_mean(&self, fallback: f64) -> f64 {
        if self.cand_sum_w <= 1e-12 {
            fallback
        } else {
            self.cand_sum_wy / self.cand_sum_w
        }
    }

    /// EWMA fixed-half-life update (zero change alarms — Refinement #1 baseline).
    pub fn update_ewma(&mut self, w: f64, y: f64, lambda_ewma: f64) {
        self.sum_w = self.sum_w * lambda_ewma + w;
        self.sum_w2 = self.sum_w2 * (lambda_ewma * lambda_ewma) + w * w;
        self.sum_wy = self.sum_wy * lambda_ewma + w * y;
        self.n_obs += 1;
    }

    /// Exact frozen OSG-02 Page-Hinkley historical control (`A2`).
    pub fn update_frozen_osg02(&mut self, w: f64, y: f64, t: usize, neg_onset: Option<usize>, pos_onset: Option<usize>) {
        let cur_est = self.raw_mean(0.80);
        if self.n_eff() >= 8.0 {
            let delta = 0.04;
            let lambda = 1.60;
            let w_det = w.min(2.0);
            self.ph_neg = (self.ph_neg + (cur_est - y - delta) * w_det).max(0.0);
            self.ph_pos = (self.ph_pos + (y - cur_est - delta) * w_det).max(0.0);
            if self.ph_neg > lambda || self.ph_pos > lambda {
                let is_neg = self.ph_neg > lambda;
                self.alarms_total += 1;
                if self.first_alarm_t.is_none() {
                    self.first_alarm_t = Some(t);
                }
                if is_neg {
                    if let Some(t0) = neg_onset {
                        if t >= t0 && self.first_neg_alarm_after.is_none() {
                            self.first_neg_alarm_after = Some(t);
                        }
                    }
                } else if let Some(t1) = pos_onset {
                    if t >= t1 && self.first_pos_alarm_after.is_none() {
                        self.first_pos_alarm_after = Some(t);
                    }
                }
                let g = 0.15;
                self.sum_w *= g;
                self.sum_w2 *= g * g;
                self.sum_wy *= g;
                self.ph_neg = 0.0;
                self.ph_pos = 0.0;
            }
        }
        self.sum_w += w;
        self.sum_w2 += w * w;
        self.sum_wy += w * y;
        self.n_obs += 1;
    }

    /// Variance-normalized martingale CUSUM update (`A3` when w=1 random-audit-only; `A4` with IPW w; `A5` with two-stage confirmation!).
    #[allow(clippy::too_many_arguments)]
    pub fn update_varnorm_cusum(
        &mut self,
        ctx: ContextId,
        w: f64,
        y: f64,
        t: usize,
        k_cusum: f64,
        h_thresh: f64,
        two_stage: bool,
        neg_onset: Option<usize>,
        pos_onset: Option<usize>,
    ) {
        let cur_est = self.raw_mean(0.80);
        let cur_neff = self.n_eff();

        // Martingale difference increment m_t = w * (cur_est - y) has E[m_t | H0] = 0!
        let m = w * (cur_est - y);
        let var_m = if self.n_obs >= 8 {
            (self.sum_m2 / (self.n_obs as f64)).max(0.25)
        } else {
            (w * w * (cur_est * (1.0 - cur_est)).max(0.05)).max(0.25)
        };
        let sigma_m = var_m.sqrt();
        // Self-normalized unit-variance increment (bounded to +/- 3.0 to guard heavy-tailed IPW single-step spikes)
        let u_neg = (m / sigma_m).clamp(-3.0, 3.0);
        let u_pos = (-m / sigma_m).clamp(-3.0, 3.0);

        if two_stage {
            match self.regime_state {
                RegimeState::SuspectedDegradation | RegimeState::SuspectedRecovery => {
                    // Stage 2 confirmation window: accumulate candidate evidence WITHOUT erasing historical cell!
                    self.cand_sum_w += w;
                    self.cand_sum_w2 += w * w;
                    self.cand_sum_wy += w * y;
                    self.cand_steps += 1;

                    let c_neff = self.cand_n_eff();
                    if c_neff >= 6.0 {
                        let r_cand = self.cand_mean(cur_est);
                        let var_cand = (r_cand * (1.0 - r_cand)).max(0.04) / c_neff;
                        let var_hist = (cur_est * (1.0 - cur_est)).max(0.04) / cur_neff.max(1.0);
                        let se_diff = (var_cand + var_hist).sqrt();
                        let is_deg = self.regime_state == RegimeState::SuspectedDegradation;
                        let confirmed = if is_deg {
                            (cur_est - r_cand) >= 1.96 * se_diff
                        } else {
                            (r_cand - cur_est) >= 1.96 * se_diff
                        };
                        if confirmed {
                            // Archive historical regime immutably before branching!
                            self.history.push(HistoricalRegimeRecord {
                                regime_index: self.regime_index,
                                context: ctx,
                                start_t: self.regime_start_t,
                                end_t: t,
                                final_r_hat: cur_est,
                                final_n_eff: cur_neff,
                                state_at_close: self.regime_state,
                            });
                            self.regime_index += 1;
                            self.regime_start_t = self.suspected_at_t.unwrap_or(t);
                            self.sum_w = self.cand_sum_w;
                            self.sum_w2 = self.cand_sum_w2;
                            self.sum_wy = self.cand_sum_wy;
                            self.sum_m2 = 0.0;
                            self.n_obs = self.cand_steps as u64;
                            self.cand_sum_w = 0.0;
                            self.cand_sum_w2 = 0.0;
                            self.cand_sum_wy = 0.0;
                            self.cand_steps = 0;
                            self.s_neg = 0.0;
                            self.s_pos = 0.0;
                            self.confirmations_total += 1;
                            self.regime_state = if is_deg {
                                if let Some(t0) = neg_onset {
                                    if t >= t0 && self.first_neg_confirm_after.is_none() {
                                        self.first_neg_confirm_after = Some(t);
                                    }
                                }
                                RegimeState::ConfirmedDegradation
                            } else {
                                if let Some(t1) = pos_onset {
                                    if t >= t1 && self.first_pos_confirm_after.is_none() {
                                        self.first_pos_confirm_after = Some(t);
                                    }
                                }
                                RegimeState::ConfirmedRecovery
                            };
                            return;
                        }
                    }
                    if self.cand_steps >= 25 {
                        // Unconfirmed suspect -> merge candidate back into historical cell (ZERO history lost!)
                        self.sum_w += self.cand_sum_w;
                        self.sum_w2 += self.cand_sum_w2;
                        self.sum_wy += self.cand_sum_wy;
                        self.n_obs += self.cand_steps as u64;
                        self.cand_sum_w = 0.0;
                        self.cand_sum_w2 = 0.0;
                        self.cand_sum_wy = 0.0;
                        self.cand_steps = 0;
                        self.s_neg = 0.0;
                        self.s_pos = 0.0;
                        self.suspected_at_t = None;
                        self.regime_state = RegimeState::Stable;
                    }
                    return;
                }
                _ => {}
            }
        }

        // Standard CUSUM accumulation once minimum effective sample size is reached
        if cur_neff >= 10.0 {
            self.s_neg = (self.s_neg + u_neg - k_cusum).max(0.0);
            self.s_pos = (self.s_pos + u_pos - k_cusum).max(0.0);

            if self.s_neg >= h_thresh || self.s_pos >= h_thresh {
                let is_neg = self.s_neg >= h_thresh;
                self.alarms_total += 1;
                if self.first_alarm_t.is_none() {
                    self.first_alarm_t = Some(t);
                }
                if is_neg {
                    if let Some(t0) = neg_onset {
                        if t >= t0 && self.first_neg_alarm_after.is_none() {
                            self.first_neg_alarm_after = Some(t);
                        }
                    }
                } else if let Some(t1) = pos_onset {
                    if t >= t1 && self.first_pos_alarm_after.is_none() {
                        self.first_pos_alarm_after = Some(t);
                    }
                }

                if two_stage {
                    // Enter Suspected state WITHOUT erasing history!
                    self.regime_state = if is_neg {
                        RegimeState::SuspectedDegradation
                    } else {
                        RegimeState::SuspectedRecovery
                    };
                    self.suspected_at_t = Some(t);
                    self.cand_sum_w = w;
                    self.cand_sum_w2 = w * w;
                    self.cand_sum_wy = w * y;
                    self.cand_steps = 1;
                    self.s_neg = 0.0;
                    self.s_pos = 0.0;
                    return;
                } else {
                    // Immediate-reset detector (`A3` / `A4`): archive & reset cleanly
                    self.history.push(HistoricalRegimeRecord {
                        regime_index: self.regime_index,
                        context: ctx,
                        start_t: self.regime_start_t,
                        end_t: t,
                        final_r_hat: cur_est,
                        final_n_eff: cur_neff,
                        state_at_close: if is_neg {
                            RegimeState::ConfirmedDegradation
                        } else {
                            RegimeState::ConfirmedRecovery
                        },
                    });
                    self.regime_index += 1;
                    self.regime_start_t = t;
                    let g = 0.15;
                    self.sum_w *= g;
                    self.sum_w2 *= g * g;
                    self.sum_wy *= g;
                    self.sum_m2 *= g;
                    self.s_neg = 0.0;
                    self.s_pos = 0.0;
                }
            }
        }

        self.sum_m2 += m * m;
        self.sum_w += w;
        self.sum_w2 += w * w;
        self.sum_wy += w * y;
        self.n_obs += 1;
    }

    pub fn reset_oracle(&mut self, ctx: ContextId, t: usize) {
        self.history.push(HistoricalRegimeRecord {
            regime_index: self.regime_index,
            context: ctx,
            start_t: self.regime_start_t,
            end_t: t,
            final_r_hat: self.raw_mean(0.80),
            final_n_eff: self.n_eff(),
            state_at_close: RegimeState::ConfirmedDegradation,
        });
        self.regime_index += 1;
        self.regime_start_t = t;
        self.sum_w = 0.0;
        self.sum_w2 = 0.0;
        self.sum_wy = 0.0;
        self.sum_m2 = 0.0;
        self.n_obs = 0;
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DetectorThresholds {
    pub k_cusum: f64,
    pub h_a3_rand_audit: f64,
    pub h_a4_varnorm_ipw: f64,
    pub h_a5_suspect: f64,
    pub ewma_lambda: f64,
}

impl Default for DetectorThresholds {
    fn default() -> Self {
        // Registered dev-calibrated defaults targeting stream-level FWER < 10% across K=3 contexts over T=250
        Self {
            k_cusum: 0.50,
            h_a3_rand_audit: 6.2,
            h_a4_varnorm_ipw: 6.8,
            h_a5_suspect: 6.2,
            ewma_lambda: 0.965,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StreamModelMetrics {
    pub regime: String,
    pub model: String,
    pub n_streams: usize,
    pub horizon_t: usize,
    pub prequential_mae: f64,
    pub prequential_brier: f64,
    pub stream_fwer_alarm_rate: f64,
    pub stream_fwer_ucb95: f64,
    pub stream_fwer_confirm_rate: f64,
    pub mean_alarms_per_stream: f64,
    pub mean_time_to_first_alarm: Option<f64>,
    pub mean_deg_detection_delay: Option<f64>,
    pub mean_deg_confirm_delay: Option<f64>,
    pub mean_rec_detection_delay: Option<f64>,
    pub mean_rec_confirm_delay: Option<f64>,
    pub historical_records_preserved: usize,
}

pub const ALL_MODELS: [&str; 8] = [
    "A0_StaticPooled",
    "A1_StaticHierarchical",
    "A_EWMA",
    "A2_FrozenOSG02",
    "A3_RandAuditOnly_CUSUM",
    "A4_SelCorr_VarNorm_CUSUM",
    "A5_RegimeManaged_TwoStage",
    "A6_OracleKnownChangepoint",
];

pub fn evaluate_regime(
    regime: &str,
    n_streams: usize,
    base_seed: u64,
    thresholds: &DetectorThresholds,
    models_to_run: &[&str],
) -> Vec<StreamModelMetrics> {
    let horizon_t = match regime {
        "LongHorizonStable_T500" => 500usize,
        "RepeatedDegAndRecovery" => 320usize,
        _ => 250usize,
    };
    let kappa = 6.0f64;
    let prior_m = 0.80f64;

    let (neg_onset, pos_onset, oracle_resets): (Option<usize>, Option<usize>, Vec<usize>) = match regime {
        "AbruptDegradation" | "DelayedVerification" => (Some(90), None, vec![90]),
        "GradualDegradation" => (Some(70), None, vec![115]),
        "ProviderRecovery" => (Some(65), Some(150), vec![65, 150]),
        "RepeatedDegAndRecovery" => (Some(60), Some(140), vec![60, 140, 220]),
        _ => (None, None, vec![]),
    };

    let mut out = Vec::new();
    for &model in models_to_run {
        let mut mae_sum = 0.0;
        let mut brier_sum = 0.0;
        let mut n_pred = 0usize;
        let mut alarmed_streams = 0usize;
        let mut confirmed_streams = 0usize;
        let mut total_alarms = 0u64;
        let mut first_alarms: Vec<f64> = Vec::new();
        let mut deg_delays: Vec<f64> = Vec::new();
        let mut deg_conf_delays: Vec<f64> = Vec::new();
        let mut rec_delays: Vec<f64> = Vec::new();
        let mut rec_conf_delays: Vec<f64> = Vec::new();
        let mut total_hist_records = 0usize;

        for s_idx in 0..n_streams {
            let mut rng = SplitMix64::new(base_seed + (s_idx as u64) * 10_007);
            let mut pooled_by_rev: BTreeMap<u64, RegimeCell> = BTreeMap::new();
            let mut ctx_by_rev: BTreeMap<(u64, ContextId), RegimeCell> = BTreeMap::new();
            let mut delayed_q: Vec<(usize, u64, ContextId, f64, f64, bool)> = Vec::new();
            let mut burst_err_left = 0usize;

            for t in 0..horizon_t {
                // Drain arriving delayed labels before predicting step t
                let mut still = Vec::new();
                for item in delayed_q.drain(..) {
                    if item.0 <= t {
                        apply_cell_update(
                            model,
                            item.1,
                            item.2,
                            item.3,
                            item.4,
                            item.5,
                            t,
                            thresholds,
                            neg_onset,
                            pos_onset,
                            &mut pooled_by_rev,
                            &mut ctx_by_rev,
                        );
                    } else {
                        still.push(item);
                    }
                }
                delayed_q = still;

                if model == "A6_OracleKnownChangepoint" && oracle_resets.contains(&t) {
                    for ((_, cx), cell) in ctx_by_rev.iter_mut() {
                        cell.reset_oracle(*cx, t);
                    }
                    for cell in pooled_by_rev.values_mut() {
                        cell.reset_oracle(ContextId::ShortClean, t);
                    }
                }

                let rev: u64 = if regime == "ProviderRevision" && t >= 110 { 2 } else { 1 };
                let ctx = match regime {
                    "StableHomogeneous" | "AbruptDegradation" | "GradualDegradation"
                    | "ProviderRecovery" | "RepeatedDegAndRecovery" | "ProviderRevision"
                    | "DelayedVerification" | "CorrelatedObsErrors" => ContextId::ShortClean,
                    "ContextMixtureShift_Simpson" => {
                        // Simpson's paradox control: mixture flips 20% -> 80% LongNoisy at t=100,
                        // while context-specific accuracies NEVER change!
                        let p_noisy = if t < 100 { 0.20 } else { 0.80 };
                        let u = rng.next_f64();
                        if u < p_noisy {
                            ContextId::LongNoisy
                        } else if u < p_noisy + 0.15 {
                            ContextId::ShortClean
                        } else {
                            ContextId::RareEdge
                        }
                    }
                    "RareContext" => {
                        let u = rng.next_f64();
                        if u < 0.05 {
                            ContextId::RareEdge
                        } else if u < 0.55 {
                            ContextId::ShortClean
                        } else {
                            ContextId::LongNoisy
                        }
                    }
                    _ => {
                        // StableHeterogeneous & LongHorizonStable_T500
                        let u = rng.next_f64();
                        if u < 0.45 {
                            ContextId::ShortClean
                        } else if u < 0.85 {
                            ContextId::LongNoisy
                        } else {
                            ContextId::RareEdge
                        }
                    }
                };

                let true_acc: f64 = match regime {
                    "StableHomogeneous" => 0.85,
                    "StableHeterogeneous" | "LongHorizonStable_T500" | "ContextMixtureShift_Simpson" => match ctx {
                        ContextId::ShortClean => 0.92,
                        ContextId::LongNoisy => 0.62,
                        ContextId::RareEdge => 0.84,
                    },
                    "RareContext" => match ctx {
                        ContextId::ShortClean => 0.86,
                        ContextId::LongNoisy => 0.82,
                        ContextId::RareEdge => 0.84,
                    },
                    "AbruptDegradation" | "DelayedVerification" => if t < 90 { 0.90 } else { 0.55 },
                    "GradualDegradation" => {
                        if t < 70 {
                            0.90
                        } else if t <= 160 {
                            0.90 - 0.35 * ((t - 70) as f64 / 90.0)
                        } else {
                            0.55
                        }
                    }
                    "ProviderRecovery" => {
                        if t < 65 {
                            0.90
                        } else if t < 150 {
                            0.55
                        } else {
                            0.90
                        }
                    }
                    "RepeatedDegAndRecovery" => {
                        if t < 60 {
                            0.90
                        } else if t < 140 {
                            0.55
                        } else if t < 220 {
                            0.90
                        } else {
                            0.55
                        }
                    }
                    "ProviderRevision" => if rev == 1 { 0.60 } else { 0.92 },
                    "CorrelatedObsErrors" => 0.82,
                    _ => 0.85,
                };

                // Strict prequential prediction BEFORE observing label!
                let parent_est = pooled_by_rev
                    .get(&rev)
                    .map(|c| {
                        let ne = c.n_eff();
                        (ne * c.raw_mean(prior_m) + 2.0 * prior_m) / (ne + 2.0)
                    })
                    .unwrap_or(prior_m);
                let pred = if model == "A0_StaticPooled" {
                    parent_est
                } else if let Some(c) = ctx_by_rev.get(&(rev, ctx)) {
                    let ne = c.n_eff();
                    (ne * c.raw_mean(parent_est) + kappa * parent_est) / (ne + kappa)
                } else {
                    parent_est
                }
                .clamp(0.02, 0.98);

                // Realize outcome y (with AR/burst correlation on CorrelatedObsErrors)
                let y = if regime == "CorrelatedObsErrors" {
                    if burst_err_left > 0 {
                        burst_err_left -= 1;
                        0.0
                    } else if rng.next_f64() < 0.06 {
                        burst_err_left = 2; // 3-step error burst!
                        0.0
                    } else {
                        1.0
                    }
                } else if rng.next_f64() < true_acc {
                    1.0
                } else {
                    0.0
                };

                let eval_step = if regime == "RareContext" {
                    ctx == ContextId::RareEdge
                } else {
                    t >= 15
                };
                if eval_step {
                    mae_sum += (pred - true_acc).abs();
                    brier_sum += (pred - y).powi(2);
                    n_pred += 1;
                }

                // Selective operational trigger + uniform randomized audit (p_audit = 0.25)
                let p_op = if y < 0.5 { 0.45 } else { 0.10 };
                let op_trig = rng.next_f64() < p_op;
                let rand_aud_coin = rng.next_f64() < 0.25;
                let selected_ipw = op_trig || rand_aud_coin;

                if model == "A3_RandAuditOnly_CUSUM" {
                    if rand_aud_coin {
                        if regime == "DelayedVerification" {
                            delayed_q.push((t + 8, rev, ctx, 1.0, y, true));
                        } else {
                            apply_cell_update(
                                model, rev, ctx, 1.0, y, true, t, thresholds, neg_onset, pos_onset,
                                &mut pooled_by_rev, &mut ctx_by_rev,
                            );
                        }
                    }
                } else if selected_ipw {
                    let w = if op_trig { 1.0 } else { 1.0 / 0.25 };
                    if regime == "DelayedVerification" {
                        delayed_q.push((t + 8, rev, ctx, w, y, !op_trig));
                    } else {
                        apply_cell_update(
                            model, rev, ctx, w, y, !op_trig, t, thresholds, neg_onset, pos_onset,
                            &mut pooled_by_rev, &mut ctx_by_rev,
                        );
                    }
                }
            }

            // Aggregate stream-level FWER across ALL K contexts!
            let stream_alarms: u64 = ctx_by_rev.values().map(|c| c.alarms_total).sum();
            let stream_confs: u64 = ctx_by_rev.values().map(|c| c.confirmations_total).sum();
            total_alarms += stream_alarms;
            if stream_alarms > 0 {
                alarmed_streams += 1;
                if let Some(ft) = ctx_by_rev.values().filter_map(|c| c.first_alarm_t).min() {
                    first_alarms.push(ft as f64);
                }
            }
            if stream_confs > 0 {
                confirmed_streams += 1;
            }
            for c in ctx_by_rev.values() {
                total_hist_records += c.history.len();
                if let (Some(t0), Some(ta)) = (neg_onset, c.first_neg_alarm_after) {
                    deg_delays.push((ta - t0) as f64);
                }
                if let (Some(t0), Some(tc)) = (neg_onset, c.first_neg_confirm_after) {
                    deg_conf_delays.push((tc - t0) as f64);
                }
                if let (Some(t1), Some(ta)) = (pos_onset, c.first_pos_alarm_after) {
                    rec_delays.push((ta - t1) as f64);
                }
                if let (Some(t1), Some(tc)) = (pos_onset, c.first_pos_confirm_after) {
                    rec_conf_delays.push((tc - t1) as f64);
                }
            }
        }

        let fwer = (alarmed_streams as f64) / (n_streams.max(1) as f64);
        let ucb95 = clopper_pearson_ucb95(alarmed_streams, n_streams);
        let mean_opt = |v: &[f64]| -> Option<f64> {
            if v.is_empty() { None } else { Some(v.iter().sum::<f64>() / (v.len() as f64)) }
        };
        let np = n_pred.max(1) as f64;
        out.push(StreamModelMetrics {
            regime: regime.into(),
            model: model.into(),
            n_streams,
            horizon_t,
            prequential_mae: mae_sum / np,
            prequential_brier: brier_sum / np,
            stream_fwer_alarm_rate: fwer,
            stream_fwer_ucb95: ucb95,
            stream_fwer_confirm_rate: (confirmed_streams as f64) / (n_streams.max(1) as f64),
            mean_alarms_per_stream: (total_alarms as f64) / (n_streams.max(1) as f64),
            mean_time_to_first_alarm: mean_opt(&first_alarms),
            mean_deg_detection_delay: mean_opt(&deg_delays),
            mean_deg_confirm_delay: mean_opt(&deg_conf_delays),
            mean_rec_detection_delay: mean_opt(&rec_delays),
            mean_rec_confirm_delay: mean_opt(&rec_conf_delays),
            historical_records_preserved: total_hist_records,
        });
    }
    out
}

#[allow(clippy::too_many_arguments)]
fn apply_cell_update(
    model: &str,
    rev: u64,
    ctx: ContextId,
    w: f64,
    y: f64,
    _is_rand_only: bool,
    t: usize,
    th: &DetectorThresholds,
    neg_onset: Option<usize>,
    pos_onset: Option<usize>,
    pooled_by_rev: &mut BTreeMap<u64, RegimeCell>,
    ctx_by_rev: &mut BTreeMap<(u64, ContextId), RegimeCell>,
) {
    let p_cell = pooled_by_rev.entry(rev).or_insert_with(|| RegimeCell::new(t));
    let c_cell = ctx_by_rev.entry((rev, ctx)).or_insert_with(|| RegimeCell::new(t));
    match model {
        "A0_StaticPooled" | "A1_StaticHierarchical" | "A6_OracleKnownChangepoint" => {
            p_cell.sum_w += w;
            p_cell.sum_w2 += w * w;
            p_cell.sum_wy += w * y;
            p_cell.n_obs += 1;
            c_cell.sum_w += w;
            c_cell.sum_w2 += w * w;
            c_cell.sum_wy += w * y;
            c_cell.n_obs += 1;
        }
        "A_EWMA" => {
            p_cell.update_ewma(w, y, th.ewma_lambda);
            c_cell.update_ewma(w, y, th.ewma_lambda);
        }
        "A2_FrozenOSG02" => {
            p_cell.update_frozen_osg02(w, y, t, neg_onset, pos_onset);
            c_cell.update_frozen_osg02(w, y, t, neg_onset, pos_onset);
        }
        "A3_RandAuditOnly_CUSUM" => {
            p_cell.update_varnorm_cusum(ctx, 1.0, y, t, th.k_cusum, th.h_a3_rand_audit, false, neg_onset, pos_onset);
            c_cell.update_varnorm_cusum(ctx, 1.0, y, t, th.k_cusum, th.h_a3_rand_audit, false, neg_onset, pos_onset);
        }
        "A4_SelCorr_VarNorm_CUSUM" => {
            p_cell.update_varnorm_cusum(ctx, w, y, t, th.k_cusum, th.h_a4_varnorm_ipw, false, neg_onset, pos_onset);
            c_cell.update_varnorm_cusum(ctx, w, y, t, th.k_cusum, th.h_a4_varnorm_ipw, false, neg_onset, pos_onset);
        }
        "A5_RegimeManaged_TwoStage" => {
            p_cell.update_varnorm_cusum(ctx, w, y, t, th.k_cusum, th.h_a5_suspect, true, neg_onset, pos_onset);
            c_cell.update_varnorm_cusum(ctx, w, y, t, th.k_cusum, th.h_a5_suspect, true, neg_onset, pos_onset);
        }
        _ => {}
    }
}
