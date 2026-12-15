//! Stream D: Empirical channel residual covariance & conditional GLS innovation selector.

use transit_kernels::info::{cholesky_spd, invert_spd_from_chol, logdet_from_chol, task_mse};
use transit_kernels::spectral::DenseMap;

#[derive(Debug, Clone)]
pub struct ResidualCovarianceModel {
    pub total_dim: usize,
    pub shrinkage: f64,
    pub noise_floor: f64,
    pub cov_joint: Vec<f64>, // total_dim x total_dim SPD matrix across all candidates stacked
}

impl ResidualCovarianceModel {
    /// Fit shrinkage + PSD-floored sample covariance over (n_samples x total_dim) stacked out-of-fold residuals.
    pub fn fit_shrinkage(residuals_flat: &[f64], n_samples: usize, total_dim: usize, shrinkage: f64, noise_floor: f64) -> Self {
        assert!(n_samples > 0);
        let mut cov = vec![0.0_f64; total_dim * total_dim];
        let inv_n = (n_samples as f64).recip();
        for s in 0..n_samples {
            let row = &residuals_flat[s * total_dim..(s + 1) * total_dim];
            for i in 0..total_dim {
                let ri = row[i];
                for j in 0..=i {
                    cov[i * total_dim + j] += ri * row[j];
                }
            }
        }
        for i in 0..total_dim {
            for j in 0..=i {
                cov[i * total_dim + j] *= inv_n;
                cov[j * total_dim + i] = cov[i * total_dim + j];
            }
        }
        // Linear shrinkage toward diagonal target + additive PSD floor
        let lam = shrinkage.clamp(0.0, 1.0);
        for i in 0..total_dim {
            for j in 0..total_dim {
                if i != j {
                    cov[i * total_dim + j] *= 1.0 - lam;
                }
            }
            cov[i * total_dim + i] = (1.0 - lam) * cov[i * total_dim + i] + lam * cov[i * total_dim + i] + noise_floor;
        }
        Self { total_dim, shrinkage: lam, noise_floor, cov_joint: cov }
    }

    pub fn block(&self, rows: &[usize], cols: &[usize]) -> Vec<f64> {
        let mut out = vec![0.0_f64; rows.len() * cols.len()];
        for (i, &ri) in rows.iter().enumerate() {
            for (j, &cj) in cols.iter().enumerate() {
                out[i * cols.len() + j] = self.cov_joint[ri * self.total_dim + cj];
            }
        }
        out
    }
}

#[derive(Debug, Clone)]
pub struct CandidateObs {
    pub id: String,
    pub cost: f64,
    pub h_mat: DenseMap,     // m_i x state_dim
    pub slice_coords: Vec<usize>, // indices in joint ResidualCovarianceModel
}

#[derive(Debug, Clone)]
pub struct GlsSelectionResult {
    pub chosen_indices: Vec<usize>,
    pub total_cost: f64,
    pub posterior_prec: Vec<f64>,
    pub posterior_cov: Vec<f64>,
    pub total_mi: f64,
    pub predicted_task_mse: f64,
}

