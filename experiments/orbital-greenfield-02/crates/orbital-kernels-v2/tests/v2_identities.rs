use orbital_kernels_v2::geodesic::{normalize_f64_vec, spherical_exp_step, spherical_log_map};
use orbital_kernels_v2::orbit::{
    apply_canonical_j, dot_f64, normalize_f32, SubspaceShiftRotation,
};
use orbital_kernels_v2::polygon_aperture::{
    polygon_max_norm_on_unit_disk, run_greedy_polygon_overlaps,
};
use orbital_kernels_v2::tq_residual::refine_with_residual_bounds;
use std::f64::consts::PI;

#[test]
fn polygon_bounded_and_empty_cases() {
    // Square [-0.5, 0.5]^2 -> max norm corner at sqrt(0.5)
    let dirs = [0.0, 0.5 * PI, PI, 1.5 * PI];
    let ts = [0.5, 0.5, 0.5, 0.5];
    let p = polygon_max_norm_on_unit_disk(&dirs, &ts);
    assert!((p.u_poly - 0.5_f64.hypot(0.5)).abs() < 1e-6);

    // Antiparallel empty feasible region: x <= -0.5 and -x <= -0.5
    let emp = polygon_max_norm_on_unit_disk(&[0.0, PI], &[-0.5, -0.5]);
    assert_eq!(emp.status, "empty_antiparallel");
    assert_eq!(emp.u_poly, 0.0);
}

#[test]
fn greedy_controller_certifies_and_matches_exact() {
    let mut ab = Vec::with_capacity(200);
    for i in 0..200 {
        let ang = (i as f64) * 0.17;
        let r = if i < 10 { 0.88 - (i as f64) * 0.005 } else { 0.45 };
        ab.push((r * ang.cos(), r * ang.sin()));
    }
    let res = run_greedy_polygon_overlaps(&ab, 10, 160, 10, None);
    assert!(res.certified);
    assert_eq!(res.top_indices, (0..10).collect::<Vec<_>>());
}

#[test]
fn block_normalized_shift_preserves_complement_and_norm() {
    let basis = vec![1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0];
    let m_sub = vec![0.0, -1.0, 1.0, 0.0];
    let shift_sub = vec![0.4, -0.3];
    let op = SubspaceShiftRotation {
        dim: 4,
        rank: 2,
        basis,
        m_sub,
        shift_sub,
    };
    let x = normalize_f32(&[0.5, -0.2, 0.7, -0.4]);
    let y = op.apply_block_normalized(&x);
    assert!((dot_f64(&y, &y) - 1.0).abs() < 1e-5);
    assert!((y[2] - x[2]).abs() < 1e-7 && (y[3] - x[3]).abs() < 1e-7);

    // Zero active energy returns exact input
    let x_zero = normalize_f32(&[0.0, 0.0, 0.6, 0.8]);
    let y_zero = op.apply_block_normalized(&x_zero);
    assert!((y_zero[0] - x_zero[0]).abs() < 1e-7 && (y_zero[2] - x_zero[2]).abs() < 1e-7);
}

#[test]
fn residual_certified_refinement_covers_exact_topk() {
    let dim = 8;
    let q = normalize_f32(&[1.0, 0.1, -0.2, 0.3, 0.0, 0.1, -0.1, 0.2]);
    let jq = apply_canonical_j(&q);
    let mut flat = Vec::new();
    let mut approx = Vec::new();
    let mut slack = Vec::new();
    for i in 0..80 {
        let mut d = vec![0.0_f32; dim];
        for (j, dj) in d.iter_mut().enumerate() {
            *dj = (((i * 11 + j * 7) % 23) as f32) - 11.0;
        }
        let du = normalize_f32(&d);
        let true_sc = dot_f64(&q, &du).hypot(dot_f64(&jq, &du));
        let noise = (((i % 5) as f64) - 2.0) * 0.015;
        approx.push(true_sc + noise);
        slack.push(0.031);
        flat.extend_from_slice(&du);
    }
    let out = refine_with_residual_bounds(&q, Some(&jq), &flat, dim, &approx, &slack, 5);
    assert!(out.certified_all_omitted);
    assert_eq!(out.top_indices.len(), 5);
}

#[test]
fn geodesic_exp_matches_exact_angle() {
    let q = normalize_f64_vec(&[1.0, 0.0, 0.0, 0.0]);
    let a = normalize_f64_vec(&[0.3, 0.7, 0.5, 0.1]);
    let tang = spherical_log_map(&q, &a, 2.8);
    let alpha = 0.25;
    let q2 = spherical_exp_step(&q, &tang, alpha);
    let q32: Vec<f32> = q.iter().map(|&v| v as f32).collect();
    let ang = dot_f64(&q32, &q2).clamp(-1.0, 1.0).acos();
    assert!((ang - alpha).abs() < 1e-5);
}
