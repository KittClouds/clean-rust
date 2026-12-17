//! Oriented Lorentz isometries of the unit-curvature hyperboloid H^m in R^{1,m}.
//!
//! A `Frame` is a real (m+1)x(m+1) matrix G with GᵀJG = J, J = diag(-1,1,...,1), G00 > 0.
//! Canonical edges are `B(p) · diag(1, R)` with a Poincaré displacement p (|p| < 1) and R ∈ O(m).
//! Validation here is a numerical contract check with a stated tolerance; it is not a proof.

use std::fmt;

#[derive(Debug, Clone, PartialEq)]
pub enum FrameError {
    Dimension { expected: usize, got: usize },
    NonFinite,
    OutsideBall { norm: f64 },
    NotOrthogonal { residual: f64 },
    NotLorentz { residual: f64 },
    NotFuture { g00: f64 },
}

impl fmt::Display for FrameError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            FrameError::Dimension { expected, got } => write!(f, "dimension: expected {expected}, got {got}"),
            FrameError::NonFinite => write!(f, "non-finite input"),
            FrameError::OutsideBall { norm } => write!(f, "Poincare point outside the unit ball (norm {norm})"),
            FrameError::NotOrthogonal { residual } => write!(f, "rotation not orthogonal (residual {residual:e})"),
            FrameError::NotLorentz { residual } => write!(f, "matrix not Lorentz (relative residual {residual:e})"),
            FrameError::NotFuture { g00 } => write!(f, "time orientation reversed (G00 = {g00})"),
        }
    }
}

/// Tolerance of the relative Lorentz residual accepted by `from_matrix`.
pub const LORENTZ_TOL: f64 = 1e-10;
/// Tolerance of the orthogonality residual accepted for rotations.
pub const ORTHO_TOL: f64 = 1e-12;

#[derive(Clone, Debug, PartialEq)]
pub struct Frame {
    /// Spatial dimension m; the matrix is (m+1)x(m+1), row-major.
    pub m: usize,
    pub g: Vec<f64>,
}

pub fn minkowski(i: usize, m: usize) -> f64 {
    debug_assert!(i <= m);
    if i == 0 { -1.0 } else { 1.0 }
}

pub fn mat_mul(a: &[f64], b: &[f64], n: usize) -> Vec<f64> {
    let mut c = vec![0.0; n * n];
    for i in 0..n {
        for k in 0..n {
            let aik = a[i * n + k];
            if aik == 0.0 {
                continue;
            }
            for j in 0..n {
                c[i * n + j] += aik * b[k * n + j];
            }
        }
    }
    c
}

pub fn norm2(v: &[f64]) -> f64 {
    v.iter().map(|x| x * x).sum::<f64>().sqrt()
}

impl Frame {
    pub fn n(&self) -> usize {
        self.m + 1
    }

    pub fn identity(m: usize) -> Frame {
        let n = m + 1;
        let mut g = vec![0.0; n * n];
        for i in 0..n {
            g[i * n + i] = 1.0;
        }
        Frame { m, g }
    }

    /// Validate an arbitrary matrix as a future-preserving Lorentz isometry.
    pub fn from_matrix(m: usize, g: Vec<f64>) -> Result<Frame, FrameError> {
        let n = m + 1;
        if g.len() != n * n {
            return Err(FrameError::Dimension { expected: n * n, got: g.len() });
        }
        if g.iter().any(|x| !x.is_finite()) {
            return Err(FrameError::NonFinite);
        }
        let f = Frame { m, g };
        if f.g[0] <= 0.0 {
            return Err(FrameError::NotFuture { g00: f.g[0] });
        }
        let r = f.lorentz_residual();
        if r > LORENTZ_TOL {
            return Err(FrameError::NotLorentz { residual: r });
        }
        Ok(f)
    }

    /// Relative residual max|GᵀJG − J| / max(1, max|G|²). Absolute residuals grow with boost size, so the
    /// relative form is used; a small residual is a numerical diagnostic, not an error bound.
    pub fn lorentz_residual(&self) -> f64 {
        let n = self.n();
        let gmax = self.g.iter().fold(0.0_f64, |a, x| a.max(x.abs()));
        let scale = (1.0_f64).max(gmax * gmax);
        let mut worst = 0.0_f64;
        for i in 0..n {
            for j in 0..n {
                let mut s = 0.0;
                for k in 0..n {
                    s += self.g[k * n + i] * minkowski(k, self.m) * self.g[k * n + j];
                }
                let target = if i == j { minkowski(i, self.m) } else { 0.0 };
                worst = worst.max((s - target).abs());
            }
        }
        worst / scale
    }

