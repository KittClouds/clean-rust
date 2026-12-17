//! Cone observers for the Ganea family sin ψ = 2K / sinh h on the unit-curvature hyperboloid.
//!
//! Membership is "Y lies in the cone with apex X, relative to origin O". For curvature −κ, divide physical
//! hyperboloid coordinates by 1/√κ first (`normalise_curvature`). K is an exact rational `(num, den)`.

use num_bigint::BigInt;
use num_rational::BigRational;
use num_traits::{One, Signed, Zero};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Why {
    Coincident,
    ApexInner,
    TargetInner,
    NonFinite,
    Dimension,
}

/// Geometric observation only. It carries no graph or evidence authority.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Obs {
    Inside,
    Outside,
    /// Exact equality (rational observer) or the stated application tolerance (FP64 observer).
    Boundary,
    Unresolved,
    Inapplicable(Why),
}

impl Obs {
    /// Closed-cone reading: the boundary belongs to the cone.
    pub fn accepts(self) -> bool {
        matches!(self, Obs::Inside | Obs::Boundary)
    }
}

pub type K = (u64, u64);
pub fn kf(k: K) -> f64 {
    k.0 as f64 / k.1 as f64
}

pub fn mink(a: &[f64], b: &[f64]) -> f64 {
    let mut s = -a[0] * b[0];
    for i in 1..a.len() {
        s += a[i] * b[i];
    }
    s
}

pub fn origin(dim: usize) -> Vec<f64> {
    let mut o = vec![0.0; dim + 1];
    o[0] = 1.0;
    o
}

/// Physical point on the hyperboloid of curvature −κ to curvature-normalised coordinates.
pub fn normalise_curvature(x_phys: &[f64], kappa: f64) -> Vec<f64> {
    let s = kappa.sqrt();
    x_phys.iter().map(|v| v * s).collect()
}

/// The three scores (A, B, C) as cosh distances.
pub fn scores(o: &[f64], x: &[f64], y: &[f64]) -> (f64, f64, f64) {
    (-mink(o, x), -mink(x, y), -mink(o, y))
}

/// C2: Three-Score algebraic predicate in FP64. `tol` is a relative application tolerance for `Boundary`
/// (0 gives a sharp, uncertified decision).
pub fn c2_algebraic(o: &[f64], x: &[f64], y: &[f64], k: K, tol: f64) -> Obs {
    if o.len() != x.len() || o.len() != y.len() {
        return Obs::Inapplicable(Why::Dimension);
    }
    let (a, b, c) = scores(o, x, y);
    if !(a.is_finite() && b.is_finite() && c.is_finite()) {
        return Obs::Inapplicable(Why::NonFinite);
    }
    let four_k2 = 4.0 * kf(k) * kf(k);
    let a2 = a * a - 1.0;
    if a2 < four_k2 {
        return Obs::Inapplicable(Why::ApexInner);
    }
    if c * c - 1.0 < four_k2 {
        return Obs::Inapplicable(Why::TargetInner);
    }
    if b <= 1.0 {
        return Obs::Inapplicable(Why::Coincident);
    }
    let m = c - a * b;
    let lhs = m * m;
    let rhs = (a2 - four_k2) * (b * b - 1.0);
    if tol > 0.0 && m >= 0.0 && (lhs - rhs).abs() <= tol * lhs.max(rhs) {
        return Obs::Boundary;
    }
    // The sign of M is tested before the squared inequality.
    if m >= 0.0 && lhs >= rhs {
        Obs::Inside
    } else {
        Obs::Outside
    }
}

/// C1: direct local tangent-angle observer.
pub fn c1_angle(o: &[f64], x: &[f64], y: &[f64], k: K) -> Obs {
    let (a, b, c) = scores(o, x, y);
    let four_k2 = 4.0 * kf(k) * kf(k);
    if a * a - 1.0 < four_k2 {
        return Obs::Inapplicable(Why::ApexInner);
    }
    if c * c - 1.0 < four_k2 {
        return Obs::Inapplicable(Why::TargetInner);
    }
    if b <= 1.0 {
        return Obs::Inapplicable(Why::Coincident);
    }
    let sa = (a * a - 1.0).sqrt();
    let sb = (b * b - 1.0).sqrt();
    let v: Vec<f64> = x.iter().zip(o).map(|(xi, oi)| (a * xi - oi) / sa).collect();
    let w: Vec<f64> = y.iter().zip(x).map(|(yi, xi)| (yi - b * xi) / sb).collect();
    let angle = mink(&v, &w).clamp(-1.0, 1.0).acos();
    let psi = (2.0 * kf(k) / sa).min(1.0).asin();
    if angle <= psi {
        Obs::Inside
    } else {
        Obs::Outside
    }
}

