//! Native Rust parity & invariance verification for Pass II (P2-01..P2-05) and Pass III (P3-01..P3-04) + degenerate cases.
use transit_kernels::info::{
    cholesky_spd, invert_spd_from_chol, task_mse, CandidateProbe, ConditionalInnovationGls,
    ImplicitPosteriorWoodbury, greedy_select_budgeted,
};
use transit_kernels::region::{RegionDescriptorF16, RegionDescriptorF32};
use transit_kernels::spectral::{AffineTransport, DenseMap, ObservabilityGramian, SpectralChannel};

struct Lcg(u64);
impl Lcg {
    fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.0
    }
    fn next_uniform(&mut self) -> f64 {
        ((self.next_u64() >> 11) as f64) / ((1u64 << 53) as f64)
    }
    fn next_normal(&mut self) -> f64 {
        let u1 = self.next_uniform().max(1e-12);
        let u2 = self.next_uniform();
        (-2.0 * u1.ln()).sqrt() * (2.0 * std::f64::consts::PI * u2).cos()
    }
}

fn gram_schmidt(cols: usize, rows: usize, rng: &mut Lcg) -> Vec<f64> {
    // Returns rows x cols with orthonormal rows (rows <= cols)
    let mut mat = vec![0.0; rows * cols];
    for r in 0..rows {
        for c in 0..cols {
            mat[r * cols + c] = rng.next_normal();
        }
        for prev in 0..r {
            let mut dot = 0.0;
            for c in 0..cols {
                dot += mat[r * cols + c] * mat[prev * cols + c];
            }
            for c in 0..cols {
                mat[r * cols + c] -= dot * mat[prev * cols + c];
            }
        }
        let norm: f64 = mat[r * cols..(r + 1) * cols].iter().map(|v| v * v).sum::<f64>().sqrt();
        for c in 0..cols {
            mat[r * cols + c] /= norm.max(1e-12);
        }
    }
    mat
}

#[test]
fn test_p2_01_heterogeneous_4hop_notch_and_affine_composition() {
    let mut rng = Lcg(20261210);
    // Dims [48, 64, 40, 56, 48], ranks [8, 12, 6, 10]
    let dims = [48usize, 64, 40, 56, 48];
    let ranks = [8usize, 12, 6, 10];
    let mut hops = Vec::new();
    for h in 0..4 {
        let u = gram_schmidt(dims[h + 1], ranks[h], &mut rng); // ranks[h] x dy
        let v = gram_schmidt(dims[h], ranks[h], &mut rng);     // ranks[h] x dx
        // Dense M = sum_k sigma_k u_k v_k^T
        let mut m = vec![0.0; dims[h + 1] * dims[h]];
        for k in 0..ranks[h] {
            let sig = 0.9 - 0.05 * (k as f64);
            for i in 0..dims[h + 1] {
                for j in 0..dims[h] {
                    m[i * dims[h] + j] += sig * u[k * dims[h + 1] + i] * v[k * dims[h] + j];
                }
            }
        }
        let bias: Vec<f64> = (0..dims[h + 1]).map(|_| 0.05 * rng.next_normal()).collect();
        hops.push(AffineTransport {
            linear: DenseMap { rows: dims[h + 1], cols: dims[h], data: m },
            bias,
        });
    }
    // Check explicit sequential application vs composed AffineTransport!
    let mut composed = hops[0].clone();
    for hop in &hops[1..] {
        composed = composed.compose(hop);
    }
    let x: Vec<f64> = (0..dims[0]).map(|_| rng.next_normal()).collect();
    let mut seq = x.clone();
    for h in &hops {
        seq = h.apply(&seq);
    }
    let comp = composed.apply(&x);
    let max_diff = seq.iter().zip(comp.iter()).map(|(a, b)| (a - b).abs()).fold(0.0_f64, f64::max);
    assert!(max_diff < 1e-12, "4-hop affine composition parity failed: {}", max_diff);

    // Zero-notch condition: orthogonal hop2 input vs hop1 output gives notch ~0; aligned gives >0
    let mut u1_col = vec![0.0; 64 * 8];
    let q_64 = gram_schmidt(64, 16, &mut rng); // rows 0..8 for B1^T, rows 8..16 for orthogonal A2
    for k in 0..8 {
        for i in 0..64 {
            u1_col[i * 8 + k] = q_64[k * 64 + i];
        }
    }
    let a2_orth = q_64[8 * 64..16 * 64].to_vec();
    let yc = &q_64[0..64];
    let (notch_orth, b_frac, a_frac) = SpectralChannel::station_notch_coupling(&u1_col, 8, &a2_orth, 8, yc);
    assert!(b_frac > 0.99 && a_frac < 1e-12 && notch_orth < 1e-12, "Orthogonal notch should vanish, got {}", notch_orth);

    let (notch_align, b2, a2) = SpectralChannel::station_notch_coupling(&u1_col, 8, &q_64[0..8 * 64], 8, yc);
    assert!(b2 > 0.99 && a2 > 0.99 && notch_align > 0.99, "Aligned notch should saturate ~1, got {}", notch_align);
}

