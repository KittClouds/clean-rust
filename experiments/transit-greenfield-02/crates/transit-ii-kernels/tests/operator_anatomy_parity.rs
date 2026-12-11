//! Stage I Operator Anatomy & Conditional GLS exact numerical parity tests.
use transit_ii_kernels::conditional_gls::{
    conditional_gls_select, CandidateObs, ResidualCovarianceModel,
};
use transit_ii_kernels::identity_residual::{
    normalize_vec, BiSubspaceTransport, CenteredResidualTransport, FactoredQueryCompiler,
    RelationalExitBand, SharedSubspacePath, UnionSubspaceCompiler,
};
use transit_kernels::info::{cholesky_spd, invert_spd_from_chol, task_mse, ConditionalInnovationGls};
use transit_kernels::spectral::DenseMap;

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

fn ortho_rows(rows: usize, cols: usize, rng: &mut Lcg) -> Vec<f64> {
    let mut m = vec![0.0_f64; rows * cols];
    for r in 0..rows {
        for c in 0..cols {
            m[r * cols + c] = rng.next_normal();
        }
        for p in 0..r {
            let dot: f64 = (0..cols).map(|c| m[r * cols + c] * m[p * cols + c]).sum();
            for c in 0..cols {
                let pv = m[p * cols + c];
                m[r * cols + c] -= dot * pv;
            }
        }
        let nrm = m[r * cols..(r + 1) * cols].iter().map(|v| v * v).sum::<f64>().sqrt();
        for c in 0..cols {
            m[r * cols + c] /= nrm.max(1e-12);
        }
    }
    m
}

fn dense_apply_affine(m: &DenseMap, a: &[f64], x: &[f64]) -> Vec<f64> {
    let mut out = m.matvec(x);
    for (o, &ai) in out.iter_mut().zip(a.iter()) {
        *o += ai;
    }
    out
}

#[test]
fn test_shared_and_bi_subspace_contraction_contract_and_path_parity() {
    let mut rng = Lcg(20261211);
    let d = 64usize;
    let r = 8usize;
    let v = ortho_rows(r, d, &mut rng);

    let mut hops = Vec::new();
    for _ in 0..4 {
        // Construct contractive K = Q1 * diag(0.5..0.95) * Q2^T (||K||_op <= 0.95 <= 1.0)
        let q1 = ortho_rows(r, r, &mut rng);
        let q2 = ortho_rows(r, r, &mut rng);
        let mut k_mat = vec![0.0_f64; r * r];
        for i in 0..r {
            for j in 0..r {
                let mut s = 0.0;
                for m in 0..r {
                    let sig = 0.95 - 0.05 * (m as f64);
                    s += q1[m * r + i] * sig * q2[m * r + j];
                }
                k_mat[i * r + j] = s;
            }
        }
        let mu_in: Vec<f64> = (0..d).map(|_| 0.1 * rng.next_normal()).collect();
        let shift_b: Vec<f64> = (0..d).map(|_| 0.08 * rng.next_normal()).collect();
        let op = CenteredResidualTransport { dim: d, rank: r, basis_v: v.clone(), k_mat, mu_in, shift_b };
        assert!(op.max_basis_ortho_error() < 1e-12);
        assert!(op.k_operator_norm() <= 1.0 + 1e-9);
        hops.push(op);
    }

    let x: Vec<f64> = (0..d).map(|_| rng.next_normal()).collect();
    // Sequential vs SharedSubspacePath parity
    let mut seq = x.clone();
    for h in &hops {
        let (md, ad) = h.to_dense_affine();
        let fh = h.apply(&x);
        let f_dense = dense_apply_affine(&md, &ad, &x);
        let err_single = fh.iter().zip(f_dense.iter()).map(|(a, b)| (a - b).abs()).fold(0.0_f64, f64::max);
        assert!(err_single < 1e-12, "single op dense parity err={}", err_single);
        seq = h.apply(&seq);
    }

    let compiled = SharedSubspacePath::compile(&hops);
    let comp_out = compiled.apply(&x);
    let path_err = seq.iter().zip(comp_out.iter()).map(|(a, b)| (a - b).abs()).fold(0.0_f64, f64::max);
    assert!(path_err < 1e-12, "4-hop SharedSubspacePath parity failed: {}", path_err);

    // Proof of Improvement #2: U != V with ||K||_op <= 1 can violate contraction ||M||_op > 1!
    // Take 2D: V = e_0^T, U = e_1^T, K = [[0]]: M = I - e_1 e_0^T -> M * [1, -1]^T = [1, -2]^T (norm sqrt(5) > sqrt(2)!)
    let bi = BiSubspaceTransport {
        dim: 2,
        rank: 1,
        basis_v_in: vec![1.0, 0.0],
        basis_u_out: vec![0.0, 1.0],
        k_mat: vec![0.0],
        mu_in: vec![0.0, 0.0],
        shift_b: vec![0.0, 0.0],
    };
    let (m_bi, _) = bi.to_dense_affine();
    let v_probe = [1.0, -1.0];
    let mv = m_bi.matvec(&v_probe);
    let norm_ratio = (mv[0] * mv[0] + mv[1] * mv[1]) / (v_probe[0] * v_probe[0] + v_probe[1] * v_probe[1]);
    assert!(norm_ratio > 2.4, "Bi-subspace U!=V norm amplification failed to trigger: {}", norm_ratio);
}

