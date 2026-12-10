use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::f64::consts::PI;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PolygonBoundResult {
    pub u_poly: f64,
    pub worst_vertex_xy: [f64; 2],
    pub status: String,
}

/// Exact conservative intersection upper bound on the closed unit disk:
/// `P = { (a, b) : a cos(theta_j) + b sin(theta_j) <= t_j + eps, a^2 + b^2 <= 1 }`.
pub fn polygon_max_norm_on_unit_disk(thetas: &[f64], thresholds: &[f64]) -> PolygonBoundResult {
    let eps = 1e-12_f64;
    if thetas.is_empty() || thresholds.len() != thetas.len() {
        return PolygonBoundResult {
            u_poly: 1.0,
            worst_vertex_xy: [1.0, 0.0],
            status: "unconstrained".into(),
        };
    }

    // Deduplicate collinear same-angle directions by retaining tightest threshold.
    let mut uniq_th = Vec::with_capacity(thetas.len());
    let mut uniq_t = Vec::with_capacity(thetas.len());
    let mut used = vec![false; thetas.len()];
    for i in 0..thetas.len() {
        if used[i] {
            continue;
        }
        let mut best_idx = i;
        for j in (i + 1)..thetas.len() {
            let d = (thetas[j] - thetas[i] + PI).rem_euclid(2.0 * PI) - PI;
            if d.abs() < 1e-9 {
                used[j] = true;
                if thresholds[j] < thresholds[best_idx] {
                    best_idx = j;
                }
            }
        }
        used[i] = true;
        uniq_th.push(thetas[best_idx]);
        uniq_t.push(thresholds[best_idx]);
    }

    let c: Vec<f64> = uniq_th.iter().map(|&t| t.cos()).collect();
    let s: Vec<f64> = uniq_th.iter().map(|&t| t.sin()).collect();
    let t_safe: Vec<f64> = uniq_t.iter().map(|&v| v + eps).collect();

    let feasible = |px: f64, py: f64| -> bool {
        if px * px + py * py > 1.0 + 1e-9 {
            return false;
        }
        c.iter()
            .zip(s.iter())
            .zip(t_safe.iter())
            .all(|((&ci, &si), &ti)| ci * px + si * py <= ti + 1e-11)
    };

    let mut pts: Vec<[f64; 2]> = Vec::new();
    let k = c.len();
    for i in 0..k {
        for j in (i + 1)..k {
            let det = c[i] * s[j] - s[i] * c[j];
            if det.abs() <= 1e-11 {
                if c[i] * c[j] + s[i] * s[j] < 0.0 && (t_safe[i] + t_safe[j]) < -1e-10 {
                    return PolygonBoundResult {
                        u_poly: 0.0,
                        worst_vertex_xy: [0.0, 0.0],
                        status: "empty_antiparallel".into(),
                    };
                }
                continue;
            }
            let px = (t_safe[i] * s[j] - s[i] * t_safe[j]) / det;
            let py = (c[i] * t_safe[j] - t_safe[i] * c[j]) / det;
            if feasible(px, py) {
                pts.push([px, py]);
            }
        }
    }

    for i in 0..k {
        let ti = uniq_t[i];
        if (-1.0 - eps..=1.0 + eps).contains(&ti) {
            let clamped = ti.clamp(-1.0, 1.0);
            let h = (1.0 - clamped * clamped).max(0.0).sqrt();
            let p1 = [clamped * c[i] - h * s[i], clamped * s[i] + h * c[i]];
            let p2 = [clamped * c[i] + h * s[i], clamped * s[i] - h * c[i]];
            if feasible(p1[0], p1[1]) {
                pts.push(p1);
            }
            if feasible(p2[0], p2[1]) {
                pts.push(p2);
            }
        }
    }

    for p in 0..32 {
        let ang = (2.0 * PI * (p as f64)) / 32.0;
        let px = ang.cos();
        let py = ang.sin();
        if feasible(px, py) {
            return PolygonBoundResult {
                u_poly: 1.0,
                worst_vertex_xy: [px, py],
                status: "unit_disk_arc".into(),
            };
        }
    }

    if pts.is_empty() {
        return PolygonBoundResult {
            u_poly: if feasible(0.0, 0.0) { 1e-12 } else { 0.0 },
            worst_vertex_xy: [0.0, 0.0],
            status: if feasible(0.0, 0.0) { "origin_only" } else { "empty" }.into(),
        };
    }

    let mut best_r = 0.0_f64;
    let mut best_xy = [0.0, 0.0];
    for p in pts {
        let r = p[0].hypot(p[1]);
        if r > best_r {
            best_r = r;
            best_xy = p;
        }
    }
    PolygonBoundResult {
        u_poly: (best_r + eps).min(1.0),
        worst_vertex_xy: best_xy,
        status: "polygon_bounded".into(),
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct GreedyApertureOutcome {
    pub top_indices: Vec<usize>,
    pub certified: bool,
    pub escaped_exhaustive: bool,
    pub unique_refined: usize,
    pub requests: usize,
    pub distinct_dirs: usize,
    pub total_entries_returned: usize,
    pub final_bound: f64,
}

/// Native Adaptive Corner-Cutting Polygon Controller operating on pre-computed `(a_i, b_i)` overlaps
/// (or oracle dot evaluator) with strict escape hatch to exhaustive 2-projection acquisition.
pub fn run_greedy_polygon_overlaps(
    ab: &[(f64, f64)],
    top_k: usize,
    budget_depth: usize,
    step_depth: usize,
    escape_max_requests: Option<usize>,
) -> GreedyApertureOutcome {
    let n = ab.len();
    if n == 0 || top_k == 0 {
        return GreedyApertureOutcome {
            top_indices: vec![],
            certified: true,
            escaped_exhaustive: false,
            unique_refined: 0,
            requests: 0,
            distinct_dirs: 0,
            total_entries_returned: 0,
            final_bound: 0.0,
        };
    }
    let k_eff = top_k.min(n);
    let exact_g: Vec<f64> = ab.iter().map(|&(a, b)| a.hypot(b)).collect();

    struct CtrlState<'a> {
        ab: &'a [(f64, f64)],
        n: usize,
        dirs: Vec<f64>,
        depths: Vec<usize>,
        orders: Vec<Vec<usize>>,
        thresholds_all: Vec<Vec<f64>>,
        union: HashSet<usize>,
        requests: usize,
        total_entries_returned: usize,
    }
    impl<'a> CtrlState<'a> {
        fn issue(&mut self, th: f64, inc: usize) {
            let near_tol = 3.0_f64.to_radians();
            let mut near_idx = None;
            let mut best_diff = near_tol;
            for (i, &dth) in self.dirs.iter().enumerate() {
                let diff = ((th - dth + PI).rem_euclid(2.0 * PI) - PI).abs();
                if diff < best_diff && self.depths[i] + inc <= self.n {
                    best_diff = diff;
                    near_idx = Some(i);
                }
            }
            self.requests += 1;
            if let Some(idx) = near_idx {
                let new_d = (self.depths[idx] + inc).min(self.n);
                self.depths[idx] = new_d;
                self.total_entries_returned += new_d;
                for &row in &self.orders[idx][..new_d] {
                    self.union.insert(row);
                }
            } else {
                let c = th.cos();
                let s = th.sin();
                let mut scored: Vec<(usize, f64)> = self
                    .ab
                    .iter()
                    .enumerate()
                    .map(|(i, &(a, b))| (i, c * a + s * b))
                    .collect();
                scored.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
                let new_d = inc.min(self.n);
                let ord: Vec<usize> = scored.iter().map(|&(i, _)| i).collect();
                let scv: Vec<f64> = scored.iter().map(|&(_, sc)| sc).collect();
                for &row in &ord[..new_d] {
                    self.union.insert(row);
                }
                self.dirs.push(th);
                self.depths.push(new_d);
                self.orders.push(ord);
                self.thresholds_all.push(scv);
                self.total_entries_returned += new_d;
            }
        }
    }

    let mut st = CtrlState {
        ab,
        n,
        dirs: Vec::new(),
        depths: Vec::new(),
        orders: Vec::new(),
        thresholds_all: Vec::new(),
        union: HashSet::new(),
        requests: 0,
        total_entries_returned: 0,
    };
    let mut best_bound = 1.0_f64;

    for th in [0.0, 0.5 * PI, PI, 1.5 * PI] {
        if st.depths.iter().sum::<usize>() + step_depth <= budget_depth {
            st.issue(th, step_depth);
        }
    }

    let mut certified = false;
    let mut escaped = false;
    loop {
        let mut u_scores: Vec<f64> = st.union.iter().map(|&i| exact_g[i]).collect();
        u_scores.sort_by(|a, b| b.total_cmp(a));
        let tau_k = if u_scores.len() >= k_eff {
            u_scores[k_eff - 1]
        } else {
            0.0
        };

        let cur_th: Vec<f64> = st
            .depths
            .iter()
            .zip(st.thresholds_all.iter())
            .map(|(&d, scv)| scv[d - 1])
            .collect();
        let poly = polygon_max_norm_on_unit_disk(&st.dirs, &cur_th);
        best_bound = best_bound.min(poly.u_poly);
        if best_bound < tau_k {
            certified = true;
            break;
        }
        if st.depths.iter().sum::<usize>() + step_depth > budget_depth {
            break;
        }
        if let Some(esc) = escape_max_requests {
            if st.requests >= esc {
                escaped = true;
                certified = true;
                for i in 0..n {
                    st.union.insert(i);
                }
                break;
            }
        }
        let target_th = poly.worst_vertex_xy[1].atan2(poly.worst_vertex_xy[0]);
        st.issue(target_th, step_depth);
    }

    let mut u_vec: Vec<(usize, f64)> = st.union.iter().map(|&i| (i, exact_g[i])).collect();
    u_vec.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
    u_vec.truncate(k_eff);

    GreedyApertureOutcome {
        top_indices: u_vec.into_iter().map(|(i, _)| i).collect(),
        certified,
        escaped_exhaustive: escaped,
        unique_refined: st.union.len(),
        requests: st.requests,
        distinct_dirs: st.dirs.len(),
        total_entries_returned: st.total_entries_returned,
        final_bound: best_bound,
    }
}
