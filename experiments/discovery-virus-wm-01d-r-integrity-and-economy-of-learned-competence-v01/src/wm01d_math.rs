//! Verified Native CPU Numerical Optimization & Calibration Solvers for `DV-WM-01D`.
//!
//! Includes:
//! - Cholesky linear solver (`solve_spd`)
//! - L2-regularized weighted binary logistic regression (exact Newton-IRLS)
//! - L2-regularized weighted ridge regression
//! - Grouped softmax + explicit null-option ranker (`P(w_i | x, W)`)
//! - Compact dense bilinear (`phi^T M h`) & low-rank factorized (`(U^T phi)^T (V^T h)`) solvers
//! - FIREFLY-style constrained protected update (`min ||dw||^2 s.t. A dw = b, C dw = 0`)
//! - Calibration metrics: NLL, Brier, 10-bin ECE, Platt scalar calibration

#[inline]
pub fn sigmoid(z: f64) -> f64 {
    if z >= 0.0 {
        let e = (-z).exp();
        1.0 / (1.0 + e)
    } else {
        let e = z.exp();
        e / (1.0 + e)
    }
}

#[inline]
pub fn softplus(z: f64) -> f64 {
    if z > 20.0 {
        z
    } else if z < -20.0 {
        z.exp()
    } else {
        (1.0 + z.exp()).ln()
    }
}

/// Solve symmetric positive-definite linear system `A x = b` (`d x d` row-major) via Cholesky.
pub fn solve_spd(a: &[f64], b: &[f64], d: usize) -> Result<Vec<f64>, String> {
    if d == 0 {
        return Ok(Vec::new());
    }
    let mut l = vec![0.0f64; d * d];
    for i in 0..d {
        for j in 0..=i {
            let mut sum = a[i * d + j];
            for k in 0..j {
                sum -= l[i * d + k] * l[j * d + k];
            }
            if i == j {
                if sum <= 1e-14 || !sum.is_finite() {
                    return Err(format!("non-SPD pivot at diag {i}: {sum}"));
                }
                l[i * d + j] = sum.sqrt();
            } else {
                l[i * d + j] = sum / l[j * d + j];
            }
        }
    }
    let mut y = vec![0.0f64; d];
    for i in 0..d {
        let mut s = b[i];
        for k in 0..i {
            s -= l[i * d + k] * y[k];
        }
        y[i] = s / l[i * d + i];
    }
    let mut x = vec![0.0f64; d];
    for i in (0..d).rev() {
        let mut s = y[i];
        for k in (i + 1)..d {
            s -= l[k * d + i] * x[k];
        }
        x[i] = s / l[i * d + i];
    }
    Ok(x)
}

#[derive(Clone, Debug)]
pub struct StandardizedLinearModel {
    pub mean: Vec<f64>,
    pub inv_std: Vec<f64>,
    pub weights: Vec<f64>,
    pub bias: f64,
}

impl StandardizedLinearModel {
    #[inline]
    pub fn logit(&self, x: &[f64]) -> f64 {
        let mut z = self.bias;
        for j in 0..self.weights.len() {
            let xj = (x[j] - self.mean[j]) * self.inv_std[j];
            z += self.weights[j] * xj;
        }
        z
    }

    #[inline]
    pub fn prob(&self, x: &[f64]) -> f64 {
        sigmoid(self.logit(x))
    }

    /// Raw weights folded back to unstandardized coordinates (`z = bias_raw + w_raw . x`).
    pub fn unstandardized_weights(&self) -> (Vec<f64>, f64) {
        let mut w_raw = Vec::with_capacity(self.weights.len());
        let mut b_raw = self.bias;
        for j in 0..self.weights.len() {
            let wj = self.weights[j] * self.inv_std[j];
            w_raw.push(wj);
            b_raw -= wj * self.mean[j];
        }
        (w_raw, b_raw)
    }

    pub fn serialize_bytes_f32(&self) -> usize {
        self.weights.len() * 4 + 4
    }
}

