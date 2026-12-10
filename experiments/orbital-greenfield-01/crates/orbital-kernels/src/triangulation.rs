/// Complex inner product `z^dagger w = (Re, Im)` where `z_j = x_{2j} + i x_{2j+1}`.
#[inline]
pub fn complex_inner_paired(z: &[f32], w: &[f32]) -> (f64, f64) {
    let pairs = z.len().min(w.len()) / 2;
    let mut re = 0.0_f64;
    let mut im = 0.0_f64;
    for j in 0..pairs {
        let zx = z[2 * j] as f64;
        let zy = z[2 * j + 1] as f64;
        let wx = w[2 * j] as f64;
        let wy = w[2 * j + 1] as f64;
        // (zx - i zy)(wx + i wy) = (zx wx + zy wy) + i(zx wy - zy wx)
        re += zx * wx + zy * wy;
        im += zx * wy - zy * wx;
    }
    (re, im)
}

#[inline]
fn cmul(a: (f64, f64), b: (f64, f64)) -> (f64, f64) {
    (a.0 * b.0 - a.1 * b.1, a.0 * b.1 + a.1 * b.0)
}

/// Three-point gauge-invariant Bargmann invariant:
/// `B(q, a, d) = (q^dagger a)(a^dagger d)(d^dagger q)`.
#[inline]
pub fn bargmann_3_paired(q: &[f32], a: &[f32], d: &[f32]) -> (f64, f64) {
    let qa = complex_inner_paired(q, a);
    let ad = complex_inner_paired(a, d);
    let dq = complex_inner_paired(d, q);
    cmul(cmul(qa, ad), dq)
}

/// Sharp analytical upper bound on `|Im B(q, a, d)|`:
/// `rho * sqrt(1 - rho^2) / 2 <= 0.25` where `rho = |q^dagger a|`.
#[inline]
pub fn bargmann_imag_bound(rho: f64) -> f64 {
    let r = rho.clamp(0.0, 1.0);
    0.5 * r * (1.0 - r * r).max(0.0).sqrt()
}

/// Reference-conditioned score:
/// `S(q, a, d) = alpha * |q^dagger d| + beta * Re(e^{-i theta_r} B(q, a, d))`.
#[inline]
pub fn triangulation_score(q: &[f32], a: &[f32], d: &[f32], theta_r: f64, alpha: f64, beta: f64) -> f64 {
    let qd = complex_inner_paired(q, d);
    let mag_qd = qd.0.hypot(qd.1);
    let qa = complex_inner_paired(q, a);
    let ad = complex_inner_paired(a, d);
    let dq = (qd.0, -qd.1);
    let b = cmul(cmul(qa, ad), dq);
    let rot = (theta_r.cos(), -theta_r.sin());
    let oriented = cmul(rot, b).0;
    alpha * mag_qd + beta * oriented
}

/// Exact rank-two compiled reference operator for weighted linear aggregation of `Im B(q, a_j, d)`:
/// `sum_j w_j Im B(q, a_j, d) = Im((v^dagger d)(d^dagger q))` with `v = sum_j w_j (a_j^dagger q) a_j`.
#[derive(Clone, Debug)]
pub struct CompiledReferenceOperator {
    /// Compiled `v` stored as interleaved real/imag pairs `[Re v_0, Im v_0, ...]`.
    pub compiled_v_paired: Vec<f64>,
    pub query_paired: Vec<f32>,
}

impl CompiledReferenceOperator {
    pub fn compile(query_paired: &[f32], weighted_refs: &[(&[f32], f64)]) -> Self {
        let n = query_paired.len();
        let pairs = n / 2;
        let mut acc = vec![0.0_f64; n];
        for (a, w) in weighted_refs {
            // a^dagger q = conj(q^dagger a)
            let qa = complex_inner_paired(query_paired, a);
            let aq = (qa.0, -qa.1);
            for j in 0..pairs {
                let ax = a[2 * j] as f64;
                let ay = a[2 * j + 1] as f64;
                // w * aq * (ax + i ay)
                acc[2 * j] += w * (aq.0 * ax - aq.1 * ay);
                acc[2 * j + 1] += w * (aq.0 * ay + aq.1 * ax);
            }
        }
        Self {
            compiled_v_paired: acc,
            query_paired: query_paired.to_vec(),
        }
    }

    /// Evaluates `sum_j w_j Im B(q, a_j, d)` in O(D) via two inner products.
    #[inline]
    pub fn eval(&self, d: &[f32]) -> f64 {
        let pairs = self.compiled_v_paired.len().min(d.len()) / 2;
        let mut vd_re = 0.0_f64;
        let mut vd_im = 0.0_f64;
        for j in 0..pairs {
            let vx = self.compiled_v_paired[2 * j];
            let vy = self.compiled_v_paired[2 * j + 1];
            let dx = d[2 * j] as f64;
            let dy = d[2 * j + 1] as f64;
            vd_re += vx * dx + vy * dy;
            vd_im += vx * dy - vy * dx;
        }
        let dq = complex_inner_paired(d, &self.query_paired);
        cmul((vd_re, vd_im), dq).1
    }
}
