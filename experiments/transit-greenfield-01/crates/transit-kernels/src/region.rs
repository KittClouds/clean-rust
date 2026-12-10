//! Spherical cap + local subspace split upper-bound descriptors (with FP16 compact storage support).

#[derive(Debug, Clone)]
pub struct RegionDescriptorF32 {
    pub dim: usize,
    pub rank: usize,
    pub mu: Vec<f32>,         // unit centroid (dim)
    pub r_cap_sin: f32,       // sin(theta_max)
    pub r_cap_cos: f32,       // cos(theta_max)
    pub mean_v: Vec<f32>,     // unnormalized Euclidean mean (dim)
    pub basis: Vec<f32>,      // rank x dim orthonormal rows V_k
    pub rho_in_max: f32,      // max ||V_k (x - mean_v)||
    pub rho_perp_max: f32,    // max ||(I - V_k^T V_k)(x - mean_v)||
    pub item_indices: Vec<usize>,
}

impl RegionDescriptorF32 {
    pub fn build(vecs: &[f32], dim: usize, basis_vk: &[f32], rank: usize, item_indices: Vec<usize>) -> Self {
        let n = vecs.len() / dim;
        assert!(n > 0);
        let mut mean_v = vec![0.0_f64; dim];
        for r in 0..n {
            let row = &vecs[r * dim..(r + 1) * dim];
            for j in 0..dim {
                mean_v[j] += row[j] as f64;
            }
        }
        for v in &mut mean_v {
            *v /= n as f64;
        }
        let mnorm = mean_v.iter().map(|v| v * v).sum::<f64>().sqrt().max(1e-12);
        let mu: Vec<f32> = mean_v.iter().map(|v| (*v / mnorm) as f32).collect();
        let mean_f32: Vec<f32> = mean_v.iter().map(|v| *v as f32).collect();

        let mut min_dot = 1.0_f64;
        let mut max_in_sq = 0.0_f64;
        let mut max_perp_sq = 0.0_f64;

        for r in 0..n {
            let row = &vecs[r * dim..(r + 1) * dim];
            let mut dot = 0.0_f64;
            let mut xc_norm_sq = 0.0_f64;
            for j in 0..dim {
                dot += (row[j] as f64) * (mu[j] as f64);
                let dj = (row[j] as f64) - mean_v[j];
                xc_norm_sq += dj * dj;
            }
            if dot < min_dot {
                min_dot = dot;
            }
            let mut in_sq = 0.0_f64;
            for k in 0..rank {
                let bk = &basis_vk[k * dim..(k + 1) * dim];
                let mut proj = 0.0_f64;
                for j in 0..dim {
                    proj += (bk[j] as f64) * ((row[j] as f64) - mean_v[j]);
                }
                in_sq += proj * proj;
            }
            let perp_sq = (xc_norm_sq - in_sq).max(0.0);
            if in_sq > max_in_sq {
                max_in_sq = in_sq;
            }
            if perp_sq > max_perp_sq {
                max_perp_sq = perp_sq;
            }
        }

        let r_cap_cos = min_dot.clamp(-1.0, 1.0) as f32;
        let r_cap_sin = (1.0 - (r_cap_cos as f64) * (r_cap_cos as f64)).max(0.0).sqrt() as f32;

        Self {
            dim,
            rank,
            mu,
            r_cap_sin,
            r_cap_cos,
            mean_v: mean_f32,
            basis: basis_vk.to_vec(),
            rho_in_max: (max_in_sq.sqrt() * (1.0 + 1e-6)) as f32,
            rho_perp_max: (max_perp_sq.sqrt() * (1.0 + 1e-6)) as f32,
            item_indices,
        }
    }

    #[inline]
    pub fn upper_bound(&self, q: &[f32]) -> (f32, f32, f32) {
        // Query q assumed unit vector; compute exact U_sphere and U_split!
        let mut q_dot_mu = 0.0_f32;
        let mut q_dot_mean = 0.0_f32;
        for (j, &qj) in q.iter().enumerate().take(self.dim) {
            q_dot_mu += qj * self.mu[j];
            q_dot_mean += qj * self.mean_v[j];
        }
        let sin_q = (1.0 - q_dot_mu * q_dot_mu).max(0.0).sqrt();
        let u_sphere = (q_dot_mu * self.r_cap_cos + sin_q * self.r_cap_sin).min(1.0);

        let mut in_sq = 0.0_f32;
        for k in 0..self.rank {
            let bk = &self.basis[k * self.dim..(k + 1) * self.dim];
            let mut acc = 0.0_f32;
            for j in 0..self.dim {
                acc += q[j] * bk[j];
            }
            in_sq += acc * acc;
        }
        let q_in = in_sq.sqrt();
        let q_perp = (1.0 - in_sq).max(0.0).sqrt();
        let u_split = (q_dot_mean + self.rho_in_max * q_in + self.rho_perp_max * q_perp).min(1.0);
        (u_sphere.min(u_split), u_sphere, u_split)
    }