#[test]
fn test_union_subspace_compiler_and_factored_single_vector_equivalence() {
    let mut rng = Lcg(987654);
    let d = 48usize;
    let r = 6usize;
    let mut hops = Vec::new();
    for _ in 0..3 {
        let vin = ortho_rows(r, d, &mut rng);
        let uout = ortho_rows(r, d, &mut rng);
        let k_mat: Vec<f64> = (0..r * r).map(|_| 0.4 * rng.next_normal()).collect();
        let mu_in: Vec<f64> = (0..d).map(|_| 0.1 * rng.next_normal()).collect();
        let shift_b: Vec<f64> = (0..d).map(|_| 0.05 * rng.next_normal()).collect();
        hops.push(BiSubspaceTransport { dim: d, rank: r, basis_v_in: vin, basis_u_out: uout, k_mat, mu_in, shift_b });
    }
    let compiler = UnionSubspaceCompiler::compile(&hops, 1e-12);
    assert!(compiler.union_rank <= 3 * 2 * r && compiler.union_rank > 0);
    let x: Vec<f64> = (0..d).map(|_| rng.next_normal()).collect();
    let mut seq = x.clone();
    for h in &hops {
        seq = h.apply(&seq);
    }
    let comp = compiler.apply(&x);
    let err = seq.iter().zip(comp.iter()).map(|(a, b)| (a - b).abs()).fold(0.0_f64, f64::max);
    assert!(err < 1e-11, "UnionSubspaceCompiler 3-hop parity failed: {}", err);

    // Improvement #1: Factored two-head single-vector equivalence!
    let y_aff: Vec<f64> = (0..d).map(|_| rng.next_normal()).collect();
    let xh = normalize_vec(&x);
    let ah = normalize_vec(&y_aff);
    let kappa = 2.75_f64;
    let q_fused = FactoredQueryCompiler::fuse(&x, &y_aff, kappa);
    let unnorm_norm = xh.iter().zip(ah.iter()).map(|(&xi, &ai)| (xi + kappa * ai).powi(2)).sum::<f64>().sqrt();

    let mut scores_direct = Vec::new();
    let mut scores_fused = Vec::new();
    for _ in 0..32 {
        let cand = normalize_vec(&(0..d).map(|_| rng.next_normal()).collect::<Vec<_>>());
        let s_dir: f64 = cand.iter().enumerate().map(|(i, &ci)| ci * (xh[i] + kappa * ah[i])).sum();
        let s_fus: f64 = cand.iter().zip(q_fused.iter()).map(|(&ci, &qi)| ci * qi).sum();
        assert!((s_dir - s_fus * unnorm_norm).abs() < 1e-12, "Factored single-vector identity failed");
        scores_direct.push(s_dir);
        scores_fused.push(s_fus);
    }

    // Also test RelationalExitBand kappa=1 gives normalized original vector
    let band = RelationalExitBand { dim: d, rank: r, band_basis: ortho_rows(r, d, &mut rng) };
    let z_unit = normalize_vec(&x);
    let ex1 = band.apply_exit(&z_unit, 1.0);
    let err_b1 = z_unit.iter().zip(ex1.iter()).map(|(a, b)| (a - b).abs()).fold(0.0_f64, f64::max);
    assert!(err_b1 < 1e-12);
}

