//! Exact rational arithmetic with integer square-root enclosures (the Pass III reference, rebuilt natively).

use num_bigint::BigInt;
use num_integer::Roots;
use num_rational::BigRational;
use num_traits::{One, Signed, Zero};

pub type Q = BigRational;

pub fn q(x: f64) -> Q {
    BigRational::from_float(x).expect("finite input")
}

/// [lo, hi] containing sqrt(x), with denominator 2^bits. Collapses when the lower endpoint is exact.
pub fn sqrt_enclosure(x: &Q, bits: u32) -> (Q, Q) {
    assert!(!x.is_negative());
    if x.is_zero() {
        return (Q::zero(), Q::zero());
    }
    let scale: BigInt = BigInt::one() << bits;
    let k: BigInt = (x.numer() * &scale * &scale / x.denom()).sqrt();
    let lo = Q::new(k.clone(), scale.clone());
    if &(&lo * &lo) == x {
        return (lo.clone(), lo);
    }
    (lo, Q::new(k + 1u32, scale))
}

pub fn to_f64_down(x: &Q) -> f64 {
    let mut v = num_traits::ToPrimitive::to_f64(x).unwrap_or(0.0);
    while q(v) > *x {
        v = v.next_down();
    }
    v
}

pub fn to_f64_up(x: &Q) -> f64 {
    let mut v = num_traits::ToPrimitive::to_f64(x).unwrap_or(0.0);
    while q(v) < *x {
        v = v.next_up();
    }
    v
}
