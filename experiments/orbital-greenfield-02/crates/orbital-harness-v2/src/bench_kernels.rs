use std::path::Path;
use std::time::Instant;

use anyhow::Result;
use orbital_kernels_v2::geodesic::{spherical_exp_step, spherical_log_map};
use orbital_kernels_v2::orbit::{
    apply_canonical_j, dot_f64, normalize_f32, LocalOrbitalTransform, SubspaceComplexStructure,
    SubspaceShiftRotation,
};
use orbital_kernels_v2::polygon_aperture::polygon_max_norm_on_unit_disk;
use serde::Serialize;

use crate::corpus_io::load_phxe1_dataset;

#[derive(Clone, Debug, Serialize)]
pub struct V2KernelBenchRow {
    pub contract: String,
    pub model_id: String,
    pub dim: usize,
    pub rank6_local_orbit_ns: f64,
    pub rank8_local_orbit_ns: f64,
    pub rank16_local_orbit_ns: f64,
    pub rank8_block_norm_shift_rot_ns: f64,
    pub polygon_8plane_solve_ns: f64,
    pub spherical_log_exp_ns: f64,
}

fn bench_rank(dim: usize, rank: usize, sample: &[f32], iters: usize) -> f64 {
    let mut basis = vec![0.0_f64; dim * rank];
    for r in 0..rank {
        basis[r * rank + r] = 1.0;
    }
    let mut j_sub = vec![0.0_f64; rank * rank];
    for p in 0..(rank / 2) {
        let a = 2 * p;
        let b = a + 1;
        j_sub[a * rank + b] = -1.0;
        j_sub[b * rank + a] = 1.0;
    }
    let op = LocalOrbitalTransform {
        theta_rad: 0.65,
        structure: SubspaceComplexStructure {
            dim,
            rank,
            basis,
            j_sub,
        },
    };
    let mut sink = 0.0_f32;
    let t0 = Instant::now();
    for _ in 0..iters {
        let out = op.apply(sample);
        sink += out[0];
    }
    std::hint::black_box(sink);
    t0.elapsed().as_nanos() as f64 / (iters as f64)
}

pub fn run_v2_kernel_benchmarks(hybrid_dir: &Path) -> Result<Vec<V2KernelBenchRow>> {
    let mut rows = Vec::new();
    for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"] {
        let ds = load_phxe1_dataset(hybrid_dir, "h0_scale", model_id)?;
        let dim = ds.dim;
        let sample = normalize_f32(&ds.span_vecs_flat[..dim]);
        let nbr = normalize_f32(&ds.span_vecs_flat[dim..2 * dim]);
        let q64: Vec<f64> = sample.iter().map(|&v| v as f64).collect();
        let n64: Vec<f64> = nbr.iter().map(|&v| v as f64).collect();

        let rank6_ns = bench_rank(dim, 6, &sample, 2000);
        let rank8_ns = bench_rank(dim, 8, &sample, 2000);
        let rank16_ns = bench_rank(dim, 16, &sample, 2000);

        // Block-normalized shift-plus-rotation rank 8
        let mut basis = vec![0.0_f64; dim * 8];
        let mut m_sub = vec![0.0_f64; 64];
        for r in 0..8 {
            basis[r * 8 + r] = 1.0;
            m_sub[r * 8 + r] = 0.8;
        }
        for p in 0..4 {
            let a = 2 * p;
            let b = a + 1;
            m_sub[a * 8 + b] = -0.6;
            m_sub[b * 8 + a] = 0.6;
        }
        let srop = SubspaceShiftRotation {
            dim,
            rank: 8,
            basis,
            m_sub,
            shift_sub: vec![0.05; 8],
        };
        let mut sink = 0.0_f32;
        let t_sr = Instant::now();
        for _ in 0..2000 {
            sink += srop.apply_block_normalized(&sample)[0];
        }
        std::hint::black_box(sink);
        let sr_ns = t_sr.elapsed().as_nanos() as f64 / 2000.0;

        // 8-plane polygon bound solve
        let dirs: Vec<f64> = (0..8).map(|i| (i as f64) * std::f64::consts::FRAC_PI_4).collect();
        let ts = [0.61, 0.54, 0.49, 0.41, 0.35, 0.42, 0.50, 0.57];
        let mut psink = 0.0_f64;
        let t_poly = Instant::now();
        for _ in 0..5000 {
            psink += polygon_max_norm_on_unit_disk(&dirs, &ts).u_poly;
        }
        std::hint::black_box(psink);
        let poly_ns = t_poly.elapsed().as_nanos() as f64 / 5000.0;

        // Geodesic log + exp step
        let _ = (dot_f64(&sample, &nbr), apply_canonical_j(&sample)[0]);
        let mut gsink = 0.0_f32;
        let t_geo = Instant::now();
        for _ in 0..2000 {
            let tg = spherical_log_map(&q64, &n64, 2.8);
            gsink += spherical_exp_step(&q64, &tg, 0.15)[0];
        }
        std::hint::black_box(gsink);
        let geo_ns = t_geo.elapsed().as_nanos() as f64 / 2000.0;

        rows.push(V2KernelBenchRow {
            contract: "orbital.v2-kernel-bench.v1".into(),
            model_id: model_id.into(),
            dim,
            rank6_local_orbit_ns: rank6_ns,
            rank8_local_orbit_ns: rank8_ns,
            rank16_local_orbit_ns: rank16_ns,
            rank8_block_norm_shift_rot_ns: sr_ns,
            polygon_8plane_solve_ns: poly_ns,
            spherical_log_exp_ns: geo_ns,
        });
    }
    Ok(rows)
}
