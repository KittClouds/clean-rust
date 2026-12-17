//! Rapidity-space boosts and collinear compilation (scale-separated composition).
//!
//! A boost is stored as (unit axis n, signed rapidity τ), so that B = exp(τ K_n) with G00 = cosh τ,
//! G0i = sinh τ · n_i, Gij = δij + (cosh τ − 1) n_i n_j. Collinear boosts combine by adding rapidities:
//! τ_a + sign(n_a·n_b) τ_b. This never forms the Poincaré merge (p+q)/(1+pq), which drives the merged radius
//! toward the boundary, where the p-chart compiler must refuse it. The cost is an overflow boundary:
//! cosh τ is not finite for |τ| ≳ 710.4, and that case is refused rather than evaluated.

use crate::compile::{CompileStats, Gen};
use crate::frame::{dist_origin, dist_origin_scaled, Frame, FrameError};

#[derive(Clone, Debug, PartialEq)]
pub enum RGen {
    Boost { axis: Vec<f64>, tau: f64 },
    Rot { m: usize, r: Vec<f64> },
}

#[derive(Debug, Clone, PartialEq)]
pub enum RapidityError {
    Overflow { tau: f64 },
    Frame(FrameError),
}

/// Convert a Poincaré-chart generator. The rapidity of B(p) is τ = 2 artanh|p| along p̂.
pub fn from_gen(g: &Gen) -> RGen {
    match g {
        Gen::Boost { p } => {
            let n = p.iter().map(|x| x * x).sum::<f64>().sqrt();
            if n == 0.0 {
                return RGen::Boost { axis: vec![0.0; p.len()], tau: 0.0 };
            }
            RGen::Boost { axis: p.iter().map(|x| x / n).collect(), tau: 2.0 * n.atanh() }
        }
        Gen::Rot { m, r } => RGen::Rot { m: *m, r: r.clone() },
    }
}

/// Boost of rapidity τ along a unit axis n. cosh τ − 1 is written as 2 sinh²(τ/2) to keep small τ exact.
pub fn boost_rapidity(n: &[f64], tau: f64) -> Result<Frame, RapidityError> {
    let m = n.len();
    if !tau.is_finite() {
        return Err(RapidityError::Overflow { tau });
    }
    let c = tau.cosh();
    let s = tau.sinh();
    if !c.is_finite() || !s.is_finite() {
        return Err(RapidityError::Overflow { tau });
    }
    let cm1 = 2.0 * (0.5 * tau).sinh().powi(2);
    let k = m + 1;
    let mut g = vec![0.0; k * k];
    g[0] = c;
    for i in 0..m {
        g[i + 1] = s * n[i];
        g[(i + 1) * k] = s * n[i];
        for j in 0..m {
            g[(i + 1) * k + (j + 1)] = (if i == j { 1.0 } else { 0.0 }) + cm1 * n[i] * n[j];
        }
    }
    Ok(Frame { m, g })
}

impl RGen {
    pub fn is_identity(&self) -> bool {
        match self {
            RGen::Boost { tau, .. } => *tau == 0.0,
            RGen::Rot { m, r } => (0..m * m).all(|k| r[k] == if k / m == k % m { 1.0 } else { 0.0 }),
        }
    }

    pub fn inverse(&self) -> RGen {
        match self {
            RGen::Boost { axis, tau } => RGen::Boost { axis: axis.clone(), tau: -tau },
            RGen::Rot { m, r } => RGen::Rot { m: *m, r: (0..m * m).map(|k| r[(k % m) * m + k / m]).collect() },
        }
    }

    pub fn to_frame(&self) -> Result<Frame, RapidityError> {
        match self {
            RGen::Boost { axis, tau } => boost_rapidity(axis, *tau),
            RGen::Rot { m, r } => Frame::rotation(r, *m).map_err(RapidityError::Frame),
        }
    }
}

/// Collinear merge of two boosts. Axes must be parallel within 1e-15 (|n_a·n_b| > 1 − 1e-15); then the
/// rapidities add with the sign of the axis dot product. Returns None when the axes are not parallel.
pub fn merge(a: &RGen, b: &RGen) -> Option<RGen> {
    match (a, b) {
        (RGen::Boost { axis: na, tau: ta }, RGen::Boost { axis: nb, tau: tb }) => {
            let dot: f64 = na.iter().zip(nb).map(|(x, y)| x * y).sum();
            if dot.abs() < 1.0 - 1e-15 {
                return None;
            }
            Some(RGen::Boost { axis: na.clone(), tau: ta + dot.signum() * tb })
        }
        _ => None,
    }
}

fn mat_prod_small(a: &[f64], b: &[f64], m: usize) -> Vec<f64> {
    let mut c = vec![0.0; m * m];
    for i in 0..m {
        for j in 0..m {
            c[i * m + j] = (0..m).map(|k| a[i * m + k] * b[k * m + j]).sum();
        }
    }
    c
}