pub fn compute_standardization(xs: &[&[f64]], d: usize) -> (Vec<f64>, Vec<f64>) {
    let mut mean = vec![0.0f64; d];
    let mut var = vec![0.0f64; d];
    let n = xs.len().max(1) as f64;
    for x in xs {
        for j in 0..d {
            mean[j] += x[j];
        }
    }
    for j in 0..d {
        mean[j] /= n;
    }
    for x in xs {
        for j in 0..d {
            let df = x[j] - mean[j];
            var[j] += df * df;
        }
    }
    let mut inv_std = vec![1.0f64; d];
    for j in 0..d {
        let sd = (var[j] / n).sqrt();
        inv_std[j] = if sd > 1e-8 { 1.0 / sd } else { 0.0 };
    }
    (mean, inv_std)
}

/// Fit L2-regularized weighted binary logistic regression via exact Newton-IRLS.
pub fn fit_logistic_irls(
    xs: &[Vec<f64>],
    ys: &[f64],
    ws: &[f64],
    l2: f64,
    max_iters: usize,
) -> Result<StandardizedLinearModel, String> {
    if xs.is_empty() {
        return Err("empty training set".into());
    }
    let d = xs[0].len();
    let xrefs: Vec<&[f64]> = xs.iter().map(|v| v.as_slice()).collect();
    let (mean, inv_std) = compute_standardization(&xrefs, d);

    let n = xs.len();
    let mut zxs = vec![0.0f64; n * d];
    for (i, x) in xs.iter().enumerate() {
        for j in 0..d {
            zxs[i * d + j] = (x[j] - mean[j]) * inv_std[j];
        }
    }

    let dim = d + 1; // last coord is bias
    let mut beta = vec![0.0f64; dim];
    let sum_wy: f64 = ys.iter().zip(ws.iter()).map(|(y, w)| y * w).sum();
    let sum_w: f64 = ws.iter().sum::<f64>().max(1e-9);
    let p0 = (sum_wy / sum_w).clamp(1e-4, 1.0 - 1e-4);
    beta[d] = (p0 / (1.0 - p0)).ln();

    let mut h_mat = vec![0.0f64; dim * dim];
    let mut grad = vec![0.0f64; dim];
    let l2_eff = l2.max(1e-6);

    for _iter in 0..max_iters {
        h_mat.fill(0.0);
        grad.fill(0.0);
        for j in 0..d {
            grad[j] = l2_eff * beta[j];
            h_mat[j * dim + j] = l2_eff;
        }
        h_mat[d * dim + d] = 1e-8; // tiny bias stabilizer

        for i in 0..n {
            let row = &zxs[i * d..(i + 1) * d];
            let wi = ws[i];
            if wi <= 0.0 {
                continue;
            }
            let mut lin = beta[d];
            for j in 0..d {
                lin += beta[j] * row[j];
            }
            let p = sigmoid(lin);
            let g_i = wi * (p - ys[i]);
            let r_i = (wi * p * (1.0 - p)).max(1e-12);
            for j in 0..d {
                grad[j] += g_i * row[j];
                let rj = r_i * row[j];
                for k in 0..=j {
                    h_mat[j * dim + k] += rj * row[k];
                }
                h_mat[d * dim + j] += rj;
            }
            grad[d] += g_i;
            h_mat[d * dim + d] += r_i;
        }
        for j in 0..dim {
            for k in (j + 1)..dim {
                h_mat[j * dim + k] = h_mat[k * dim + j];
            }
        }
        let step = solve_spd(&h_mat, &grad, dim)?;
        let mut max_step = 0.0f64;
        for j in 0..dim {
            beta[j] -= step[j];
            max_step = max_step.max(step[j].abs());
        }
        if max_step < 1e-7 {
            break;
        }
    }

    Ok(StandardizedLinearModel {
        mean,
        inv_std,
        weights: beta[..d].to_vec(),
        bias: beta[d],
    })
}

