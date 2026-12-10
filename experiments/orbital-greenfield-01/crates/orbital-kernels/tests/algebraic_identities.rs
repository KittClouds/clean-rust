use std::f64::consts::{FRAC_PI_4, PI};

use orbital_kernels::aperture::{certified_orbital_topk, exhaustive_projective_topk};
use orbital_kernels::holonomy::bargmann_cycle_paired;
use orbital_kernels::local_orbit::LocalOrbitalTransform;
use orbital_kernels::orbit::{
    apply_canonical_j, dot_f64, fit_shared_angle, normalize_f32, phase_conditioned_dot,
    projective_similarity, SubspaceComplexStructure,
};
use orbital_kernels::sync::{spectral_angular_sync, SyncEdge};
use orbital_kernels::triangulation::{
    bargmann_3_paired, bargmann_imag_bound, complex_inner_paired, CompiledReferenceOperator,
};

#[test]
fn orbit_canonical_j_and_analytic_angle() {
    let x = normalize_f32(&[1.0, 2.0, -0.5, 0.75, 0.25, -1.5]);
    let jx = apply_canonical_j(&x);
    let jjx = apply_canonical_j(&jx);
    // J^2 = -I and x . (Jx) = 0
    assert!(dot_f64(&x, &jx).abs() < 1e-6);
    for (a, b) in x.iter().zip(jjx.iter()) {
        assert!((*a as f64 + *b as f64).abs() < 1e-6);
    }

    // Rotate x by exact theta = pi/4 and recover analytically
    let theta = FRAC_PI_4;
    let y: Vec<f32> = x
        .iter()
        .zip(jx.iter())
        .map(|(&xi, &jxi)| (theta.cos() * (xi as f64) + theta.sin() * (jxi as f64)) as f32)
        .collect();
    let fit = fit_shared_angle([(&x[..], &jx[..], &y[..])]);
    assert!((fit - theta).abs() < 1e-6);
    assert!((phase_conditioned_dot(&x, &jx, &y, fit) - 1.0).abs() < 1e-6);
    assert!((projective_similarity(&x, &jx, &y) - 1.0).abs() < 1e-6);
}

#[test]
fn local_orbit_preserves_norm_and_orthogonal_complement() {
    // Active subspace is span{e0, e1} in R^6
    let basis = vec![
        1.0, 0.0, // dim 0
        0.0, 1.0, // dim 1
        0.0, 0.0, // dim 2
        0.0, 0.0, // dim 3
        0.0, 0.0, // dim 4
        0.0, 0.0, // dim 5
    ];
    let j_sub = vec![0.0, -1.0, 1.0, 0.0];
    let cs = SubspaceComplexStructure {
        dim: 6,
        rank: 2,
        basis,
        j_sub,
    };
    let (sk, j2, vtv) = cs.constraint_residuals();
    assert!(sk < 1e-12 && j2 < 1e-12 && vtv < 1e-12);

    let op = LocalOrbitalTransform {
        theta_rad: 1.1,
        structure: cs,
    };
    let x = normalize_f32(&[0.6, -0.2, 0.5, -0.4, 0.3, 0.25]);
    let rx = op.apply(&x);
    assert!((dot_f64(&rx, &rx) - 1.0).abs() < 1e-5);
    // Components >= 2 are strictly outside V and untouched
    for i in 2..6 {
        assert!((rx[i] - x[i]).abs() < 1e-7);
    }
    let part = op.participation_coeff(&x);
    assert!((part - (x[0] * x[0] + x[1] * x[1]) as f64).abs() < 1e-5);
}