/// C3: apex-relative observer. Boost X to the origin and compare directions there.
pub fn c3_apex(o: &[f64], x: &[f64], y: &[f64], k: K) -> Obs {
    let (a, b, c) = scores(o, x, y);
    let four_k2 = 4.0 * kf(k) * kf(k);
    if a * a - 1.0 < four_k2 {
        return Obs::Inapplicable(Why::ApexInner);
    }
    if c * c - 1.0 < four_k2 {
        return Obs::Inapplicable(Why::TargetInner);
    }
    if b <= 1.0 {
        return Obs::Inapplicable(Why::Coincident);
    }
    // Pure boost taking x to the origin, applied to o and y (no frame is materialised).
    let to_apex = |p: &[f64]| -> Vec<f64> {
        let x0 = x[0];
        let dot: f64 = x[1..].iter().zip(&p[1..]).map(|(a, b)| a * b).sum();
        let t = x0 * p[0] - dot;
        let f = (dot / (1.0 + x0)) - p[0];
        let mut r = vec![t];
        r.extend(p[1..].iter().zip(&x[1..]).map(|(pi, xi)| pi + f * xi));
        r
    };
    let (op, yp) = (to_apex(o), to_apex(y));
    let norm = |v: &[f64]| v.iter().map(|q| q * q).sum::<f64>().sqrt();
    let (no, ny) = (norm(&op[1..]), norm(&yp[1..]));
    // Angle between the outward direction (away from the origin image) and the target, by the chord formula.
    let chord = op[1..].iter().zip(&yp[1..]).map(|(p, q)| (-p / no - q / ny).powi(2)).sum::<f64>().sqrt();
    let angle = 2.0 * (chord * 0.5).min(1.0).asin();
    let psi = (2.0 * kf(k) / (a * a - 1.0).sqrt()).min(1.0).asin();
    if angle <= psi {
        Obs::Inside
    } else {
        Obs::Outside
    }
}

/// Closed interval with outward rounding. Only + − × ÷ are used, which IEEE 754 rounds correctly, so one step
/// outward per operation encloses the exact result.
#[derive(Debug, Clone, Copy)]
pub struct Iv {
    pub lo: f64,
    pub hi: f64,
}

impl Iv {
    pub fn point(v: f64) -> Iv {
        Iv { lo: v, hi: v }
    }
    fn out(lo: f64, hi: f64) -> Iv {
        Iv { lo: lo.next_down(), hi: hi.next_up() }
    }
    pub fn add(self, o: Iv) -> Iv {
        Iv::out(self.lo + o.lo, self.hi + o.hi)
    }
    pub fn sub(self, o: Iv) -> Iv {
        Iv::out(self.lo - o.hi, self.hi - o.lo)
    }
    pub fn mul(self, o: Iv) -> Iv {
        let p = [self.lo * o.lo, self.lo * o.hi, self.hi * o.lo, self.hi * o.hi];
        Iv::out(p.iter().cloned().fold(f64::INFINITY, f64::min), p.iter().cloned().fold(f64::NEG_INFINITY, f64::max))
    }
    pub fn square(self) -> Iv {
        let (a, b) = (self.lo * self.lo, self.hi * self.hi);
        if self.lo >= 0.0 {
            Iv::out(a, b)
        } else if self.hi <= 0.0 {
            Iv::out(b, a)
        } else {
            Iv { lo: 0.0, hi: a.max(b).next_up() }
        }
    }
    /// Division by a strictly positive interval; `None` otherwise.
    pub fn div_pos(self, o: Iv) -> Option<Iv> {
        if !(o.lo > 0.0) {
            return None;
        }
        let p = [self.lo / o.lo, self.lo / o.hi, self.hi / o.lo, self.hi / o.hi];
        Some(Iv::out(p.iter().cloned().fold(f64::INFINITY, f64::min), p.iter().cloned().fold(f64::NEG_INFINITY, f64::max)))
    }
    pub fn finite(self) -> bool {
        self.lo.is_finite() && self.hi.is_finite()
    }
}

