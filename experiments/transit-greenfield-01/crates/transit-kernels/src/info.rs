//! Channel-space Fisher information, Woodbury implicit posterior, shared-trunk GLS innovations, and budgeted selection.

use crate::spectral::DenseMap;

/// Dense symmetric positive-definite Cholesky decomposition L L^T = A (lower-triangular row-major).
pub fn cholesky_spd(a: &[f64], n: usize) -> Option<Vec<f64>> {
    let mut l = vec![0.0; n * n];
    for i in 0..n {
        for j in 0..=i {
            let mut sum = a[i * n + j];
            for k in 0..j {
                sum -= l[i * n + k] * l[j * n + k];
            }
            if i == j {
                if sum <= 1e-18 || !sum.is_finite() {
                    return None;
                }
                l[i * n + j] = sum.sqrt();
            } else {
                l[i * n + j] = sum / l[j * n + j];
            }
        }
    }
    Some(l)
}

pub fn solve_cholesky_vec(l: &[f64], n: usize, b: &[f64]) -> Vec<f64> {
    let mut y = vec![0.0; n];
    for i in 0..n {
        let mut s = b[i];
        for k in 0..i {
            s -= l[i * n + k] * y[k];
        }
        y[i] = s / l[i * n + i];
    }
    let mut x = vec![0.0; n];
    for i in (0..n).rev() {
        let mut s = y[i];
        for k in (i + 1)..n {
            s -= l[k * n + i] * x[k];
        }
        x[i] = s / l[i * n + i];
    }
    x
}

pub fn invert_spd_from_chol(l: &[f64], n: usize) -> Vec<f64> {
    let mut inv = vec![0.0; n * n];
    let mut e = vec![0.0; n];
    for col in 0..n {
        e.fill(0.0);
        e[col] = 1.0;
        let x = solve_cholesky_vec(l, n, &e);
        for row in 0..n {
            inv[row * n + col] = x[row];
        }
    }
    inv
}

pub fn logdet_from_chol(l: &[f64], n: usize) -> f64 {
    let mut s = 0.0;
    for i in 0..n {
        s += 2.0 * l[i * n + i].ln();
    }
    s
}

/// Implicit Woodbury posterior covariance Sigma_post = (alpha I + U^T Omega^{-1} U)^{-1}
/// evaluated implicitly in channel-sum rank r << d without instantiating d x d where desired,
/// or returning Sigma_post(z) = alpha^{-1} (I - U_tilde^T M^{-1} U_tilde).
#[derive(Debug, Clone)]
pub struct ImplicitPosteriorWoodbury {
    pub dim: usize,
    pub alpha: f64,
    pub whitened_rows: Vec<f64>, // total_r x dim: row i is Omega^{-1/2} Z_i
    pub total_r: usize,
}

impl ImplicitPosteriorWoodbury {
    pub fn new(dim: usize, alpha: f64, whitened_rows: Vec<f64>) -> Self {
        let total_r = whitened_rows.len().checked_div(dim).unwrap_or(0);
        Self { dim, alpha, whitened_rows, total_r }
    }

    /// Dual matrix K = alpha * I_r + U U^T (r x r) and its inverse M_inv (r x r).
    pub fn dual_matrix(&self) -> (Vec<f64>, Vec<f64>, f64) {
        let r = self.total_r;
        let mut k = vec![0.0; r * r];
        for i in 0..r {
            let ri = &self.whitened_rows[i * self.dim..(i + 1) * self.dim];
            for j in 0..=i {
                let rj = &self.whitened_rows[j * self.dim..(j + 1) * self.dim];
                let mut dot = 0.0;
                for t in 0..self.dim {
                    dot += ri[t] * rj[t];
                }
                k[i * r + j] = dot;
                k[j * r + i] = dot;
            }
            k[i * r + i] += self.alpha;
        }
        //Wait: posterior formula: (alpha I + U^T U)^{-1} = alpha^{-1}(I - U^T (alpha I_r + U U^T)^{-1} U)
        let chol = cholesky_spd(&k, r).expect("Woodbury dual SPD");
        let inv = invert_spd_from_chol(&chol, r);
        // log det(I + alpha^{-1} U^T U) = log det(I_r + alpha^{-1} U U^T) = log det(K) - r ln(alpha)
        let ld_gain = 0.5 * (logdet_from_chol(&chol, r) - (r as f64) * self.alpha.ln());
        (k, inv, ld_gain)
    }

