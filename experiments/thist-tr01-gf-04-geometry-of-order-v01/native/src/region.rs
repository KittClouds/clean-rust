//! Geodesic half-spaces H(n) = {X : ⟨n, X⟩ ≤ 0} in H², with unit spacelike normals, exact over rationals.
//! A Lorentz isometry F maps H(n) to H(Fn). Containment of one region in another is a different question from
//! membership of a point.

use crate::cone::qr;
use num_rational::BigRational;
use num_traits::{One, Signed, Zero};

pub type Q = BigRational;
pub type V3 = [Q; 3];

pub fn mink3(a: &V3, b: &V3) -> Q {
    &a[1] * &b[1] + &a[2] * &b[2] - &a[0] * &b[0]
}

/// Upper half-plane semicircle of centre c and radius s > 0; the inside of the disk is the half-space.
pub fn normal(c: &Q, s: &Q) -> V3 {
    let one = Q::one();
    let q = c * c - s * s;
    let d = qr(2, 1) * s;
    [-(&one + &q) / &d, -(qr(2, 1) * c) / &d, (&one - &q) / &d]
}
pub fn normal_of_interval(l: &Q, r: &Q) -> V3 {
    let two = qr(2, 1);
    normal(&((l + r) / &two), &((r - l) / &two))
}
/// Upper half-plane point on the hyperboloid.
pub fn point(x: &Q, y: &Q) -> V3 {
    let r2 = x * x + y * y;
    let d = qr(2, 1) * y;
    [(Q::one() + &r2) / &d, x / y, (&r2 - Q::one()) / &d]
}
pub fn member(n: &V3, x: &V3) -> bool {
    !mink3(n, x).is_positive()
}

/// Exact H(inner) ⊆ H(outer): there is λ ≥ 0 with n_outer − λ n_inner future causal (Farkas lemma on the
/// self-dual Lorentz cone). Decided without square roots.
pub fn contains(outer: &V3, inner: &V3) -> bool {
    let c = mink3(inner, outer);
    let one = Q::one();
    if c < one {
        return false;
    }
    let (b1, b2) = (&inner[0], &outer[0]);
    if b1.is_zero() {
        return !b2.is_negative();
    }
    // λ ranges over the roots' interval of λ² − 2cλ + 1 ≤ 0; need b2 − λ b1 ≥ 0 somewhere in it.
    let t = b2 / b1;
    let p = &t * &t - qr(2, 1) * &c * &t + &one;
    if b1.is_positive() {
        !t.is_negative() && (t >= c || !p.is_positive())
    } else {
        t <= c || !p.is_positive()
    }
}

#[derive(Clone)]
pub struct Iso(pub [[Q; 3]; 3]);

impl Iso {
    /// Rational boost along axis 1 or 2; `a` in (−1, 1) is the disk translation parameter.
    pub fn boost(axis: usize, a: &Q) -> Iso {
        let one = Q::one();
        let den = &one - a * a;
        let ch = (&one + a * a) / &den;
        let sh = (qr(2, 1) * a) / &den;
        let mut m: [[Q; 3]; 3] = std::array::from_fn(|_| std::array::from_fn(|_| Q::zero()));
        for i in 0..3 {
            m[i][i] = one.clone();
        }
        m[0][0] = ch.clone();
        m[axis][axis] = ch;
        m[0][axis] = sh.clone();
        m[axis][0] = sh;
        Iso(m)
    }
    pub fn apply(&self, v: &V3) -> V3 {
        std::array::from_fn(|i| &self.0[i][0] * &v[0] + &self.0[i][1] * &v[1] + &self.0[i][2] * &v[2])
    }
}

/// A region with a generation stamp; transport moves the normal and keeps the structural identity.
#[derive(Clone)]
pub struct TransportableOrderRegion {
    pub node: usize,
    pub normal: V3,
    pub generation: u64,
}

impl TransportableOrderRegion {
    pub fn transport(&mut self, f: &Iso) {
        self.normal = f.apply(&self.normal);
        self.generation += 1;
    }
    pub fn holds(&self, inner: &TransportableOrderRegion) -> bool {
        contains(&self.normal, &inner.normal)
    }
}
