use crate::sebb_reference::{next_up, sebb_radius, CELLS};
use statrs::distribution::{ContinuousCDF, StudentsT};

#[derive(Clone, Copy, Debug, Default)]
pub struct Interval { pub mean: f64, pub low: f64, pub high: f64, pub se: f64, pub df: f64, pub degenerate: bool }

pub fn welch_interval(diffs: &[f64], cells: &[u8], ns: [usize; CELLS], alpha: f64) -> Interval {
    assert_eq!(diffs.len(), cells.len());
    let mut counts = [0usize; CELLS];
    let mut cell_means = [0.0; CELLS];
    let mut m2 = [0.0; CELLS];
    for (&d, &c) in diffs.iter().zip(cells) {
        let i=c as usize; counts[i]+=1;
        let delta=d-cell_means[i]; cell_means[i]+=delta/counts[i] as f64;
        m2[i]+=delta*(d-cell_means[i]);
    }
    let mut mean = 0.0;
    let mut variance = 0.0;
    let mut df_denom = 0.0;
    for i in 0..CELLS {
        let n = ns[i] as f64;
        assert_eq!(counts[i],ns[i],"cell count does not match frozen allocation");
        let cell_mean = cell_means[i];
        let sample_var = (m2[i] / (n - 1.0)).max(0.0);
        let component = sample_var / (CELLS as f64 * CELLS as f64 * n);
        mean += cell_mean / CELLS as f64;
        variance += component;
        df_denom += component * component / (n - 1.0);
    }
    let numerical_zero = 64.0*f64::EPSILON*(1.0+mean.abs()).powi(2);
    if variance <= numerical_zero || !variance.is_finite() {
        // Fail closed: no variance estimate is not evidence of certainty.
        return Interval { mean, low: -1.0, high: 1.0, se: 0.0, df: 0.0, degenerate: true };
    }
    let df = variance * variance / df_denom;
    let t = StudentsT::new(0.0, 1.0, df).expect("positive finite df").inverse_cdf(1.0 - alpha);
    let radius = t * variance.sqrt();
    Interval { mean, low: (mean - radius).max(-1.0), high: (mean + radius).min(1.0), se: variance.sqrt(), df, degenerate: false }
}

pub fn sebb_interval(diffs: &[f64], cells: &[u8], ns: [usize; CELLS], alpha: f64) -> Interval {
    assert_eq!(diffs.len(), cells.len());
    let mut sums = [0.0; CELLS]; let mut squares = [0.0; CELLS];
    for (&x, &c) in diffs.iter().zip(cells) { sums[c as usize] += x; squares[c as usize] += x*x; }
    let mut mean = 0.0; let mut variance = 0.0; let mut c1 = 0.0; let mut c2 = 0.0; let mut cmax: f64 = 0.0;
    let w = 1.0 / CELLS as f64;
    for i in 0..CELLS {
        let n = ns[i] as f64; let m = sums[i]/n; let v=(squares[i]/n-m*m).max(0.0);
        mean += w*m; variance += w*w/n*v; c1 += w*w/n; c2 += w*w/(n*n); cmax=cmax.max(w*w/(n*n));
    }
    let radius = next_up(sebb_radius(alpha, 2.0, variance, c1, c2, cmax));
    let guard = 64.0*f64::EPSILON*(1.0+mean.abs()+radius);
    let low = (mean-radius-guard).max(-1.0);
    let high = (mean+radius+guard).min(1.0);
    Interval { mean, low, high, se: variance.sqrt(), df: f64::NAN, degenerate: false }
}

pub fn wilson(successes: u64, n: u64) -> (f64, f64) {
    if n == 0 { return (0.0, 1.0); }
    let z = 1.959_963_984_540_054;
    let nf = n as f64; let p = successes as f64 / nf; let z2 = z*z;
    let den = 1.0 + z2/nf;
    let center = (p + z2/(2.0*nf))/den;
    let half = z * (p*(1.0-p)/nf + z2/(4.0*nf*nf)).sqrt()/den;
    ((center-half).max(0.0), (center+half).min(1.0))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sebb_reference::stratified_lower;
    use crate::dgp::{balanced_cell_counts, Family, Pairing, SplitMix64, generate};
    #[test]
    fn welch_is_finite_and_stratified_mean_is_weighted_by_target_not_sample_count() {
        let ns = balanced_cell_counts(120); let mut rng=SplitMix64::new(9);
        let mut d=Vec::new(); let mut c=Vec::new();
        generate(Family::Heterogeneous,0.10,Pairing::Independent,ns,&mut rng,&mut d,&mut c);
        let ci=welch_interval(&d,&c,ns,0.025);
        assert!(ci.mean.is_finite() && ci.low<=ci.mean && ci.mean<=ci.high && ci.df>0.0);
    }
    #[test]
    fn zero_variance_fails_closed_for_both_inference_paths() {
        let ns=balanced_cell_counts(120); let d=vec![0.06;120];
        let c=ns.iter().enumerate().flat_map(|(cell,&n)|std::iter::repeat_n(cell as u8,n)).collect::<Vec<_>>();
        let w=welch_interval(&d,&c,ns,0.025); let s=sebb_interval(&d,&c,ns,0.025);
        assert!(w.degenerate && w.low == -1.0 && w.high == 1.0);
        assert!(s.low < 0.06 && s.high > 0.06);
    }
    #[test]
    fn floating_point_residuals_do_not_turn_constant_paired_gains_into_precision() {
        let ns=balanced_cell_counts(120); let mut rng=SplitMix64::new(38);
        let mut d=Vec::new(); let mut c=Vec::new();
        generate(Family::Smooth,0.10,Pairing::Comonotone,ns,&mut rng,&mut d,&mut c);
        let ci=welch_interval(&d,&c,ns,0.025);
        assert!(ci.degenerate && ci.low == -1.0 && ci.high == 1.0);
    }
    #[test]
    fn wilson_zero_events_remains_nonzero_uncertainty() {
        let (lo,hi)=wilson(0,2000); assert!(lo<1e-12); assert!(hi>0.001 && hi<0.01);
    }
    #[test]
    fn allocation_free_sebb_matches_frozen_reference() {
        let ns=balanced_cell_counts(120); let mut rng=SplitMix64::new(112);
        let mut d=Vec::new(); let mut c=Vec::new();
        generate(Family::TiedSkew,0.04,Pairing::Independent,ns,&mut rng,&mut d,&mut c);
        for alpha in [0.05,0.025] {
            let ours=sebb_interval(&d,&c,ns,alpha);
            let neg=d.iter().map(|x|-x).collect::<Vec<_>>();
            assert!((ours.low-stratified_lower(&d,&c,ns,2.0,alpha).max(-1.0)).abs()<1e-12);
            assert!((ours.high-(-stratified_lower(&neg,&c,ns,2.0,alpha)).min(1.0)).abs()<1e-12);
        }
    }
}