    /// Posterior variance of linear functional l^T x: v = l^T Sigma_post l
    pub fn functional_variance(&self, l_vec: &[f64], dual_inv: &[f64]) -> f64 {
        assert_eq!(l_vec.len(), self.dim);
        let r = self.total_r;
        let l_norm_sq: f64 = l_vec.iter().map(|v| v * v).sum();
        if r == 0 {
            return l_norm_sq / self.alpha;
        }
        let mut u_l = vec![0.0; r];
        for (i, ul) in u_l.iter_mut().enumerate().take(r) {
            let ri = &self.whitened_rows[i * self.dim..(i + 1) * self.dim];
            let mut dot = 0.0;
            for j in 0..self.dim {
                dot += ri[j] * l_vec[j];
            }
            *ul = dot;
        }
        let mut quad = 0.0;
        for i in 0..r {
            for j in 0..r {
                quad += u_l[i] * dual_inv[i * r + j] * u_l[j];
            }
        }
        (l_norm_sq - quad) / self.alpha
    }

    /// Posterior covariance applied to vector v: Sigma_post v
    pub fn apply_cov(&self, v: &[f64], dual_inv: &[f64]) -> Vec<f64> {
        let r = self.total_r;
        let mut u_v = vec![0.0; r];
        for (i, uv) in u_v.iter_mut().enumerate().take(r) {
            let ri = &self.whitened_rows[i * self.dim..(i + 1) * self.dim];
            let mut dot = 0.0;
            for j in 0..self.dim {
                dot += ri[j] * v[j];
            }
            *uv = dot;
        }
        let mut w = vec![0.0; r];
        for i in 0..r {
            let mut s = 0.0;
            for j in 0..r {
                s += dual_inv[i * r + j] * u_v[j];
            }
            w[i] = s;
        }
        let mut out = v.to_vec();
        for (i, &wi) in w.iter().enumerate().take(r) {
            let ri = &self.whitened_rows[i * self.dim..(i + 1) * self.dim];
            for j in 0..self.dim {
                out[j] -= wi * ri[j];
            }
        }
        let inv_a = 1.0 / self.alpha;
        for x in &mut out {
            *x *= inv_a;
        }
        out
    }
}

/// Exact GLS Fisher information J = H_stack^T Sigma_joint^{-1} H_stack and conditional innovation Fisher!
#[derive(Debug, Clone)]
pub struct ConditionalInnovationGls {
    pub dim: usize,
    pub prior_prec: Vec<f64>, // dim x dim
}

impl ConditionalInnovationGls {
    pub fn isotropic(dim: usize, alpha: f64) -> Self {
        let mut p = vec![0.0; dim * dim];
        for i in 0..dim {
            p[i * dim + i] = alpha;
        }
        Self { dim, prior_prec: p }
    }

    /// Joint Fisher information (prior_prec + H_stack^T Sigma^{-1} H_stack) given full joint noise covariance Sigma (m x m)
    /// and stacked operator H_stack (m x dim).
    pub fn joint_fisher(&self, h_stack: &DenseMap, sigma_noise: &[f64]) -> Option<(Vec<f64>, Vec<f64>)> {
        let m = h_stack.rows;
        assert_eq!(h_stack.cols, self.dim);
        let chol_s = cholesky_spd(sigma_noise, m)?;
        let sigma_inv = invert_spd_from_chol(&chol_s, m);

        // Compute Sigma_inv * H_stack (m x d)
        let mut sih = vec![0.0; m * self.dim];
        for i in 0..m {
            for k in 0..m {
                let sv = sigma_inv[i * m + k];
                for j in 0..self.dim {
                    sih[i * self.dim + j] += sv * h_stack.data[k * self.dim + j];
                }
            }
        }
        // Fisher J = prior_prec + H_stack^T * sih
        let mut j_mat = self.prior_prec.clone();
        for k in 0..m {
            for a in 0..self.dim {
                let ha = h_stack.data[k * self.dim + a];
                for b in 0..self.dim {
                    j_mat[a * self.dim + b] += ha * sih[k * self.dim + b];
                }
            }
        }
        let chol_j = cholesky_spd(&j_mat, self.dim)?;
        let cov_post = invert_spd_from_chol(&chol_j, self.dim);
        Some((j_mat, cov_post))
    }

