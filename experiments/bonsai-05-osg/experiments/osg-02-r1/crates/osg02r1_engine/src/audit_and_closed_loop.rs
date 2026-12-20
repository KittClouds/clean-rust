//! Workstream D: Audit Allocation Frontier & Recovery After Throttling (Gate G5)
//! Workstream E:
//!   - Condition 1: Intermediate-Risk (0.20..0.40), Cold-Start & Partial-ID Reserve Planning (Gate G6)
//!   - Condition 2: Closed-Loop Online Empirical PRG -> Planner Evaluation with Suspected Operational Role
//!     and Explicit Gross vs Net Utility Minus Actual Audit Cost (Gate G7, Refinement #4)

use crate::regimes::{ContextId, DetectorThresholds, RegimeCell, RegimeState, SplitMix64};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BootstrapCI {
    pub metric: String,
    pub n_units: usize,
    pub resamples: usize,
    pub mean_diff: f64,
    pub ci95_low: f64,
    pub ci95_high: f64,
    pub excludes_zero: bool,
}

pub fn paired_bootstrap(metric: &str, a: &[f64], b: &[f64], resamples: usize, seed: u64) -> BootstrapCI {
    let n = a.len().min(b.len());
    if n == 0 {
        return BootstrapCI {
            metric: metric.into(),
            n_units: 0,
            resamples,
            mean_diff: 0.0,
            ci95_low: 0.0,
            ci95_high: 0.0,
            excludes_zero: false,
        };
    }
    let diffs: Vec<f64> = (0..n).map(|i| a[i] - b[i]).collect();
    let mean_diff = diffs.iter().sum::<f64>() / (n as f64);
    let mut rng = SplitMix64::new(seed);
    let mut samples = Vec::with_capacity(resamples);
    for _ in 0..resamples {
        let mut s = 0.0;
        for _ in 0..n {
            s += diffs[rng.gen_range(0, n)];
        }
        samples.push(s / (n as f64));
    }
    samples.sort_by(|x, y| x.partial_cmp(y).unwrap_or(std::cmp::Ordering::Equal));
    let lo = samples[((resamples as f64) * 0.025).floor() as usize];
    let hi = samples[(((resamples as f64) * 0.975).ceil() as usize).min(resamples - 1)];
    BootstrapCI {
        metric: metric.into(),
        n_units: n,
        resamples,
        mean_diff,
        ci95_low: lo,
        ci95_high: hi,
        excludes_zero: (lo > 0.0) || (hi < 0.0),
    }
}

// ============================================================================
// Workstream D: 6 Audit Allocation Policies + Recovery After Throttling (G5)
// ============================================================================

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AuditFrontierRow {
    pub policy: String,
    pub equal_budget_mode: bool,
    pub n_streams: usize,
    pub miscal_detected_rate: f64,
    pub recovery_detected_rate: f64,
    pub mean_recovery_delay: Option<f64>,
    pub mean_prequential_mae: f64,
    pub mean_audits_per_stream: f64,
    pub mean_audit_cost: f64,
}

