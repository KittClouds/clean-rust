//! Certified observation of GF03-style relative words: fixed-point BigInt interval composition.
//!
//! Generators have rational parameters (Poincare displacement p, Pythagorean plane rotations), so every
//! matrix entry is rational and is enclosed exactly at 2^-bits. Matrix-vector products are interval products
//! with outward shifts. The only libm step is the final asinh / ln, widened by 16 ulp (an assumption).

use num_bigint::{BigInt, Sign};
use num_integer::{Integer, Roots};
use num_traits::{One, Signed, ToPrimitive, Zero};
use thist_gf03::compile::Gen;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum XGen {
    /// Boost by Poincare displacement p_i = num_i / den.
    Boost { num: Vec<i64>, den: i64 },
    /// Rotation in spatial plane (i, j) by the angle with cos = (a^2-b^2)/(a^2+b^2), sin = 2ab/(a^2+b^2).
    Rot { i: usize, j: usize, a: i64, b: i64 },
}

impl XGen {
    pub fn inverse(&self) -> XGen {
        match self {
            XGen::Boost { num, den } => XGen::Boost { num: num.iter().map(|x| -x).collect(), den: *den },
            XGen::Rot { i, j, a, b } => XGen::Rot { i: *i, j: *j, a: *a, b: -*b },
        }
    }

    /// The same generator for the GF03 FP64 observers.
    pub fn to_gf03(&self, m: usize) -> Gen {
        match self {
            XGen::Boost { num, den } => Gen::Boost { p: num.iter().map(|&x| x as f64 / *den as f64).collect() },
            XGen::Rot { i, j, a, b } => {
                let h = (*a as f64) * (*a as f64) + (*b as f64) * (*b as f64);
                let c = ((*a as f64) * (*a as f64) - (*b as f64) * (*b as f64)) / h;
                let s = 2.0 * (*a as f64) * (*b as f64) / h;
                let mut r = vec![0.0; m * m];
                for k in 0..m {
                    r[k * m + k] = 1.0;
                }
                r[i * m + i] = c;
                r[j * m + j] = c;
                r[i * m + j] = -s;
                r[j * m + i] = s;
                Gen::Rot { m, r }
            }
        }
    }
}

#[derive(Clone, Debug)]
pub struct Fx {
    pub lo: BigInt,
    pub hi: BigInt,
}

fn frac(num: BigInt, den: &BigInt, bits: u32) -> Fx {
    let n = num << bits;
    let lo = n.div_floor(den);
    let hi = if (&lo * den) == n { lo.clone() } else { &lo + 1 };
    Fx { lo, hi }
}

fn mul_exact(a: &Fx, b: &Fx) -> Fx {
    let p = [&a.lo * &b.lo, &a.lo * &b.hi, &a.hi * &b.lo, &a.hi * &b.hi];
    let mut lo = p[0].clone();
    let mut hi = p[0].clone();
    for x in &p[1..] {
        if x < &lo {
            lo = x.clone();
        }
        if x > &hi {
            hi = x.clone();
        }
    }
    Fx { lo, hi }
}

/// out = M v where `rows[r]` lists the non-zero (column, entry) of M.
fn apply_rows(rows: &[Vec<(usize, Fx)>], v: &[Fx], bits: u32) -> Vec<Fx> {
    let one = BigInt::one() << bits;
    rows.iter()
        .map(|row| {
            let mut lo = BigInt::zero();
            let mut hi = BigInt::zero();
            for (c, e) in row {
                let p = mul_exact(e, &v[*c]);
                lo += p.lo;
                hi += p.hi;
            }
            Fx { lo: lo.div_floor(&one), hi: hi.div_ceil(&one) }
        })
        .collect()
}

fn rows_of(g: &XGen, m: usize, bits: u32) -> Vec<Vec<(usize, Fx)>> {
    let n = m + 1;
    let one = Fx { lo: BigInt::one() << bits, hi: BigInt::one() << bits };
    match g {
        XGen::Boost { num, den } => {
            let d = BigInt::from(*den);
            let s2: BigInt = num.iter().map(|&x| BigInt::from(x) * BigInt::from(x)).sum();
            let d2 = &d * &d;
            let k = &d2 - &s2; // (1 - |p|^2) den^2
            assert!(k.is_positive(), "boost outside the ball");
            let mut rows = vec![Vec::new(); n];
            rows[0].push((0, frac(&d2 + &s2, &k, bits)));
            for i in 0..m {
                if num[i] != 0 {
                    let off = frac(BigInt::from(2) * BigInt::from(num[i]) * &d, &k, bits);
                    rows[0].push((i + 1, off.clone()));
                    rows[i + 1].push((0, off));
                }
                for j in 0..m {
                    let prod = BigInt::from(2) * BigInt::from(num[i]) * BigInt::from(num[j]);
                    if i == j {
                        rows[i + 1].push((j + 1, frac(&k + prod, &k, bits)));
                    } else if num[i] != 0 && num[j] != 0 {
                        rows[i + 1].push((j + 1, frac(prod, &k, bits)));
                    }
                }
            }
            rows
        }
        XGen::Rot { i, j, a, b } => {
            let (a, b) = (BigInt::from(*a), BigInt::from(*b));
            let h = &a * &a + &b * &b;
            let c = frac(&a * &a - &b * &b, &h, bits);
            let s = frac(BigInt::from(2) * &a * &b, &h, bits);
            let ms = frac(BigInt::from(-2) * &a * &b, &h, bits);
            (0..n)
                .map(|r| {
                    if r == i + 1 {
                        vec![(i + 1, c.clone()), (j + 1, ms.clone())]
                    } else if r == j + 1 {
                        vec![(i + 1, s.clone()), (j + 1, c.clone())]
                    } else {
                        vec![(r, one.clone())]
                    }
                })
                .collect()
        }
    }
}