/// Fit L2-regularized weighted ridge regression (`argmin sum w_i (w.x + b - y)^2 + l2 ||w||^2`).
pub fn fit_ridge(
    xs: &[Vec<f64>],
    ys: &[f64],
    ws: &[f64],
    l2: f64,
) -> Result<StandardizedLinearModel, String> {
    if xs.is_empty() {
        return Err("empty training set".into());
    }
    let d = xs[0].len();
    let xrefs: Vec<&[f64]> = xs.iter().map(|v| v.as_slice()).collect();
    let (mean, inv_std) = compute_standardization(&xrefs, d);
    let dim = d + 1;
    let mut a = vec![0.0f64; dim * dim];
    let mut rhs = vec![0.0f64; dim];
    for j in 0..d {
        a[j * dim + j] = l2.max(1e-6);
    }
    a[d * dim + d] = 1e-8;
    let mut zx = vec![0.0f64; d];
    for (i, x) in xs.iter().enumerate() {
        let w = ws[i];
        if w <= 0.0 {
            continue;
        }
        let y = ys[i];
        for j in 0..d {
            zx[j] = (x[j] - mean[j]) * inv_std[j];
        }
        for j in 0..d {
            rhs[j] += w * y * zx[j];
            for k in 0..=j {
                a[j * dim + k] += w * zx[j] * zx[k];
            }
            a[d * dim + j] += w * zx[j];
        }
        rhs[d] += w * y;
        a[d * dim + d] += w;
    }
    for j in 0..dim {
        for k in (j + 1)..dim {
            a[j * dim + k] = a[k * dim + j];
        }
    }
    let beta = solve_spd(&a, &rhs, dim)?;
    Ok(StandardizedLinearModel {
        mean,
        inv_std,
        weights: beta[..d].to_vec(),
        bias: beta[d],
    })
}

/// Calibration diagnostics: (NLL, Brier, 10-bin ECE, mean_p, mean_y).
pub fn calibration_metrics(probs: &[f64], ys: &[f64]) -> (f64, f64, f64, f64, f64) {
    if probs.is_empty() {
        return (0.0, 0.0, 0.0, 0.0, 0.0);
    }
    let mut nll = 0.0;
    let mut brier = 0.0;
    let mut sum_p = 0.0;
    let mut sum_y = 0.0;
    let mut bin_n = [0usize; 10];
    let mut bin_p = [0.0f64; 10];
    let mut bin_y = [0.0f64; 10];
    for (&p_raw, &y) in probs.iter().zip(ys.iter()) {
        let p = p_raw.clamp(1e-7, 1.0 - 1e-7);
        nll -= y * p.ln() + (1.0 - y) * (1.0 - p).ln();
        let diff = p - y;
        brier += diff * diff;
        sum_p += p;
        sum_y += y;
        let b = ((p * 10.0).floor() as usize).min(9);
        bin_n[b] += 1;
        bin_p[b] += p;
        bin_y[b] += y;
    }
    let n = probs.len() as f64;
    let mut ece = 0.0;
    for b in 0..10 {
        if bin_n[b] > 0 {
            ece += (bin_n[b] as f64 / n) * ((bin_p[b] - bin_y[b]).abs() / bin_n[b] as f64);
        }
    }
    (nll / n, brier / n, ece, sum_p / n, sum_y / n)
}

/// Grouped competing-witness softmax + explicit null option (`f_null(x) = v . x_null + b_null`).
#[derive(Clone, Debug)]
pub struct GroupedNullRanker {
    pub pair_mean: Vec<f64>,
    pub pair_inv_std: Vec<f64>,
    pub pair_w: Vec<f64>,
    pub pair_bias: f64,
    pub null_mean: Vec<f64>,
    pub null_inv_std: Vec<f64>,
    pub null_w: Vec<f64>,
    pub null_bias: f64,
}

impl GroupedNullRanker {
    pub fn score_pair(&self, psi: &[f64]) -> f64 {
        let mut s = self.pair_bias;
        for j in 0..self.pair_w.len() {
            s += self.pair_w[j] * ((psi[j] - self.pair_mean[j]) * self.pair_inv_std[j]);
        }
        s
    }

    pub fn score_null(&self, x_null: &[f64]) -> f64 {
        let mut s = self.null_bias;
        for j in 0..self.null_w.len() {
            s += self.null_w[j] * ((x_null[j] - self.null_mean[j]) * self.null_inv_std[j]);
        }
        s
    }

    pub fn probs(&self, x_null: &[f64], cand_psis: &[Vec<f64>]) -> (f64, Vec<f64>) {
        let sn = self.score_null(x_null);
        let mut scores = Vec::with_capacity(cand_psis.len() + 1);
        scores.push(sn);
        let mut mx = sn;
        for psi in cand_psis {
            let s = self.score_pair(psi);
            mx = mx.max(s);
            scores.push(s);
        }
        let mut sum_e = 0.0;
        let mut exps = vec![0.0; scores.len()];
        for (i, &s) in scores.iter().enumerate() {
            let e = (s - mx).exp();
            exps[i] = e;
            sum_e += e;
        }
        let inv = 1.0 / sum_e.max(1e-12);
        let p_null = exps[0] * inv;
        let p_cands = exps[1..].iter().map(|e| e * inv).collect();
        (p_null, p_cands)
    }
}