/// Conditional innovation selector (Pass III / Transit II Eq. 11):
/// At each greedy step given active observation coordinates S, compute
///   B = R_{nS} R_{SS}^{-1},
///   H'_n = H_n - B H_S,
///   R'_n = R_{nn} - B R_{Sn},
///   Z'_n = (R'_n)^{-1/2} H'_n,
///   S_n = I + Z'_n Sigma Z'_n^T,
///   Delta I_n = 0.5 * logdet(S_n),
///   Delta MSE_{L,n} = tr(L Sigma Z'_n^T S_n^{-1} Z'_n Sigma L^T).
pub fn conditional_gls_select(
    state_dim: usize,
    prior_prec: &[f64],
    cov_model: &ResidualCovarianceModel,
    candidates: &[CandidateObs],
    budget: f64,
    l_task: Option<&DenseMap>,
    rank_by_task_mse: bool,
) -> GlsSelectionResult {
    let p_chol = cholesky_spd(prior_prec, state_dim).expect("SPD prior precision");
    let p_ld = logdet_from_chol(&p_chol, state_dim);
    let mut curr_prec = prior_prec.to_vec();
    let mut curr_cov = invert_spd_from_chol(&p_chol, state_dim);
    let mut curr_ld = p_ld;

    let mut chosen = Vec::new();
    let mut used_cost = 0.0;
    let mut active_coords: Vec<usize> = Vec::new();
    let mut active_h_rows: Vec<f64> = Vec::new(); // |S| x state_dim

    let mut used_flag = vec![false; candidates.len()];

    loop {
        let m_s = active_coords.len();
        let r_ss_inv = if m_s > 0 {
            let r_ss = cov_model.block(&active_coords, &active_coords);
            let chol_ss = cholesky_spd(&r_ss, m_s).expect("active R_SS SPD");
            invert_spd_from_chol(&chol_ss, m_s)
        } else {
            Vec::new()
        };

        let mut best_pick = None;
        let mut best_ratio = 0.0;

        for (idx, cand) in candidates.iter().enumerate() {
            if used_flag[idx] || used_cost + cand.cost > budget + 1e-12 || cand.cost <= 0.0 {
                continue;
            }
            let m_n = cand.slice_coords.len();
            assert_eq!(cand.h_mat.rows, m_n);
            assert_eq!(cand.h_mat.cols, state_dim);

            let (h_prime, r_prime) = conditional_innovation(
                state_dim,
                &cand.h_mat.data,
                &cand.slice_coords,
                cov_model,
                &active_coords,
                &active_h_rows,
                &r_ss_inv,
            );

            // Cholesky of R'_n + tiny floor safeguard in case of exact duplicate observation (zero conditional variance)
            let Some((z_prime, _r_inv)) = whiten_conditional(&h_prime, &r_prime, m_n, state_dim) else {
                // Exact duplicate or zero conditional innovation covariance -> zero info gain
                continue;
            };

            // S_n = I_{m_n} + Z'_n * curr_cov * Z'_n^T (m_n x m_n)
            let mut z_sig = vec![0.0_f64; m_n * state_dim];
            for i in 0..m_n {
                for j in 0..state_dim {
                    let mut s = 0.0;
                    for k in 0..state_dim {
                        s += z_prime[i * state_dim + k] * curr_cov[k * state_dim + j];
                    }
                    z_sig[i * state_dim + j] = s;
                }
            }
            let mut s_mat = vec![0.0_f64; m_n * m_n];
            for i in 0..m_n {
                s_mat[i * m_n + i] = 1.0;
                for j in 0..=i {
                    let dot: f64 = (0..state_dim).map(|k| z_sig[i * state_dim + k] * z_prime[j * state_dim + k]).sum();
                    s_mat[i * m_n + j] += dot;
                    if i != j {
                        s_mat[j * m_n + i] += dot;
                    }
                }
            }
            let s_chol = cholesky_spd(&s_mat, m_n).expect("S_n SPD");
            let gain = if rank_by_task_mse {
                let l = l_task.expect("task matrix required for Delta MSE_L");
                let s_inv = invert_spd_from_chol(&s_chol, m_n);
                // Delta MSE_L = tr((L Sigma Z'^T) * S^{-1} * (L Sigma Z'^T)^T) = || S^{-1/2} Z' Sigma L^T ||_F^2
                let mut l_sig_zt = vec![0.0_f64; l.rows * m_n];
                for r in 0..l.rows {
                    let lr = &l.data[r * state_dim..(r + 1) * state_dim];
                    for i in 0..m_n {
                        let dot: f64 = lr.iter().zip(z_sig[i * state_dim..(i + 1) * state_dim].iter()).map(|(&a, &b)| a * b).sum();
                        l_sig_zt[r * m_n + i] = dot;
                    }
                }
                let mut tr = 0.0;
                for r in 0..l.rows {
                    let row = &l_sig_zt[r * m_n..(r + 1) * m_n];
                    for a in 0..m_n {
                        for b in 0..m_n {
                            tr += row[a] * s_inv[a * m_n + b] * row[b];
                        }
                    }
                }
                tr.max(0.0)
            } else {
                0.5 * logdet_from_chol(&s_chol, m_n).max(0.0)
            };

            let ratio = gain / cand.cost;
            if ratio > best_ratio + 1e-14 {
                best_ratio = ratio;
                best_pick = Some((idx, z_prime));
            }
        }

        let Some((pick, z_pick)) = best_pick else { break };
        used_flag[pick] = true;
        chosen.push(pick);
        used_cost += candidates[pick].cost;
        let m_p = candidates[pick].slice_coords.len();
        // Exact Bayes/GLS update: prec_next = prec + Z'_pick^T * Z'_pick
        for a in 0..state_dim {
            for b in 0..=a {
                let add: f64 = (0..m_p).map(|k| z_pick[k * state_dim + a] * z_pick[k * state_dim + b]).sum();
                curr_prec[a * state_dim + b] += add;
                if a != b {
                    curr_prec[b * state_dim + a] += add;
                }
            }
        }
        let chol_p = cholesky_spd(&curr_prec, state_dim).expect("updated prec SPD");
        curr_cov = invert_spd_from_chol(&chol_p, state_dim);
        curr_ld = logdet_from_chol(&chol_p, state_dim);

        active_coords.extend_from_slice(&candidates[pick].slice_coords);
        active_h_rows.extend_from_slice(&candidates[pick].h_mat.data);
    }

    let pred_mse = l_task.map(|l| task_mse(l, &curr_cov)).unwrap_or(0.0);
    GlsSelectionResult {
        chosen_indices: chosen,
        total_cost: used_cost,
        posterior_prec: curr_prec,
        posterior_cov: curr_cov,
        total_mi: 0.5 * (curr_ld - p_ld),
        predicted_task_mse: pred_mse,
    }
}