/// Adjacent-only rewriting in rapidity space. Same rule set as `compile::compile`, with the boost rule replaced.
/// Identity generators are removed; adjacent collinear boosts merge (exact inverse pairs vanish); adjacent
/// rotations multiply. Order is never changed.
pub fn compile_rapidity(word: &[Gen]) -> (Vec<RGen>, CompileStats) {
    let mut st = CompileStats { ops_in: word.len(), ..Default::default() };
    let mut out: Vec<RGen> = Vec::with_capacity(word.len());
    for g in word {
        let rg = from_gen(g);
        if rg.is_identity() {
            st.identity_removed += 1;
            continue;
        }
        let mut cur = rg;
        loop {
            let Some(last) = out.last().cloned() else { break };
            let next = match (&last, &cur) {
                (RGen::Boost { .. }, RGen::Boost { .. }) => merge(&last, &cur),
                (RGen::Rot { m, r: a }, RGen::Rot { r: b, .. }) => {
                    Some(RGen::Rot { m: *m, r: mat_prod_small(a, b, *m) })
                }
                _ => None,
            };
            let Some(next) = next else { break };
            out.pop();
            let is_id = next.is_identity();
            match (&last, is_id) {
                (RGen::Boost { .. }, true) | (RGen::Rot { .. }, true) => st.inverse_pairs_cancelled += 1,
                (RGen::Boost { .. }, false) => st.boosts_merged += 1,
                (RGen::Rot { .. }, false) => st.rotations_merged += 1,
            }
            cur = next;
            if cur.is_identity() {
                break;
            }
        }
        if cur.is_identity() {
            st.identity_removed += 1;
        } else {
            out.push(cur);
        }
    }
    st.ops_out = out.len();
    (out, st)
}

/// Distance from the origin of the point W·o, where W is the rapidity-compiled word. Applied right to left
/// to the origin vector, so no matrix product is formed. d = asinh|x_s| is evaluated without subtraction.
pub fn rapidity_distance(word: &[Gen], m: usize) -> Result<f64, RapidityError> {
    let (cw, _) = compile_rapidity(word);
    let mut v = vec![0.0; m + 1];
    v[0] = 1.0;
    for g in cw.iter().rev() {
        v = g.to_frame()?.apply(&v);
    }
    Ok(dist_origin_scaled(&v))
}

/// Control: identical to `rapidity_distance` but with the naive norm, which squares the entries and overflows
/// once the distance exceeds about 355. Kept as a separate observer so the overflow is reported, not hidden.
pub fn rapidity_distance_naive_norm(word: &[Gen], m: usize) -> Result<f64, RapidityError> {
    let (cw, _) = compile_rapidity(word);
    let mut v = vec![0.0; m + 1];
    v[0] = 1.0;
    for g in cw.iter().rev() {
        v = g.to_frame()?.apply(&v);
    }
    Ok(dist_origin(&v))
}

/// Same evaluation without any compilation (every generator applied in turn). Used as the control.
pub fn rapidity_distance_uncompiled(word: &[Gen], m: usize) -> Result<f64, RapidityError> {
    let mut v = vec![0.0; m + 1];
    v[0] = 1.0;
    for g in word.iter().rev() {
        v = from_gen(g).to_frame()?.apply(&v);
    }
    Ok(dist_origin(&v))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn collinear_inverse_pairs_cancel_exactly_in_rapidity_space() {
        let q = 0.5;
        let mut w: Vec<Gen> = (0..200).map(|_| Gen::Boost { p: vec![-q, 0.0] }).collect();
        w.extend((0..200).map(|_| Gen::Boost { p: vec![q, 0.0] }));
        w.push(Gen::Boost { p: vec![2.0_f64.powi(-20), 0.0] });
        let (c, _) = compile_rapidity(&w);
        assert_eq!(c.len(), 1);
        let d = rapidity_distance(&w, 2).unwrap();
        assert!((d - 2.0 * 2.0_f64.powi(-20).atanh()).abs() < 1e-13, "d = {d}");
    }

    #[test]
    fn overflow_is_refused_not_evaluated() {
        assert!(matches!(boost_rapidity(&[1.0, 0.0], 800.0), Err(RapidityError::Overflow { .. })));
    }

    #[test]
    fn rapidity_matches_p_chart_for_single_boost() {
        let g = Gen::Boost { p: vec![0.3, 0.4] };
        let d1 = rapidity_distance(&[g.clone()], 2).unwrap();
        let p = (0.3_f64 * 0.3 + 0.4 * 0.4).sqrt();
        assert!((d1 - 2.0 * p.atanh()).abs() < 1e-14);
    }
}
