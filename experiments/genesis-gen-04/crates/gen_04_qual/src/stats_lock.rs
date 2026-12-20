//! Pre-Registered GEN-04 V02.1 Stage 1 Statistical Qualification Engine (`EXP-4D`).
//!
//! Implements:
//! 1) Paired family-cluster sign-flip permutation test (10,000 draws) against null delta <= 0,
//!    recomputing fractional lower-tail `CVaR_0.20` dynamically inside every draw for `H2`.
//! 2) Paired family-cluster bootstrap (2,000 draws) for 95% two-sided CIs and Holm-adjusted 97.5% CIs.
//! 3) Holm-Bonferroni FWER=0.05 adjustment across Track I co-primary tests (`H1`, `H2`).
//! 4) Formal TOST Equivalence against pre-declared margins (`H1 +/-0.025`, `H2 +/-0.015`).
//! 5) Exact 5-way outcome classification separating statistical superiority, MID attainment,
//!    equivalence, inconclusive, and adverse transfer.
//! 6) Exact Wilson 95% CI for binomial preservation telemetry (`non_agentive_by <= 0.02`).
//! 7) Development-only empirical null-calibration validator (Stage 2 preflight check).

use anyhow::{ensure, Result};
use serde::Serialize;

use crate::shared::round6;

pub const H1_MID: f64 = 0.05;
pub const H2_MID: f64 = 0.03;
pub const H1_EQUIV_MARGIN: f64 = 0.025;
pub const H2_EQUIV_MARGIN: f64 = 0.015;
pub const FWER_ALPHA: f64 = 0.05;

#[derive(Clone, Copy)]
pub struct XorShift64(pub u64);

impl XorShift64 {
    #[inline]
    pub fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }

    #[inline]
    pub fn gen_range(&mut self, n: usize) -> usize {
        (self.next_u64() as usize) % n
    }
}

pub fn cvar_0p20_slice(vals: &[f64]) -> Result<f64> {
    ensure!(!vals.is_empty(), "EMPTY_SLICE_CVAR");
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let m = 0.20 * s.len() as f64;
    if m <= 1.0 {
        return Ok(s[0]);
    }
    let whole = m.floor() as usize;
    let frac = m - whole as f64;
    let mut acc: f64 = s[..whole].iter().sum();
    if whole < s.len() && frac > 0.0 {
        acc += frac * s[whole];
    }
    Ok(acc / m)
}

/// Wilson score 95% CI for observed binomial proportion `k / n` (`z = 1.959964`).
pub fn wilson_ci95(k: usize, n: usize) -> Result<(f64, f64, f64)> {
    ensure!(n > 0, "EMPTY_BINOMIAL_DENOM");
    let z = 1.959963984540054_f64;
    let nf = n as f64;
    let phat = k as f64 / nf;
    let z2 = z * z;
    let denom = 1.0 + z2 / nf;
    let center = (phat + z2 / (2.0 * nf)) / denom;
    let half = (z / denom) * ((phat * (1.0 - phat) / nf) + z2 / (4.0 * nf * nf)).sqrt();
    Ok((round6(phat), round6((center - half).max(0.0)), round6((center + half).min(1.0))))
}

#[derive(Clone, Debug, Serialize)]
pub struct HypothesisStatsReport {
    pub hypothesis_id: String,
    pub n_clusters: usize,
    pub point_estimate: f64,
    pub ci95_two_sided: [f64; 2],
    pub ci95_holm_adjusted: [f64; 2],
    pub one_sided_perm_p_sup_gt_0: f64,
    pub one_sided_perm_p_adv_lt_0: f64,
    pub holm_adjusted_p_sup: f64,
    pub tost_equiv_margin: f64,
    pub tost_p_upper: f64,
    pub tost_p_lower: f64,
    pub tost_equivalent_at_0p05: bool,
    pub mid_threshold: f64,
    pub point_exceeds_mid: bool,
    pub holm_lower_bound_exceeds_mid: bool,
    pub classification: String,
    pub significant_small_gain_and_equiv_overlap: bool,
}

#[derive(Clone, Copy, Debug)]
pub enum EndpointEstimator {
    FamilyMacroMean,
    FractionalCvar0p20,
}