#[test]
fn test_conditional_gls_parity_against_joint_block_and_duplicate_rejection() {
    let mut rng = Lcg(777333);
    let d = 6usize;
    let total_m = 8usize; // 4 candidates of dim 2 each (with candidates 0 & 1 correlated, candidate 3 duplicate of 0!)

    let mut res_samples = vec![0.0_f64; 300 * total_m];
    for s in 0..300 {
        let trunk = [rng.next_normal(), rng.next_normal()];
        for c in 0..4 {
            for j in 0..2 {
                let v = if c < 2 {
                    0.85 * trunk[j] + 0.3 * rng.next_normal()
                } else if c == 2 {
                    0.6 * rng.next_normal()
                } else {
                    // Near-exact duplicate of candidate 0!
                    res_samples[s * total_m + j] + 1e-4 * rng.next_normal()
                };
                res_samples[s * total_m + c * 2 + j] = v;
            }
        }
    }
    let cov_model = ResidualCovarianceModel::fit_shrinkage(&res_samples, 300, total_m, 0.02, 1e-6);

    let mut cands: Vec<CandidateObs> = Vec::new();
    for c in 0..4 {
        let h_raw = if c == 3 {
            cands[0].h_mat.data.clone()
        } else {
            ortho_rows(2, d, &mut rng)
        };
        cands.push(CandidateObs {
            id: format!("p{}", c),
            cost: 1.0,
            h_mat: DenseMap { rows: 2, cols: d, data: h_raw },
            slice_coords: vec![c * 2, c * 2 + 1],
        });
    }

    let mut prior = vec![0.0_f64; d * d];
    for i in 0..d {
        prior[i * d + i] = 1.0;
    }
    let l_task = DenseMap { rows: 2, cols: d, data: ortho_rows(2, d, &mut rng) };

    let res = conditional_gls_select(d, &prior, &cov_model, &cands, 2.0, Some(&l_task), true);
    assert_eq!(res.chosen_indices.len(), 2);
    // Candidate 3 (duplicate of candidate 0) must never be co-selected with 0!
    assert!(!(res.chosen_indices.contains(&0) && res.chosen_indices.contains(&3)));

    // Verify Conditional GLS posterior precision matches direct Joint GLS block formula to < 1e-11!
    let mut stack_coords = Vec::new();
    let mut stack_h = Vec::new();
    for &idx in &res.chosen_indices {
        stack_coords.extend_from_slice(&cands[idx].slice_coords);
        stack_h.extend_from_slice(&cands[idx].h_mat.data);
    }
    let m_tot = stack_coords.len();
    let r_joint = cov_model.block(&stack_coords, &stack_coords);
    let mut gls_ref = ConditionalInnovationGls::isotropic(d, 1.0);
    gls_ref.prior_prec = prior.clone();
    let (j_ref, cov_ref) = gls_ref.joint_fisher(&DenseMap { rows: m_tot, cols: d, data: stack_h }, &r_joint).unwrap();
    let max_p_err = res.posterior_prec.iter().zip(j_ref.iter()).map(|(a, b)| (a - b).abs()).fold(0.0_f64, f64::max);
    let max_c_err = res.posterior_cov.iter().zip(cov_ref.iter()).map(|(a, b)| (a - b).abs()).fold(0.0_f64, f64::max);
    assert!(max_p_err < 1e-11 && max_c_err < 1e-11, "Conditional GLS vs direct block mismatch: {}, {}", max_p_err, max_c_err);
    let mse_ref = task_mse(&l_task, &cov_ref);
    assert!((res.predicted_task_mse - mse_ref).abs() < 1e-12);
    let _ = invert_spd_from_chol(&cholesky_spd(&j_ref, d).unwrap(), d);
}
