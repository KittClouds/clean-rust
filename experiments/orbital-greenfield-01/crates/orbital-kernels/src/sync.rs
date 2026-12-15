use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SyncEdge {
    pub u: usize,
    pub v: usize,
    /// Observed relative phase `delta_uv ~= theta_u - theta_v` in radians.
    pub delta_uv_rad: f64,
    pub weight: f64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SyncResult {
    pub phases_rad: Vec<f64>,
    pub edge_consistency: f64,
    pub mean_degree: f64,
    pub has_cycles: bool,
    pub iterations: usize,
}

/// Spectral angular synchronization via degree-normalized Hermitian connection matrix `I + D^{-1} H`
/// (shifted positive semi-definite iteration). Preserves nonzero cycle frustration as reduced edge_consistency.
pub fn spectral_angular_sync(n_nodes: usize, edges: &[SyncEdge], max_iters: usize) -> SyncResult {
    if n_nodes == 0 {
        return SyncResult {
            phases_rad: vec![],
            edge_consistency: 1.0,
            mean_degree: 0.0,
            has_cycles: false,
            iterations: 0,
        };
    }

    let mut deg = vec![0.0_f64; n_nodes];
    let mut adj: Vec<Vec<(usize, f64, f64, f64)>> = vec![Vec::new(); n_nodes];
    let mut total_w = 0.0_f64;
    for e in edges {
        if e.u >= n_nodes || e.v >= n_nodes || e.u == e.v || e.weight <= 0.0 {
            continue;
        }
        let c = e.delta_uv_rad.cos();
        let s = e.delta_uv_rad.sin();
        // H_{u,v} = w * e^{+i delta_uv}, H_{v,u} = w * e^{-i delta_uv}
        adj[e.u].push((e.v, e.weight, c, s));
        adj[e.v].push((e.u, e.weight, c, -s));
        deg[e.u] += e.weight;
        deg[e.v] += e.weight;
        total_w += e.weight;
    }

    // Deterministic non-uniform initialization to avoid symmetric cancellation
    let mut vec_re: Vec<f64> = (0..n_nodes).map(|i| ((i as f64) * 0.618_033_988_7).cos()).collect();
    let mut vec_im: Vec<f64> = (0..n_nodes).map(|i| ((i as f64) * 0.618_033_988_7).sin()).collect();
    let mut next_re = vec![0.0_f64; n_nodes];
    let mut next_im = vec![0.0_f64; n_nodes];

    let mut iters_done = 0;
    for it in 0..max_iters.max(1) {
        iters_done = it + 1;
        for i in 0..n_nodes {
            let di = deg[i].max(1e-12);
            let mut acc_re = vec_re[i];
            let mut acc_im = vec_im[i];
            for &(j, w, c, s) in &adj[i] {
                let scale = w / di;
                // (c + i s) * (vec_re[j] + i vec_im[j])
                acc_re += scale * (c * vec_re[j] - s * vec_im[j]);
                acc_im += scale * (c * vec_im[j] + s * vec_re[j]);
            }
            next_re[i] = acc_re;
            next_im[i] = acc_im;
        }
        let norm: f64 = next_re
            .iter()
            .zip(next_im.iter())
            .map(|(&r, &im)| r * r + im * im)
            .sum::<f64>()
            .sqrt()
            .max(1e-12);
        let mut max_step = 0.0_f64;
        for i in 0..n_nodes {
            let nr = next_re[i] / norm;
            let ni = next_im[i] / norm;
            max_step = max_step.max((nr - vec_re[i]).hypot(ni - vec_im[i]));
            vec_re[i] = nr;
            vec_im[i] = ni;
        }
        if max_step < 1e-10 {
            break;
        }
    }

    let phases_rad: Vec<f64> = vec_re
        .iter()
        .zip(vec_im.iter())
        .map(|(&r, &im)| im.atan2(r))
        .collect();

    let edge_consistency = if total_w > 0.0 {
        let mut weighted_cos = 0.0_f64;
        for e in edges {
            if e.u < n_nodes && e.v < n_nodes && e.u != e.v && e.weight > 0.0 {
                let diff = (phases_rad[e.u] - phases_rad[e.v]) - e.delta_uv_rad;
                weighted_cos += e.weight * diff.cos();
            }
        }
        weighted_cos / total_w
    } else {
        1.0
    };

    // Approximate cycle presence check on connected component count vs undirected unique edge count:
    let unique_edges = edges
        .iter()
        .filter(|e| e.u < n_nodes && e.v < n_nodes && e.u != e.v && e.weight > 0.0)
        .count();
    let has_cycles = unique_edges >= n_nodes;

    SyncResult {
        phases_rad,
        edge_consistency,
        mean_degree: (2.0 * unique_edges as f64) / (n_nodes.max(1) as f64),
        has_cycles,
        iterations: iters_done,
    }
}

/// Evaluates aligned circular concentration `(1/N) |sum_i e^{i (recovered_i - truth_i)}|`.
pub fn circular_concentration(recovered: &[f64], truth: &[f64]) -> f64 {
    let n = recovered.len().min(truth.len());
    if n == 0 {
        return 1.0;
    }
    let mut sum_re = 0.0_f64;
    let mut sum_im = 0.0_f64;
    for i in 0..n {
        let d = recovered[i] - truth[i];
        sum_re += d.cos();
        sum_im += d.sin();
    }
    sum_re.hypot(sum_im) / (n as f64)
}
