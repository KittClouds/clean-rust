//! Dimension-general hyperboloid / Poincare primitives at unit curvature.
//! Curvature -c is obtained by building with tau = sqrt(c) * length and dividing distances by sqrt(c).

/// A point in polar form about a frame origin: geodesic radius and unit direction.
#[derive(Clone, Debug)]
pub struct Polar {
    pub a: f64,
    pub n: Vec<f64>,
}

fn ln_sinh(a: f64) -> f64 {
    if a > 20.0 {
        a - std::f64::consts::LN_2
    } else {
        a.sinh().ln()
    }
}

/// d = 2 asinh sqrt( sinh^2((a-b)/2) + sinh a sinh b |n - m|^2 / 4 ): no subtraction of nearly equal
/// cosh values. Large radii are handled in the log domain, so depth cannot overflow it.
pub fn polar_distance(x: &Polar, y: &Polar) -> f64 {
    let chord: f64 = x.n.iter().zip(&y.n).map(|(p, q)| (p - q) * (p - q)).sum();
    if x.a.max(y.a) < 300.0 {
        let s = ((x.a - y.a) * 0.5).sinh();
        return 2.0 * (s * s + x.a.sinh() * y.a.sinh() * chord * 0.25).sqrt().asinh();
    }
    let radial = 2.0 * ln_sinh((x.a - y.a).abs() * 0.5);
    let angular = ln_sinh(x.a) + ln_sinh(y.a) + (chord * 0.25).ln();
    let (hi, lo) = if radial > angular { (radial, angular) } else { (angular, radial) };
    if hi == f64::NEG_INFINITY {
        return 0.0;
    }
    let ln_x = hi + (lo - hi).exp().ln_1p();
    if ln_x > 40.0 {
        ln_x + 2.0 * std::f64::consts::LN_2
    } else {
        2.0 * (ln_x * 0.5).exp().asinh()
    }
}

/// Apply one edge isometry to a hyperboloid vector `v = (v0, v1..vn)`, mapping child-frame
/// coordinates into parent-frame coordinates: boost by `tau` along e1, then the Householder
/// reflection that takes e1 to `dir`. In the child frame the parent lies along -e1.
pub fn apply_edge(v: &mut [f64], dir: &[f64], tau: f64) {
    let (ch, sh) = (tau.cosh(), tau.sinh());
    let (t, x) = (v[0], v[1]);
    v[0] = ch * t + sh * x;
    v[1] = sh * t + ch * x;
    // w = e1 - dir; reflection I - 2 w w^T / |w|^2.
    let mut ww = 0.0;
    let mut wv = 0.0;
    for (i, &d) in dir.iter().enumerate() {
        let w = if i == 0 { 1.0 - d } else { -d };
        ww += w * w;
        wv += w * v[i + 1];
    }
    if ww > 1e-30 {
        let k = 2.0 * wv / ww;
        for (i, &d) in dir.iter().enumerate() {
            let w = if i == 0 { 1.0 - d } else { -d };
            v[i + 1] -= k * w;
        }
    }
}

/// Polar form of `v * exp(log_scale)`.
pub fn polar_scaled(v: &[f64], log_scale: f64) -> Polar {
    let mut p = polar(v);
    if log_scale > 0.0 {
        let r = v[1..].iter().map(|x| x * x).sum::<f64>().sqrt();
        p.a = log_scale + r.ln() + std::f64::consts::LN_2;
    }
    p
}

pub fn polar(v: &[f64]) -> Polar {
    let r = v[1..].iter().map(|x| x * x).sum::<f64>().sqrt();
    if r == 0.0 {
        let mut n = vec![0.0; v.len() - 1];
        n[0] = 1.0;
        return Polar { a: 0.0, n };
    }
    Polar { a: r.asinh(), n: v[1..].iter().map(|x| x / r).collect() }
}

/// Poincare coordinates of a polar point.
pub fn to_poincare(p: &Polar) -> Vec<f64> {
    let t = (p.a * 0.5).tanh();
    p.n.iter().map(|x| x * t).collect()
}

/// Spatial hyperboloid coordinates of a polar point (time is recomputed as sqrt(1+|x|^2)).
pub fn to_lorentz(p: &Polar) -> Vec<f64> {
    let s = p.a.sinh();
    p.n.iter().map(|x| x * s).collect()
}

pub fn poincare_distance_f64(u: &[f64], v: &[f64]) -> f64 {
    let (mut du, mut uu, mut vv) = (0.0, 0.0, 0.0);
    for (a, b) in u.iter().zip(v) {
        du += (a - b) * (a - b);
        uu += a * a;
        vv += b * b;
    }
    let den: f64 = (1.0 - uu) * (1.0 - vv);
    if !(1.0 - uu > 0.0 && 1.0 - vv > 0.0) {
        return f64::INFINITY;
    }
    2.0 * (du / den).sqrt().asinh()
}

pub fn poincare_distance_f32(u: &[f32], v: &[f32]) -> f32 {
    let (mut du, mut uu, mut vv) = (0.0_f32, 0.0_f32, 0.0_f32);
    for (a, b) in u.iter().zip(v) {
        du += (a - b) * (a - b);
        uu += a * a;
        vv += b * b;
    }
    if !(1.0 - uu > 0.0 && 1.0 - vv > 0.0) {
        return f32::INFINITY;
    }
    2.0 * (du / ((1.0 - uu) * (1.0 - vv))).sqrt().asinh()
}

/// acosh(-<x,y>_L) from spatial coordinates: the textbook hyperboloid formula, kept to expose its cancellation.
pub fn lorentz_distance_f64(x: &[f64], y: &[f64]) -> f64 {
    let xx: f64 = x.iter().map(|v| v * v).sum();
    let yy: f64 = y.iter().map(|v| v * v).sum();
    let xy: f64 = x.iter().zip(y).map(|(a, b)| a * b).sum();
    ((1.0 + xx).sqrt() * (1.0 + yy).sqrt() - xy).max(1.0).acosh()
}

pub fn lorentz_distance_f32(x: &[f32], y: &[f32]) -> f32 {
    let xx: f32 = x.iter().map(|v| v * v).sum();
    let yy: f32 = y.iter().map(|v| v * v).sum();
    let xy: f32 = x.iter().zip(y).map(|(a, b)| a * b).sum();
    ((1.0 + xx).sqrt() * (1.0 + yy).sqrt() - xy).max(1.0).acosh()
}

pub fn angle(a: &[f64], b: &[f64]) -> f64 {
    // atan2 of |a-b| and |a+b| stays accurate for nearly (anti)parallel unit vectors.
    let d: f64 = a.iter().zip(b).map(|(x, y)| (x - y) * (x - y)).sum::<f64>().sqrt();
    let s: f64 = a.iter().zip(b).map(|(x, y)| (x + y) * (x + y)).sum::<f64>().sqrt();
    2.0 * d.atan2(s)
}