    pub fn descriptor_bytes_f32(&self) -> usize {
        (self.dim * (2 + self.rank) + 4) * 4
    }

    pub fn descriptor_bytes_f16(&self) -> usize {
        (self.dim * (2 + self.rank)) * 2 + 16
    }
}

#[inline]
pub fn f32_to_f16_bits(val: f32) -> u16 {
    let bits = val.to_bits();
    let sign = ((bits >> 16) & 0x8000) as u16;
    let exp = ((bits >> 23) & 0xff) as i32;
    let mant = bits & 0x7fffff;
    if exp == 255 {
        return sign | 0x7c00 | if mant != 0 { 0x0200 } else { 0 };
    }
    let exp16 = exp - 127 + 15;
    if exp16 >= 31 {
        return sign | 0x7c00;
    }
    if exp16 <= 0 {
        if exp16 < -10 {
            return sign;
        }
        let m = (mant | 0x800000) >> (14 - exp16);
        return sign | (m as u16);
    }
    sign | ((exp16 as u16) << 10) | ((mant >> 13) as u16)
}

#[inline]
pub fn f16_bits_to_f32(h: u16) -> f32 {
    let sign = ((h & 0x8000) as u32) << 16;
    let exp = ((h >> 10) & 0x1f) as u32;
    let mant = (h & 0x03ff) as u32;
    if exp == 0 {
        if mant == 0 {
            return f32::from_bits(sign);
        }
        let mut e = 127_u32 - 14;
        let mut m = mant << 13;
        while (m & 0x0080_0000) == 0 {
            m <<= 1;
            e -= 1;
        }
        m &= 0x007f_ffff;
        return f32::from_bits(sign | (e << 23) | m);
    }
    if exp == 31 {
        return f32::from_bits(sign | (0xff << 23) | (mant << 13));
    }
    let e = exp + (127 - 15);
    f32::from_bits(sign | (e << 23) | (mant << 13))
}

/// Compact FP16 region descriptor with radii calibrated against the exact decoded FP16 anchor/basis
/// (preserving strict upper-bound soundness under FP16 storage compression).
#[derive(Debug, Clone)]
pub struct RegionDescriptorF16 {
    pub dim: usize,
    pub rank: usize,
    pub mu_q: Vec<u16>,
    pub mu_norm: f32,
    pub r_cap_cos: f32,
    pub r_cap_sin: f32,
    pub mean_q: Vec<u16>,
    pub basis_q: Vec<u16>,
    pub rho_in_max: f32,
    pub rho_perp_max: f32,
    pub quant_slack: f32,
    pub item_indices: Vec<usize>,
}