    /// Mutual information gain I(X; Y) = 0.5 * (log det J_post - log det prior_prec)
    pub fn mutual_info(&self, j_mat: &[f64]) -> Option<f64> {
        let cj = cholesky_spd(j_mat, self.dim)?;
        let cp = cholesky_spd(&self.prior_prec, self.dim)?;
        Some(0.5 * (logdet_from_chol(&cj, self.dim) - logdet_from_chol(&cp, self.dim)))
    }
}

/// Task MSE tr(L Sigma_post L^T) for task matrix L (task_dim x dim).
pub fn task_mse(l_task: &DenseMap, sigma_post: &[f64]) -> f64 {
    let d = l_task.cols;
    let m = l_task.rows;
    let mut mse = 0.0;
    for r in 0..m {
        let row = &l_task.data[r * d..(r + 1) * d];
        for i in 0..d {
            let ri = row[i];
            if ri == 0.0 {
                continue;
            }
            for j in 0..d {
                mse += ri * sigma_post[i * d + j] * row[j];
            }
        }
    }
    mse
}

#[derive(Debug, Clone)]
pub struct CandidateProbe {
    pub id: String,
    pub cost: f64,
    pub fisher_gram: Vec<f64>, // d x d: Z_i^T Omega_i^{-1} Z_i (for independent candidates)
}

/// Greedy selector maximizing either Delta I / cost or Delta MSE_L / cost over independent Fisher blocks.
pub fn greedy_select_budgeted(
    prior_prec: &[f64],
    dim: usize,
    candidates: &[CandidateProbe],
    budget: f64,
    l_task: Option<&DenseMap>,
) -> (Vec<usize>, f64, f64) {
    let mut curr_j = prior_prec.to_vec();
    let mut chosen = Vec::new();
    let mut used_cost = 0.0;
    let mut used_flag = vec![false; candidates.len()];

    let mut curr_chol = cholesky_spd(&curr_j, dim).expect("SPD prior");
    let mut curr_ld = logdet_from_chol(&curr_chol, dim);
    let mut curr_cov = invert_spd_from_chol(&curr_chol, dim);
    let mut curr_mse = l_task.map(|l| task_mse(l, &curr_cov)).unwrap_or(0.0);

    loop {
        let mut best_idx = None;
        let mut best_ratio = 0.0;
        for (idx, c) in candidates.iter().enumerate() {
            if used_flag[idx] || used_cost + c.cost > budget + 1e-12 || c.cost <= 0.0 {
                continue;
            }
            let mut next_j = curr_j.clone();
            for (dst, &src) in next_j.iter_mut().zip(c.fisher_gram.iter()) {
                *dst += src;
            }
            let next_chol = cholesky_spd(&next_j, dim).expect("SPD next J");
            let gain = if let Some(l) = l_task {
                let next_cov = invert_spd_from_chol(&next_chol, dim);
                (curr_mse - task_mse(l, &next_cov)).max(0.0)
            } else {
                0.5 * (logdet_from_chol(&next_chol, dim) - curr_ld).max(0.0)
            };
            let ratio = gain / c.cost;
            if ratio > best_ratio + 1e-15 {
                best_ratio = ratio;
                best_idx = Some(idx);
            }
        }
        let Some(pick) = best_idx else { break };
        used_flag[pick] = true;
        used_cost += candidates[pick].cost;
        for (dst, &src) in curr_j.iter_mut().zip(candidates[pick].fisher_gram.iter()) {
            *dst += src;
        }
        curr_chol = cholesky_spd(&curr_j, dim).expect("SPD updated");
        curr_ld = logdet_from_chol(&curr_chol, dim);
        curr_cov = invert_spd_from_chol(&curr_chol, dim);
        if let Some(l) = l_task {
            curr_mse = task_mse(l, &curr_cov);
        }
        chosen.push(pick);
    }

    let chol_p = cholesky_spd(prior_prec, dim).expect("SPD prior");
    let total_mi = 0.5 * (curr_ld - logdet_from_chol(&chol_p, dim));
    (chosen, total_mi, curr_mse)
}
