//! Workstream B: Stratum-Weighted Manski Partial Identification + Imbens-Manski Finite-Sample Bands (G3)
//! Workstream C: Fallible-Verifier Rogan-Gladen Correction + Youden J_LCB <= 0.20 Abstention Floor (G4)

use crate::regimes::SplitMix64;
use serde::{Deserialize, Serialize};

// ============================================================================
// Workstream B: Partial Identification Under Combined Selection Bias & MNAR
// ============================================================================

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PartialIdRegimeResult {
    pub regime: String,
    pub n_streams: usize,
    pub mean_truth: f64,
    pub naive_point_mae: f64,
    pub ipw_point_mae: f64,
    pub unweighted_manski_coverage: f64,
    pub unweighted_manski_width: f64,
    pub stratum_weighted_manski_point_coverage: f64,
    pub stratum_weighted_manski_ci95_coverage: f64,
    pub stratum_weighted_manski_ci95_width: f64,
    pub overconfident_point_error_rate: f64, // IPW point CI misses truth by > 0
}

pub fn run_partial_id_benchmark(n_streams: usize, base_seed: u64) -> Vec<PartialIdRegimeResult> {
    let regimes = [
        "RandomUnavailable_MCAR",
        "ContextDependentAvailability",
        "ErrorDependent_MNAR",
        "ChangingAvailability",
        "CombinedSelectionBiasAndMNAR",
    ];
    let stream_len = 500usize;
    let p_audit = 0.15f64;
    let mut results = Vec::new();

    for (r_idx, &regime) in regimes.iter().enumerate() {
        let mut truth_sum = 0.0;
        let mut naive_mae = 0.0;
        let mut ipw_mae = 0.0;
        let mut unw_cov = 0usize;
        let mut unw_w = 0.0;
        let mut sw_pt_cov = 0usize;
        let mut sw_ci_cov = 0usize;
        let mut sw_ci_w = 0.0;
        let mut overconf_cnt = 0usize;

        for s_idx in 0..n_streams {
            let mut rng = SplitMix64::new(base_seed + (r_idx as u64) * 50_021 + (s_idx as u64) * 4_999);
            let mut true_ok = 0usize;

            // Stratum 0 = conflict-triggered (pi = 1.0), Stratum 1 = untriggered (pi = p_audit)
            let mut n_stratum = [0usize; 2];
            let mut m_sampled = [0usize; 2];
            let mut c_avail = [0usize; 2];
            let mut c_avail_pos = [0usize; 2];
            let mut naive_avail = 0usize;
            let mut naive_pos = 0usize;
            let mut unw_total_samp = 0usize;
            let mut ipw_sum_w = 0.0;
            let mut ipw_sum_wy = 0.0;
            let mut ipw_sum_w2 = 0.0;

            for t in 0..stream_len {
                let is_combined = regime == "CombinedSelectionBiasAndMNAR";
                let is_trig = if is_combined {
                    rng.next_f64() < 0.22
                } else {
                    false
                };
                let is_noisy = rng.next_f64() < 0.40;
                let true_p = if is_combined {
                    if is_trig { 0.30 } else { 0.94 }
                } else if regime == "ContextDependentAvailability" {
                    if is_noisy { 0.62 } else { 0.92 }
                } else {
                    0.82
                };
                let y_ok = rng.next_f64() < true_p;
                if y_ok {
                    true_ok += 1;
                }
                let st = if is_trig { 0 } else { 1 };
                n_stratum[st] += 1;

                // Selection indicator
                let sampled = if is_combined {
                    if is_trig { true } else { rng.next_f64() < p_audit }
                } else {
                    true
                };
                if !sampled {
                    continue;
                }
                m_sampled[st] += 1;
                unw_total_samp += 1;

                // Availability mechanism
                let avail_p = match regime {
                    "RandomUnavailable_MCAR" => 0.70,
                    "ContextDependentAvailability" => if is_noisy { 0.55 } else { 0.95 },
                    "ErrorDependent_MNAR" => if y_ok { 0.95 } else { 0.40 },
                    "ChangingAvailability" => if t < 250 { 0.90 } else { 0.50 },
                    "CombinedSelectionBiasAndMNAR" => if y_ok { 0.92 } else { 0.35 },
                    _ => 0.80,
                };
                let avail = rng.next_f64() < avail_p;
                if avail {
                    c_avail[st] += 1;
                    naive_avail += 1;
                    let w = if is_combined && !is_trig { 1.0 / p_audit } else { 1.0 };
                    ipw_sum_w += w;
                    ipw_sum_w2 += w * w;
                    if y_ok {
                        c_avail_pos[st] += 1;
                        naive_pos += 1;
                        ipw_sum_wy += w;
                    }
                }
            }

            let truth = (true_ok as f64) / (stream_len as f64);
            truth_sum += truth;

            // 1. Naive point estimate
            let naive_pt = if naive_avail > 0 { (naive_pos as f64) / (naive_avail as f64) } else { 0.5 };
            naive_mae += (naive_pt - truth).abs();

            // 2. IPW point estimate (ignores MNAR missingness!)
            let ipw_pt = if ipw_sum_w > 0.0 { ipw_sum_wy / ipw_sum_w } else { 0.5 };
            ipw_mae += (ipw_pt - truth).abs();
            let ipw_neff = if ipw_sum_w2 > 0.0 { (ipw_sum_w * ipw_sum_w) / ipw_sum_w2 } else { 1.0 };
            let ipw_se = ((ipw_pt * (1.0 - ipw_pt)).max(0.01) / ipw_neff).sqrt();
            if truth < ipw_pt - 1.96 * ipw_se || truth > ipw_pt + 1.96 * ipw_se {
                overconf_cnt += 1;
            }

            // 3. Unweighted raw Manski [p1_raw, p1_raw + (1 - v_raw)] (fails under Combined Selection Bias + MNAR!)
            let v_raw = (naive_avail as f64) / (unw_total_samp.max(1) as f64);
            let p1_raw = (naive_pos as f64) / (unw_total_samp.max(1) as f64);
            let l_raw = p1_raw;
            let u_raw = p1_raw + (1.0 - v_raw);
            if truth >= l_raw - 1e-9 && truth <= u_raw + 1e-9 {
                unw_cov += 1;
            }
            unw_w += u_raw - l_raw;

            // 4. Stratum-Weighted Manski + Finite-Sample Imbens-Manski Simultaneous 95% Band!
            let mut l_hat = 0.0;
            let mut u_hat = 0.0;
            let mut var_l = 0.0;
            let mut var_u = 0.0;
            for st in 0..2 {
                if n_stratum[st] == 0 {
                    continue;
                }
                let f_s = (n_stratum[st] as f64) / (stream_len as f64);
                let m = m_sampled[st].max(1) as f64;
                let p1_s = (c_avail_pos[st] as f64) / m;
                let v_s = (c_avail[st] as f64) / m;
                // Indicator for upper bound event: (avail == 1 && y == 1) OR (avail == 0) => prob = p1_s + 1 - v_s
                let u_s = (p1_s + (1.0 - v_s)).clamp(0.0, 1.0);
                l_hat += f_s * p1_s;
                u_hat += f_s * u_s;

                let fpc = (1.0 - m / (n_stratum[st] as f64)).max(0.0);
                // Add population-vs-superpopulation floor variance so even 100%-sampled strata have valid finite-sample margins
                let v_l_s = (p1_s * (1.0 - p1_s) / m) * fpc.max(0.05);
                let v_u_s = (u_s * (1.0 - u_s) / m) * fpc.max(0.05);
                var_l += f_s * f_s * v_l_s;
                var_u += f_s * f_s * v_u_s;
            }
            if truth >= l_hat - 1e-9 && truth <= u_hat + 1e-9 {
                sw_pt_cov += 1;
            }
            let l_ci = (l_hat - 1.96 * var_l.sqrt()).clamp(0.0, 1.0);
            let u_ci = (u_hat + 1.96 * var_u.sqrt()).clamp(0.0, 1.0);
            if truth >= l_ci - 1e-9 && truth <= u_ci + 1e-9 {
                sw_ci_cov += 1;
            }
            sw_ci_w += u_ci - l_ci;
        }

        let nf = n_streams.max(1) as f64;
        results.push(PartialIdRegimeResult {
            regime: regime.into(),
            n_streams,
            mean_truth: truth_sum / nf,
            naive_point_mae: naive_mae / nf,
            ipw_point_mae: ipw_mae / nf,
            unweighted_manski_coverage: (unw_cov as f64) / nf,
            unweighted_manski_width: unw_w / nf,
            stratum_weighted_manski_point_coverage: (sw_pt_cov as f64) / nf,
            stratum_weighted_manski_ci95_coverage: (sw_ci_cov as f64) / nf,
            stratum_weighted_manski_ci95_width: sw_ci_w / nf,
            overconfident_point_error_rate: (overconf_cnt as f64) / nf,
        });
    }
    results
}