pub struct RankGroupSample<'a> {
    pub x_null: &'a [f64],
    pub cand_psis: &'a [Vec<f64>],
    /// Multi-label mask: 1.0 for valid resolving witnesses, 0.0 for invalid; all 0.0 => null target.
    pub valid_mask: &'a [f64],
}

pub fn fit_grouped_null_ranker(
    groups: &[RankGroupSample<'_>],
    d_pair: usize,
    d_null: usize,
    l2: f64,
    steps: usize,
) -> Result<GroupedNullRanker, String> {
    let mut all_pairs: Vec<&[f64]> = Vec::new();
    let mut all_nulls: Vec<&[f64]> = Vec::new();
    for g in groups {
        all_nulls.push(g.x_null);
        for p in g.cand_psis {
            all_pairs.push(p.as_slice());
        }
    }
    if all_pairs.is_empty() || all_nulls.is_empty() {
        return Err("empty rank groups".into());
    }
    let (pair_mean, pair_inv_std) = compute_standardization(&all_pairs, d_pair);
    let (null_mean, null_inv_std) = compute_standardization(&all_nulls, d_null);

    let dim = d_pair + 1 + d_null + 1;
    let mut w = vec![0.0f64; dim];
    let mut m = vec![0.0f64; dim];
    let mut v = vec![0.0f64; dim];
    let lr = 0.08;
    let mut grad = vec![0.0f64; dim];
    let inv_n = 1.0 / (groups.len().max(1) as f64);

    for step in 1..=steps {
        grad.fill(0.0);
        for j in 0..d_pair {
            grad[j] = l2 * w[j];
        }
        for j in 0..d_null {
            grad[d_pair + 1 + j] = l2 * w[d_pair + 1 + j];
        }
        let null_off = d_pair + 1;
        for g in groups {
            let k = g.cand_psis.len();
            if k == 0 {
                continue;
            }
            let mut sn = w[null_off + d_null];
            for j in 0..d_null {
                sn += w[null_off + j] * ((g.x_null[j] - null_mean[j]) * null_inv_std[j]);
            }
            let mut scores = Vec::with_capacity(k + 1);
            scores.push(sn);
            let mut mx = sn;
            for psi in g.cand_psis {
                let mut sp = w[d_pair];
                for j in 0..d_pair {
                    sp += w[j] * ((psi[j] - pair_mean[j]) * pair_inv_std[j]);
                }
                mx = mx.max(sp);
                scores.push(sp);
            }
            let mut sum_all = 0.0;
            let mut sum_pos = 0.0;
            let mut has_pos = false;
            for (i, &s) in scores.iter().enumerate() {
                let e = (s - mx).exp();
                sum_all += e;
                if i > 0 && g.valid_mask[i - 1] > 0.5 {
                    sum_pos += e;
                    has_pos = true;
                }
            }
            let p_all_inv = 1.0 / sum_all.max(1e-12);
            // Soft marginal likelihood of positive set (or null if no positive witness exists)
            let p_null_model = (scores[0] - mx).exp() * p_all_inv;
            let y_null = if has_pos { 0.0 } else { 1.0 };
            let g_null = (p_null_model - y_null) * inv_n;
            grad[null_off + d_null] += g_null;
            for j in 0..d_null {
                grad[null_off + j] += g_null * ((g.x_null[j] - null_mean[j]) * null_inv_std[j]);
            }
            for (idx, psi) in g.cand_psis.iter().enumerate() {
                let p_model = (scores[idx + 1] - mx).exp() * p_all_inv;
                let y_cand = if has_pos && g.valid_mask[idx] > 0.5 {
                    (scores[idx + 1] - mx).exp() / sum_pos.max(1e-12)
                } else {
                    0.0
                };
                let gi = (p_model - y_cand) * inv_n;
                grad[d_pair] += gi;
                for j in 0..d_pair {
                    grad[j] += gi * ((psi[j] - pair_mean[j]) * pair_inv_std[j]);
                }
            }
        }
        let b1 = 0.9f64;
        let b2 = 0.999f64;
        let t = step as i32;
        let lr_t = lr * (1.0 - b2.powi(t)).sqrt() / (1.0 - b1.powi(t));
        for j in 0..dim {
            m[j] = b1 * m[j] + (1.0 - b1) * grad[j];
            v[j] = b2 * v[j] + (1.0 - b2) * grad[j] * grad[j];
            w[j] -= lr_t * m[j] / (v[j].sqrt() + 1e-8);
        }
    }

    Ok(GroupedNullRanker {
        pair_mean,
        pair_inv_std,
        pair_w: w[..d_pair].to_vec(),
        pair_bias: w[d_pair],
        null_mean,
        null_inv_std,
        null_w: w[d_pair + 1..d_pair + 1 + d_null].to_vec(),
        null_bias: w[d_pair + 1 + d_null],
    })
}

/// Low-rank factorized bilinear interaction `delta_z = (U^T x)^T (V^T h) + w_x . x + w_h . h + b`.
#[derive(Clone, Debug)]
pub struct LowRankBilinearModel {
    pub d_x: usize,
    pub d_h: usize,
    pub rank: usize,
    pub x_mean: Vec<f64>,
    pub x_inv_std: Vec<f64>,
    pub h_mean: Vec<f64>,
    pub h_inv_std: Vec<f64>,
    pub u_mat: Vec<f64>, // d_x * rank
    pub v_mat: Vec<f64>, // d_h * rank
    pub w_x: Vec<f64>,
    pub w_h: Vec<f64>,
    pub bias: f64,
}

impl LowRankBilinearModel {
    /// Evaluates `(U^T x_norm)^T (V^T h_norm)` cleanly without materializing dense `w_eff`.
    pub fn predict_logit(&self, x: &[f64], h: &[f64]) -> f64 {
        let mut z = self.bias;
        let mut proj_x = [0.0f64; 32];
        let mut proj_h = [0.0f64; 32];
        let r = self.rank.min(32);
        for j in 0..self.d_x {
            let xj = (x[j] - self.x_mean[j]) * self.x_inv_std[j];
            z += self.w_x[j] * xj;
            let row = &self.u_mat[j * self.rank..(j + 1) * self.rank];
            for k in 0..r {
                proj_x[k] += row[k] * xj;
            }
        }
        for j in 0..self.d_h {
            let hj = (h[j] - self.h_mean[j]) * self.h_inv_std[j];
            z += self.w_h[j] * hj;
            let row = &self.v_mat[j * self.rank..(j + 1) * self.rank];
            for k in 0..r {
                proj_h[k] += row[k] * hj;
            }
        }
        for k in 0..r {
            z += proj_x[k] * proj_h[k];
        }
        z
    }

    pub fn materialize_dense_m(&self) -> Vec<f64> {
        let mut m = vec![0.0f64; self.d_x * self.d_h];
        for i in 0..self.d_x {
            for j in 0..self.d_h {
                let mut s = 0.0;
                for k in 0..self.rank {
                    s += self.u_mat[i * self.rank + k] * self.v_mat[j * self.rank + k];
                }
                m[i * self.d_h + j] = s;
            }
        }
        m
    }

    pub fn param_count(&self) -> usize {
        self.d_x * self.rank + self.d_h * self.rank + self.d_x + self.d_h + 1
    }
}

pub fn fit_low_rank_bilinear_logistic(
    xs: &[Vec<f64>],
    hs: &[Vec<f64>],
    base_z: &[f64],
    ys: &[f64],
    ws: &[f64],
    rank: usize,
    l2: f64,
    steps: usize,
    seed: u64,
) -> Result<LowRankBilinearModel, String> {
    if xs.is_empty() || rank == 0 || rank > 32 {
        return Err("invalid low-rank inputs".into());
    }
    let d_x = xs[0].len();
    let d_h = hs[0].len();
    let xrefs: Vec<&[f64]> = xs.iter().map(|v| v.as_slice()).collect();
    let hrefs: Vec<&[f64]> = hs.iter().map(|v| v.as_slice()).collect();
    let (x_mean, x_inv_std) = compute_standardization(&xrefs, d_x);
    let (h_mean, h_inv_std) = compute_standardization(&hrefs, d_h);

    let n = xs.len();
    let mut zx = vec![0.0f64; n * d_x];
    let mut zh = vec![0.0f64; n * d_h];
    for i in 0..n {
        for j in 0..d_x {
            zx[i * d_x + j] = (xs[i][j] - x_mean[j]) * x_inv_std[j];
        }
        for j in 0..d_h {
            zh[i * d_h + j] = (hs[i][j] - h_mean[j]) * h_inv_std[j];
        }
    }

    let mut u_mat = vec![0.0f64; d_x * rank];
    let mut v_mat = vec![0.0f64; d_h * rank];
    let mut rng = seed ^ 0x9e37_79b9_7f4a_7c15;
    let scale = 0.05 / (rank as f64).sqrt();
    for val in u_mat.iter_mut().chain(v_mat.iter_mut()) {
        rng ^= rng << 13;
        rng ^= rng >> 7;
        rng ^= rng << 17;
        let f = ((rng >> 11) as f64) * (1.0 / ((1u64 << 53) as f64)) - 0.5;
        *val = f * scale;
    }

    let mut w_x = vec![0.0f64; d_x];
    let mut w_h = vec![0.0f64; d_h];
    let mut bias = 0.0f64;

    let total_p = d_x * rank + d_h * rank + d_x + d_h + 1;
    let mut m_adam = vec![0.0f64; total_p];
    let mut v_adam = vec![0.0f64; total_p];
    let mut grad = vec![0.0f64; total_p];
    let inv_w: f64 = 1.0 / ws.iter().sum::<f64>().max(1e-9);
    let lr = 0.05;

    for step in 1..=steps {
        grad.fill(0.0);
        let u_off = 0usize;
        let v_off = d_x * rank;
        let wx_off = v_off + d_h * rank;
        let wh_off = wx_off + d_x;
        let b_off = wh_off + d_h;

        for j in 0..u_mat.len() {
            grad[u_off + j] = l2 * u_mat[j];
        }
        for j in 0..v_mat.len() {
            grad[v_off + j] = l2 * v_mat[j];
        }
        for j in 0..d_x {
            grad[wx_off + j] = l2 * w_x[j];
        }
        for j in 0..d_h {
            grad[wh_off + j] = l2 * w_h[j];
        }

        for i in 0..n {
            let wi = ws[i] * inv_w;
            if wi <= 0.0 {
                continue;
            }
            let xr = &zx[i * d_x..(i + 1) * d_x];
            let hr = &zh[i * d_h..(i + 1) * d_h];
            let mut px = [0.0f64; 32];
            let mut ph = [0.0f64; 32];
            let mut z = base_z[i] + bias;
            for j in 0..d_x {
                z += w_x[j] * xr[j];
                let row = &u_mat[j * rank..(j + 1) * rank];
                for k in 0..rank {
                    px[k] += row[k] * xr[j];
                }
            }
            for j in 0..d_h {
                z += w_h[j] * hr[j];
                let row = &v_mat[j * rank..(j + 1) * rank];
                for k in 0..rank {
                    ph[k] += row[k] * hr[j];
                }
            }
            for k in 0..rank {
                z += px[k] * ph[k];
            }
            let g_i = wi * (sigmoid(z) - ys[i]);
            grad[b_off] += g_i;
            for j in 0..d_x {
                grad[wx_off + j] += g_i * xr[j];
                let gxj = g_i * xr[j];
                let grow = &mut grad[u_off + j * rank..u_off + (j + 1) * rank];
                for k in 0..rank {
                    grow[k] += gxj * ph[k];
                }
            }
            for j in 0..d_h {
                grad[wh_off + j] += g_i * hr[j];
                let ghj = g_i * hr[j];
                let grow = &mut grad[v_off + j * rank..v_off + (j + 1) * rank];
                for k in 0..rank {
                    grow[k] += ghj * px[k];
                }
            }
        }

        let b1 = 0.9f64;
        let b2 = 0.999f64;
        let t = step as i32;
        let lr_t = lr * (1.0 - b2.powi(t)).sqrt() / (1.0 - b1.powi(t));
        for idx in 0..total_p {
            m_adam[idx] = b1 * m_adam[idx] + (1.0 - b1) * grad[idx];
            v_adam[idx] = b2 * v_adam[idx] + (1.0 - b2) * grad[idx] * grad[idx];
            let step_p = lr_t * m_adam[idx] / (v_adam[idx].sqrt() + 1e-8);
            if idx < v_off {
                u_mat[idx - u_off] -= step_p;
            } else if idx < wx_off {
                v_mat[idx - v_off] -= step_p;
            } else if idx < wh_off {
                w_x[idx - wx_off] -= step_p;
            } else if idx < b_off {
                w_h[idx - wh_off] -= step_p;
            } else {
                bias -= step_p;
            }
        }
    }

    Ok(LowRankBilinearModel {
        d_x,
        d_h,
        rank,
        x_mean,
        x_inv_std,
        h_mean,
        h_inv_std,
        u_mat,
        v_mat,
        w_x,
        w_h,
        bias,
    })
}

/// FIREFLY-style constrained linear modification:
/// Minimize `0.5 ||dw||_2^2` subject to `A dw = b` and `C dw = 0`, checking norm budget `max_norm`.
#[derive(Clone, Debug)]
pub enum ProtectedSolveStatus {
    Feasible {
        dw: Vec<f64>,
        l2_norm: f64,
        max_prot_residual: f64,
        max_target_residual: f64,
    },
    RejectInfeasible {
        reason: String,
        required_norm: f64,
    },
}

pub fn solve_protected_minimum_norm(
    a_rows: &[Vec<f64>],
    b_rhs: &[f64],
    c_rows: &[Vec<f64>],
    d: usize,
    max_norm: f64,
) -> ProtectedSolveStatus {
    let m_a = a_rows.len();
    let m_c = c_rows.len();
    let m_tot = m_a + m_c;
    if m_tot == 0 {
        return ProtectedSolveStatus::Feasible {
            dw: vec![0.0; d],
            l2_norm: 0.0,
            max_prot_residual: 0.0,
            max_target_residual: 0.0,
        };
    }
    let mut mat = vec![0.0f64; m_tot * m_tot];
    let mut rhs = vec![0.0f64; m_tot];
    let get_row = |idx: usize| -> (&[f64], f64) {
        if idx < m_a {
            (&a_rows[idx], b_rhs[idx])
        } else {
            (&c_rows[idx - m_a], 0.0)
        }
    };
    for i in 0..m_tot {
        let (ri, bi) = get_row(i);
        rhs[i] = bi;
        for j in 0..=i {
            let (rj, _) = get_row(j);
            let mut dot = 0.0;
            for k in 0..d {
                dot += ri[k] * rj[k];
            }
            mat[i * m_tot + j] = dot;
            mat[j * m_tot + i] = dot;
        }
        mat[i * m_tot + i] += 1e-12;
    }
    let lambda = match solve_spd(&mat, &rhs, m_tot) {
        Ok(l) => l,
        Err(e) => {
            return ProtectedSolveStatus::RejectInfeasible {
                reason: format!("inconsistent/singular constraint system: {e}"),
                required_norm: f64::INFINITY,
            }
        }
    };
    let mut dw = vec![0.0f64; d];
    for i in 0..m_tot {
        let (ri, _) = get_row(i);
        for k in 0..d {
            dw[k] += lambda[i] * ri[k];
        }
    }
    let l2_norm = dw.iter().map(|v| v * v).sum::<f64>().sqrt();
    let mut max_target = 0.0f64;
    for (ri, &bi) in a_rows.iter().zip(b_rhs.iter()) {
        let val: f64 = ri.iter().zip(dw.iter()).map(|(a, b)| a * b).sum();
        max_target = max_target.max((val - bi).abs());
    }
    let mut max_prot = 0.0f64;
    for ri in c_rows {
        let val: f64 = ri.iter().zip(dw.iter()).map(|(a, b)| a * b).sum();
        max_prot = max_prot.max(val.abs());
    }
    if max_target > 1e-4 || max_prot > 1e-4 || !l2_norm.is_finite() || l2_norm > max_norm {
        ProtectedSolveStatus::RejectInfeasible {
            reason: format!(
                "norm={l2_norm:.4} (cap={max_norm:.4}), target_res={max_target:.2e}, prot_res={max_prot:.2e}"
            ),
            required_norm: l2_norm,
        }
    } else {
        ProtectedSolveStatus::Feasible {
            dw,
            l2_norm,
            max_prot_residual: max_prot,
            max_target_residual: max_target,
        }
    }
}