#[test]
fn test_p2_04_observability_gramian_complementarity_and_singular_cases() {
    // Operator H1 observes dim 0..2; H2 observes dim 1..3; cancelling pair (H3 = -H1) vs complementary!
    let mut h1 = DenseMap::zeros(2, 4);
    h1.data[0] = 1.0;
    h1.data[5] = 1.0;

    let mut h2 = DenseMap::zeros(2, 4);
    h2.data[2] = 1.0;
    h2.data[7] = 1.0;

    let g_single = ObservabilityGramian::from_operators(4, &[&h1]);
    let g_comp = ObservabilityGramian::from_operators(4, &[&h1, &h2]);

    // Task L = e_2^T (3rd coord) is unobservable under H1 alone (trace residual > 0), observable under H1 + H2!
    let l_task = DenseMap { rows: 1, cols: 4, data: vec![0.0, 0.0, 1.0, 0.0] };
    // Regularized observability inverse: sigma_post = (1e-6 I + G_obs)^{-1}
    let eps = 1e-9;
    let mut reg_s = g_single.data.clone();
    let mut reg_c = g_comp.data.clone();
    for i in 0..4 {
        reg_s[i * 4 + i] += eps;
        reg_c[i * 4 + i] += eps;
    }
    let cs = cholesky_spd(&reg_s, 4).unwrap();
    let cc = cholesky_spd(&reg_c, 4).unwrap();
    let inv_s = invert_spd_from_chol(&cs, 4);
    let inv_c = invert_spd_from_chol(&cc, 4);
    let mse_s = task_mse(&l_task, &inv_s);
    let mse_c = task_mse(&l_task, &inv_c);
    assert!(mse_s > 1e8 && mse_c < 2.0, "Observability gap failed: single={}, comp={}", mse_s, mse_c);
}

