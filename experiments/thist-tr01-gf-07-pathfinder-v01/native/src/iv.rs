//! Inherited unmodified from GF06 (experiments/thist-tr01-gf-06-warped-world-v01/native/src/iv.rs, commit 28251d61).
//! Outward-rounded f64 intervals restricted to +, -, *, / and sqrt.
//!
//! IEEE 754 requires these five operations to be correctly rounded, so the true result of one operation on
//! the given operands lies within half an ulp of the computed value and [next_down(r), next_up(r)] contains
//! it. No libm function appears here. This assumes default rounding mode and strict IEEE evaluation (x86_64
//! SSE2, no fast-math), which rustc provides.

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Iv {
    pub lo: f64,
    pub hi: f64,
}

fn out(lo: f64, hi: f64) -> Iv {
    Iv { lo: lo.next_down(), hi: hi.next_up() }
}

impl Iv {
    pub fn exact(x: f64) -> Iv {
        Iv { lo: x, hi: x }
    }
    pub fn new(lo: f64, hi: f64) -> Iv {
        Iv { lo, hi }
    }
    pub fn add(self, o: Iv) -> Iv {
        out(self.lo + o.lo, self.hi + o.hi)
    }
    pub fn sub(self, o: Iv) -> Iv {
        out(self.lo - o.hi, self.hi - o.lo)
    }
    pub fn mul(self, o: Iv) -> Iv {
        let p = [self.lo * o.lo, self.lo * o.hi, self.hi * o.lo, self.hi * o.hi];
        out(p.iter().fold(f64::INFINITY, |a, &b| a.min(b)), p.iter().fold(f64::NEG_INFINITY, |a, &b| a.max(b)))
    }
    /// Divisor must be strictly positive.
    pub fn div(self, o: Iv) -> Iv {
        debug_assert!(o.lo > 0.0);
        let p = [self.lo / o.lo, self.lo / o.hi, self.hi / o.lo, self.hi / o.hi];
        out(p.iter().fold(f64::INFINITY, |a, &b| a.min(b)), p.iter().fold(f64::NEG_INFINITY, |a, &b| a.max(b)))
    }
    pub fn sqrt(self) -> Iv {
        let lo = self.lo.max(0.0).sqrt().next_down().max(0.0);
        Iv { lo, hi: self.hi.max(0.0).sqrt().next_up() }
    }
    pub fn sq(self) -> Iv {
        let r = self.mul(self);
        Iv { lo: r.lo.max(0.0), hi: r.hi }
    }
    /// sqrt(x^2 + y^2), scaled by a power of two (exact) so that squares neither overflow nor underflow.
    pub fn hypot(x: Iv, y: Iv) -> Iv {
        let m = x.hi.abs().max(x.lo.abs()).max(y.hi.abs()).max(y.lo.abs());
        if m == 0.0 {
            return Iv::exact(0.0);
        }
        let e = if m.is_finite() { (m.log2().floor() as i32).clamp(-1000, 1000) } else { 0 };
        let s = 2f64.powi(-e);
        let t = 2f64.powi(e);
        let a = x.mul(Iv::exact(s));
        let b = y.mul(Iv::exact(s));
        a.sq().add(b.sq()).sqrt().mul(Iv::exact(t))
    }
    pub fn width(&self) -> f64 {
        self.hi - self.lo
    }
    pub fn contains(&self, x: f64) -> bool {
        self.lo <= x && x <= self.hi
    }
}