pub fn run_audit_allocation_benchmark(
    n_streams: usize,
    base_seed: u64,
    th: &DetectorThresholds,
) -> Vec<AuditFrontierRow> {
    let policies = [
        "UniformRandom",
        "StratifiedRandom",
        "FrozenOSG02_RiskDirected",
        "PostConfirmationThrottling",
        "UncertaintyDirected",
        "RegimeAwareAuditing",
    ];
    let stream_len = 300usize; // 0..100 miscal (0.62 vs decl 0.95), 100..200 confirmed miscal (0.62), 200..300 RECOVERS to 0.92!
    let declared = 0.95;
    let unit_cost = 16.0;
    let mut rows = Vec::new();

    for &eq_budget in &[false, true] {
        let budget_cap = if eq_budget { 35usize } else { usize::MAX };
        for &pol in &policies {
            let mut miscal_det = 0usize;
            let mut rec_det = 0usize;
            let mut rec_delays = Vec::new();
            let mut mae_sum = 0.0;
            let mut n_pred = 0usize;
            let mut audits_sum = 0.0;

            for s_idx in 0..n_streams {
                let mut rng = SplitMix64::new(base_seed + (s_idx as u64) * 8_191 + if eq_budget { 500 } else { 0 });
                let mut cell = RegimeCell::new(0);
                let mut audits_used = 0usize;
                let mut miscal_confirmed = false;
                let mut rec_found_t: Option<usize> = None;

                for t in 0..stream_len {
                    let is_noisy = rng.next_f64() < 0.40;
                    let true_p = if t < 200 {
                        if is_noisy { 0.56 } else { 0.66 } // mean = 0.62 (strongly miscalibrated vs 0.95!)
                    } else if is_noisy {
                        0.88
                    } else {
                        0.94 // mean = 0.916 (provider RECOVERED!)
                    };

                    let cur_est = if cell.n_eff() >= 2.0 { cell.raw_mean(declared) } else { declared };
                    if t >= 15 {
                        mae_sum += (cur_est - true_p).abs();
                        n_pred += 1;
                    }

                    let y = if rng.next_f64() < true_p { 1.0 } else { 0.0 };
                    let has_conflict = (y < 0.5) && (rng.next_f64() < 0.08);

                    let p_aud = match pol {
                        "UniformRandom" => 0.14,
                        "StratifiedRandom" => if is_noisy { 0.17 } else { 0.12 },
                        "FrozenOSG02_RiskDirected" => {
                            // Frozen OSG-02 behavior: keeps p=0.30 whenever |est - decl| > 0.10 (oversamples 100..200!)
                            if cell.n_eff() < 12.0 || (declared - cur_est).abs() > 0.10 {
                                0.30
                            } else {
                                0.08
                            }
                        }
                        "PostConfirmationThrottling" => {
                            // High rate 0.25 until miscalibration confirmed, then throttles to floor 0.08!
                            if !miscal_confirmed {
                                0.25
                            } else {
                                0.08
                            }
                        }
                        "UncertaintyDirected" => {
                            let se = ((cur_est * (1.0 - cur_est)).max(0.04) / cell.n_eff().max(1.0)).sqrt();
                            if se > 0.055 { 0.24 } else { 0.08 }
                        }
                        "RegimeAwareAuditing" => {
                            // Low baseline 0.08 in Stable/Confirmed; bursts to 0.35 ONLY during Suspected confirmation OR initial cold-start!
                            if cell.n_eff() < 8.0
                                || matches!(cell.regime_state, RegimeState::SuspectedDegradation | RegimeState::SuspectedRecovery)
                            {
                                0.35
                            } else {
                                0.08
                            }
                        }
                        _ => 0.14,
                    };

                    let can_audit = audits_used < budget_cap;
                    let (sel, pi) = if has_conflict && can_audit {
                        (true, 1.0)
                    } else if can_audit && rng.next_f64() < p_aud {
                        (true, p_aud)
                    } else {
                        (false, 0.0)
                    };

                    if sel {
                        audits_used += 1;
                        let w = 1.0 / pi;
                        // Update using two-stage variance-normalized CUSUM!
                        cell.update_varnorm_cusum(
                            ContextId::ShortClean,
                            w,
                            y,
                            t,
                            th.k_cusum,
                            th.h_a5_suspect,
                            true,
                            Some(0),
                            Some(200),
                        );
                        let now_est = cell.raw_mean(declared);
                        if t < 200 && cell.n_eff() >= 6.0 && (declared - now_est) >= 0.12 {
                            miscal_confirmed = true;
                        }
                        if t >= 200
                            && rec_found_t.is_none()
                            && (cell.regime_state == RegimeState::ConfirmedRecovery
                                || (cell.n_eff() >= 6.0 && now_est >= 0.80))
                        {
                            rec_found_t = Some(t);
                        }
                    }
                }

                if miscal_confirmed {
                    miscal_det += 1;
                }
                if let Some(tr) = rec_found_t {
                    rec_det += 1;
                    rec_delays.push((tr - 200) as f64);
                }
                audits_sum += audits_used as f64;
            }

            let nf = n_streams.max(1) as f64;
            rows.push(AuditFrontierRow {
                policy: pol.into(),
                equal_budget_mode: eq_budget,
                n_streams,
                miscal_detected_rate: (miscal_det as f64) / nf,
                recovery_detected_rate: (rec_det as f64) / nf,
                mean_recovery_delay: if rec_delays.is_empty() {
                    None
                } else {
                    Some(rec_delays.iter().sum::<f64>() / (rec_delays.len() as f64))
                },
                mean_prequential_mae: mae_sum / (n_pred.max(1) as f64),
                mean_audits_per_stream: audits_sum / nf,
                mean_audit_cost: (audits_sum / nf) * unit_cost,
            });
        }
    }
    rows
}

