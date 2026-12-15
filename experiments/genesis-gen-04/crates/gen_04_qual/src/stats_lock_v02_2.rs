//! GEN-04 V02.2 diagnostic statistical engine.
//!
//! V02.1 remains preserved in `stats_lock.rs`. V02.2 replaces paired outcome
//! sign-flips with a paired, studentized Mammen wild-multiplier procedure over
//! endpoint influence values. CVaR point estimates remain the locked dynamic
//! fractional lower-tail estimator; only inference changes.

use anyhow::{ensure, Result};
use serde::Serialize;

use crate::shared::round6;

pub const H1_MID: f64 = 0.05;
pub const H2_MID: f64 = 0.03;
pub const H1_EQUIV_MARGIN: f64 = 0.025;
pub const H2_EQUIV_MARGIN: f64 = 0.015;
pub const FWER_ALPHA: f64 = 0.05;
const CVAR_ALPHA: f64 = 0.20;
const CALIBRATION_WORLDS: usize = 120;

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
    #[allow(dead_code)]
    pub fn gen_range(&mut self, n: usize) -> usize {
        (self.next_u64() as usize) % n
    }

    #[inline]
    fn unit_f64(&mut self) -> f64 {
        ((self.next_u64() >> 11) as f64) * (1.0 / ((1_u64 << 53) as f64))
    }

    #[inline]
    fn mammen_weight(&mut self) -> f64 {
        const SQRT_5: f64 = 2.236_067_977_499_79;
        const NEG_PROB: f64 = 0.723_606_797_749_979;
        if self.unit_f64() < NEG_PROB {
            (1.0 - SQRT_5) * 0.5
        } else {
            (1.0 + SQRT_5) * 0.5
        }
    }
}

pub fn cvar_0p20_slice(vals: &[f64]) -> Result<f64> {
    Ok(cvar_and_cutoff(vals)?.0)
}

fn cvar_and_cutoff(vals: &[f64]) -> Result<(f64, f64)> {
    ensure!(vals.len() >= 5, "INSUFFICIENT_CLUSTERS_FOR_CVAR20");
    ensure!(vals.iter().all(|v| v.is_finite()), "NONFINITE_CVAR_INPUT");
    let mut sorted = vals.to_vec();
    sorted.sort_by(|a, b| a.total_cmp(b));
    let tail_n = CVAR_ALPHA * sorted.len() as f64;
    let whole = tail_n.floor() as usize;
    let frac = tail_n - whole as f64;
    let mut sum: f64 = sorted[..whole].iter().sum();
    if frac > 0.0 {
        sum += frac * sorted[whole];
    }
    let cutoff_index = (tail_n.ceil() as usize).saturating_sub(1);
    Ok((sum / tail_n, sorted[cutoff_index]))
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
    Ok((
        round6(phat),
        round6((center - half).max(0.0)),
        round6((center + half).min(1.0)),
    ))
}