fn eval_statistic(est: EndpointEstimator, a_vals: &[f64], b_vals: &[f64]) -> Result<f64> {
    match est {
        EndpointEstimator::FamilyMacroMean => {
            let n = a_vals.len() as f64;
            let ma: f64 = a_vals.iter().sum::<f64>() / n;
            let mb: f64 = b_vals.iter().sum::<f64>() / n;
            Ok(mb - ma)
        }
        EndpointEstimator::FractionalCvar0p20 => {
            Ok(cvar_0p20_slice(b_vals)? - cvar_0p20_slice(a_vals)?)
        }
    }
}

/// Evaluates ONE hypothesis (`arm_b - arm_a`) on paired cluster outcomes `(a_i, b_i)` before Holm ranking.
pub fn compute_paired_cluster_hypothesis(
    hypothesis_id: &str,
    est: EndpointEstimator,
    a_vals: &[f64],
    b_vals: &[f64],
    mid_threshold: f64,
    equiv_margin: f64,
    n_perm: usize,
    n_boot: usize,
    seed: u64,
) -> Result<HypothesisStatsReport> {
    let n = a_vals.len();
    ensure!(n >= 2 && n == b_vals.len(), "INVALID_PAIRED_CLUSTERS");
    let delta_obs = eval_statistic(est, a_vals, b_vals)?;

    let mut rng = XorShift64(seed);
    let mut perm_ge = 0_usize;
    let mut perm_le = 0_usize;
    let mut pa = Vec::with_capacity(n);
    let mut pb = Vec::with_capacity(n);

    for _ in 0..n_perm {
        pa.clear();
        pb.clear();
        for i in 0..n {
            if (rng.next_u64() & 1) == 0 {
                pa.push(a_vals[i]);
                pb.push(b_vals[i]);
            } else {
                pa.push(b_vals[i]);
                pb.push(a_vals[i]);
            }
        }
        let d = eval_statistic(est, &pa, &pb)?;
        if d >= delta_obs - 1e-12 {
            perm_ge += 1;
        }
        if d <= delta_obs + 1e-12 {
            perm_le += 1;
        }
    }
    let p_sup = (perm_ge as f64 + 1.0) / (n_perm as f64 + 1.0);
    let p_adv = (perm_le as f64 + 1.0) / (n_perm as f64 + 1.0);

    // Paired family-cluster bootstrap (recomputes CVaR_0.20 dynamically inside every draw)
    let mut boots = Vec::with_capacity(n_boot);
    let mut ba = Vec::with_capacity(n);
    let mut bb = Vec::with_capacity(n);
    for _ in 0..n_boot {
        ba.clear();
        bb.clear();
        for _ in 0..n {
            let idx = rng.gen_range(n);
            ba.push(a_vals[idx]);
            bb.push(b_vals[idx]);
        }
        boots.push(eval_statistic(est, &ba, &bb)?);
    }
    boots.sort_by(|x, y| x.total_cmp(y));

    let q_idx = |q: f64| -> f64 { boots[((n_boot - 1) as f64 * q).round() as usize] };
    let ci95 = [round6(q_idx(0.025)), round6(q_idx(0.975))];
    // Compatible two-sided Holm-step-1 97.5% CI (alpha/2 = 0.0125 tail each side)
    let ci_holm = [round6(q_idx(0.0125)), round6(q_idx(0.9875))];

    // Formal TOST equivalence: H0_lower: delta <= -margin vs H1: delta > -margin; H0_upper: delta >= +margin vs H1: delta < +margin
    let se_boot = {
        let mean = boots.iter().sum::<f64>() / n_boot as f64;
        (boots.iter().map(|v| (v - mean).powi(2)).sum::<f64>() / (n_boot - 1).max(1) as f64).sqrt().max(1e-9)
    };
    let n_below_neg_m = boots.iter().filter(|&&d| (d - delta_obs) <= -equiv_margin - delta_obs).count();
    let _ = n_below_neg_m;
    // Percentile-aligned bootstrap TOST p-values (shifted null distribution via centered boots)
    let mut p_tost_lo_cnt = 0_usize;
    let mut p_tost_hi_cnt = 0_usize;
    for &b in &boots {
        let centered = b - delta_obs;
        // H_0_lower boundary at -equiv_margin: shifted stat >= delta_obs
        if (-equiv_margin + centered) >= delta_obs - 1e-12 {
            p_tost_lo_cnt += 1;
        }
        // H_0_upper boundary at +equiv_margin: shifted stat <= delta_obs
        if (equiv_margin + centered) <= delta_obs + 1e-12 {
            p_tost_hi_cnt += 1;
        }
    }
    let _ = se_boot;
    let tost_p_lower = (p_tost_lo_cnt as f64 + 1.0) / (n_boot as f64 + 1.0);
    let tost_p_upper = (p_tost_hi_cnt as f64 + 1.0) / (n_boot as f64 + 1.0);
    let equiv_ok = tost_p_lower.max(tost_p_upper) < FWER_ALPHA;

    Ok(HypothesisStatsReport {
        hypothesis_id: hypothesis_id.to_string(),
        n_clusters: n,
        point_estimate: round6(delta_obs),
        ci95_two_sided: ci95,
        ci95_holm_adjusted: ci_holm,
        one_sided_perm_p_sup_gt_0: round6(p_sup),
        one_sided_perm_p_adv_lt_0: round6(p_adv),
        holm_adjusted_p_sup: round6(p_sup), // finalized by apply_holm_two_hypotheses
        tost_equiv_margin: equiv_margin,
        tost_p_upper: round6(tost_p_upper),
        tost_p_lower: round6(tost_p_lower),
        tost_equivalent_at_0p05: equiv_ok,
        mid_threshold,
        point_exceeds_mid: delta_obs >= mid_threshold,
        holm_lower_bound_exceeds_mid: ci_holm[0] > mid_threshold,
        classification: "PENDING_HOLM".to_string(),
        significant_small_gain_and_equiv_overlap: false,
    })
}

