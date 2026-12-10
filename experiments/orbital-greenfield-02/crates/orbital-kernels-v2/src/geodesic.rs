//! Stream D: Native spherical logarithmic vs angle-matched projected Euclidean feedback.

pub fn normalize_f64_vec(v: &[f64]) -> Vec<f64> {
    let n = v.iter().map(|&x| x * x).sum::<f64>().sqrt();
    if !n.is_finite() || n <= 1e-12 {
        let mut z = vec![0.0_f64; v.len().max(1)];
        z[0] = 1.0;
        return z;
    }
    let inv = n.recip();
    v.iter().map(|&x| x * inv).collect()
}

/// Spherical log map `log_q(a) = (theta / sin(theta)) * (a - (q . a) q)` with antipodal clipping guard.
pub fn spherical_log_map(q: &[f64], a: &[f64], max_theta_rad: f64) -> Vec<f64> {
    let dim = q.len().min(a.len());
    let dot: f64 = q.iter().zip(a.iter()).map(|(&x, &y)| x * y).sum();
    let cos_t = dot.clamp(-1.0, 1.0);
    let theta = cos_t.acos().min(max_theta_rad);
    let mut tangent = vec![0.0_f64; dim];
    let mut tang_sq = 0.0_f64;
    for i in 0..dim {
        let t = a[i] - cos_t * q[i];
        tangent[i] = t;
        tang_sq += t * t;
    }
    let tang_norm = tang_sq.sqrt();
    if tang_norm <= 1e-12 || theta <= 1e-12 {
        return vec![0.0_f64; dim];
    }
    let scale = theta / tang_norm;
    tangent.iter().map(|&v| v * scale).collect()
}

/// Exponential map on the unit sphere `exp_q(alpha * u_hat) = cos(alpha) q + sin(alpha) u_hat`.
pub fn spherical_exp_step(q: &[f64], dir_tangent: &[f64], alpha_rad: f64) -> Vec<f32> {
    let dim = q.len().min(dir_tangent.len());
    let dot_q: f64 = q.iter().zip(dir_tangent.iter()).map(|(&x, &y)| x * y).sum();
    let mut ortho: Vec<f64> = (0..dim).map(|i| dir_tangent[i] - dot_q * q[i]).collect();
    let norm = ortho.iter().map(|&x| x * x).sum::<f64>().sqrt();
    if norm <= 1e-12 || alpha_rad.abs() <= 1e-12 {
        return q.iter().map(|&v| v as f32).collect();
    }
    let inv = norm.recip();
    for x in &mut ortho {
        *x *= inv;
    }
    let c = alpha_rad.cos();
    let s = alpha_rad.sin();
    (0..dim).map(|i| (c * q[i] + s * ortho[i]) as f32).collect()
}