    /// Canonical boost B(p) for a Poincaré point p with |p| < 1 (unit curvature).
    /// Rapidity τ = 2 artanh|p| along p̂; `B(tanh(τ/2) v̂)` is the boost of rapidity τ along v̂.
    pub fn boost(p: &[f64]) -> Result<Frame, FrameError> {
        let m = p.len();
        if p.iter().any(|x| !x.is_finite()) {
            return Err(FrameError::NonFinite);
        }
        let s2: f64 = p.iter().map(|x| x * x).sum();
        if s2 >= 1.0 {
            return Err(FrameError::OutsideBall { norm: s2.sqrt() });
        }
        let n = m + 1;
        let den = 1.0 - s2;
        let mut g = vec![0.0; n * n];
        g[0] = (1.0 + s2) / den;
        for i in 0..m {
            g[i + 1] = 2.0 * p[i] / den; // G0s
            g[(i + 1) * n] = 2.0 * p[i] / den; // Gs0
            for j in 0..m {
                g[(i + 1) * n + (j + 1)] = (if i == j { 1.0 } else { 0.0 }) + 2.0 * p[i] * p[j] / den;
            }
        }
        Ok(Frame { m, g })
    }

    /// Spatial rotation (block diag(1, R)); R must be orthogonal (row-major m×m).
    pub fn rotation(r: &[f64], m: usize) -> Result<Frame, FrameError> {
        if r.len() != m * m {
            return Err(FrameError::Dimension { expected: m * m, got: r.len() });
        }
        if r.iter().any(|x| !x.is_finite()) {
            return Err(FrameError::NonFinite);
        }
        let mut worst = 0.0_f64;
        for i in 0..m {
            for j in 0..m {
                let s: f64 = (0..m).map(|k| r[i * m + k] * r[j * m + k]).sum();
                let t = if i == j { 1.0 } else { 0.0 };
                worst = worst.max((s - t).abs());
            }
        }
        if worst > ORTHO_TOL {
            return Err(FrameError::NotOrthogonal { residual: worst });
        }
        let n = m + 1;
        let mut g = vec![0.0; n * n];
        g[0] = 1.0;
        for i in 0..m {
            for j in 0..m {
                g[(i + 1) * n + (j + 1)] = r[i * m + j];
            }
        }
        Ok(Frame { m, g })
    }

    /// Canonical edge B(p) · diag(1, R).
    pub fn edge(p: &[f64], r: &[f64]) -> Result<Frame, FrameError> {
        let m = p.len();
        let b = Frame::boost(p)?;
        let rot = Frame::rotation(r, m)?;
        Ok(b.compose(&rot))
    }

    /// Ordered product self · other: `other` acts first on a point.
    pub fn compose(&self, other: &Frame) -> Frame {
        assert_eq!(self.m, other.m, "composition of frames with different dimensions");
        let n = self.n();
        Frame { m: self.m, g: mat_mul(&self.g, &other.g, n) }
    }

    /// Exact inverse for a Lorentz matrix: G⁻¹ = J Gᵀ J.
    pub fn inverse(&self) -> Frame {
        let n = self.n();
        let mut g = vec![0.0; n * n];
        for i in 0..n {
            for j in 0..n {
                g[i * n + j] = minkowski(i, self.m) * self.g[j * n + i] * minkowski(j, self.m);
            }
        }
        Frame { m: self.m, g }
    }

    pub fn apply(&self, x: &[f64]) -> Vec<f64> {
        let n = self.n();
        assert_eq!(x.len(), n);
        (0..n).map(|i| (0..n).map(|j| self.g[i * n + j] * x[j]).sum()).collect()
    }

    /// Determinant by Gaussian elimination with partial pivoting.
    pub fn det(&self) -> f64 {
        let n = self.n();
        let mut a = self.g.clone();
        let mut det = 1.0;
        for c in 0..n {
            let piv = (c..n).max_by(|&i, &j| a[i * n + c].abs().total_cmp(&a[j * n + c].abs())).unwrap();
            if a[piv * n + c] == 0.0 {
                return 0.0;
            }
            if piv != c {
                for k in 0..n {
                    a.swap(c * n + k, piv * n + k);
                }
                det = -det;
            }
            det *= a[c * n + c];
            for r in c + 1..n {
                let f = a[r * n + c] / a[c * n + c];
                for k in c..n {
                    a[r * n + k] -= f * a[c * n + k];
                }
            }
        }
        det
    }

    pub fn is_orientation_preserving(&self) -> bool {
        self.det() > 0.0
    }
}

/// Hyperboloid point → Poincaré ball coordinates (x_s / (1 + x_0)).
pub fn to_poincare(x: &[f64]) -> Vec<f64> {
    x[1..].iter().map(|v| v / (1.0 + x[0])).collect()
}

/// Poincaré ball point → hyperboloid coordinates.
pub fn from_poincare(p: &[f64]) -> Vec<f64> {
    let s2: f64 = p.iter().map(|x| x * x).sum();
    let mut x = Vec::with_capacity(p.len() + 1);
    x.push((1.0 + s2) / (1.0 - s2));
    x.extend(p.iter().map(|v| 2.0 * v / (1.0 - s2)));
    x
}

/// Distance from the origin of a hyperboloid point: d = asinh(|x_s|), no subtraction of nearly equal terms.
pub fn dist_origin(x: &[f64]) -> f64 {
    norm2(&x[1..]).asinh()
}