/// Applies Holm-Bonferroni FWER = 0.05 step-down across Track I `(H1, H2)` and assigns exact verdicts.
pub fn apply_holm_and_classify(h1: &mut HypothesisStatsReport, h2: &mut HypothesisStatsReport) {
    let p1 = h1.one_sided_perm_p_sup_gt_0;
    let p2 = h2.one_sided_perm_p_sup_gt_0;
    if p1 <= p2 {
        h1.holm_adjusted_p_sup = round6((p1 * 2.0).min(1.0));
        h2.holm_adjusted_p_sup = round6((p2 * 1.0).max(h1.holm_adjusted_p_sup).min(1.0));
    } else {
        h2.holm_adjusted_p_sup = round6((p2 * 2.0).min(1.0));
        h1.holm_adjusted_p_sup = round6((p1 * 1.0).max(h2.holm_adjusted_p_sup).min(1.0));
    }

    for h in [h1, h2] {
        let sup_ok = h.holm_adjusted_p_sup < FWER_ALPHA;
        let adv_ok = h.one_sided_perm_p_adv_lt_0 < (FWER_ALPHA / 2.0);
        h.significant_small_gain_and_equiv_overlap = sup_ok && h.tost_equivalent_at_0p05;
        h.classification = if sup_ok {
            if h.holm_lower_bound_exceeds_mid {
                "MEANINGFUL_SUPERIORITY_ESTABLISHED".to_string()
            } else {
                "POSITIVE_SUPERIORITY_SUPPORTED".to_string()
            }
        } else if adv_ok {
            "ADVERSE_TRANSFER".to_string()
        } else if h.tost_equivalent_at_0p05 {
            "PRACTICAL_EQUIVALENCE".to_string()
        } else {
            "INCONCLUSIVE".to_string()
        };
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct NullCalibrationSummary {
    pub test_name: String,
    pub n_null_replicates: usize,
    pub n_clusters_resampled: usize,
    pub empirical_rejection_rate_alpha_0p05: f64,
    pub target_nominal_alpha: f64,
    pub calibration_pass: bool,
}

/// Stage 2 dev-only validation confirming exact Type-I error <= ~0.05 under H0 symmetry
/// on both `H1` (macro mean) and `H2` (dynamically recomputed `CVaR_0.20`).
pub fn validate_dev_null_calibration(
    dev_a_comp: &[f64],
    dev_a_util: &[f64],
    n_null_reps: usize,
) -> Result<Vec<NullCalibrationSummary>> {
    let nf = dev_a_comp.len();
    ensure!(nf == dev_a_util.len() && nf >= 16);
    let n_worlds = 60_usize;
    let n_perm_inner = 200_usize;
    let mut rng = XorShift64(0xDEAD_BEEF_CAFE_2026);

    let mut rej_h1 = 0_usize;
    let mut rej_h2 = 0_usize;
    for _ in 0..n_null_reps {
        let mut a_c = Vec::with_capacity(n_worlds);
        let mut b_c = Vec::with_capacity(n_worlds);
        let mut a_u = Vec::with_capacity(n_worlds);
        let mut b_u = Vec::with_capacity(n_worlds);
        for _ in 0..n_worlds {
            let i1 = rng.gen_range(nf);
            let i2 = rng.gen_range(nf);
            // Under H0 exchangeability: paired baseline + symmetric noise
            let uc = dev_a_comp[i1];
            let dc = 0.05 * (dev_a_comp[i2] - uc);
            let sign_c = if (rng.next_u64() & 1) == 0 { 1.0 } else { -1.0 };
            a_c.push((uc - 0.5 * sign_c * dc).clamp(0.0, 1.0));
            b_c.push((uc + 0.5 * sign_c * dc).clamp(0.0, 1.0));

            let uu = dev_a_util[i1];
            let du = 0.10 * (dev_a_util[i2] - uu);
            let sign_u = if (rng.next_u64() & 1) == 0 { 1.0 } else { -1.0 };
            a_u.push((uu - 0.5 * sign_u * du).clamp(0.0, 1.0));
            b_u.push((uu + 0.5 * sign_u * du).clamp(0.0, 1.0));
        }

        let obs1 = eval_statistic(EndpointEstimator::FamilyMacroMean, &a_c, &b_c)?;
        let obs2 = eval_statistic(EndpointEstimator::FractionalCvar0p20, &a_u, &b_u)?;
        let mut g1 = 0_usize;
        let mut g2 = 0_usize;
        let mut pa1 = Vec::with_capacity(n_worlds);
        let mut pb1 = Vec::with_capacity(n_worlds);
        let mut pa2 = Vec::with_capacity(n_worlds);
        let mut pb2 = Vec::with_capacity(n_worlds);
        for _ in 0..n_perm_inner {
            pa1.clear(); pb1.clear(); pa2.clear(); pb2.clear();
            for j in 0..n_worlds {
                if (rng.next_u64() & 1) == 0 {
                    pa1.push(a_c[j]); pb1.push(b_c[j]);
                    pa2.push(a_u[j]); pb2.push(b_u[j]);
                } else {
                    pa1.push(b_c[j]); pb1.push(a_c[j]);
                    pa2.push(b_u[j]); pb2.push(a_u[j]);
                }
            }
            if eval_statistic(EndpointEstimator::FamilyMacroMean, &pa1, &pb1)? >= obs1 - 1e-12 {
                g1 += 1;
            }
            if eval_statistic(EndpointEstimator::FractionalCvar0p20, &pa2, &pb2)? >= obs2 - 1e-12 {
                g2 += 1;
            }
        }
        let p1 = (g1 as f64 + 1.0) / (n_perm_inner as f64 + 1.0);
        let p2 = (g2 as f64 + 1.0) / (n_perm_inner as f64 + 1.0);
        if p1 < 0.05 { rej_h1 += 1; }
        if p2 < 0.05 { rej_h2 += 1; }
    }

    let r1 = round6(rej_h1 as f64 / n_null_reps as f64);
    let r2 = round6(rej_h2 as f64 / n_null_reps as f64);
    Ok(vec![
        NullCalibrationSummary {
            test_name: "H1_PAIRED_CLUSTER_MACRO_MEAN_NULL_CALIBRATION".to_string(),
            n_null_replicates: n_null_reps,
            n_clusters_resampled: n_worlds,
            empirical_rejection_rate_alpha_0p05: r1,
            target_nominal_alpha: 0.05,
            calibration_pass: r1 <= 0.08,
        },
        NullCalibrationSummary {
            test_name: "H2_PAIRED_CLUSTER_DYNAMIC_CVAR20_NULL_CALIBRATION".to_string(),
            n_null_replicates: n_null_reps,
            n_clusters_resampled: n_worlds,
            empirical_rejection_rate_alpha_0p05: r2,
            target_nominal_alpha: 0.05,
            calibration_pass: r2 <= 0.08,
        },
    ])
}
