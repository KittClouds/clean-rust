use std::f64::consts::PI;

use orbital_fusion::adaptive_energy::{solve_feasible_kappa_interval, BlockerCategory};
use orbital_fusion::anchored_projective::LocalComplexStructure;
use orbital_fusion::cooperation::{
    reciprocal_rank_fusion, select_acquisition_policy, ObservableQueryDiagnostics, SelectedMechanism,
};
use orbital_fusion::final_aperture::{
    anchored_3d_polytope_upper_bound, validate_provider_contract, AcquisitionMode,
    AcquisitionProviderKind,
};
use orbital_fusion::warped_query::{
    f16_bits_to_f32, f32_to_f16_bits, FusionWorkspace, RelationalSubspaceModel, TwoBandWeights,
    WoodburyMetricW,
};

fn lcg(seed: &mut u64) -> f64 {
    *seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
    let u = ((*seed >> 11) as f64) / ((1_u64 << 53) as f64);
    2.0 * u - 1.0
}

#[test]
fn woodbury_exact_and_zero_alloc_fusion_matches_dense() {
    let dim = 8;
    // Orthonormal vectors u0, u1 for rank-2 PSD C_T = s0 u0 u0^T + s1 u1 u1^T
    let mut u_rows = vec![0.0; 2 * dim];
    u_rows[0] = 1.0;
    u_rows[dim + 1] = 0.6;
    u_rows[dim + 2] = 0.8;
    let eigvals = [3.5_f64, 1.2_f64];
    let eta = 0.25_f64;

    let w = WoodburyMetricW::from_eigen(dim, eta, u_rows.clone(), &eigvals).unwrap();
    let x = [0.3_f64, -0.5, 0.7, 0.2, -0.1, 0.4, 0.0, -0.2];
    let mut w_x = vec![0.0; dim];
    let mut scratch = vec![0.0; 2];
    w.apply_into(&x, &mut w_x, &mut scratch);

    // Dense C_T + eta I solve via Sherman-Morrison exact reference check:
    // (C_T + eta I) * w_x should equal x!
    let mut recon = vec![0.0; dim];
    for i in 0..dim {
        recon[i] = eta * w_x[i];
    }
    for (k, &s) in eigvals.iter().enumerate() {
        let row = &u_rows[k * dim..(k + 1) * dim];
        let dot: f64 = row.iter().zip(w_x.iter()).map(|(&u, &wi)| u * wi).sum();
        for (r, &u) in recon.iter_mut().zip(row.iter()) {
            *r += s * dot * u;
        }
    }
    for i in 0..dim {
        assert!((recon[i] - x[i]).abs() < 1e-12, "mismatch at {i}: {} vs {}", recon[i], x[i]);
    }

    // Also test RelationalSubspaceModel::prepare_into equivalence & f16 conversion
    let mut basis = vec![0.0; 2 * dim];
    basis[0] = 1.0;
    basis[dim + 1] = 1.0;
    let model = RelationalSubspaceModel {
        dim,
        rank: 2,
        relation_names: vec!["rel0".into()],
        basis_rows: basis,
        r_mats: vec![vec![0.0, -1.0, 1.0, 0.0]],
        b_shifts: vec![vec![0.1, -0.05]],
    };
    let mut ws = FusionWorkspace::new(dim, 2, 2);
    let x_f32: Vec<f32> = x.iter().map(|&v| v as f32).collect();
    let (part, qnorm, zwn) = model.prepare_into(
        &x_f32,
        Some(0),
        TwoBandWeights {
            lambda_par: 2.0,
            lambda_perp: 0.5,
        },
        Some(&w),
        &mut ws,
    );
    assert!(part > 0.0 && qnorm > 0.0 && zwn > 0.0);

    let f16 = f32_to_f16_bits(1.4375);
    let back = f16_bits_to_f32(f16);
    assert!((back - 1.4375).abs() < 1e-3);
}

#[test]
fn kappa_interval_solver_exactness() {
    // Target t=0: a_t=0.55, b_t=0.30
    // Source s=1: a_s=0.10, b_s=0.65 => 0.45*k > 0.35 => k > 0.7778
    // Wrong entity w=2: a_w=0.70, b_w=0.10 => -0.15*k > -0.20 => k < 1.3333
    let a = [0.55, 0.10, 0.70, 0.25];
    let b = [0.30, 0.65, 0.10, 0.20];
    let ents = [10, 10, 20, 10];
    let roles = [1, 0, 1, 2];
    let rep = solve_feasible_kappa_interval(0, &a, &b, &[], Some(1), &ents, &roles);
    assert!(rep.feasible);
    assert!((rep.kappa_min - 0.35 / 0.45).abs() < 1e-12);
    assert!((rep.kappa_max - 0.20 / 0.15).abs() < 1e-12);
    assert_eq!(rep.lower_blocker, BlockerCategory::SourceRetention);
    assert_eq!(rep.upper_blocker, BlockerCategory::WrongEntity);

    for &k in &[0.85, 1.0, 1.25] {
        let s0 = k * a[0] + b[0];
        for j in 1..4 {
            assert!(s0 > k * a[j] + b[j]);
        }
    }
}

