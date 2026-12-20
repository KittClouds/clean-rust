use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum FeasibilityError {
    #[error("empty competitor matrix or dimension mismatch")]
    InvalidMatrix,
    #[error("solver did not converge within iteration cap")]
    SolverFailed,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum MissingnessPolicy {
    /// Disable an unavailable query factor globally across all candidates.
    DisableGloballyForQuery,
    /// Propagate conservative [lo, hi] interval bounds for missing candidate scores.
    ConservativeIntervalBounds,
    /// Neutral fixed fallback (explicitly non-renormalizing).
    FixedNeutralFill,
    /// Per-candidate renormalization over present factors (dangerous control; can invert rank!).
    RenormalizePresentWeightsUnsafe,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PartialFactorQuery {
    pub factor_values: Vec<Option<f64>>,
    pub weights: Vec<f64>,
    pub lower_bounds: Vec<f64>,
    pub upper_bounds: Vec<f64>,
}

impl PartialFactorQuery {
    /// Score a candidate using explicit `Option<f64>` candidate factor availability.
    /// Returns `(point_or_lower_score, upper_score, has_missing_candidate_factor)`.
    pub fn score_candidate(
        &self,
        cand_factors: &[Option<f64>],
        policy: MissingnessPolicy,
    ) -> Result<(f64, f64, bool), FeasibilityError> {
        let m = self.weights.len();
        if cand_factors.len() != m || self.factor_values.len() != m {
            return Err(FeasibilityError::InvalidMatrix);
        }
        let mut lo = 0.0_f64;
        let mut hi = 0.0_f64;
        let mut present_w = 0.0_f64;
        let mut present_sum = 0.0_f64;
        let mut missing_cand = false;

        for (i, cf) in cand_factors.iter().enumerate().take(m) {
            if self.factor_values[i].is_none() {
                // Missing query factor disabled globally
                continue;
            }
            let w = self.weights[i].max(0.0);
            match *cf {
                Some(v) => {
                    lo += w * v;
                    hi += w * v;
                    present_w += w;
                    present_sum += w * v;
                }
                None => {
                    missing_cand = true;
                    match policy {
                        MissingnessPolicy::DisableGloballyForQuery
                        | MissingnessPolicy::FixedNeutralFill => {
                            // Zero/neutral contribution without renormalizing
                        }
                        MissingnessPolicy::ConservativeIntervalBounds => {
                            lo += w * self.lower_bounds[i];
                            hi += w * self.upper_bounds[i];
                        }
                        MissingnessPolicy::RenormalizePresentWeightsUnsafe => {}
                    }
                }
            }
        }
        if matches!(policy, MissingnessPolicy::RenormalizePresentWeightsUnsafe) && present_w > 1e-12 {
            let total_q_w: f64 = (0..m)
                .filter(|&i| self.factor_values[i].is_some())
                .map(|i| self.weights[i].max(0.0))
                .sum();
            let scaled = (present_sum / present_w) * total_q_w;
            return Ok((scaled, scaled, missing_cand));
        }
        Ok((lo, hi, missing_cand))
    }
}

/// Conservative partial-acquisition support bounds (`L(y), U(y)`).
pub struct FactorSupportBound;

impl FactorSupportBound {
    #[inline]
    pub fn evaluate_bounds(
        evaluated_weighted_sum: f64,
        unevaluated_weights: &[f64],
        lower_bounds: &[f64],
        upper_bounds: &[f64],
    ) -> (f64, f64) {
        let mut lo = evaluated_weighted_sum;
        let mut hi = evaluated_weighted_sum;
        for ((&w, &l), &u) in unevaluated_weights
            .iter()
            .zip(lower_bounds.iter())
            .zip(upper_bounds.iter())
        {
            let wp = w.max(0.0);
            lo += wp * l;
            hi += wp * u;
        }
        (lo, hi)
    }

    /// Strict certified pruning predicate: only safe to prune candidate `cand_upper`
    /// against an exact certified kth lower bound `kth_certified_lower` with FP margin `eps_fp`.
    #[inline]
    pub fn can_prune_strict(cand_upper: f64, kth_certified_lower: f64, eps_fp: f64) -> bool {
        cand_upper + eps_fp.max(0.0) < kth_certified_lower
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DualCompetitorWitness {
    pub witness_indices: Vec<usize>,
    pub witness_weights: Vec<f64>,
    pub dominated_target_coords: Vec<bool>,
    pub dual_margin: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FactorFeasibilityOracle {
    pub feasible_strict: bool,
    pub gamma_primal: f64,
    pub gamma_dual: f64,
    pub primal_dual_gap: f64,
    pub optimal_weights: Vec<f64>,
    pub witness: DualCompetitorWitness,
}

pub struct RobustWeightPolytope;

impl RobustWeightPolytope {
    /// Conservative difference matrix `D_rob[j][i] = s_t_lo[i] - s_j_hi[i]`
    /// and solver invocation over the bounded scores.
    pub fn solve_robust(
        target_lo: &[f64],
        comp_hi: &[Vec<f64>],
    ) -> Result<FactorFeasibilityOracle, FeasibilityError> {
        let m = target_lo.len();
        if m == 0 || comp_hi.is_empty() || comp_hi.iter().any(|r| r.len() != m) {
            return Err(FeasibilityError::InvalidMatrix);
        }
        let d_mat: Vec<Vec<f64>> = comp_hi
            .iter()
            .map(|c| (0..m).map(|i| target_lo[i] - c[i]).collect())
            .collect();
        FactorFeasibilityOracle::solve(&d_mat)
    }

    /// Uniform bounded error `|s_err| <= eps` lowers pairwise differences by `2 * eps`.
    pub fn solve_uniform_eps(
        diffs: &[Vec<f64>],
        eps: f64,
    ) -> Result<FactorFeasibilityOracle, FeasibilityError> {
        let shifted: Vec<Vec<f64>> = diffs
            .iter()
            .map(|row| row.iter().map(|&v| v - 2.0 * eps).collect())
            .collect();
        FactorFeasibilityOracle::solve(&shifted)
    }
}

// --- Pure-Rust Two-Phase Tableau Simplex + Cutting-Plane Maximin Solver ---

fn pivot_tableau(t: &mut [Vec<f64>], basis: &mut [usize], r: usize, col: usize) {
    let piv = t[r][col];
    let ncols = t[r].len();
    for item in t[r].iter_mut().take(ncols) {
        *item /= piv;
    }
    let nrows = t.len();
    for i in 0..nrows {
        if i != r {
            let fac = t[i][col];
            if fac.abs() > 1e-15 {
                let (row_r_slice, row_i_val) = (t[r].clone(), &mut t[i]);
                for j in 0..ncols {
                    row_i_val[j] -= fac * row_r_slice[j];
                }
            }
        }
    }
    basis[r] = col;
}

fn run_simplex(
    t: &mut [Vec<f64>],
    basis: &mut [usize],
    n_cons: usize,
    allowed: &[usize],
) -> Result<(), FeasibilityError> {
    let ncols = t[0].len();
    let max_iters = (n_cons + allowed.len()) * 12 + 256;
    for _ in 0..max_iters {
        let mut entering = None;
        for &col in allowed {
            if t[n_cons][col] > 1e-11 {
                entering = Some(col);
                break;
            }
        }
        let Some(ent) = entering else {
            return Ok(());
        };
        let mut leaving = None;
        let mut best_ratio = f64::INFINITY;
        for r in 0..n_cons {
            let a = t[r][ent];
            if a > 1e-11 {
                let ratio = t[r][ncols - 1].max(0.0) / a;
                let better = ratio < best_ratio - 1e-12
                    || ((ratio - best_ratio).abs() <= 1e-12
                        && leaving.is_none_or(|lv| basis[r] < basis[lv]));
                if better {
                    best_ratio = ratio;
                    leaving = Some(r);
                }
            }
        }
        let Some(lv) = leaving else {
            return Err(FeasibilityError::SolverFailed);
        };
        pivot_tableau(t, basis, lv, ent);
    }
    Err(FeasibilityError::SolverFailed)
}

/// Solve `min c^T x s.t. A_ub x <= b_ub, A_eq x == b_eq, x >= 0`.
fn simplex_min(
    c: &[f64],
    a_ub: &[Vec<f64>],
    b_ub: &[f64],
    a_eq: &[Vec<f64>],
    b_eq: &[f64],
) -> Result<Vec<f64>, FeasibilityError> {
    let n_vars = c.len();
    let mut rows_a = Vec::new();
    let mut rows_b = Vec::new();
    let mut sense = Vec::new(); // -1 <=, 0 ==, +1 >=

    for (r, &b) in a_ub.iter().zip(b_ub.iter()) {
        if b >= 0.0 {
            rows_a.push(r.clone());
            rows_b.push(b);
            sense.push(-1);
        } else {
            rows_a.push(r.iter().map(|&v| -v).collect());
            rows_b.push(-b);
            sense.push(1);
        }
    }
    for (r, &b) in a_eq.iter().zip(b_eq.iter()) {
        if b >= 0.0 {
            rows_a.push(r.clone());
            rows_b.push(b);
        } else {
            rows_a.push(r.iter().map(|&v| -v).collect());
            rows_b.push(-b);
        }
        sense.push(0);
    }

    let m_cons = rows_a.len();
    let mut col_idx = n_vars;
    let mut basis = vec![0usize; m_cons];
    let mut slack_entries = Vec::new();
    let mut art_entries = Vec::new();
    let mut art_cols = Vec::new();

    for (i, &s) in sense.iter().enumerate() {
        if s == -1 {
            slack_entries.push((i, col_idx, 1.0));
            basis[i] = col_idx;
            col_idx += 1;
        } else if s == 1 {
            slack_entries.push((i, col_idx, -1.0));
            col_idx += 1;
            art_entries.push((i, col_idx));
            art_cols.push(col_idx);
            basis[i] = col_idx;
            col_idx += 1;
        } else {
            art_entries.push((i, col_idx));
            art_cols.push(col_idx);
            basis[i] = col_idx;
            col_idx += 1;
        }
    }

    let total_cols = col_idx;
    let mut t = vec![vec![0.0_f64; total_cols + 1]; m_cons + 1];
    for i in 0..m_cons {
        t[i][..n_vars].copy_from_slice(&rows_a[i][..n_vars]);
        t[i][total_cols] = rows_b[i];
    }
    for (i, ci, coef) in slack_entries {
        t[i][ci] = coef;
    }
    for (i, ci) in &art_entries {
        t[*i][*ci] = 1.0;
    }

    if !art_entries.is_empty() {
        for &ac in &art_cols {
            t[m_cons][ac] = -1.0;
        }
        for &(i, _) in &art_entries {
            let row_i = t[i].clone();
            for j in 0..=total_cols {
                t[m_cons][j] += row_i[j];
            }
        }
        let all_cols: Vec<usize> = (0..total_cols).collect();
        run_simplex(&mut t, &mut basis, m_cons, &all_cols)?;
        if t[m_cons][total_cols].abs() > 1e-7 {
            return Err(FeasibilityError::SolverFailed);
        }
        for r in 0..m_cons {
            if art_cols.contains(&basis[r])
                && let Some(piv_col) =
                    (0..total_cols).find(|&col| !art_cols.contains(&col) && t[r][col].abs() > 1e-10)
            {
                pivot_tableau(&mut t, &mut basis, r, piv_col);
            }
        }
    }

    for item in t[m_cons].iter_mut().take(total_cols + 1) {
        *item = 0.0;
    }
    for (j, &cj) in c.iter().enumerate() {
        t[m_cons][j] = -cj;
    }
    for &ac in &art_cols {
        t[m_cons][ac] = -1e9;
    }
    let allowed: Vec<usize> = (0..total_cols)
        .filter(|c_id| !art_cols.contains(c_id))
        .collect();
        for (r, &bc) in basis.iter().enumerate().take(m_cons) {
            if bc < n_vars && c[bc] != 0.0 {
                let fac = c[bc];
                let row_r = t[r].clone();
                for (dst, &rv) in t[m_cons].iter_mut().zip(row_r.iter()) {
                    *dst += fac * rv;
                }
            }
        }

    run_simplex(&mut t, &mut basis, m_cons, &allowed)?;
    let mut x = vec![0.0_f64; total_cols];
    for r in 0..m_cons {
        x[basis[r]] = t[r][total_cols].max(0.0);
    }
    Ok(x[..n_vars].to_vec())
}

impl FactorFeasibilityOracle {
    /// Solve exact primal `max_{w in Delta^{m-1}} min_j w^T D[j]` and extract its
    /// sparse Caratheodory dual witness `p* in Delta^{n-1}` (`<= m+1` nonzeros).
    pub fn solve(diffs: &[Vec<f64>]) -> Result<Self, FeasibilityError> {
        let n = diffs.len();
        if n == 0 || diffs[0].is_empty() {
            return Err(FeasibilityError::InvalidMatrix);
        }
        let m = diffs[0].len();
        if diffs.iter().any(|r| r.len() != m) {
            return Err(FeasibilityError::InvalidMatrix);
        }

        let mut min_entry = f64::INFINITY;
        for row in diffs {
            for &v in row {
                if !v.is_finite() {
                    return Err(FeasibilityError::InvalidMatrix);
                }
                if v < min_entry {
                    min_entry = v;
                }
            }
        }
        let shift = if min_entry < 1.0 { 1.0 - min_entry } else { 0.0 };
        let d_pos: Vec<Vec<f64>> = diffs
            .iter()
            .map(|r| r.iter().map(|&v| v + shift).collect())
            .collect();

        // Seed active cutting set with worst per factor + worst uniform mean
        let mut active = Vec::new();
        #[allow(clippy::needless_range_loop)]
        for col in 0..m {
            let best_j = (0..n)
                .min_by(|&a, &b| d_pos[a][col].total_cmp(&d_pos[b][col]))
                .unwrap_or(0);
            if !active.contains(&best_j) {
                active.push(best_j);
            }
        }
        let best_mean = (0..n)
            .min_by(|&a, &b| {
                let sa: f64 = d_pos[a].iter().sum();
                let sb: f64 = d_pos[b].iter().sum();
                sa.total_cmp(&sb)
            })
            .unwrap_or(0);
        if !active.contains(&best_mean) {
            active.push(best_mean);
        }

        let mut w_opt = vec![1.0 / (m as f64); m];
        for _ in 0..(n + 32) {
            let k = active.len();
            let mut c_p = vec![0.0_f64; m + 1];
            c_p[m] = -1.0;
            let a_ub_p: Vec<Vec<f64>> = active
                .iter()
                .map(|&j| {
                    let mut row: Vec<f64> = d_pos[j].iter().map(|&v| -v).collect();
                    row.push(1.0);
                    row
                })
                .collect();
            let b_ub_p = vec![0.0_f64; k];
            let mut eq_row = vec![1.0_f64; m + 1];
            eq_row[m] = 0.0;
            let sol_p = simplex_min(&c_p, &a_ub_p, &b_ub_p, &[eq_row], &[1.0])?;
            let w_sum: f64 = sol_p[..m].iter().map(|&v| v.max(0.0)).sum::<f64>().max(1e-12);
            w_opt = sol_p[..m].iter().map(|&v| v.max(0.0) / w_sum).collect();
            let g_sub = sol_p[m];

            let mut worst_j = 0;
            let mut worst_val = f64::INFINITY;
            for (j, row) in d_pos.iter().enumerate() {
                let val: f64 = row.iter().zip(w_opt.iter()).map(|(&a, &b)| a * b).sum();
                if val < worst_val {
                    worst_val = val;
                    worst_j = j;
                }
            }
            if worst_val >= g_sub - 1e-10 {
                break;
            }
            if !active.contains(&worst_j) {
                active.push(worst_j);
            } else {
                break;
            }
        }

        // Solve compact dual on active set: min -1^T y s.t. sub_D^T y <= 1, y >= 0
        let k = active.len();
        let c_d = vec![-1.0_f64; k];
        let mut a_ub_d = vec![vec![0.0_f64; k]; m];
        for i in 0..m {
            for (idx, &j) in active.iter().enumerate() {
                a_ub_d[i][idx] = d_pos[j][i];
            }
        }
        let b_ub_d = vec![1.0_f64; m];
        let y_sol = simplex_min(&c_d, &a_ub_d, &b_ub_d, &[], &[])?;
        let y_sum: f64 = y_sol.iter().map(|&v| v.max(0.0)).sum::<f64>().max(1e-12);

        let mut witness_indices = Vec::new();
        let mut witness_weights = Vec::new();
        for (idx, &j) in active.iter().enumerate() {
            let p_val = y_sol[idx].max(0.0) / y_sum;
            if p_val > 1e-11 {
                witness_indices.push(j);
                witness_weights.push(p_val);
            }
        }

        let gamma_primal = diffs
            .iter()
            .map(|r| r.iter().zip(w_opt.iter()).map(|(&a, &b)| a * b).sum::<f64>())
            .fold(f64::INFINITY, f64::min);

        let mut dual_coords = vec![0.0_f64; m];
        for (&j, &pw) in witness_indices.iter().zip(witness_weights.iter()) {
            for i in 0..m {
                dual_coords[i] += pw * diffs[j][i];
            }
        }
        let gamma_dual = dual_coords.iter().copied().fold(f64::NEG_INFINITY, f64::max);
        let dominated_target_coords = dual_coords.iter().map(|&v| v <= 1e-9).collect();

        Ok(Self {
            feasible_strict: gamma_primal > 1e-10,
            gamma_primal,
            gamma_dual,
            primal_dual_gap: (gamma_dual - gamma_primal).abs(),
            optimal_weights: w_opt,
            witness: DualCompetitorWitness {
                witness_indices,
                witness_weights,
                dominated_target_coords,
                dual_margin: gamma_dual,
            },
        })
    }

    /// Remove factor `col` (`w_col = 0`) and recompute margin gap `delta = gamma* - gamma*_{-col}`.
    pub fn leave_one_out_margin_drop(diffs: &[Vec<f64>], full_gamma: f64, col: usize) -> Result<f64, FeasibilityError> {
        let m = diffs.first().map_or(0, Vec::len);
        if col >= m || m <= 1 {
            return Err(FeasibilityError::InvalidMatrix);
        }
        let sub: Vec<Vec<f64>> = diffs
            .iter()
            .map(|r| {
                r.iter()
                    .enumerate()
                    .filter(|&(i, _)| i != col)
                    .map(|(_, &v)| v)
                    .collect()
            })
            .collect();
        let res = Self::solve(&sub)?;
        Ok(full_gamma - res.gamma_primal)
    }
}