impl RegionDescriptorF16 {
    pub fn from_f32_calibrated(desc: &RegionDescriptorF32, vecs: &[f32]) -> Self {
        let d = desc.dim;
        let n = vecs.len() / d;
        let mu_q: Vec<u16> = desc.mu.iter().map(|&v| f32_to_f16_bits(v)).collect();
        let mean_q: Vec<u16> = desc.mean_v.iter().map(|&v| f32_to_f16_bits(v)).collect();
        let basis_q: Vec<u16> = desc.basis.iter().map(|&v| f32_to_f16_bits(v)).collect();

        // Decode & normalize mu_d; orthonormalize decoded basis rows by Gram-Schmidt so projection is exact!
        let mut mu_d: Vec<f64> = mu_q.iter().map(|&h| f16_bits_to_f32(h) as f64).collect();
        let mu_norm = mu_d.iter().map(|v| v * v).sum::<f64>().sqrt().max(1e-12);
        for v in &mut mu_d {
            *v /= mu_norm;
        }
        let mean_d: Vec<f64> = mean_q.iter().map(|&h| f16_bits_to_f32(h) as f64).collect();
        let basis_d: Vec<f64> = basis_q.iter().map(|&h| f16_bits_to_f32(h) as f64).collect();
        let mut ortho = vec![0.0_f64; desc.rank * d];
        for k in 0..desc.rank {
            ortho[k * d..(k + 1) * d].copy_from_slice(&basis_d[k * d..(k + 1) * d]);
            for prev in 0..k {
                let mut dot = 0.0;
                for j in 0..d {
                    dot += ortho[k * d + j] * ortho[prev * d + j];
                }
                for j in 0..d {
                    ortho[k * d + j] -= dot * ortho[prev * d + j];
                }
            }
            let nrm = ortho[k * d..(k + 1) * d].iter().map(|v| v * v).sum::<f64>().sqrt().max(1e-12);
            for j in 0..d {
                ortho[k * d + j] /= nrm;
            }
        }
        let mut diff_sq = 0.0;
        for (a, b) in basis_d.iter().zip(ortho.iter()) {
            diff_sq += (a - b) * (a - b);
        }
        let frame_slack = diff_sq.sqrt();
        let mut min_dot = 1.0_f64;
        let mut max_in_sq = 0.0_f64;
        let mut max_perp_sq = 0.0_f64;
        for r in 0..n {
            let row = &vecs[r * d..(r + 1) * d];
            let mut dot = 0.0;
            let mut xc_norm_sq = 0.0;
            for j in 0..d {
                dot += (row[j] as f64) * mu_d[j];
                let dj = (row[j] as f64) - mean_d[j];
                xc_norm_sq += dj * dj;
            }
            if dot < min_dot {
                min_dot = dot;
            }
            let mut in_sq = 0.0;
            for k in 0..desc.rank {
                let mut p = 0.0;
                for j in 0..d {
                    p += ortho[k * d + j] * ((row[j] as f64) - mean_d[j]);
                }
                in_sq += p * p;
            }
            let perp_sq = (xc_norm_sq - in_sq).max(0.0);
            if in_sq > max_in_sq {
                max_in_sq = in_sq;
            }
            if perp_sq > max_perp_sq {
                max_perp_sq = perp_sq;
            }
        }
        let rho_in = max_in_sq.sqrt();
        let rho_perp = max_perp_sq.sqrt();
        let r_cap_cos = min_dot.clamp(-1.0, 1.0) as f32;
        let r_cap_sin = (1.0 - (r_cap_cos as f64) * (r_cap_cos as f64)).max(0.0).sqrt() as f32;
        // Account for: (1) |q_ortho - q_basis_d| <= frame_slack, (2) |sqrt(1-||q_b||^2) - sqrt(1-||q_o||^2)| <= sqrt(2*frame_slack)
        let perp_slack = if frame_slack > 0.0 {
            rho_perp * (2.0 * frame_slack + frame_slack * frame_slack).sqrt()
        } else {
            0.0
        };
        Self {
            dim: d,
            rank: desc.rank,
            mu_q,
            mu_norm: mu_norm as f32,
            r_cap_cos,
            r_cap_sin,
            mean_q,
            basis_q,
            rho_in_max: (rho_in * (1.0 + 1e-5)) as f32,
            rho_perp_max: (rho_perp * (1.0 + 1e-5)) as f32,
            quant_slack: (rho_in * frame_slack + perp_slack + 1e-5) as f32,
            item_indices: desc.item_indices.clone(),
        }
    }

    #[inline]
    pub fn upper_bound(&self, q: &[f32]) -> f32 {
        let mut q_dot_mu = 0.0_f32;
        let mut q_dot_mean = 0.0_f32;
        for (j, &qj) in q.iter().enumerate().take(self.dim) {
            q_dot_mu += qj * f16_bits_to_f32(self.mu_q[j]);
            q_dot_mean += qj * f16_bits_to_f32(self.mean_q[j]);
        }
        q_dot_mu /= self.mu_norm;
        let sin_q = (1.0 - q_dot_mu * q_dot_mu).max(0.0).sqrt();
        let u_sphere = (q_dot_mu * self.r_cap_cos + sin_q * self.r_cap_sin).min(1.0);

        let mut in_sq = 0.0_f32;
        for k in 0..self.rank {
            let bk = &self.basis_q[k * self.dim..(k + 1) * self.dim];
            let mut acc = 0.0_f32;
            for j in 0..self.dim {
                acc += q[j] * f16_bits_to_f32(bk[j]);
            }
            in_sq += acc * acc;
        }
        let q_in = in_sq.min(1.0).sqrt();
        let q_perp = (1.0 - in_sq.min(1.0)).max(0.0).sqrt();
        let u_split = (q_dot_mean + self.rho_in_max * q_in + self.rho_perp_max * q_perp + self.quant_slack).min(1.0);
        u_sphere.min(u_split)
    }

    pub fn byte_len(&self) -> usize {
        (self.mu_q.len() + self.mean_q.len() + self.basis_q.len()) * 2 + 20
    }
}
