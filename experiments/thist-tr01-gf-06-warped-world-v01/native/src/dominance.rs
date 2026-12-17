//! Sufficient certificates that itinerary A is never costlier than itinerary B, for every theta >= 0.
//!
//! F(theta) = max_{0<=J<=m} J theta + C(J), C(J) = sum l_i sqrt(1 - J^2/w_i^2). So m_A <= m_B together with
//! C_A <= C_B on [0, m_A] gives F_A <= F_B. Three ways to certify the second condition:
//!  * `grid`: concavity of C (secants of B below, tangents of A above), outward rounded.
//!  * `warp_tail`: C is an integral over segment length of f(w) = sqrt(1 - J^2/w^2), increasing in w, so
//!    L_A(w >= t) <= L_B(w >= t) for every t suffices. Exact, no square roots.
//!  * `concave_order`: f is also concave in w on [m_A, inf), so the increasing concave order suffices:
//!    total length L_A <= L_B and sum_A l min(w - m_A, t) <= sum_B l min(w - m_A, t) for every t.
//!    Exact, no square roots, strictly contains `warp_tail`.

use crate::exact::{q, Q};
use crate::iv::Iv;
use crate::route::Route;
use num_traits::Zero;

fn c_value(r: &Route, j: f64) -> Iv {
    let j = Iv::exact(j);
    let mut s = Iv::exact(0.0);
    for &(l, w) in &r.segs {
        if l == 0.0 {
            continue;
        }
        let x = j.div(Iv::exact(w));
        s = s.add(Iv::exact(l).mul(Iv::exact(1.0).sub(x.sq()).sqrt()));
    }
    s
}

/// C'(J) = -sum l J / (w^2 sqrt(1 - J^2/w^2)); None where a segment makes it singular.
fn c_slope(r: &Route, j: f64) -> Option<Iv> {
    let jv = Iv::exact(j);
    let mut s = Iv::exact(0.0);
    for &(l, w) in &r.segs {
        if l == 0.0 {
            continue;
        }
        let x = jv.div(Iv::exact(w));
        let root = Iv::exact(1.0).sub(x.sq()).sqrt();
        if root.lo <= 0.0 {
            return None;
        }
        let w2 = Iv::exact(w).mul(Iv::exact(w));
        s = s.add(Iv::exact(l).mul(jv).div(w2.mul(root)));
    }
    Some(Iv::new(-s.hi, -s.lo))
}

pub fn grid(a: &Route, b: &Route, cells: usize) -> bool {
    let (ma, mb) = (a.m(), b.m());
    if !(ma <= mb) {
        return false;
    }
    let pts: Vec<f64> = (0..=cells).map(|k| if k == cells { ma } else { ma * k as f64 / cells as f64 }).collect();
    let bv: Vec<f64> = pts.iter().map(|&j| c_value(b, j).lo).collect();
    let av: Vec<f64> = pts.iter().map(|&j| c_value(a, j).hi).collect();
    let tan: Vec<Option<Iv>> = pts.iter().map(|&j| c_slope(a, j)).collect();
    for k in 0..cells {
        let (x0, x1) = (pts[k], pts[k + 1]);
        if x1 <= x0 {
            continue;
        }
        // upper bound of the tangent at pts[i] evaluated at x
        let t_at = |i: usize, x: f64| -> f64 {
            let s = tan[i].unwrap();
            let dx = Iv::exact(x).sub(Iv::exact(pts[i]));
            Iv::exact(av[i]).add(s.mul(dx)).hi
        };
        // lower bound of the secant of B over the cell at x
        let sec = |x: f64| -> f64 {
            let lam = Iv::exact(x).sub(Iv::exact(x0)).div(Iv::exact(x1).sub(Iv::exact(x0)));
            let lam = Iv::new(lam.lo.max(0.0), lam.hi.min(1.0));
            Iv::exact(bv[k]).mul(Iv::exact(1.0).sub(lam)).add(Iv::exact(bv[k + 1]).mul(lam)).lo
        };
        let ok = match (tan[k], tan[k + 1]) {
            (Some(s0), Some(s1)) => {
                // any split point is sound; the float intersection of the tangents is a good one
                let d = s0.lo - s1.lo;
                let x = if d != 0.0 { (av[k + 1] - av[k] + s0.lo * x0 - s1.lo * x1) / d } else { x0 };
                let x = x.clamp(x0, x1);
                t_at(k, x0) <= sec(x0) && t_at(k, x) <= sec(x) && t_at(k + 1, x) <= sec(x) && t_at(k + 1, x1) <= sec(x1)
            }
            (Some(_), None) => t_at(k, x0) <= sec(x0) && t_at(k, x1) <= sec(x1),
            _ => false,
        };
        if !ok {
            return false;
        }
    }
    true
}