fn cosh_iv(p: &[f64], q: &[f64]) -> Option<Iv> {
    let one = Iv::point(1.0);
    let (mut d2, mut pp, mut qq) = (Iv::point(0.0), Iv::point(0.0), Iv::point(0.0));
    for i in 0..p.len() {
        d2 = d2.add(Iv::point(p[i]).sub(Iv::point(q[i])).square());
        pp = pp.add(Iv::point(p[i]).square());
        qq = qq.add(Iv::point(q[i]).square());
    }
    let den = one.sub(pp).mul(one.sub(qq));
    let r = one.add(Iv::point(2.0).mul(d2).div_pos(den)?);
    r.finite().then_some(r)
}

/// C4: interval observer on admitted Poincaré coordinates. A decision is returned only when every value in the
/// enclosure agrees; otherwise `Unresolved`.
pub fn c4_interval(po: &[f64], px: &[f64], py: &[f64], k: K) -> Obs {
    let (Some(a), Some(b), Some(c)) = (cosh_iv(po, px), cosh_iv(px, py), cosh_iv(po, py)) else {
        return Obs::Unresolved;
    };
    let kv = Iv::point(k.0 as f64).div_pos(Iv::point(k.1 as f64)).expect("positive denominator");
    let four_k2 = Iv::point(4.0).mul(kv.square());
    let one = Iv::point(1.0);
    let a2 = a.square().sub(one);
    let c2 = c.square().sub(one);
    if a2.hi < four_k2.lo {
        return Obs::Inapplicable(Why::ApexInner);
    }
    if c2.hi < four_k2.lo {
        return Obs::Inapplicable(Why::TargetInner);
    }
    if px == py {
        return Obs::Inapplicable(Why::Coincident);
    }
    let domain_certain = a2.lo >= four_k2.hi && c2.lo >= four_k2.hi && b.lo > 1.0;
    let m = c.sub(a.mul(b));
    let rhs = a2.sub(four_k2).mul(b.square().sub(one));
    let lhs = m.square();
    if m.hi < 0.0 || lhs.hi < rhs.lo {
        return if domain_certain { Obs::Outside } else { Obs::Unresolved };
    }
    if domain_certain && m.lo >= 0.0 && lhs.lo >= rhs.hi {
        return Obs::Inside;
    }
    Obs::Unresolved
}

pub fn q(v: f64) -> BigRational {
    BigRational::from_float(v).expect("finite coordinate")
}
pub fn qr(n: i64, d: i64) -> BigRational {
    BigRational::new(BigInt::from(n), BigInt::from(d))
}
pub fn qpoint(p: &[f64]) -> Vec<BigRational> {
    p.iter().map(|&v| q(v)).collect()
}

/// cosh distance between two rational Poincaré points (exact).
pub fn cosh_q(p: &[BigRational], r: &[BigRational]) -> Option<BigRational> {
    let one = BigRational::one();
    let (mut d2, mut pp, mut rr) = (BigRational::zero(), BigRational::zero(), BigRational::zero());
    for i in 0..p.len() {
        let d = &p[i] - &r[i];
        d2 += &d * &d;
        pp += &p[i] * &p[i];
        rr += &r[i] * &r[i];
    }
    if pp >= one || rr >= one {
        return None;
    }
    Some(&one + (qr(2, 1) * d2) / ((&one - pp) * (&one - rr)))
}

/// C6: exact rational predicate. Exact for the admitted rational coordinates and rational K only.
pub fn c6_exact(po: &[BigRational], px: &[BigRational], py: &[BigRational], k: K) -> Obs {
    let (Some(a), Some(b), Some(c)) = (cosh_q(po, px), cosh_q(px, py), cosh_q(po, py)) else {
        return Obs::Inapplicable(Why::NonFinite);
    };
    let one = BigRational::one();
    let kv = BigRational::new(BigInt::from(k.0), BigInt::from(k.1));
    let four_k2 = qr(4, 1) * &kv * &kv;
    let a2 = &a * &a - &one;
    if a2 < four_k2 {
        return Obs::Inapplicable(Why::ApexInner);
    }
    if &c * &c - &one < four_k2 {
        return Obs::Inapplicable(Why::TargetInner);
    }
    if b <= one {
        return Obs::Inapplicable(Why::Coincident);
    }
    let m = &c - &a * &b;
    if m.is_negative() {
        return Obs::Outside;
    }
    let d = &m * &m - (a2 - four_k2) * (&b * &b - &one);
    if d.is_zero() {
        Obs::Boundary
    } else if d.is_positive() {
        Obs::Inside
    } else {
        Obs::Outside
    }
}