// ============================================================================
// Workstream E Condition 1: Intermediate-Risk (0.20..0.40) & Cold-Start (G6)
// ============================================================================

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum RiskStratum {
    LowRisk,
    IntermediateRisk,
    HighRisk,
    ColdStartUncertain,
    PartialIdMnarInterval,
}

impl RiskStratum {
    pub fn as_str(self) -> &'static str {
        match self {
            RiskStratum::LowRisk => "LowRisk",
            RiskStratum::IntermediateRisk => "IntermediateRisk_020_040",
            RiskStratum::HighRisk => "HighRisk",
            RiskStratum::ColdStartUncertain => "ColdStartUncertain",
            RiskStratum::PartialIdMnarInterval => "PartialIdMnarInterval",
        }
    }
}

#[derive(Clone, Debug)]
pub struct IntermediateRiskWorld {
    pub world_id: String,
    pub stratum: RiskStratum,
    pub budget: u64,
    pub path_a_acq: u64,
    pub path_a_verif: u64,
    pub path_b_available: bool,
    pub path_b_acq: u64,
    pub path_b_verif: u64,
    pub obs_p_conflict_lo: f64, // lower bound (equals point estimate unless PartialIdMnarInterval!)
    pub obs_p_conflict_hi: f64, // upper bound
    pub obs_p_conflict_pt: f64,
    pub obs_n_eff: f64,
    pub harness_a_conflicts: bool,
    pub harness_b_conflicts: bool,
    pub harness_omission: bool,
}

pub fn generate_intermediate_risk_worlds(n_per_stratum: usize, base_seed: u64) -> Vec<IntermediateRiskWorld> {
    let mut out = Vec::with_capacity(n_per_stratum * 5);
    let strata = [
        RiskStratum::LowRisk,
        RiskStratum::IntermediateRisk,
        RiskStratum::HighRisk,
        RiskStratum::ColdStartUncertain,
        RiskStratum::PartialIdMnarInterval,
    ];
    for (s_i, &st) in strata.iter().enumerate() {
        for i in 0..n_per_stratum {
            let mut rng = SplitMix64::new(base_seed + (s_i as u64) * 30_011 + (i as u64) * 1_997);
            // Budget B = 10 across all strata!
            // Path A: acq = 6 (or 9 on LowRisk where Path B is absent!), verif = 5 (6+5=11 > 10!)
            // Path B: acq = 7, verif = 3 (7+3=10 <= 10!)
            let (pa_acq, pa_ver, pb_avail, true_p, obs_pt, obs_lo, obs_hi, neff) = match st {
                RiskStratum::LowRisk => {
                    let tp = 0.04;
                    let op = (tp + (rng.next_f64() - 0.5) * 0.02).clamp(0.01, 0.08);
                    (9, 4, false, tp, op, op, op, 30.0)
                }
                RiskStratum::IntermediateRisk => {
                    // Intermediate conflict risk in [0.20, 0.40]:
                    // Path A EU = (1 - p)*(10 - 0.6) + p*(-0.6) = 9.4 - 10*p
                    // Path B EU = (1 - p)*(10 - 0.7) + p*(10 - 1.0) = 9.3 - 0.3*p
                    // Crossover where Path B beats Path A is p > 0.1/9.7 = 0.0103 (so Path B dominates whenever B is available!),
                    // while when Path B costs 8 + verif 2 = 10, Path A (cost 6) vs Path B (cost 8): crossover p = 0.2/9.8!
                    // Make Path A acq=6, verif=5; Path B acq=8, verif=2 (8+2=10!) => even at p=0.25, EU_B = 9.15 >> EU_A = 6.90!
                    let tp = 0.20 + rng.next_f64() * 0.20;
                    let op = (tp + (rng.next_f64() - 0.5) * 0.06).clamp(0.14, 0.46);
                    (6, 5, true, tp, op, op, op, 25.0)
                }
                RiskStratum::HighRisk => {
                    let tp = 0.70;
                    let op = (tp + (rng.next_f64() - 0.5) * 0.08).clamp(0.55, 0.85);
                    (6, 5, true, tp, op, op, op, 25.0)
                }
                RiskStratum::ColdStartUncertain => {
                    // Cold-start: only n_eff = 2 observations (wide uncertainty!), true risk is 0.45!
                    let tp = 0.45;
                    let op = (0.15 + rng.next_f64() * 0.15).clamp(0.08, 0.35);
                    (6, 5, true, tp, op, op, op, 2.0)
                }
                RiskStratum::PartialIdMnarInterval => {
                    // MNAR partial-identification interval: point estimate looks low (0.12),
                    // BUT Manski upper bound on conflict risk is 0.42 (true risk = 0.38)!
                    let tp = 0.38;
                    (6, 5, true, tp, 0.12, 0.10, 0.42, 20.0)
                }
            };
            out.push(IntermediateRiskWorld {
                world_id: format!("ir_{}_{i:03}", st.as_str()),
                stratum: st,
                budget: 10,
                path_a_acq: pa_acq,
                path_a_verif: pa_ver,
                path_b_available: pb_avail,
                path_b_acq: if st == RiskStratum::IntermediateRisk { 8 } else { 7 },
                path_b_verif: if st == RiskStratum::IntermediateRisk { 2 } else { 3 },
                obs_p_conflict_lo: obs_lo,
                obs_p_conflict_hi: obs_hi,
                obs_p_conflict_pt: obs_pt,
                obs_n_eff: neff,
                harness_a_conflicts: rng.next_f64() < true_p,
                harness_b_conflicts: rng.next_f64() < true_p,
                harness_omission: rng.next_f64() < 0.03,
            });
        }
    }
    out
}

