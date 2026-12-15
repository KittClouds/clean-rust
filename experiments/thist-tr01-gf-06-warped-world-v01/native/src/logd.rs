//! Stable semantic angle, tagged logarithmic observations and the two analytical warps.
//! These use libm (ln, exp, atan2, asinh); their accuracy is assumed, not certified, and is checked against a
//! high-precision reference by `scripts/ref_independent.py`.

use std::f64::consts::LN_2;

#[derive(Debug, Clone, PartialEq)]
pub enum AngleError {
    NotFinite,
    NotUnit { norm: f64 },
    Dimension,
}

/// theta = 2 atan2(|u - v|, |u + v|) for unit vectors. Inputs off the unit sphere by more than `tol` are
/// refused rather than clamped.
pub fn stable_angle(u: &[f64], v: &[f64], tol: f64) -> Result<f64, AngleError> {
    if u.len() != v.len() {
        return Err(AngleError::Dimension);
    }
    let norm = |x: &[f64]| x.iter().map(|a| a * a).sum::<f64>().sqrt();
    let (nu, nv) = (norm(u), norm(v));
    for n in [nu, nv] {
        if !n.is_finite() {
            return Err(AngleError::NotFinite);
        }
        if (n - 1.0).abs() > tol {
            return Err(AngleError::NotUnit { norm: n });
        }
    }
    if u == v {
        return Ok(0.0);
    }
    let scaled = |sign: f64| {
        let d: Vec<f64> = u.iter().zip(v).map(|(a, b)| a / nu + sign * b / nv).collect();
        let m = d.iter().fold(0.0f64, |a, x| a.max(x.abs()));
        if m == 0.0 {
            0.0
        } else {
            m * d.iter().map(|x| (x / m) * (x / m)).sum::<f64>().sqrt()
        }
    };
    Ok(2.0 * scaled(-1.0).atan2(scaled(1.0)))
}

/// ln sinh(x) for x > 0 given ln x, without overflow or underflow.
pub fn ln_sinh_from_ln(lx: f64) -> f64 {
    if lx < -20.0 {
        return lx; // sinh x = x (1 + x^2/6 + ...), relative term below 1e-17
    }
    let x = lx.exp();
    if x > 1.0 {
        x - LN_2 + (-(-2.0 * x).exp()).ln_1p()
    } else {
        x.sinh().ln()
    }
}

pub fn ln_cosh(x: f64) -> f64 {
    let a = x.abs();
    a - LN_2 + (-2.0 * a).exp().ln_1p()
}

pub fn ln_add(a: f64, b: f64) -> f64 {
    if a == f64::NEG_INFINITY {
        return b;
    }
    if b == f64::NEG_INFINITY {
        return a;
    }
    let (h, l) = if a > b { (a, b) } else { (b, a) };
    h + (l - h).exp().ln_1p()
}

/// Which quantity a number bounds. `LogDistance` = ln D. `HalfAngle` = L = ln sinh^2(D/2).
/// `ExactZero` is a statement about the inputs, never a rounded value.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum LogObs {
    ExactZero,
    LogDistance(f64),
    HalfAngle(f64),
}

/// Half-angle score of the Cosh warp. `ln_db` / `ln_theta` are NEG_INFINITY for exact zeros, so positive
/// separations far below the f64 range are expressible.
pub fn cosh_warp(ln_db: f64, hp: f64, hq: f64, ln_a: f64, ln_theta: f64) -> LogObs {
    if ln_db == f64::NEG_INFINITY && ln_theta == f64::NEG_INFINITY {
        return LogObs::ExactZero;
    }
    let base = if ln_db == f64::NEG_INFINITY { f64::NEG_INFINITY } else { 2.0 * ln_sinh_from_ln(ln_db - LN_2) };
    let fib = if ln_theta == f64::NEG_INFINITY {
        f64::NEG_INFINITY
    } else {
        ln_cosh(hp) + ln_cosh(hq) + 2.0 * ln_sinh_from_ln(ln_a + ln_theta - LN_2)
    };
    LogObs::HalfAngle(ln_add(base, fib))
}

/// Half-angle score of the horospherical warp with weights exp(ln_wp), exp(ln_wq).
pub fn horo_warp(ln_db: f64, ln_wp: f64, ln_wq: f64, ln_theta: f64) -> LogObs {
    if ln_db == f64::NEG_INFINITY && ln_theta == f64::NEG_INFINITY {
        return LogObs::ExactZero;
    }
    let base = if ln_db == f64::NEG_INFINITY { f64::NEG_INFINITY } else { 2.0 * ln_sinh_from_ln(ln_db - LN_2) };
    let fib = if ln_theta == f64::NEG_INFINITY { f64::NEG_INFINITY } else { ln_wp + ln_wq + 2.0 * ln_theta - 2.0 * LN_2 };
    LogObs::HalfAngle(ln_add(base, fib))
}

/// ln D from L = ln sinh^2(D/2).
pub fn ln_distance(l: f64) -> f64 {
    let half = 0.5 * l; // ln sinh(D/2)
    if half < -20.0 {
        return LN_2 + half;
    }
    if half > 20.0 {
        let d = l + 2.0 * (1.0 + (-l).exp()).sqrt().ln_1p();
        return d.ln();
    }
    (2.0 * half.exp().asinh()).ln()
}

/// Correct transport of the half-angle score under D' = a D: H_a(L) = 2 ln sinh(a asinh(e^{L/2})).
pub fn transport_half_angle(l: f64, a: f64) -> f64 {
    let ln_x = ln_distance(l) - LN_2; // ln(D/2)
    2.0 * ln_sinh_from_ln(ln_x + a.ln())
}

/// The additive rule that is valid for ln D but NOT for L (kept as a negative control).
pub fn additive_rule_on_half_angle(l: f64, a: f64) -> f64 {
    l + 2.0 * a.ln()
}