/// C5: interval first, exact rational when the enclosure straddles. Returns the state and whether the exact
/// path ran. Sound for the admitted f64 inputs.
pub fn c5_refined(po: &[f64], px: &[f64], py: &[f64], k: K) -> (Obs, bool) {
    match c4_interval(po, px, py, k) {
        Obs::Unresolved => (c6_exact(&qpoint(po), &qpoint(px), &qpoint(py), k), true),
        s => (s, false),
    }
}

// ---- shadow caps ------------------------------------------------------------------------------------------

/// The cone order as a cap order. With t0 = tanh(asinh 2K), a point X at hyperbolic radius h and direction u,
/// outside radius asinh 2K, casts the cap {v : angle(u, v) ≤ θ} with cos θ = t0 / tanh h. Y is in the cone of
/// X exactly when cap(X) ⊆ cap(Y).
#[derive(Debug, Clone)]
pub struct Cap {
    pub u: Vec<f64>,
    pub cos: f64,
    pub sin: f64,
    pub theta: f64,
}

pub fn t0(k: K) -> f64 {
    let v = 2.0 * kf(k);
    v / (1.0 + v * v).sqrt()
}
pub fn theta_max(k: K) -> f64 {
    t0(k).acos()
}

impl Cap {
    /// From a hyperboloid point about the standard origin. `None` inside the excluded ball.
    pub fn of(x: &[f64], k: K) -> Option<Cap> {
        let s = x[1..].iter().map(|v| v * v).sum::<f64>().sqrt();
        if !(s > 2.0 * kf(k)) {
            return None;
        }
        let u: Vec<f64> = x[1..].iter().map(|v| v / s).collect();
        // cos θ = t0 / tanh h, tanh h = s / sqrt(1 + s²); sin θ from the factored difference.
        let cos = (t0(k) * (1.0 + s * s).sqrt() / s).min(1.0);
        let sin = ((1.0 - cos) * (1.0 + cos)).max(0.0).sqrt();
        Some(Cap { u, cos, sin, theta: sin.atan2(cos) })
    }
    pub fn from_arc(u: Vec<f64>, theta: f64) -> Cap {
        Cap { u, cos: theta.cos(), sin: theta.sin(), theta }
    }
    /// The hyperboloid point that casts this cap.
    pub fn point(&self, k: K) -> Vec<f64> {
        let t = (t0(k) / self.cos).min(1.0 - 1e-16);
        let g = 1.0 / ((1.0 - t) * (1.0 + t)).sqrt();
        let mut x = vec![g];
        x.extend(self.u.iter().map(|v| g * t * v));
        x
    }
}

pub fn angle_between(a: &[f64], b: &[f64]) -> f64 {
    let c = a.iter().zip(b).map(|(p, q)| (p - q) * (p - q)).sum::<f64>().sqrt();
    2.0 * (c * 0.5).min(1.0).asin()
}

/// Cap-containment observer: is Y (cap `y`) in the cone of X (cap `x`)?
#[inline]
pub fn cap_contains(x: &Cap, y: &Cap) -> bool {
    if y.cos > x.cos {
        return false;
    }
    // cos φ ≥ cos(θ_y − θ_x), written without trigonometric calls.
    let d: f64 = x.u.iter().zip(&y.u).map(|(a, b)| a * b).sum();
    d >= x.cos * y.cos + x.sin * y.sin
}

/// Better conditioned form for small angles (uses the chord and θ difference).
pub fn cap_contains_angle(x: &Cap, y: &Cap) -> bool {
    angle_between(&x.u, &y.u) <= y.theta - x.theta
}