#[test]
fn triangulation_bound_gauge_and_compiled_rank2_parity() {
    let q = normalize_f32(&[0.8, 0.1, -0.3, 0.4, 0.2, -0.1]);
    let a = normalize_f32(&[0.5, 0.6, -0.2, 0.3, -0.1, 0.2]);
    let d = normalize_f32(&[0.1, -0.7, 0.5, 0.2, 0.4, 0.3]);

    let b3 = bargmann_3_paired(&q, &a, &d);
    let qa = complex_inner_paired(&q, &a);
    let rho = qa.0.hypot(qa.1);
    let bound = bargmann_imag_bound(rho);
    assert!(b3.1.abs() <= bound + 1e-12);

    // Phase-rotate all vertices independently; B_3 must remain invariant
    let rotate_vertex = |v: &[f32], alpha: f64| -> Vec<f32> {
        let (c, s) = (alpha.cos(), alpha.sin());
        let mut out = vec![0.0_f32; v.len()];
        for j in 0..(v.len() / 2) {
            let x = v[2 * j] as f64;
            let y = v[2 * j + 1] as f64;
            out[2 * j] = (c * x - s * y) as f32;
            out[2 * j + 1] = (s * x + c * y) as f32;
        }
        out
    };
    let b3_g = bargmann_3_paired(
        &rotate_vertex(&q, 0.7),
        &rotate_vertex(&a, -1.9),
        &rotate_vertex(&d, 2.3),
    );
    assert!((b3.0 - b3_g.0).abs() < 1e-5 && (b3.1 - b3_g.1).abs() < 1e-5);

    // Exact compiled rank-2 operator parity against direct linear sum of references
    let w1 = 0.75;
    let w2 = -1.25;
    let a2 = normalize_f32(&[-0.2, 0.5, 0.6, -0.1, 0.3, -0.4]);
    let naive = w1 * bargmann_3_paired(&q, &a, &d).1 + w2 * bargmann_3_paired(&q, &a2, &d).1;
    let compiled = CompiledReferenceOperator::compile(&q, &[(&a, w1), (&a2, w2)]);
    assert!((compiled.eval(&d) - naive).abs() < 1e-12);
}

#[test]
fn holonomy_reversal_and_sync_cycle_vs_tree() {
    let v0 = normalize_f32(&[0.9, 0.0, 0.1, 0.2]);
    let v1 = normalize_f32(&[0.6, 0.3, 0.4, -0.2]);
    let v2 = normalize_f32(&[0.2, 0.7, -0.3, 0.4]);
    let v3 = normalize_f32(&[-0.3, 0.5, 0.5, 0.3]);
    let (_, im_f, mag_f, ph_f) = bargmann_cycle_paired(&[&v0, &v1, &v2, &v3]);
    let (_, im_r, mag_r, ph_r) = bargmann_cycle_paired(&[&v0, &v3, &v2, &v1]);
    assert!((mag_f - mag_r).abs() < 1e-12);
    assert!((im_f + im_r).abs() < 1e-12);
    assert!((ph_f + ph_r).abs() < 1e-12);

    // Corrupted tree reports 1.0 consistency while dense graph exposes frustration (< 1.0)
    let tree_edges = vec![
        SyncEdge { u: 0, v: 1, delta_uv_rad: 0.4, weight: 1.0 },
        SyncEdge { u: 1, v: 2, delta_uv_rad: 0.4, weight: 1.0 },
        SyncEdge { u: 2, v: 3, delta_uv_rad: 0.4 + PI, weight: 1.0 }, // corrupted edge
    ];
    let tree_res = spectral_angular_sync(4, &tree_edges, 200);
    assert!(!tree_res.has_cycles);
    assert!((tree_res.edge_consistency - 1.0).abs() < 1e-6);

    let mut dense_edges = tree_edges;
    dense_edges.push(SyncEdge { u: 0, v: 2, delta_uv_rad: 0.8, weight: 1.0 });
    dense_edges.push(SyncEdge { u: 1, v: 3, delta_uv_rad: 0.8, weight: 1.0 });
    dense_edges.push(SyncEdge { u: 0, v: 3, delta_uv_rad: 1.2, weight: 1.0 });
    let dense_res = spectral_angular_sync(4, &dense_edges, 200);
    assert!(dense_res.has_cycles);
    assert!(dense_res.edge_consistency < 0.9);
}

#[test]
fn aperture_certified_union_matches_exact_when_certified() {
    let dim = 8;
    let q = normalize_f32(&[1.0, 0.2, -0.1, 0.0, 0.3, -0.2, 0.1, 0.0]);
    let jq = apply_canonical_j(&q);
    let mut flat = Vec::new();
    for i in 0..40 {
        let mut v = vec![0.0_f32; dim];
        for (d, vd) in v.iter_mut().enumerate().take(dim) {
            *vd = (((i * 7 + d * 13) % 19) as f32) - 9.0;
        }
        flat.extend_from_slice(&normalize_f32(&v));
    }
    let exact = exhaustive_projective_topk(&q, &jq, &flat, dim, 5);
    let cert = certified_orbital_topk(&q, &jq, &flat, dim, 8, 12, 5);
    assert_eq!(exact.len(), 5);
    assert_eq!(cert.hits.len(), 5);
    if cert.certified_global_exact {
        for (a, b) in exact.iter().zip(cert.hits.iter()) {
            assert_eq!(a.index, b.index);
        }
    }
}
