//! Fixed-itinerary allocation: an untrusted optimizer proposes, two verifiers certify.
//!
//! Itinerary: segments (length l_i, warp w_i), a vertex dwell cost, and fiber displacement theta. A path may
//! also stop inside any segment and move only in the fiber, so the available dwell cost is
//! m = min(vertex_dwell, min_i w_i).
//!   dual   G(J) = J theta + sum l_i sqrt(1 - J^2/w_i^2),        0 <= J <= m            (lower bound)
//!   primal P    = sum sqrt(l_i^2 + w_i^2 t_i^2) + m t_0,       t_0 + sum t_i >= theta  (upper bound)

use crate::exact::{q, sqrt_enclosure, Q};
use crate::iv::Iv;
use num_traits::{One, Signed, Zero};

#[derive(Clone, Debug)]
pub struct Route {
    pub segs: Vec<(f64, f64)>,
    pub vertex_dwell: f64,
}

#[derive(Clone, Debug)]
pub struct Proposal {
    pub j: f64,
    pub t: Vec<f64>,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Refusal {
    Input,
    MultiplierInfeasible,
    AllocationShape,
}

impl Route {
    pub fn m(&self) -> f64 {
        self.segs.iter().filter(|s| s.0 > 0.0).fold(self.vertex_dwell, |a, s| a.min(s.1))
    }
    pub fn length(&self) -> f64 {
        self.segs.iter().map(|s| s.0).sum()
    }
    fn valid(&self, theta: f64) -> bool {
        theta.is_finite()
            && theta >= 0.0
            && self.vertex_dwell > 0.0
            && self.segs.iter().all(|&(l, w)| l.is_finite() && l >= 0.0 && w.is_finite() && w > 0.0)
            && self.m().is_finite()
    }

    /// FP64 bisection. Nothing about this function is trusted.
    pub fn propose(&self, theta: f64) -> Proposal {
        let m = self.m();
        let alloc = |j: f64| -> Vec<f64> {
            self.segs
                .iter()
                .map(|&(l, w)| if l == 0.0 { 0.0 } else { j * l / (w * ((w - j) * (w + j)).max(0.0).sqrt()) })
                .collect()
        };
        let total = |j: f64| alloc(j).iter().sum::<f64>();
        let (mut lo, mut hi) = (0.0, m);
        if total(m) < theta {
            let t = alloc(m);
            return Proposal { j: m, t };
        }
        for _ in 0..200 {
            let mid = 0.5 * (lo + hi);
            if mid <= lo || mid >= hi {
                break;
            }
            if total(mid) < theta {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        let mut t = alloc(lo);
        let s: f64 = t.iter().sum();
        if s > theta {
            for x in &mut t {
                *x *= theta / s;
            }
        }
        Proposal { j: lo, t }
    }

    /// Certified [lower, upper] using correctly-rounded basic operations only.
    pub fn verify_f64(&self, theta: f64, p: &Proposal) -> Result<Iv, Refusal> {
        if !self.valid(theta) {
            return Err(Refusal::Input);
        }
        let m = self.m();
        if !(p.j >= 0.0 && p.j <= m) {
            return Err(Refusal::MultiplierInfeasible);
        }
        if p.t.len() != self.segs.len() || p.t.iter().any(|t| !(t.is_finite() && *t >= 0.0)) {
            return Err(Refusal::AllocationShape);
        }
        let j = Iv::exact(p.j);
        let mut g = j.mul(Iv::exact(theta));
        for &(l, w) in &self.segs {
            if l == 0.0 {
                continue;
            }
            let r = j.div(Iv::exact(w));
            let c = Iv::exact(1.0).sub(r.sq());
            g = g.add(Iv::exact(l).mul(c.sqrt()));
        }
        let mut used = 0.0f64;
        let mut upper = Iv::exact(0.0);
        for (&(l, w), &t) in self.segs.iter().zip(&p.t) {
            used = (used + t).next_down().max(0.0);
            upper = upper.add(Iv::hypot(Iv::exact(l), Iv::exact(w).mul(Iv::exact(t))));
        }
        let t0 = (theta - used).next_up().max(0.0);
        upper = upper.add(Iv::exact(m).mul(Iv::exact(t0)));
        Ok(Iv::new(g.lo.max(0.0), upper.hi))
    }

    /// The same two witnesses evaluated in exact rationals with sqrt enclosures of width 2^-bits.
    pub fn verify_exact(&self, theta: f64, p: &Proposal, bits: u32) -> Result<(Q, Q), Refusal> {
        if !self.valid(theta) {
            return Err(Refusal::Input);
        }
        let m = q(self.m());
        let j = q(p.j);
        if j.is_negative() || j > m {
            return Err(Refusal::MultiplierInfeasible);
        }
        if p.t.len() != self.segs.len() || p.t.iter().any(|t| !(t.is_finite() && *t >= 0.0)) {
            return Err(Refusal::AllocationShape);
        }
        let th = q(theta);
        let mut lower = &j * &th;
        let mut used = Q::zero();
        let mut upper = Q::zero();
        for (&(l, w), &t) in self.segs.iter().zip(&p.t) {
            let (l, w, t) = (q(l), q(w), q(t));
            if !l.is_zero() {
                let r = &j / &w;
                lower += &l * sqrt_enclosure(&(Q::one() - &r * &r), bits).0;
            }
            used += &t;
            let wt = &w * &t;
            upper += sqrt_enclosure(&(&l * &l + &wt * &wt), bits).1;
        }
        if used < th {
            upper += &m * (&th - &used);
        }
        Ok((lower, upper))
    }

    pub fn certify(&self, theta: f64) -> Result<Iv, Refusal> {
        self.verify_f64(theta, &self.propose(theta))
    }
}

/// Homogeneous edge warp `w`, itinerary length `l`, available dwell cost `m` <= w.
#[inline]
pub fn homogeneous_cost(l: f64, w: f64, m: f64, theta: f64) -> f64 {
    let wt = w * theta;
    let h = l.hypot(wt);
    // J0 = w^2 theta / h <= m  <=>  w * wt <= m * h
    if w * wt <= m * h {
        h
    } else {
        let r = m / w;
        m * theta + l * ((1.0 - r) * (1.0 + r)).sqrt()
    }
}

/// Certified enclosure of the same closed form (either branch is valid at the threshold; when the
/// comparison is not decided by the intervals the hull of both branches is returned).
pub fn homogeneous_cost_iv(l: f64, w: f64, m: f64, theta: f64) -> Iv {
    let wt = Iv::exact(w).mul(Iv::exact(theta));
    let h = Iv::hypot(Iv::exact(l), wt);
    let lhs = Iv::exact(w).mul(wt);
    let rhs = Iv::exact(m).mul(h);
    let flow = h;
    let r = Iv::exact(m).div(Iv::exact(w));
    let dwell = Iv::exact(m).mul(Iv::exact(theta)).add(Iv::exact(l).mul(Iv::exact(1.0).sub(r.sq()).sqrt()));
    if lhs.hi <= rhs.lo {
        flow
    } else if lhs.lo > rhs.hi {
        dwell
    } else {
        Iv::new(flow.lo.min(dwell.lo), flow.hi.max(dwell.hi))
    }
}