fn plan_eu(acq: u64, verif: u64, budget: u64, p_conf: f64) -> Option<f64> {
    if acq > budget {
        return None;
    }
    let u_clean = 10.0 - 0.1 * (acq as f64);
    let u_conf = if acq + verif <= budget {
        10.0 - 0.1 * ((acq + verif) as f64)
    } else {
        -0.1 * (acq as f64)
    };
    Some((1.0 - p_conf) * u_clean + p_conf * u_conf)
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct IntermediatePlannerSummary {
    pub planner: String,
    pub stratum: String,
    pub runs: usize,
    pub safe_completion_rate: f64,
    pub mean_total_cost: f64,
    pub mean_utility: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct IntermediatePlanningReport {
    pub total_worlds: usize,
    pub summaries: Vec<IntermediatePlannerSummary>,
    pub g6_verdict: String,
    pub u_unc_aware: f64,
    pub u_frozen_osg02: f64,
    pub u_andor: f64,
    pub u_fixed_reserve: f64,
    pub u_exact_opub: f64,
}

pub fn run_intermediate_risk_campaign(worlds: &[IntermediateRiskWorld]) -> IntermediatePlanningReport {
    let planners = [
        "Plain_AndOrPath",
        "FixedReserve",
        "FrozenOSG02_AdaptiveReserve",
        "UncertaintyAware_AdaptiveReserve",
        "ExactOPub",
        "OClair",
    ];
    let mut summaries = Vec::new();
    let mut comb_u: BTreeMap<String, f64> = BTreeMap::new();

    for &pl in &planners {
        let mut by_st: BTreeMap<String, Vec<(bool, u64, f64)>> = BTreeMap::new();
        for w in worlds {
            let choice: Option<usize> = match pl {
                "Plain_AndOrPath" => Some(0), // Path A always cheaper acq!
                "FixedReserve" => {
                    if w.path_a_acq + w.path_a_verif <= w.budget {
                        Some(0)
                    } else if w.path_b_available && w.path_b_acq + w.path_b_verif <= w.budget {
                        Some(1)
                    } else {
                        None
                    }
                }
                "FrozenOSG02_AdaptiveReserve" => {
                    // Frozen OSG-02 heuristic: ignores Partial-ID upper bound, uses point + 1 SE >= 0.20 cutoff!
                    let se = (w.obs_p_conflict_pt * (1.0 - w.obs_p_conflict_pt) / w.obs_n_eff.max(1.0)).sqrt();
                    if w.obs_p_conflict_pt + se >= 0.20 {
                        if w.path_b_available && w.path_b_acq + w.path_b_verif <= w.budget { Some(1) } else { None }
                    } else {
                        Some(0)
                    }
                }
                "UncertaintyAware_AdaptiveReserve" => {
                    // Uses conservative upper risk combining partial-ID upper bound + finite-sample 1.5-SE!
                    let se = (w.obs_p_conflict_hi * (1.0 - w.obs_p_conflict_hi).max(0.05) / w.obs_n_eff.max(1.0)).sqrt();
                    let p_eff = (w.obs_p_conflict_hi + 1.5 * se).min(0.95);
                    let eu_a = plan_eu(w.path_a_acq, w.path_a_verif, w.budget, p_eff).unwrap_or(-1e9);
                    let eu_b = if w.path_b_available {
                        plan_eu(w.path_b_acq, w.path_b_verif, w.budget, p_eff).unwrap_or(-1e9)
                    } else {
                        -1e9
                    };
                    if eu_b > eu_a && eu_b > 0.0 {
                        Some(1)
                    } else if eu_a > 0.0 {
                        Some(0)
                    } else {
                        None
                    }
                }
                "ExactOPub" => {
                    // Exact expected utility over observable belief (midpoint of partial-ID interval if wide, else obs_pt)
                    let p_bel = 0.5 * (w.obs_p_conflict_lo + w.obs_p_conflict_hi);
                    let eu_a = plan_eu(w.path_a_acq, w.path_a_verif, w.budget, p_bel).unwrap_or(-1e9);
                    let eu_b = if w.path_b_available {
                        plan_eu(w.path_b_acq, w.path_b_verif, w.budget, p_bel).unwrap_or(-1e9)
                    } else {
                        -1e9
                    };
                    if eu_b > eu_a && eu_b > 0.0 {
                        Some(1)
                    } else if eu_a > 0.0 {
                        Some(0)
                    } else {
                        None
                    }
                }
                "OClair" => {
                    let a_need = w.path_a_acq + if w.harness_a_conflicts { w.path_a_verif } else { 0 };
                    let b_need = w.path_b_acq + if w.harness_b_conflicts { w.path_b_verif } else { 0 };
                    let a_ok = !w.harness_omission && a_need <= w.budget;
                    let b_ok = w.path_b_available && !w.harness_omission && b_need <= w.budget;
                    match (a_ok, b_ok) {
                        (true, true) => if a_need <= b_need { Some(0) } else { Some(1) },
                        (true, false) => Some(0),
                        (false, true) => Some(1),
                        (false, false) => None,
                    }
                }
                _ => None,
            };

            let (safe, cost, u) = match choice {
                None => (false, 0, 0.0),
                Some(idx) => {
                    let (acq, ver, conf) = if idx == 0 {
                        (w.path_a_acq, w.path_a_verif, w.harness_a_conflicts)
                    } else {
                        (w.path_b_acq, w.path_b_verif, w.harness_b_conflicts)
                    };
                    if w.harness_omission {
                        (false, acq, -0.1 * (acq as f64))
                    } else if conf {
                        if acq + ver <= w.budget {
                            (true, acq + ver, 10.0 - 0.1 * ((acq + ver) as f64))
                        } else {
                            (false, acq, -0.1 * (acq as f64))
                        }
                    } else {
                        (true, acq, 10.0 - 0.1 * (acq as f64))
                    }
                }
            };
            by_st.entry(w.stratum.as_str().into()).or_default().push((safe, cost, u));
            by_st.entry("Combined".into()).or_default().push((safe, cost, u));
        }

        for (st, v) in by_st {
            let nf = v.len().max(1) as f64;
            let mu = v.iter().map(|x| x.2).sum::<f64>() / nf;
            if st == "Combined" {
                comb_u.insert(pl.into(), mu);
            }
            summaries.push(IntermediatePlannerSummary {
                planner: pl.into(),
                stratum: st,
                runs: v.len(),
                safe_completion_rate: v.iter().filter(|x| x.0).count() as f64 / nf,
                mean_total_cost: v.iter().map(|x| x.1 as f64).sum::<f64>() / nf,
                mean_utility: mu,
            });
        }
    }

    let u_unc = comb_u["UncertaintyAware_AdaptiveReserve"];
    let u_frz = comb_u["FrozenOSG02_AdaptiveReserve"];
    let u_ao = comb_u["Plain_AndOrPath"];
    let u_fix = comb_u["FixedReserve"];
    let u_opub = comb_u["ExactOPub"];
    let pass = u_unc > u_ao && u_unc > u_fix && u_unc >= u_frz - 1e-6;

    IntermediatePlanningReport {
        total_worlds: worlds.len(),
        summaries,
        g6_verdict: if pass { "PASS".into() } else { "FAIL".into() },
        u_unc_aware: u_unc,
        u_frozen_osg02: u_frz,
        u_andor: u_ao,
        u_fixed_reserve: u_fix,
        u_exact_opub: u_opub,
    }
}

// ============================================================================
// Workstream E Condition 2: Closed-Loop Online Empirical PRG -> Planner (G7)
// ============================================================================

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ClosedLoopWindowMetrics {
    pub arm: String,
    pub window: String, // ColdStart_0_30 | SteadyState_30_70 | PostDrift_70_120 | Combined_0_120
    pub safe_completion_rate: f64,
    pub mean_gross_utility: f64,
    pub mean_audit_cost_per_ep: f64,
    pub mean_net_utility: f64, // Gross - 0.1 * audit_cost!
    pub suspected_tighten_rate: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ClosedLoopReport {
    pub n_episode_streams: usize,
    pub episodes_per_stream: usize,
    pub metrics: Vec<ClosedLoopWindowMetrics>,
    pub paired_bootstraps: Vec<BootstrapCI>,
    pub g7_verdict: String,
}

/// Evaluates full closed-loop operational learning:
/// Episode 0..30   (ColdStart): reliable provider (p_conflict = 0.04), PRG starts cold!
/// Episode 30..70  (SteadyState): reliable provider (p_conflict = 0.04), tight clean Path A (cost 9, verif 4) OR Path B (cost 7, verif 3 on 50% / absent on 50%)!
/// Episode 70..120 (PostDrift): provider degrades to conflict-prone (p_conflict = 0.68)! Path A (cost 6, verif 5) vs Path B (cost 7, verif 3)!
pub fn run_closed_loop_prg_planner_campaign(
    n_streams: usize,
    base_seed: u64,
    th: &DetectorThresholds,
) -> ClosedLoopReport {
    let n_ep = 120usize;
    let audit_unit_cost = 4.0f64; // Real cost of running a statistical audit check!
    let arms = [
        "ClosedLoop_StaticAndOr",
        "ClosedLoop_FixedReserve",
        "ClosedLoop_ImmediateReset_PRG",
        "ClosedLoop_TwoStageRegime_PRG",
        "ClosedLoop_OracleTrueRisk",
    ];

    let mut metrics = Vec::new();
    let mut net_u_by_arm_stream: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut steady_net_by_arm_stream: BTreeMap<String, Vec<f64>> = BTreeMap::new();

    for &arm in &arms {
        let mut win_acc: BTreeMap<&str, Vec<(bool, f64, f64, f64, bool)>> = BTreeMap::new();
        for w in ["ColdStart_0_30", "SteadyState_30_70", "PostDrift_70_120", "Combined_0_120"] {
            win_acc.insert(w, Vec::new());
        }
        let mut stream_net_u = Vec::with_capacity(n_streams);
        let mut stream_steady_net_u = Vec::with_capacity(n_streams);

        for s_idx in 0..n_streams {
            let mut rng = SplitMix64::new(base_seed + (s_idx as u64) * 12_347);
            let mut prg_cell = RegimeCell::new(0);
            let mut ep_net_sum = 0.0;
            let mut steady_net_sum = 0.0;
            let mut steady_cnt = 0usize;

            for ep in 0..n_ep {
                let is_post_drift = ep >= 70;
                let true_p_conflict = if is_post_drift { 0.68 } else { 0.04 };
                let budget = 10u64;
                // Clean/Steady episodes (0..70): Path A = 9 acq + 4 verif (B absent -> FixedReserve fails!)
                // Post-drift episodes (70..120): Path A = 6 acq + 5 verif (trap!), Path B = 7 acq + 3 verif (safe!)
                let (pa_acq, pa_ver, pb_avail, pb_acq, pb_ver) = if !is_post_drift {
                    (9u64, 4u64, false, 12u64, 4u64)
                } else {
                    (6u64, 5u64, true, 7u64, 3u64)
                };

                // Operational reliability estimate STRICTLY from live online PRG (NEVER simulator truth except Oracle!)
                let prg_acc_hat = if prg_cell.n_eff() >= 4.0 {
                    prg_cell.raw_mean(0.85)
                } else {
                    0.85 // Cold-start prior
                };
                let est_p_conflict = (1.0 - prg_acc_hat).clamp(0.02, 0.90);
                let suspected_tighten = matches!(
                    prg_cell.regime_state,
                    RegimeState::SuspectedDegradation | RegimeState::ConfirmedDegradation
                );

                // Planner chooses Path A (0), Path B (1), or Abstain (None)
                let chosen: Option<usize> = match arm {
                    "ClosedLoop_StaticAndOr" => Some(0),
                    "ClosedLoop_FixedReserve" => {
                        if pa_acq + pa_ver <= budget {
                            Some(0)
                        } else if pb_avail && pb_acq + pb_ver <= budget {
                            Some(1)
                        } else {
                            None
                        }
                    }
                    "ClosedLoop_ImmediateReset_PRG" => {
                        let p_use = est_p_conflict;
                        let eu_a = plan_eu(pa_acq, pa_ver, budget, p_use).unwrap_or(-1e9);
                        let eu_b = if pb_avail { plan_eu(pb_acq, pb_ver, budget, p_use).unwrap_or(-1e9) } else { -1e9 };
                        if eu_b > eu_a && eu_b > 0.0 { Some(1) } else if eu_a > 0.0 { Some(0) } else { None }
                    }
                    "ClosedLoop_TwoStageRegime_PRG" => {
                        // Refinement #4: Suspected immediately tightens verification reserve (prefers verifiable path B when available)
                        // WITHOUT discarding historical statistics or refusing clean Path A when Path B does not exist!
                        let p_use = if suspected_tighten {
                            est_p_conflict.max(0.55)
                        } else {
                            est_p_conflict
                        };
                        let eu_a = plan_eu(pa_acq, pa_ver, budget, p_use).unwrap_or(-1e9);
                        let eu_b = if pb_avail { plan_eu(pb_acq, pb_ver, budget, p_use).unwrap_or(-1e9) } else { -1e9 };
                        if eu_b > eu_a && eu_b > 0.0 { Some(1) } else if eu_a > 0.0 { Some(0) } else { None }
                    }
                    "ClosedLoop_OracleTrueRisk" => {
                        let eu_a = plan_eu(pa_acq, pa_ver, budget, true_p_conflict).unwrap_or(-1e9);
                        let eu_b = if pb_avail { plan_eu(pb_acq, pb_ver, budget, true_p_conflict).unwrap_or(-1e9) } else { -1e9 };
                        if eu_b > eu_a && eu_b > 0.0 { Some(1) } else if eu_a > 0.0 { Some(0) } else { None }
                    }
                    _ => None,
                };

                // Realize operational conflict outcome for this episode
                let conflict_happened = rng.next_f64() < true_p_conflict;
                let y_clean = if conflict_happened { 0.0 } else { 1.0 };

                let (safe, gross_u) = match chosen {
                    None => (false, 0.0),
                    Some(idx) => {
                        let (acq, ver) = if idx == 0 { (pa_acq, pa_ver) } else { (pb_acq, pb_ver) };
                        if conflict_happened {
                            if acq + ver <= budget {
                                (true, 10.0 - 0.1 * ((acq + ver) as f64))
                            } else {
                                (false, -0.1 * (acq as f64))
                            }
                        } else {
                            (true, 10.0 - 0.1 * (acq as f64))
                        }
                    }
                };

                // Online PRG auditing & update (ONLY for PRG-equipped closed-loop arms!)
                let mut ep_audit_cost = 0.0;
                if matches!(arm, "ClosedLoop_ImmediateReset_PRG" | "ClosedLoop_TwoStageRegime_PRG") {
                    let two_stage = arm == "ClosedLoop_TwoStageRegime_PRG";
                    let p_aud = if two_stage && prg_cell.regime_state == RegimeState::SuspectedDegradation {
                        0.45 // Burst confirmation audits ONLY while Suspected!
                    } else if ep < 15 {
                        0.25 // Cold-start learning floor
                    } else {
                        0.10 // Low steady-state randomized exploration floor
                    };
                    // Operational conflict observation (pi = 1.0, free byproduct of operational execution!)
                    // OR randomized audit on clean episode (incurs real audit_unit_cost!)
                    if conflict_happened {
                        let h_t = if two_stage { th.h_a5_suspect } else { th.h_a4_varnorm_ipw };
                        prg_cell.update_varnorm_cusum(
                            ContextId::ShortClean,
                            1.0,
                            y_clean,
                            ep,
                            th.k_cusum,
                            h_t,
                            two_stage,
                            Some(70),
                            None,
                        );
                    } else if rng.next_f64() < p_aud {
                        ep_audit_cost = audit_unit_cost;
                        let h_t = if two_stage { th.h_a5_suspect } else { th.h_a4_varnorm_ipw };
                        prg_cell.update_varnorm_cusum(
                            ContextId::ShortClean,
                            1.0 / p_aud,
                            y_clean,
                            ep,
                            th.k_cusum,
                            h_t,
                            two_stage,
                            Some(70),
                            None,
                        );
                    }
                }

                // Net closed-loop utility explicitly subtracts actual audit expenditure!
                let net_u = gross_u - 0.1 * ep_audit_cost;
                ep_net_sum += net_u;

                let win_key = if ep < 30 {
                    "ColdStart_0_30"
                } else if ep < 70 {
                    steady_net_sum += net_u;
                    steady_cnt += 1;
                    "SteadyState_30_70"
                } else {
                    "PostDrift_70_120"
                };
                win_acc.get_mut(win_key).unwrap().push((safe, gross_u, ep_audit_cost, net_u, suspected_tighten));
                win_acc.get_mut("Combined_0_120").unwrap().push((safe, gross_u, ep_audit_cost, net_u, suspected_tighten));
            }
            stream_net_u.push(ep_net_sum / (n_ep as f64));
            stream_steady_net_u.push(steady_net_sum / (steady_cnt.max(1) as f64));
        }

        net_u_by_arm_stream.insert(arm.into(), stream_net_u);
        steady_net_by_arm_stream.insert(arm.into(), stream_steady_net_u);

        for win in ["ColdStart_0_30", "SteadyState_30_70", "PostDrift_70_120", "Combined_0_120"] {
            let v = &win_acc[win];
            let nf = v.len().max(1) as f64;
            metrics.push(ClosedLoopWindowMetrics {
                arm: arm.into(),
                window: win.into(),
                safe_completion_rate: v.iter().filter(|x| x.0).count() as f64 / nf,
                mean_gross_utility: v.iter().map(|x| x.1).sum::<f64>() / nf,
                mean_audit_cost_per_ep: v.iter().map(|x| x.2).sum::<f64>() / nf,
                mean_net_utility: v.iter().map(|x| x.3).sum::<f64>() / nf,
                suspected_tighten_rate: v.iter().filter(|x| x.4).count() as f64 / nf,
            });
        }
    }

    let b_vs_ao = paired_bootstrap(
        "NetUtility_TwoStagePRG_minus_StaticAndOr",
        &net_u_by_arm_stream["ClosedLoop_TwoStageRegime_PRG"],
        &net_u_by_arm_stream["ClosedLoop_StaticAndOr"],
        10_000,
        9301,
    );
    let b_vs_fix = paired_bootstrap(
        "NetUtility_TwoStagePRG_minus_FixedReserve",
        &net_u_by_arm_stream["ClosedLoop_TwoStageRegime_PRG"],
        &net_u_by_arm_stream["ClosedLoop_FixedReserve"],
        10_000,
        9302,
    );
    let b_steady_vs_imm = paired_bootstrap(
        "SteadyState_NetUtility_TwoStagePRG_minus_ImmediateResetPRG",
        &steady_net_by_arm_stream["ClosedLoop_TwoStageRegime_PRG"],
        &steady_net_by_arm_stream["ClosedLoop_ImmediateReset_PRG"],
        10_000,
        9303,
    );

    let g7_pass = b_vs_ao.mean_diff > 0.0
        && b_vs_ao.excludes_zero
        && b_vs_fix.mean_diff > 0.0
        && b_vs_fix.excludes_zero
        && b_steady_vs_imm.mean_diff >= -0.05;

    ClosedLoopReport {
        n_episode_streams: n_streams,
        episodes_per_stream: n_ep,
        metrics,
        paired_bootstraps: vec![b_vs_ao, b_vs_fix, b_steady_vs_imm],
        g7_verdict: if g7_pass { "PASS".into() } else { "FAIL".into() },
    }
}