#[test]
fn test_p2_05_region_split_bound_soundness_and_tightness() {
    let mut rng = Lcg(99887766);
    let d = 64usize;
    let r = 4usize;
    let n = 256usize;
    let vk = gram_schmidt(d, r, &mut rng); // r x d
    let mut anchor = vec![0.0; d];
    anchor[0] = 1.0;

    // Low-rank structured region near anchor: span mostly inside vk + tiny ortho jitter
    let mut vecs = vec![0.0_f32; n * d];
    for row in 0..n {
        let mut x = anchor.clone();
        for k in 0..r {
            let c = 0.25 * rng.next_normal();
            for j in 0..d {
                x[j] += c * vk[k * d + j];
            }
        }
        for xj in x.iter_mut().take(d) {
            *xj += 0.005 * rng.next_normal();
        }
        let norm = x.iter().map(|v| v * v).sum::<f64>().sqrt();
        for j in 0..d {
            vecs[row * d + j] = (x[j] / norm) as f32;
        }
    }
    let vk_f32: Vec<f32> = vk.iter().map(|&v| v as f32).collect();
    let desc = RegionDescriptorF32::build(&vecs, d, &vk_f32, r, (0..n).collect());
    let desc_f16 = RegionDescriptorF16::from_f32_calibrated(&desc, &vecs);
    assert!(desc_f16.byte_len() < desc.descriptor_bytes_f32());

    let mut violations = 0usize;
    let mut violations_f16 = 0usize;
    let mut split_wins = 0usize;
    for _ in 0..500 {
        // Generate random unit query
        let q_f64: Vec<f64> = (0..d).map(|_| rng.next_normal()).collect();
        let qn = q_f64.iter().map(|v| v * v).sum::<f64>().sqrt();
        let q: Vec<f32> = q_f64.iter().map(|&v| (v / qn) as f32).collect();
        let (u_min, u_sph, u_spl) = desc.upper_bound(&q);
        let u_f16 = desc_f16.upper_bound(&q);
        let mut max_true = -1.0_f32;
        for row in 0..n {
            let mut dot = 0.0_f32;
            for j in 0..d {
                dot += q[j] * vecs[row * d + j];
            }
            if dot > max_true {
                max_true = dot;
            }
        }
        if max_true > u_min + 1e-5 {
            violations += 1;
        }
        if max_true > u_f16 + 1e-5 {
            violations_f16 += 1;
        }
        if u_spl < u_sph - 1e-4 {
            split_wins += 1;
        }
    }
    assert_eq!(violations, 0, "Soundness violation in RegionDescriptorF32");
    assert_eq!(violations_f16, 0, "Soundness violation in RegionDescriptorF16");
    assert!(split_wins > 400, "Split bound should strictly tighten low-rank region ({}/500)", split_wins);
}

#[test]
fn test_p3_01_p3_02_woodbury_and_shared_trunk_saturation() {
    let mut rng = Lcg(55443322);
    // P3-02 parity: D=64, total_r=12
    let d = 64usize;
    let r = 12usize;
    let alpha = 1.5_f64;
    let mut u_rows = vec![0.0; r * d];
    for v in &mut u_rows {
        *v = 0.3 * rng.next_normal();
    }
    let wb = ImplicitPosteriorWoodbury::new(d, alpha, u_rows.clone());
    let (_, dual_inv, mi_wb) = wb.dual_matrix();

    // Build explicit D x D precision matrix (alpha I + U^T U) and invert
    let mut prec = vec![0.0; d * d];
    for i in 0..d {
        prec[i * d + i] = alpha;
    }
    for row in 0..r {
        let ur = &u_rows[row * d..(row + 1) * d];
        for i in 0..d {
            for j in 0..d {
                prec[i * d + j] += ur[i] * ur[j];
            }
        }
    }
    let chol = cholesky_spd(&prec, d).unwrap();
    let explicit_cov = invert_spd_from_chol(&chol, d);
    let mut max_cov_err = 0.0_f64;
    let mut e = vec![0.0; d];
    for col in 0..d {
        e.fill(0.0);
        e[col] = 1.0;
        let wb_col = wb.apply_cov(&e, &dual_inv);
        for row in 0..d {
            max_cov_err = max_cov_err.max((wb_col[row] - explicit_cov[row * d + col]).abs());
        }
        let var_wb = wb.functional_variance(&e, &dual_inv);
        max_cov_err = max_cov_err.max((var_wb - explicit_cov[col * d + col]).abs());
    }
    assert!(max_cov_err < 1e-12, "Woodbury posterior D=64 parity failed: {}", max_cov_err);

    // Explicit MI vs Woodbury MI
    let explicit_ld = transit_kernels::info::logdet_from_chol(&chol, d);
    let mi_explicit = 0.5 * (explicit_ld - (d as f64) * alpha.ln());
    assert!((mi_wb - mi_explicit).abs() < 1e-12, "MI parity failed: {} vs {}", mi_wb, mi_explicit);

    // P3-01 Shared-trunk Fisher saturation for K=1..16 observations sharing a trunk with noise_trunk=1.0, noise_leaf=1.0
    // Model: y_k = x + eps_trunk + eps_leaf_k for scalar x (d=1, h_stack = ones(K, 1))
    // True Sigma_noise = ones(K, K)*sigma_t^2 + I*sigma_l^2 -> J_true = 1 + K / (K * sigma_t^2 + sigma_l^2) < 1 + 1/sigma_t^2!
    let gls = ConditionalInnovationGls::isotropic(1, 0.0);
    let mut j_prev = 0.0;
    for k in [1usize, 4, 8, 16, 32] {
        let h_stack = DenseMap { rows: k, cols: 1, data: vec![1.0; k] };
        let mut sigma = vec![1.0; k * k]; // shared variance = 1.0
        for i in 0..k {
            sigma[i * k + i] += 1.0; // leaf variance = 1.0
        }
        let (j_mat, _) = gls.joint_fisher(&h_stack, &sigma).unwrap();
        let expected = (k as f64) / ((k as f64) + 1.0);
        assert!((j_mat[0] - expected).abs() < 1e-12, "Shared trunk scalar Fisher failed at K={}: {} vs {}", k, j_mat[0], expected);
        assert!(j_mat[0] < 1.0 && j_mat[0] >= j_prev);
        j_prev = j_mat[0];
    }
}