/// Stable polar distance between two hyperboloid points (GF02 formula, transcribed):
/// d = 2 asinh sqrt( sinh²((a−b)/2) + sinh a sinh b |n−m|²/4 ), a/b radii about the origin.
pub fn stable_distance(x: &[f64], y: &[f64]) -> f64 {
    let a = dist_origin(x);
    let b = dist_origin(y);
    let nx: Vec<f64> = x[1..].iter().map(|v| v / norm2(&x[1..]).max(f64::MIN_POSITIVE)).collect();
    let ny: Vec<f64> = y[1..].iter().map(|v| v / norm2(&y[1..]).max(f64::MIN_POSITIVE)).collect();
    if a == 0.0 && b == 0.0 {
        return 0.0;
    }
    let chord: f64 = nx.iter().zip(&ny).map(|(p, q)| (p - q) * (p - q)).sum();
    let s = ((a - b) * 0.5).sinh();
    2.0 * (s * s + a.sinh() * b.sinh() * chord * 0.25).sqrt().asinh()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn boost_matches_rapidity() {
        // B(tanh(τ/2) e1) has G00 = cosh τ, G01 = sinh τ.
        let tau = 0.7_f64;
        let p = vec![(tau * 0.5).tanh(), 0.0];
        let b = Frame::boost(&p).unwrap();
        assert!((b.g[0] - tau.cosh()).abs() < 1e-14);
        assert!((b.g[1] - tau.sinh()).abs() < 1e-14);
        assert!(b.lorentz_residual() < 1e-14);
    }

    #[test]
    fn inverse_is_exact_group_inverse() {
        let p = vec![0.3, -0.2, 0.1];
        let r = vec![0.0, 1.0, 0.0, -1.0, 0.0, 0.0, 0.0, 0.0, 1.0];
        let g = Frame::edge(&p, &r).unwrap();
        let id = g.compose(&g.inverse());
        for (k, v) in id.g.iter().enumerate() {
            let want = if k / id.n() == k % id.n() { 1.0 } else { 0.0 };
            assert!((v - want).abs() < 1e-13, "entry {k}");
        }
    }

    #[test]
    fn refusals() {
        assert_eq!(Frame::boost(&[1.0, 0.0]).unwrap_err(), FrameError::OutsideBall { norm: 1.0 });
        assert!(matches!(Frame::boost(&[f64::NAN, 0.0]), Err(FrameError::NonFinite)));
        assert!(matches!(Frame::rotation(&[2.0, 0.0, 0.0, 1.0], 2), Err(FrameError::NotOrthogonal { .. })));
        assert!(matches!(Frame::from_matrix(1, vec![-1.0, 0.0, 0.0, -1.0]), Err(FrameError::NotFuture { .. })));
        assert!(matches!(Frame::from_matrix(2, vec![1.0; 4]), Err(FrameError::Dimension { .. })));
    }

    #[test]
    fn orientation_is_detected() {
        let refl = vec![-1.0, 0.0, 0.0, 1.0]; // diag(-1,1): det -1 on the spatial block
        let r = Frame::rotation(&refl, 2).unwrap();
        assert!(!r.is_orientation_preserving());
        assert!(Frame::identity(2).is_orientation_preserving());
    }
}

impl Frame {
    /// out = G · x, without allocation.
    pub fn apply_into(&self, x: &[f64], out: &mut [f64]) {
        let n = self.n();
        for i in 0..n {
            let row = &self.g[i * n..(i + 1) * n];
            out[i] = row.iter().zip(x).map(|(a, b)| a * b).sum();
        }
    }

    /// out = G⁻¹ · x = J Gᵀ J x, without allocation and without forming the inverse matrix.
    pub fn apply_inverse_into(&self, x: &[f64], out: &mut [f64]) {
        let n = self.n();
        for i in 0..n {
            let mut s = 0.0;
            for j in 0..n {
                s += self.g[j * n + i] * minkowski(j, self.m) * x[j];
            }
            out[i] = minkowski(i, self.m) * s;
        }
    }
}

/// Max-scaled Euclidean norm. Unlike `norm2` it does not square large entries, so it is finite for every
/// finite input whose norm is finite. `norm2` overflows once the entries exceed about 1.3e154.
pub fn norm2_scaled(v: &[f64]) -> f64 {
    // f64::max ignores NaN, so NaN entries must be rejected explicitly before the fold; otherwise a NaN
    // vector would silently report a zero norm.
    if v.iter().any(|x| x.is_nan()) {
        return f64::NAN;
    }
    if v.iter().any(|x| x.is_infinite()) {
        return f64::INFINITY;
    }
    let mx = v.iter().fold(0.0_f64, |a, x| a.max(x.abs()));
    if mx == 0.0 {
        return 0.0;
    }
    mx * v.iter().map(|x| (x / mx) * (x / mx)).sum::<f64>().sqrt()
}

/// asinh of the scaled spatial norm: the distance from the origin, with no overflow for large distances.
pub fn dist_origin_scaled(x: &[f64]) -> f64 {
    norm2_scaled(&x[1..]).asinh()
}