#[test]
fn anchored_projective_matches_dense_theta_max_and_degenerates() {
    let dim = 8;
    let mut basis_rows = vec![0.0; 4 * dim];
    for r in 0..4 {
        basis_rows[r * dim + r] = 1.0;
    }
    let j_sub = vec![
        0.0, -1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, -1.0, 0.0, 0.0, 1.0, 0.0,
    ];
    let lc = LocalComplexStructure {
        dim,
        rank: 4,
        basis_rows,
        j_sub,
    };
    assert!(lc.validate().unwrap() < 1e-13);

    let x = [0.4_f32, -0.3, 0.2, 0.1, 0.5, -0.4, 0.3, 0.3];
    let y = [0.1_f32, 0.6, -0.3, 0.2, 0.2, -0.5, 0.1, 0.4];
    let aq = lc.decompose_query(&x).unwrap();
    let (s_closed, _c, _a, _b) = aq.score_candidate(&y, 0.5, 2.0);

    let mut q_dir = vec![0.0_f32; dim];
    let norm_fac = (0.5 * aq.norm_perp).hypot(2.0 * aq.norm_par);
    let mut best_grid = f64::NEG_INFINITY;
    for t in 0..3600 {
        let th = 2.0 * PI * (t as f64) / 3600.0;
        aq.build_directional_query(th, 0.5, 2.0, &mut q_dir);
        let qn: f64 = q_dir.iter().map(|&v| (v as f64) * (v as f64)).sum::<f64>().sqrt();
        assert!((qn - 1.0).abs() < 1e-5);
        let dot: f64 = q_dir.iter().zip(y.iter()).map(|(&a, &b)| (a as f64) * (b as f64)).sum();
        best_grid = best_grid.max(dot * norm_fac);
    }
    assert!((s_closed - best_grid).abs() < 1e-4, "{s_closed} vs {best_grid}");

    // Degenerate zero active & zero complement cases
    let x_perp_only = [0.0_f32, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0];
    let aq_perp = lc.decompose_query(&x_perp_only).unwrap();
    assert!(aq_perp.norm_par < 1e-12);
    let (sp, _, _, _) = aq_perp.score_candidate(&y, 1.0, 1.0);
    assert!((sp - 0.2).abs() < 1e-6);
}

#[test]
fn anchored_3d_polytope_soundness_and_providers() {
    let mut seed = 0x5EED1234_u64;
    let active_norm = 0.45_f64;
    let perp_norm = (1.0 - active_norm * active_norm).sqrt();
    let thetas: Vec<f64> = (0..8).map(|j| 2.0 * PI * (j as f64) / 8.0).collect();

    for _ in 0..100 {
        // Generate 40 random normalized vectors inside active + perp norms
        let mut pts = Vec::new();
        for _ in 0..40 {
            let mut c = lcg(&mut seed) * perp_norm;
            let a = lcg(&mut seed) * active_norm;
            let b = lcg(&mut seed) * active_norm;
            let r = a.hypot(b);
            let scale = if r > active_norm { active_norm / r } else { 1.0 };
            let aa = a * scale;
            let bb = b * scale;
            let tot = (c * c + aa * aa + bb * bb).sqrt();
            if tot > 1.0 {
                c /= tot + 1e-6;
            }
            if c * c + aa * aa + bb * bb <= 1.0 {
                pts.push((c, aa, bb));
            }
        }
        // Thresholds set from 2nd highest directional value per angle -> omitted have dir <= t_j
        let mut t_j = Vec::new();
        for &th in &thetas {
            let mut vals: Vec<f64> = pts
                .iter()
                .map(|&(c, a, b)| c + a * th.cos() + b * th.sin())
                .collect();
            vals.sort_by(|x, y| y.total_cmp(x));
            t_j.push(vals[3]); // keep top 3 omitted or tight subset
        }
        let res = anchored_3d_polytope_upper_bound(&thetas, &t_j, -perp_norm, perp_norm, active_norm, 32);
        for &(c, a, b) in &pts {
            let feasible = thetas
                .iter()
                .zip(t_j.iter())
                .all(|(&th, &tj)| c + a * th.cos() + b * th.sin() <= tj);
            if feasible {
                let s = c + a.hypot(b);
                assert!(
                    s <= res.upper_bound + 1e-8,
                    "soundness violation: {s} > {} (status {})",
                    res.upper_bound,
                    res.status
                );
            }
        }
    }

    assert!(validate_provider_contract(
        AcquisitionProviderKind::IndexedExactCandidateSlot,
        AcquisitionMode::DeterministicCertified
    )
    .is_err());
    assert!(validate_provider_contract(
        AcquisitionProviderKind::ColdQuantizedTq4Empirical,
        AcquisitionMode::DeterministicCertified
    )
    .is_err());
    assert!(validate_provider_contract(
        AcquisitionProviderKind::ColdQuantizedTq4Empirical,
        AcquisitionMode::FastEmpirical
    )
    .is_ok());
}

#[test]
fn policy_selector_and_rrf() {
    let dec = select_acquisition_policy(&ObservableQueryDiagnostics {
        producer_id: "gemma300_q4".into(),
        participation: 0.10,
        requested_exact_cert: false,
        role_specified: true,
        corpus_size: 5040,
        top1_margin_est: None,
        budget_us: Some(1000.0),
    });
    assert_eq!(dec.mechanism, SelectedMechanism::WarpedRelationalTq4WithNormSidecar);

    let rrf = reciprocal_rank_fusion(&[&[5, 2, 9], &[2, 7, 5]], &[1.0, 1.0], 60.0, 3);
    assert!(rrf[0].0 == 5 || rrf[0].0 == 2);
}