// ============================================================================
// Workstream C: Fallible-Verifier Rogan-Gladen Correction + J_LCB Floor (G4)
// ============================================================================

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct VerifierCorrectionRegimeResult {
    pub regime: String,
    pub n_streams: usize,
    pub true_se: f64,
    pub true_sp: f64,
    pub true_youden_j: f64,
    pub naive_as_truth_mae: f64,
    pub rg_known_mae: f64,
    pub rg_estimated_mae_when_identified: Option<f64>,
    pub rg_abstention_unidentifiable_rate: f64,
    pub bounded_rg_interval_coverage: Option<f64>,
    pub bounded_rg_mean_width: Option<f64>,
    pub mae_reduction_known_vs_naive_pct: f64,
    pub scientific_note: String,
}

pub fn run_verifier_correction_benchmark(n_streams: usize, base_seed: u64) -> Vec<VerifierCorrectionRegimeResult> {
    let stream_len = 500usize;
    let j_floor = 0.20f64; // Registered Youden's J_LCB abstention floor (Refinement #3)!

    struct Cfg<'a> {
        name: &'a str,
        se: f64,
        sp: f64,
        n_cal: usize,
        corr_fail: bool,
        note: &'a str,
    }
    let cfgs = [
        Cfg {
            name: "SymmetricKnownSeSp",
            se: 0.92,
            sp: 0.92,
            n_cal: 400,
            corr_fail: false,
            note: "Identifiable symmetric fallible verifier (Se=Sp=0.92); Rogan-Gladen eliminates attenuation bias.",
        },
        Cfg {
            name: "AsymmetricEstimatedSeSp",
            se: 0.95,
            sp: 0.80,
            n_cal: 250,
            corr_fail: false,
            note: "Asymmetric Se=0.95, Sp=0.80 estimated from independent calibration fixture (n=250); delta-method uncertainty propagated.",
        },
        Cfg {
            name: "WeakDiscrimination_Abstain",
            se: 0.58,
            sp: 0.56,
            n_cal: 250,
            corr_fail: false,
            note: "Weak verifier (J=0.14 <= 0.20 floor): MUST abstain as Unidentifiable rather than silently clipping garbage to [0,1].",
        },
        Cfg {
            name: "BorderlineEstimatedJ",
            se: 0.65,
            sp: 0.65,
            n_cal: 80,
            corr_fail: false,
            note: "Borderline J=0.30 with small calibration sample (n=80): J_LCB frequently falls <= 0.20, triggering safe abstention.",
        },
        Cfg {
            name: "CorrelatedProviderVerifierFailure",
            se: 0.92,
            sp: 0.92,
            n_cal: 400,
            corr_fail: true,
            note: "Shared computational failure mode violates conditional independence: Rogan-Gladen fails honestly, proving G_E computational lineage remains mandatory.",
        },
    ];

    let mut out = Vec::new();
    for (c_idx, cfg) in cfgs.iter().enumerate() {
        let mut naive_mae = 0.0;
        let mut rg_known_mae = 0.0;
        let mut rg_est_errs = Vec::new();
        let mut abstain_cnt = 0usize;
        let mut cov_cnt = 0usize;
        let mut widths = Vec::new();

        for s_idx in 0..n_streams {
            let mut rng = SplitMix64::new(base_seed + (c_idx as u64) * 60_013 + (s_idx as u64) * 3_571);
            let true_r = 0.82 + ((s_idx % 5) as f64 - 2.0) * 0.02;

            // 1. Independent verifier calibration fixture (n_cal positive + n_cal negative items)
            let mut cal_tp = 0usize;
            let mut cal_tn = 0usize;
            for _ in 0..cfg.n_cal {
                if rng.next_f64() < cfg.se {
                    cal_tp += 1;
                }
                if rng.next_f64() < cfg.sp {
                    cal_tn += 1;
                }
            }
            let se_hat = (cal_tp as f64) / (cfg.n_cal as f64);
            let sp_hat = (cal_tn as f64) / (cfg.n_cal as f64);
            let j_hat = se_hat + sp_hat - 1.0;
            let var_se = (se_hat * (1.0 - se_hat)) / (cfg.n_cal as f64);
            let var_sp = (sp_hat * (1.0 - sp_hat)) / (cfg.n_cal as f64);
            let se_j = (var_se + var_sp).sqrt();
            let j_lcb = j_hat - 1.96 * se_j;

            // 2. Operational evaluation stream
            let mut true_pos = 0usize;
            let mut obs_pos = 0usize;
            for _ in 0..stream_len {
                let y_true = rng.next_f64() < true_r;
                if y_true {
                    true_pos += 1;
                }
                let y_ver = if cfg.corr_fail && !y_true {
                    // Shared computational failure: when provider errs (y_true=false), verifier misses it 60% of the time!
                    rng.next_f64() < 0.60
                } else if y_true {
                    rng.next_f64() < cfg.se
                } else {
                    rng.next_f64() >= cfg.sp
                };
                if y_ver {
                    obs_pos += 1;
                }
            }

            let truth = (true_pos as f64) / (stream_len as f64);
            let r_obs = (obs_pos as f64) / (stream_len as f64);
            naive_mae += (r_obs - truth).abs();

            // Known-parameter Rogan-Gladen
            let j_true = cfg.se + cfg.sp - 1.0;
            let r_rg_known = ((r_obs + cfg.sp - 1.0) / j_true.max(1e-6)).clamp(0.0, 1.0);
            rg_known_mae += (r_rg_known - truth).abs();

            // Estimated Rogan-Gladen with explicit Youden J_LCB <= 0.20 abstention floor!
            if j_lcb <= j_floor {
                abstain_cnt += 1;
            } else {
                let r_rg = (r_obs + sp_hat - 1.0) / j_hat;
                let r_rg_clamped = r_rg.clamp(0.0, 1.0);
                rg_est_errs.push((r_rg_clamped - truth).abs());

                // Delta-method variance propagating BOTH r_obs AND (se_hat, sp_hat) estimation uncertainty!
                let var_obs = (r_obs * (1.0 - r_obs)) / (stream_len as f64);
                let var_rg = (var_obs + r_rg_clamped.powi(2) * var_se + (1.0 - r_rg_clamped).powi(2) * var_sp)
                    / (j_hat * j_hat);
                let se_rg = var_rg.sqrt();
                let lo = (r_rg_clamped - 1.96 * se_rg).clamp(0.0, 1.0);
                let hi = (r_rg_clamped + 1.96 * se_rg).clamp(0.0, 1.0);
                if truth >= lo && truth <= hi {
                    cov_cnt += 1;
                }
                widths.push(hi - lo);
            }
        }

        let nf = n_streams.max(1) as f64;
        let nm = naive_mae / nf;
        let km = rg_known_mae / nf;
        let n_id = rg_est_errs.len();
        out.push(VerifierCorrectionRegimeResult {
            regime: cfg.name.into(),
            n_streams,
            true_se: cfg.se,
            true_sp: cfg.sp,
            true_youden_j: cfg.se + cfg.sp - 1.0,
            naive_as_truth_mae: nm,
            rg_known_mae: km,
            rg_estimated_mae_when_identified: if n_id > 0 {
                Some(rg_est_errs.iter().sum::<f64>() / (n_id as f64))
            } else {
                None
            },
            rg_abstention_unidentifiable_rate: (abstain_cnt as f64) / nf,
            bounded_rg_interval_coverage: if n_id > 0 {
                Some((cov_cnt as f64) / (n_id as f64))
            } else {
                None
            },
            bounded_rg_mean_width: if n_id > 0 {
                Some(widths.iter().sum::<f64>() / (n_id as f64))
            } else {
                None
            },
            mae_reduction_known_vs_naive_pct: if nm > 1e-9 { (nm - km) / nm * 100.0 } else { 0.0 },
            scientific_note: cfg.note.into(),
        });
    }
    out
}