#[derive(Clone, Debug, Serialize)]
pub struct HypothesisStatsReport {
    pub hypothesis_id: String,
    pub n_clusters: usize,
    pub point_estimate: f64,
    pub standard_error: f64,
    pub ci95_two_sided: [f64; 2],
    pub ci95_holm_adjusted: [f64; 2],
    pub one_sided_wild_p_sup_gt_0: f64,
    pub one_sided_wild_p_adv_lt_0: f64,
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

#[derive(Clone, Debug, Serialize)]
pub struct NullCalibrationSummary {
    pub test_name: String,
    pub endpoint: String,
    pub n_null_replicates: usize,
    pub n_clusters_resampled: usize,
    pub n_wild_draws: usize,
    pub rejections_at_alpha_0p05: usize,
    pub empirical_rejection_rate_alpha_0p05: f64,
    pub rejection_rate_wilson_ci95: [f64; 2],
    pub target_nominal_alpha: f64,
    pub calibration_pass: bool,
}

fn paired_influence(est: EndpointEstimator, a: &[f64], b: &[f64]) -> Result<(f64, Vec<f64>)> {
    ensure!(
        a.len() >= 2 && a.len() == b.len(),
        "INVALID_PAIRED_CLUSTERS"
    );
    ensure!(
        a.iter().chain(b).all(|v| v.is_finite()),
        "NONFINITE_ENDPOINT_INPUT"
    );
    let n = a.len();
    let mut influence = Vec::with_capacity(n);
    let delta = match est {
        EndpointEstimator::FamilyMacroMean => {
            let ma = a.iter().sum::<f64>() / n as f64;
            let mb = b.iter().sum::<f64>() / n as f64;
            influence.extend(a.iter().zip(b).map(|(&av, &bv)| (bv - mb) - (av - ma)));
            mb - ma
        }
        EndpointEstimator::FractionalCvar0p20 => {
            let (ea, qa) = cvar_and_cutoff(a)?;
            let (eb, qb) = cvar_and_cutoff(b)?;
            influence.extend(a.iter().zip(b).map(|(&av, &bv)| {
                let if_a = qa - ea + (av - qa).min(0.0) / CVAR_ALPHA;
                let if_b = qb - eb + (bv - qb).min(0.0) / CVAR_ALPHA;
                if_b - if_a
            }));
            eb - ea
        }
    };
    center_in_place(&mut influence);
    Ok((delta, influence))
}

fn center_in_place(values: &mut [f64]) {
    let mean = values.iter().sum::<f64>() / values.len() as f64;
    for value in values {
        *value -= mean;
    }
}

fn standard_error(influence: &[f64]) -> f64 {
    if influence.len() < 2 {
        return 0.0;
    }
    let mean = influence.iter().sum::<f64>() / influence.len() as f64;
    let ss = influence.iter().map(|v| (v - mean).powi(2)).sum::<f64>();
    ((ss / (influence.len() - 1) as f64) / influence.len() as f64).sqrt()
}

fn studentized_multiplier_sum(values: &[f64], rng: &mut XorShift64) -> f64 {
    let n = values.len() as f64;
    let mut sum = 0.0;
    let mut sum_sq = 0.0;
    for &value in values {
        let weighted = value * rng.mammen_weight();
        sum += weighted;
        sum_sq += weighted * weighted;
    }
    let centered_ss = (sum_sq - sum * sum / n).max(0.0);
    let denom = ((n / (n - 1.0)) * centered_ss).sqrt();
    if denom > 1e-15 {
        sum / denom
    } else {
        0.0
    }
}

fn wild_t_reference(influence: &[f64], n_draws: usize, rng: &mut XorShift64) -> Result<Vec<f64>> {
    ensure!(n_draws >= 99, "INSUFFICIENT_WILD_DRAWS");
    let mut ref_dist = Vec::with_capacity(n_draws);
    for _ in 0..n_draws {
        ref_dist.push(studentized_multiplier_sum(influence, rng));
    }
    ref_dist.sort_by(|a, b| a.total_cmp(b));
    Ok(ref_dist)
}

fn quantile(sorted: &[f64], probability: f64) -> f64 {
    let idx = ((sorted.len() - 1) as f64 * probability).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn upper_tail_p(sorted: &[f64], observed: f64) -> f64 {
    let count = sorted
        .iter()
        .filter(|&&value| value >= observed - 1e-12)
        .count();
    (count as f64 + 1.0) / (sorted.len() as f64 + 1.0)
}

fn lower_tail_p(sorted: &[f64], observed: f64) -> f64 {
    let count = sorted
        .iter()
        .filter(|&&value| value <= observed + 1e-12)
        .count();
    (count as f64 + 1.0) / (sorted.len() as f64 + 1.0)
}

fn observed_t(delta: f64, se: f64) -> f64 {
    if se > 1e-15 {
        delta / se
    } else if delta > 0.0 {
        f64::INFINITY
    } else if delta < 0.0 {
        f64::NEG_INFINITY
    } else {
        0.0
    }
}

/// Computes a dynamic endpoint estimate, influence-function standard error, and
/// Mammen wild-bootstrap-t reference distribution for the paired cluster contrast.
pub fn compute_paired_cluster_hypothesis(
    hypothesis_id: &str,
    est: EndpointEstimator,
    a_vals: &[f64],
    b_vals: &[f64],
    mid_threshold: f64,
    equiv_margin: f64,
    n_wild_draws: usize,
    seed: u64,
) -> Result<HypothesisStatsReport> {
    ensure!(n_wild_draws >= 99, "INSUFFICIENT_WILD_DRAWS");
    let (delta, influence) = paired_influence(est, a_vals, b_vals)?;
    let n = influence.len();
    let se = standard_error(&influence);
    let mut rng = XorShift64(seed);
    let wild_t = wild_t_reference(&influence, n_wild_draws, &mut rng)?;
    let t_obs = observed_t(delta, se);

    let p_sup = if se <= 1e-15 && delta > 0.0 {
        1.0 / (n_wild_draws as f64 + 1.0)
    } else {
        upper_tail_p(&wild_t, t_obs)
    };
    let p_adv = if se <= 1e-15 && delta < 0.0 {
        1.0 / (n_wild_draws as f64 + 1.0)
    } else {
        lower_tail_p(&wild_t, t_obs)
    };
    let ci95 = if se <= 1e-15 {
        [round6(delta), round6(delta)]
    } else {
        [
            round6(delta - quantile(&wild_t, 0.975) * se),
            round6(delta - quantile(&wild_t, 0.025) * se),
        ]
    };
    let ci_holm = if se <= 1e-15 {
        [round6(delta), round6(delta)]
    } else {
        [
            round6(delta - quantile(&wild_t, 0.9875) * se),
            round6(delta - quantile(&wild_t, 0.0125) * se),
        ]
    };

    let (tost_p_lower, tost_p_upper) = if se <= 1e-15 {
        (
            if delta > -equiv_margin { 0.0 } else { 1.0 },
            if delta < equiv_margin { 0.0 } else { 1.0 },
        )
    } else {
        (
            upper_tail_p(&wild_t, (delta + equiv_margin) / se),
            lower_tail_p(&wild_t, (delta - equiv_margin) / se),
        )
    };
    let equiv_ok = tost_p_lower.max(tost_p_upper) < FWER_ALPHA;

    Ok(HypothesisStatsReport {
        hypothesis_id: hypothesis_id.to_string(),
        n_clusters: n,
        point_estimate: round6(delta),
        standard_error: round6(se),
        ci95_two_sided: ci95,
        ci95_holm_adjusted: ci_holm,
        one_sided_wild_p_sup_gt_0: round6(p_sup),
        one_sided_wild_p_adv_lt_0: round6(p_adv),
        holm_adjusted_p_sup: round6(p_sup),
        tost_equiv_margin: equiv_margin,
        tost_p_upper: round6(tost_p_upper),
        tost_p_lower: round6(tost_p_lower),
        tost_equivalent_at_0p05: equiv_ok,
        mid_threshold,
        point_exceeds_mid: delta >= mid_threshold,
        holm_lower_bound_exceeds_mid: ci_holm[0] > mid_threshold,
        classification: "PENDING_HOLM".to_string(),
        significant_small_gain_and_equiv_overlap: false,
    })
}

/// Holm-Bonferroni FWER=0.05 across Track-I co-primary H1/H2 tests.
pub fn apply_holm_and_classify(h1: &mut HypothesisStatsReport, h2: &mut HypothesisStatsReport) {
    let p1 = h1.one_sided_wild_p_sup_gt_0;
    let p2 = h2.one_sided_wild_p_sup_gt_0;
    if p1 <= p2 {
        h1.holm_adjusted_p_sup = round6((p1 * 2.0).min(1.0));
        h2.holm_adjusted_p_sup = round6((p2.max(h1.holm_adjusted_p_sup)).min(1.0));
    } else {
        h2.holm_adjusted_p_sup = round6((p2 * 2.0).min(1.0));
        h1.holm_adjusted_p_sup = round6((p1.max(h2.holm_adjusted_p_sup)).min(1.0));
    }
    for h in [h1, h2] {
        let sup_ok = h.holm_adjusted_p_sup < FWER_ALPHA;
        let adv_ok = h.one_sided_wild_p_adv_lt_0 < FWER_ALPHA / 2.0;
        h.significant_small_gain_and_equiv_overlap = sup_ok && h.tost_equivalent_at_0p05;
        h.classification = if sup_ok {
            if h.holm_lower_bound_exceeds_mid {
                "MEANINGFUL_SUPERIORITY_ESTABLISHED"
            } else {
                "POSITIVE_SUPERIORITY_SUPPORTED"
            }
            .to_string()
        } else if adv_ok {
            "ADVERSE_TRANSFER".to_string()
        } else if h.tost_equivalent_at_0p05 {
            "PRACTICAL_EQUIVALENCE".to_string()
        } else {
            "INCONCLUSIVE".to_string()
        };
    }
}

fn calibration_row(
    test_name: &str,
    endpoint: &str,
    rejections: usize,
    reps: usize,
    n_wild_draws: usize,
) -> Result<NullCalibrationSummary> {
    let (rate, lo, hi) = wilson_ci95(rejections, reps)?;
    Ok(NullCalibrationSummary {
        test_name: test_name.to_string(),
        endpoint: endpoint.to_string(),
        n_null_replicates: reps,
        n_clusters_resampled: CALIBRATION_WORLDS,
        n_wild_draws,
        rejections_at_alpha_0p05: rejections,
        empirical_rejection_rate_alpha_0p05: rate,
        rejection_rate_wilson_ci95: [lo, hi],
        target_nominal_alpha: 0.05,
        calibration_pass: hi <= 0.08,
    })
}

fn calibrate_fixture<F>(
    name: &str,
    est: EndpointEstimator,
    mut generate: F,
    n_reps: usize,
    n_wild_draws: usize,
    seed: u64,
) -> Result<NullCalibrationSummary>
where
    F: FnMut(&mut XorShift64, usize) -> (Vec<f64>, Vec<f64>),
{
    let mut rng = XorShift64(seed);
    let mut rejections = 0_usize;
    for _ in 0..n_reps {
        let (a, b) = generate(&mut rng, CALIBRATION_WORLDS);
        let (delta, influence) = paired_influence(est, &a, &b)?;
        let se = standard_error(&influence);
        let t_obs = observed_t(delta, se);
        let wild_t = wild_t_reference(&influence, n_wild_draws, &mut rng)?;
        let p = if se <= 1e-15 && delta > 0.0 {
            1.0 / (n_wild_draws as f64 + 1.0)
        } else {
            upper_tail_p(&wild_t, t_obs)
        };
        rejections += usize::from(p < 0.05);
    }
    calibration_row(
        name,
        match est {
            EndpointEstimator::FamilyMacroMean => "H1_FAMILY_MACRO_MEAN",
            EndpointEstimator::FractionalCvar0p20 => "H2_DYNAMIC_CVAR20",
        },
        rejections,
        n_reps,
        n_wild_draws,
    )
}

/// Development-only calibration against nulls that preserve the endpoint while
/// deliberately violating paired outcome exchangeability. Inputs are retained
/// for interface compatibility but the fixtures are synthetic and deterministic.
pub fn validate_dev_null_calibration(
    dev_a_comp: &[f64],
    dev_a_util: &[f64],
    n_null_reps: usize,
) -> Result<Vec<NullCalibrationSummary>> {
    ensure!(
        dev_a_comp.len() == dev_a_util.len() && dev_a_comp.len() >= 16,
        "INVALID_DEV_CALIBRATION_INPUT"
    );
    ensure!(n_null_reps >= 250, "INSUFFICIENT_NULL_REPLICATES");
    let n_wild_draws = 999;
    let mut rows = Vec::with_capacity(6);

    rows.push(calibrate_fixture(
        "H1_EQUAL_MEAN_BERNOULLI_VS_TRI_POINT_NONEXCHANGEABLE",
        EndpointEstimator::FamilyMacroMean,
        |rng, n| {
            let mut a = Vec::with_capacity(n);
            let mut b = Vec::with_capacity(n);
            for _ in 0..n {
                let u = rng.unit_f64();
                let v = rng.unit_f64();
                a.push(if u < 0.5 { 0.0 } else { 1.0 });
                b.push(if v < 0.25 {
                    0.0
                } else if v < 0.75 {
                    0.5
                } else {
                    1.0
                });
            }
            (a, b)
        },
        n_null_reps,
        n_wild_draws,
        0x4831_0001,
    )?);

    rows.push(calibrate_fixture(
        "H2_EQUAL_CVAR20_UNIFORM_MARGINS_INDEPENDENT",
        EndpointEstimator::FractionalCvar0p20,
        |rng, n| {
            let mut a = Vec::with_capacity(n);
            let mut b = Vec::with_capacity(n);
            for _ in 0..n {
                let u = rng.unit_f64();
                let v = rng.unit_f64();
                a.push(0.20 + 0.40 * u); // lower-tail ES20 = 0.24
                b.push(1.0 / 6.0 + (0.90 - 1.0 / 6.0) * v); // lower-tail ES20 = 0.24
            }
            (a, b)
        },
        n_null_reps,
        n_wild_draws,
        0x4832_0001,
    )?);

    for (name, reverse, seed) in [
        (
            "H2_EQUAL_CVAR20_UNIFORM_POSITIVELY_PAIRED",
            false,
            0x4832_0002,
        ),
        (
            "H2_EQUAL_CVAR20_UNIFORM_NEGATIVELY_PAIRED",
            true,
            0x4832_0003,
        ),
    ] {
        rows.push(calibrate_fixture(
            name,
            EndpointEstimator::FractionalCvar0p20,
            move |rng, n| {
                let mut a = Vec::with_capacity(n);
                let mut b = Vec::with_capacity(n);
                for _ in 0..n {
                    let u = rng.unit_f64();
                    let v = if reverse { 1.0 - u } else { u };
                    a.push(0.20 + 0.40 * u);
                    b.push(1.0 / 6.0 + (0.90 - 1.0 / 6.0) * v);
                }
                (a, b)
            },
            n_null_reps,
            n_wild_draws,
            seed,
        )?);
    }

    rows.push(calibrate_fixture(
        "H2_EQUAL_CVAR20_DISCRETE_TIED_TAILS_PAIRED",
        EndpointEstimator::FractionalCvar0p20,
        |rng, n| {
            let mut a = Vec::with_capacity(n);
            let mut b = Vec::with_capacity(n);
            for _ in 0..n {
                let u = rng.unit_f64();
                a.push(if u < 0.15 { 0.05 } else { 0.65 });
                b.push(if u < 0.10 {
                    0.10
                } else if u < 0.20 {
                    0.30
                } else {
                    0.80
                });
            }
            (a, b)
        },
        n_null_reps,
        n_wild_draws,
        0x4832_0004,
    )?);

    rows.push(calibrate_fixture(
        "H2_EQUAL_CVAR20_VOLATILE_MIXTURE_VS_CONSTANT",
        EndpointEstimator::FractionalCvar0p20,
        |rng, n| {
            let mut a = Vec::with_capacity(n);
            let mut b = Vec::with_capacity(n);
            for _ in 0..n {
                a.push(if rng.unit_f64() < 0.15 { 0.05 } else { 0.65 });
                b.push(0.20);
            }
            (a, b)
        },
        n_null_reps,
        n_wild_draws,
        0x4832_0005,
    )?);

    Ok(rows)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fractional_cvar_uses_exact_partial_tail_mass() {
        assert!((cvar_0p20_slice(&[0.0, 1.0, 2.0, 3.0, 4.0]).unwrap() - 0.0).abs() < 1e-12);
        assert!(
            (cvar_0p20_slice(&[0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0]).unwrap() - 0.5)
                .abs()
                < 1e-12
        );
    }

    #[test]
    fn paired_mammen_reference_is_deterministic_and_centered() {
        let psi = [-1.0, -0.25, 0.25, 1.0];
        let a = wild_t_reference(&psi, 999, &mut XorShift64(7)).unwrap();
        let b = wild_t_reference(&psi, 999, &mut XorShift64(7)).unwrap();
        assert_eq!(a, b);
        assert_eq!(a.len(), 999);
        assert!(a.iter().all(|x| x.is_finite()));
    }

    #[test]
    fn exact_zero_pair_is_not_called_superior_and_passes_tost() {
        let vals: Vec<f64> = (0..40).map(|i| i as f64 * 0.01).collect();
        let report = compute_paired_cluster_hypothesis(
            "zero",
            EndpointEstimator::FractionalCvar0p20,
            &vals,
            &vals,
            0.03,
            0.015,
            999,
            42,
        )
        .unwrap();
        assert_eq!(report.point_estimate, 0.0);
        assert_eq!(report.one_sided_wild_p_sup_gt_0, 1.0);
        assert!(report.tost_equivalent_at_0p05);
    }

    #[test]
    fn synthetic_nonexchangeable_null_panel_exposes_tied_tail_failure() {
        let dev: Vec<f64> = (0..32).map(|i| (i as f64) / 31.0).collect();
        let rows = validate_dev_null_calibration(&dev, &dev, 250).unwrap();
        assert_eq!(rows.len(), 6);
        assert!(
            rows[..4].iter().all(|row| row.calibration_pass),
            "{rows:#?}"
        );
        assert!(!rows[4].calibration_pass, "{rows:#?}");
        assert!(!rows[5].calibration_pass, "{rows:#?}");
    }
}