#[test]
fn test_p3_03_p3_04_budgeted_selector_vs_exhaustive() {
    let mut rng = Lcg(13579246);
    let d = 6usize;
    let n_cand = 8usize;
    let budget = 5.0_f64;
    let mut prior = vec![0.0; d * d];
    for i in 0..d {
        prior[i * d + i] = 1.0;
    }

    let mut cands = Vec::new();
    for idx in 0..n_cand {
        let cost = 0.8 + 1.4 * rng.next_uniform();
        let z = gram_schmidt(d, 2, &mut rng); // rank 2 observation
        let scale = 0.5 + 2.0 * rng.next_uniform();
        let mut gram = vec![0.0; d * d];
        for i in 0..d {
            for j in 0..d {
                for r in 0..2 {
                    gram[i * d + j] += scale * z[r * d + i] * z[r * d + j];
                }
            }
        }
        cands.push(CandidateProbe { id: format!("c{}", idx), cost, fisher_gram: gram });
    }

    let (chosen, mi_greedy, _) = greedy_select_budgeted(&prior, d, &cands, budget, None);
    assert!(!chosen.is_empty());

    // Exhaustive oracle over all 2^8 subsets
    let mut mi_opt = 0.0_f64;
    let prior_chol = cholesky_spd(&prior, d).unwrap();
    let prior_ld = transit_kernels::info::logdet_from_chol(&prior_chol, d);
    for mask in 0..(1usize << n_cand) {
        let mut cost = 0.0;
        let mut j = prior.clone();
        for (i, c) in cands.iter().enumerate().take(n_cand) {
            if (mask & (1 << i)) != 0 {
                cost += c.cost;
                for (dst, &src) in j.iter_mut().zip(c.fisher_gram.iter()) {
                    *dst += src;
                }
            }
        }
        if cost <= budget + 1e-12 {
            let cj = cholesky_spd(&j, d).unwrap();
            let mi = 0.5 * (transit_kernels::info::logdet_from_chol(&cj, d) - prior_ld);
            if mi > mi_opt {
                mi_opt = mi;
            }
        }
    }
    assert!(mi_greedy <= mi_opt + 1e-12 && mi_greedy >= 0.6 * mi_opt, "Greedy MI {} vs Opt {}", mi_greedy, mi_opt);
}