pub fn origin(m: usize, bits: u32) -> Vec<Fx> {
    let mut v = vec![Fx { lo: BigInt::zero(), hi: BigInt::zero() }; m + 1];
    v[0] = Fx { lo: BigInt::one() << bits, hi: BigInt::one() << bits };
    v
}

/// W o, applying the word right to left.
pub fn image(word: &[XGen], m: usize, bits: u32) -> Vec<Fx> {
    word.iter().rev().fold(origin(m, bits), |v, g| apply_rows(&rows_of(g, m, bits), &v, bits))
}

fn ln_big(x: &BigInt) -> f64 {
    let b = x.bits();
    let shift = b.saturating_sub(63);
    let top = (x >> shift).to_u64().expect("fits") as f64;
    top.ln() + shift as f64 * std::f64::consts::LN_2
}

/// asinh(n / 2^bits) for n >= 0.
fn asinh_fixed(n: &BigInt, bits: u32) -> f64 {
    if n.sign() == Sign::NoSign {
        return 0.0;
    }
    let exp = n.bits() as i64 - bits as i64;
    if exp > 500 {
        ln_big(n) + (1.0 - bits as f64) * std::f64::consts::LN_2
    } else if exp < -500 {
        (ln_big(n) - bits as f64 * std::f64::consts::LN_2).exp()
    } else {
        let shift = n.bits().saturating_sub(63);
        let top = (n >> shift).to_u64().expect("fits") as f64;
        (top * 2f64.powi(shift as i32 - bits as i32)).asinh()
    }
}

/// Certified distance from the origin: asinh of the spatial norm.
pub fn radius(v: &[Fx], bits: u32) -> (f64, f64) {
    let mut lo = BigInt::zero();
    let mut hi = BigInt::zero();
    for c in &v[1..] {
        let a = &c.lo * &c.lo;
        let b = &c.hi * &c.hi;
        if c.lo.is_positive() || c.hi.is_negative() {
            lo += a.clone().min(b.clone());
        }
        hi += a.max(b);
    }
    let nl = lo.sqrt();
    let mut nh = hi.sqrt();
    if &nh * &nh != hi {
        nh += 1;
    }
    let widen = |x: f64, up: bool| {
        let e = x.abs() * 16.0 * f64::EPSILON;
        if up {
            x + e
        } else {
            (x - e).max(0.0)
        }
    };
    (widen(asinh_fixed(&nl, bits), false), widen(asinh_fixed(&nh, bits), true))
}

#[derive(Clone, Copy, Debug)]
pub struct Certified {
    pub lo: f64,
    pub hi: f64,
    pub bits: u32,
    pub resolved: bool,
}

/// Exact common-prefix cancellation followed by precision doubling until the relative width is below `rel`.
pub fn distance(w1: &[XGen], w2: &[XGen], m: usize, rel: f64, max_bits: u32) -> Certified {
    let k = w1.iter().zip(w2).take_while(|(a, b)| a == b).count();
    let mut w: Vec<XGen> = w1[k..].iter().rev().map(XGen::inverse).collect();
    w.extend_from_slice(&w2[k..]);
    if w.is_empty() {
        return Certified { lo: 0.0, hi: 0.0, bits: 0, resolved: true };
    }
    let mut bits = 96;
    loop {
        let (lo, hi) = radius(&image(&w, m, bits), bits);
        let ok = lo > 0.0 && (hi - lo) <= rel * lo;
        if ok || bits >= max_bits {
            return Certified { lo, hi, bits, resolved: ok };
        }
        bits *= 2;
    }
}

/// Intrinsic envelope of the point W o: the sum over generators of the largest displacement a change of
/// boost rapidity (or rotation angle) `delta[i]` can cause at the nominal point it produces. Hybrid argument:
/// later isometries do not amplify earlier displacements.
pub fn intrinsic_envelope(word: &[XGen], delta: &[f64], m: usize, bits: u32) -> f64 {
    let mut v = origin(m, bits);
    let mut total = 0.0;
    for (g, &d) in word.iter().zip(delta).rev() {
        v = apply_rows(&rows_of(g, m, bits), &v, bits);
        let r = radius(&v, bits).1;
        let half = 0.5 * d;
        total += match g {
            // sinh(disp/2) = cosh(rho) sinh(delta/2), rho = distance from the boost axis <= r
            XGen::Boost { .. } => 2.0 * (r.cosh() * half.sinh()).asinh(),
            // sinh(disp/2) = sinh(rho) sin(delta/2), rho = distance from the fixed set <= r
            XGen::Rot { .. } => 2.0 * (r.sinh() * half.sin().abs()).asinh(),
        };
    }
    total * (1.0 + 1e-12)
}