fn measure(r: &Route) -> Vec<(Q, Q)> {
    r.segs.iter().filter(|s| s.0 > 0.0).map(|&(l, w)| (q(l), q(w))).collect()
}

pub fn warp_tail(a: &Route, b: &Route) -> bool {
    if !(a.m() <= b.m()) {
        return false;
    }
    let (ma, mb) = (measure(a), measure(b));
    ma.iter().all(|(_, t)| {
        let sum = |m: &[(Q, Q)]| m.iter().filter(|(_, w)| w >= t).fold(Q::zero(), |s, (l, _)| s + l);
        sum(&ma) <= sum(&mb)
    })
}

pub fn concave_order(a: &Route, b: &Route) -> bool {
    if !(a.m() <= b.m()) {
        return false;
    }
    let base = q(a.m());
    let shift = |m: Vec<(Q, Q)>| -> Vec<(Q, Q)> { m.into_iter().map(|(l, w)| (l, w - &base)).collect() };
    let (ma, mb) = (shift(measure(a)), shift(measure(b)));
    let total = |m: &[(Q, Q)]| m.iter().fold(Q::zero(), |s, (l, _)| s + l);
    if total(&ma) > total(&mb) {
        return false;
    }
    let trunc = |m: &[(Q, Q)], t: &Q| m.iter().fold(Q::zero(), |s, (l, w)| s + l * if w < t { w } else { t });
    ma.iter().chain(mb.iter()).all(|(_, t)| trunc(&ma, t) <= trunc(&mb, t))
}

/// Outward-rounded versions of the two order certificates (equality cases that are not exactly representable
/// are reported as not certified).
fn iv_sum(it: impl Iterator<Item = Iv>) -> Iv {
    it.fold(Iv::exact(0.0), |s, x| if s.hi == 0.0 && s.lo == 0.0 { x } else { s.add(x) })
}

pub fn warp_tail_f64(a: &Route, b: &Route) -> bool {
    if !(a.m() <= b.m()) {
        return false;
    }
    a.segs.iter().filter(|s| s.0 > 0.0).all(|&(_, t)| {
        let sum = |r: &Route| iv_sum(r.segs.iter().filter(|s| s.0 > 0.0 && s.1 >= t).map(|s| Iv::exact(s.0)));
        sum(a).hi <= sum(b).lo
    })
}

pub fn concave_order_f64(a: &Route, b: &Route) -> bool {
    if !(a.m() <= b.m()) {
        return false;
    }
    let base = a.m();
    let total = |r: &Route| iv_sum(r.segs.iter().filter(|s| s.0 > 0.0).map(|s| Iv::exact(s.0)));
    if !(total(a).hi <= total(b).lo) {
        return false;
    }
    // sum l * min(w - base, t), evaluated at each breakpoint t = x - base
    let trunc = |r: &Route, x: f64| {
        iv_sum(r.segs.iter().filter(|s| s.0 > 0.0).map(|&(l, w)| Iv::exact(l).mul(Iv::exact(w.min(x)).sub(Iv::exact(base)))))
    };
    a.segs.iter().chain(&b.segs).filter(|s| s.0 > 0.0).all(|&(_, x)| trunc(a, x).hi <= trunc(b, x).lo)
}