fn conditional_innovation(
    state_dim: usize,
    h_n: &[f64],
    n_coords: &[usize],
    cov_model: &ResidualCovarianceModel,
    s_coords: &[usize],
    h_s: &[f64],
    r_ss_inv: &[f64],
) -> (Vec<f64>, Vec<f64>) {
    let m_n = n_coords.len();
    let m_s = s_coords.len();
    let r_nn = cov_model.block(n_coords, n_coords);
    if m_s == 0 {
        return (h_n.to_vec(), r_nn);
    }
    let r_ns = cov_model.block(n_coords, s_coords); // m_n x m_s
    let r_sn = cov_model.block(s_coords, n_coords); // m_s x m_n

    // B = R_nS * R_SS^{-1} (m_n x m_s)
    let mut b_mat = vec![0.0_f64; m_n * m_s];
    for i in 0..m_n {
        for j in 0..m_s {
            let mut s = 0.0;
            for k in 0..m_s {
                s += r_ns[i * m_s + k] * r_ss_inv[k * m_s + j];
            }
            b_mat[i * m_s + j] = s;
        }
    }

    // H'_n = H_n - B * H_S (m_n x state_dim)
    let mut h_prime = h_n.to_vec();
    for i in 0..m_n {
        for j in 0..state_dim {
            let mut s = 0.0;
            for k in 0..m_s {
                s += b_mat[i * m_s + k] * h_s[k * state_dim + j];
            }
            h_prime[i * state_dim + j] -= s;
        }
    }

    // R'_n = R_nn - B * R_Sn (m_n x m_n)
    let mut r_prime = r_nn;
    for i in 0..m_n {
        for j in 0..m_n {
            let mut s = 0.0;
            for k in 0..m_s {
                s += b_mat[i * m_s + k] * r_sn[k * m_n + j];
            }
            r_prime[i * m_n + j] -= s;
        }
    }
    // Symmetrize R'_n
    for i in 0..m_n {
        for j in 0..i {
            let avg = 0.5 * (r_prime[i * m_n + j] + r_prime[j * m_n + i]);
            r_prime[i * m_n + j] = avg;
            r_prime[j * m_n + i] = avg;
        }
    }
    (h_prime, r_prime)
}

fn whiten_conditional(h_prime: &[f64], r_prime: &[f64], m_n: usize, d: usize) -> Option<(Vec<f64>, Vec<f64>)> {
    // Lower Cholesky L_r L_r^T = R'_n -> solve L_r Z'_n = H'_n (unitarily equivalent to symmetric R'_n^{-1/2})!
    let l_r = cholesky_spd(r_prime, m_n)?;
    let r_inv = invert_spd_from_chol(&l_r, m_n);
    let mut z_prime = vec![0.0_f64; m_n * d];
    for col in 0..d {
        for i in 0..m_n {
            let mut s = h_prime[i * d + col];
            for k in 0..i {
                s -= l_r[i * m_n + k] * z_prime[k * d + col];
            }
            z_prime[i * d + col] = s / l_r[i * m_n + i];
        }
    }
    Some((z_prime, r_inv))
}