// ---- Klein polynomial form ---------------------------------------------------------------------------------
//
// In Klein coordinates the predicate is polynomial (no division, no square root):
//   d = x·(y − x) ≥ 0  and  d² ≥ (1 + 4K²)(|x|² − t0²)(|x − y|² − |x ∧ y|²),   t0² = 4K² / (1 + 4K²).
// Domain: t0² ≤ |x|, |y|² < 1 and x ≠ y. Rational Klein coordinates therefore give an exact decision.

/// C6k: exact rational decision in Klein coordinates.
pub fn klein_exact(x: &[BigRational], y: &[BigRational], k: K) -> Obs {
    let one = BigRational::one();
    let kv = BigRational::new(BigInt::from(k.0), BigInt::from(k.1));
    let g = &one + qr(4, 1) * &kv * &kv;
    let (mut xx, mut yy, mut xy, mut dd) = (BigRational::zero(), BigRational::zero(), BigRational::zero(), BigRational::zero());
    for i in 0..x.len() {
        xx += &x[i] * &x[i];
        yy += &y[i] * &y[i];
        xy += &x[i] * &y[i];
        let e = &x[i] - &y[i];
        dd += &e * &e;
    }
    if xx >= one || yy >= one {
        return Obs::Inapplicable(Why::NonFinite);
    }
    let t2 = (&g - &one) / &g;
    if xx < t2 {
        return Obs::Inapplicable(Why::ApexInner);
    }
    if yy < t2 {
        return Obs::Inapplicable(Why::TargetInner);
    }
    if dd.is_zero() {
        return Obs::Inapplicable(Why::Coincident);
    }
    let d = &xy - &xx;
    if d.is_negative() {
        return Obs::Outside;
    }
    let wedge2 = &xx * &yy - &xy * &xy;
    let r = &d * &d - g * (&xx - t2) * (dd - wedge2);
    if r.is_zero() {
        Obs::Boundary
    } else if r.is_positive() {
        Obs::Inside
    } else {
        Obs::Outside
    }
}

/// C4k: the same polynomial in outward-rounded arithmetic.
pub fn klein_interval(x: &[f64], y: &[f64], k: K) -> Obs {
    let z = Iv::point(0.0);
    let one = Iv::point(1.0);
    let kv = Iv::point(k.0 as f64).div_pos(Iv::point(k.1 as f64)).expect("positive denominator");
    let four_k2 = Iv::point(4.0).mul(kv.square());
    let g = one.add(four_k2);
    let t2 = four_k2.div_pos(g).expect("positive");
    let (mut xx, mut yy, mut xy, mut dd) = (z, z, z, z);
    for i in 0..x.len() {
        let (a, b) = (Iv::point(x[i]), Iv::point(y[i]));
        xx = xx.add(a.square());
        yy = yy.add(b.square());
        xy = xy.add(a.mul(b));
        dd = dd.add(a.sub(b).square());
    }
    if xx.hi < t2.lo {
        return Obs::Inapplicable(Why::ApexInner);
    }
    if yy.hi < t2.lo {
        return Obs::Inapplicable(Why::TargetInner);
    }
    if x == y {
        return Obs::Inapplicable(Why::Coincident);
    }
    if !(xx.lo >= t2.hi && yy.lo >= t2.hi && xx.hi < 1.0 && yy.hi < 1.0) {
        return Obs::Unresolved;
    }
    let d = xy.sub(xx);
    // Lagrange identity: |x ∧ y|² as a sum of squares keeps the enclosure tight.
    let mut wedge2 = z;
    for i in 0..x.len() {
        for j in i + 1..x.len() {
            wedge2 = wedge2.add(Iv::point(x[i]).mul(Iv::point(y[j])).sub(Iv::point(x[j]).mul(Iv::point(y[i]))).square());
        }
    }
    let rhs = g.mul(xx.sub(t2)).mul(dd.sub(wedge2));
    let lhs = d.square();
    if d.hi < 0.0 || lhs.hi < rhs.lo {
        return Obs::Outside;
    }
    if d.lo >= 0.0 && lhs.lo >= rhs.hi {
        return Obs::Inside;
    }
    Obs::Unresolved
}

pub fn klein_of(h: &[f64]) -> Vec<f64> {
    h[1..].iter().map(|v| v / h[0]).collect()
}
pub fn poincare_of(h: &[f64]) -> Vec<f64> {
    h[1..].iter().map(|v| v / (1.0 + h[0])).collect()
}
