//! The homogeneous-edge vertex-well route formula and its bounds.
//!
//! Variational form (derivation D1): with warp W on edges and warp m <= W available at one vertex of an
//! itinerary of structural length l,
//!     F(l, m, theta) = min over phi in [0, theta] of  sqrt(l^2 + W^2 phi^2) + m (theta - phi).
//! The minimiser is phi* = m l / (W sqrt(W^2 - m^2)); if phi* >= theta (equivalently J0 = W^2 theta /
//! hypot(l, W theta) <= m) then F = hypot(l, W theta), otherwise F = m theta + l b with b = sqrt(1-(m/W)^2).
//! Each function under the min is nondecreasing in l, m and theta, and the feasible set grows with theta,
//! so F is nondecreasing in all three. Also l <= F, m theta + l b <= F (unconstrained minimum) and
//! F <= hypot(l, W theta).

use crate::iv::Iv;

#[derive(Clone, Copy, Debug)]
pub struct Warp {
    pub w: f64,
}

impl Warp {
    #[inline]
    pub fn b(&self, m: f64) -> f64 {
        if m >= self.w {
            0.0
        } else {
            let r = m / self.w;
            (1.0 - r * r).sqrt()
        }
    }

    /// direct route: no well
    #[inline]
    pub fn direct(&self, l: f64, th: f64) -> f64 {
        let y = self.w * th;
        (l * l + y * y).sqrt()
    }

    /// F with b = b(m) supplied by the caller
    #[inline]
    pub fn f(&self, l: f64, m: f64, b: f64, th: f64) -> f64 {
        let y = self.w * th;
        let h = (l * l + y * y).sqrt();
        if m >= self.w || h == 0.0 {
            return h;
        }
        // J0 <= m  <=>  W^2 theta <= m h   (both sides nonnegative)
        if self.w * y <= m * h { h } else { m * th + l * b }
    }

    #[inline]
    pub fn fm(&self, l: f64, m: f64, th: f64) -> f64 {
        self.f(l, m, self.b(m), th)
    }

    /// Outward-rounded enclosure of F for exact inputs l, m, theta (theta taken as the declared observation).
    pub fn f_iv(&self, l: f64, m: f64, th: f64) -> Iv {
        let w = Iv::exact(self.w);
        let (li, ti, mi) = (Iv::exact(l), Iv::exact(th), Iv::exact(m));
        let h = Iv::hypot(li, w.mul(ti));
        if m >= self.w || (l == 0.0 && th == 0.0) {
            return h;
        }
        let r = mi.div(w);
        let b = Iv::exact(1.0).sub(r.sq()).sqrt();
        let lin = mi.mul(ti).add(li.mul(b));
        // switch test W^2 theta <= m h, decided with intervals; an undecided switch takes the hull of both
        // branches, which is valid because F is continuous and equals one of them on each side
        let lhs = w.mul(w).mul(ti);
        let rhs = mi.mul(h);
        if lhs.hi <= rhs.lo {
            h
        } else if lhs.lo > rhs.hi {
            lin
        } else {
            Iv::new(h.lo.min(lin.lo), h.hi.max(lin.hi))
        }
    }
}

/// Relative guard for floating exclusion decisions. One evaluation of F uses at most nine correctly rounded
/// operations, each within half an ulp, so a computed value is within about 5e-16 relative of the real
/// F of the same inputs; two independent evaluations differ by at most ~1e-15 relative. Exclusion requires
/// lower > U (1 + GUARD), a margin a thousand times larger; anything inside the guard is resolved exactly.
pub const GUARD: f64 = 1e-12;

#[inline]
pub fn excluded(lower: f64, u: f64) -> bool {
    lower > u * (1.0 + GUARD)
}

/// Structural budget inversion (S2-3 §22): the largest angle a route of structural length l with warp m can
/// afford inside budget U. Returns None when l > U (the route is excluded before any semantic observation).
pub fn theta_max(w: &Warp, l: f64, m: f64, u: f64) -> Option<f64> {
    if l > u {
        return None;
    }
    if m >= w.w {
        return Some((u * u - l * l).max(0.0).sqrt() / w.w);
    }
    let b = w.b(m);
    // U* = l / b is where the hypot branch hands over to the product branch
    if b > 0.0 && u <= l / b {
        Some((u * u - l * l).max(0.0).sqrt() / w.w)
    } else {
        Some((u - l * b) / m)
    }
}
