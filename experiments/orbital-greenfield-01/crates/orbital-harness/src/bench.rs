use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::time::Instant;

use anyhow::Result;
use orbital_kernels::aperture::{certified_orbital_topk, exhaustive_cosine_topk, exhaustive_projective_topk};
use orbital_kernels::holonomy::bargmann_cycle_paired;
use orbital_kernels::local_orbit::LocalOrbitalTransform;
use orbital_kernels::orbit::{apply_canonical_j, fit_shared_angle, SubspaceComplexStructure};
use orbital_kernels::sync::{circular_concentration, spectral_angular_sync, SyncEdge};
use orbital_kernels::triangulation::{bargmann_3_paired, bargmann_imag_bound, CompiledReferenceOperator};
use phoenix_turboquant::{SearchKernel, SearchScratch as TqSearchScratch, VerifiedQuantizedIndex};
use serde::Serialize;

use crate::corpus_io::load_phxe1_dataset;

#[derive(Clone, Debug, Serialize)]
pub struct KernelBenchReport {
    pub contract: String,
    pub model_id: String,
    pub dim: usize,
    pub corpus_spans: usize,
    pub query_count: usize,
    pub cosine_exhaustive_mean_us: f64,
    pub projective_exhaustive_mean_us: f64,
    pub aperture_m8_l20_mean_us: f64,
    pub aperture_m8_l20_recall10: f64,
    pub aperture_m8_l20_cert_rate: f64,
    pub aperture_m8_l20_mean_union: f64,
    pub aperture_m16_l10_mean_us: f64,
    pub aperture_m16_l10_recall10: f64,
    pub aperture_m16_l10_cert_rate: f64,
    pub aperture_m16_l10_mean_union: f64,
    pub tq4_m8_shortlist_recall10: f64,
    pub tq4_m8_mean_us: f64,
    pub orbit_local_rank16_apply_ns: f64,
    pub orbit_subspace_residuals: (f64, f64, f64),
    pub triangulation_bound_max_err: f64,
    pub compiled_ref_op_max_err: f64,
    pub holonomy_4cycle_gauge_err: f64,
    pub sync_ring_concentration: f64,
}

pub fn run_kernel_benchmarks(hybrid_dir: &Path) -> Result<Vec<KernelBenchReport>> {
    let mut reports = Vec::new();
    for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"] {
        let ds = load_phxe1_dataset(hybrid_dir, "h0_scale", model_id)?;
        let dim = ds.dim;
        let tq_path = hybrid_dir.join(format!("indexes/h0_scale/phxq1/{model_id}.b4.phxq1"));
        let tq_idx = VerifiedQuantizedIndex::open(&tq_path)?;
        let row_by_subject: HashMap<u64, usize> = ds
            .spans
            .iter()
            .enumerate()
            .map(|(i, sp)| (sp.numeric_id, i))
            .collect();

        let qvecs: Vec<&[f32]> = ds.queries.iter().map(|q| ds.query_vecs[&q.id].as_slice()).collect();
        let j_qvecs: Vec<Vec<f32>> = qvecs.iter().map(|q| apply_canonical_j(q)).collect();

        // 1. Exhaustive cosine timing
        let tc = Instant::now();
        for q in &qvecs {
            let _ = exhaustive_cosine_topk(q, &ds.span_vecs_flat, dim, 10);
        }
        let cos_us = (tc.elapsed().as_secs_f64() * 1e6) / (qvecs.len() as f64);

        // 2. Exhaustive projective timing + reference top-10
        let tp = Instant::now();
        let mut exact_proj_top10 = Vec::with_capacity(qvecs.len());
        for (q, jq) in qvecs.iter().zip(j_qvecs.iter()) {
            let res = exhaustive_projective_topk(q, jq, &ds.span_vecs_flat, dim, 10);
            exact_proj_top10.push(res.into_iter().map(|h| h.index).collect::<HashSet<_>>());
        }
        let proj_us = (tp.elapsed().as_secs_f64() * 1e6) / (qvecs.len() as f64);

        // 3. Certified Aperture M=8, L=20 and M=16, L=10
        let run_ap = |m: usize, l: usize| -> (f64, f64, f64, f64) {
            let t0 = Instant::now();
            let mut rec = 0.0;
            let mut cert = 0usize;
            let mut uni = 0usize;
            for (qi, (q, jq)) in qvecs.iter().zip(j_qvecs.iter()).enumerate() {
                let res = certified_orbital_topk(q, jq, &ds.span_vecs_flat, dim, m, l, 10);
                let got: HashSet<usize> = res.hits.iter().map(|h| h.index).collect();
                let inter = got.intersection(&exact_proj_top10[qi]).count() as f64;
                rec += inter / 10.0;
                if res.certified_global_exact {
                    cert += 1;
                }
                uni += res.union_size;
            }
            let nq = qvecs.len() as f64;
            (
                (t0.elapsed().as_secs_f64() * 1e6) / nq,
                rec / nq,
                (cert as f64) / nq,
                (uni as f64) / nq,
            )
        };
        let (m8_us, m8_rec, m8_cert, m8_uni) = run_ap(8, 20);
        let (m16_us, m16_rec, m16_cert, m16_uni) = run_ap(16, 10);

        // 4. Approximate TurboQuant 4-bit M=8 directional union (no global certificate claimed)
        let mut tq_scratch = TqSearchScratch::new(dim, 20);
        let mut tq_hits = Vec::with_capacity(20);
        let ttq = Instant::now();
        let mut tq_rec = 0.0;
        for (qi, (q, jq)) in qvecs.iter().zip(j_qvecs.iter()).enumerate() {
            let mut union_idx = HashSet::new();
            for j in 0..8 {
                let theta = (2.0 * std::f64::consts::PI * (j as f64)) / 8.0;
                let (c, s) = (theta.cos() as f32, theta.sin() as f32);
                let dir_q: Vec<f32> = q.iter().zip(jq.iter()).map(|(&a, &b)| c * a + s * b).collect();
                tq_idx.search_into(&dir_q, 20, SearchKernel::Auto, &mut tq_scratch, &mut tq_hits)?;
                for h in &tq_hits {
                    if let Some(&idx) = row_by_subject.get(&h.subject_id) {
                        union_idx.insert(idx);
                    }
                }
            }
            let mut ref_scores: Vec<(usize, f64)> = union_idx
                .into_iter()
                .map(|idx| {
                    let y = &ds.span_vecs_flat[idx * dim..(idx + 1) * dim];
                    (idx, orbital_kernels::orbit::projective_similarity(q, jq, y))
                })
                .collect();
            ref_scores.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            let got: HashSet<usize> = ref_scores.into_iter().take(10).map(|x| x.0).collect();
            tq_rec += (got.intersection(&exact_proj_top10[qi]).count() as f64) / 10.0;
        }
        let tq_us = (ttq.elapsed().as_secs_f64() * 1e6) / (qvecs.len() as f64);

        // 5. LocalOrbit rank-16 speed & constraint residuals
        let k_sub = 16usize;
        let mut basis = vec![0.0_f64; dim * k_sub];
        let mut j_sub = vec![0.0_f64; k_sub * k_sub];
        for r in 0..k_sub {
            basis[r * k_sub + r] = 1.0;
        }
        for b in 0..(k_sub / 2) {
            j_sub[(2 * b) * k_sub + (2 * b + 1)] = -1.0;
            j_sub[(2 * b + 1) * k_sub + (2 * b)] = 1.0;
        }
        let sc_struct = SubspaceComplexStructure {
            dim,
            rank: k_sub,
            basis,
            j_sub,
        };
        let sub_res = sc_struct.constraint_residuals();
        let local_op = LocalOrbitalTransform {
            theta_rad: 0.4,
            structure: sc_struct,
        };
        let tloc = Instant::now();
        for _ in 0..1000 {
            let _ = std::hint::black_box(local_op.apply(qvecs[0]));
        }
        let loc_ns = (tloc.elapsed().as_secs_f64() * 1e9) / 1000.0;
        let _ = fit_shared_angle(std::iter::empty::<(&[f32], &[f32], &[f32])>());

        // 6. Triangulation & Compiled Reference Operator exact check
        let a_ref = &ds.span_vecs_flat[0..dim];
        let b_ref = &ds.span_vecs_flat[dim..2 * dim];
        let refs_weighted = vec![(a_ref, 0.7), (b_ref, -0.3)];
        let comp = CompiledReferenceOperator::compile(qvecs[0], &refs_weighted);
        let mut max_comp_err = 0.0_f64;
        let mut max_bnd_excess = 0.0_f64;
        for i in 2..66 {
            let d = &ds.span_vecs_flat[i * dim..(i + 1) * dim];
            let explicit = 0.7 * bargmann_3_paired(qvecs[0], a_ref, d).1 - 0.3 * bargmann_3_paired(qvecs[0], b_ref, d).1;
            max_comp_err = max_comp_err.max((explicit - comp.eval(d)).abs());
            let b3 = bargmann_3_paired(qvecs[0], a_ref, d);
            let qa = orbital_kernels::triangulation::complex_inner_paired(qvecs[0], a_ref);
            let bound = bargmann_imag_bound(qa.0.hypot(qa.1));
            max_bnd_excess = max_bnd_excess.max((b3.1.abs() - bound).max(0.0));
        }

        // 7. Holonomy gauge-invariance check & Sync quick check
        let v0 = qvecs[0];
        let v1 = a_ref;
        let v2 = b_ref;
        let v3 = &ds.span_vecs_flat[2 * dim..3 * dim];
        let (_, _, _, p0) = bargmann_cycle_paired(&[v0, v1, v2, v3]);
        // Apply arbitrary individual phase rotation to v1 (+0.7 rad) and v3 (-1.1 rad)
        let rot = |vec: &[f32], ang: f64| -> Vec<f32> {
            let mut out = vec![0.0_f32; vec.len()];
            let (c, s) = (ang.cos(), ang.sin());
            for j in 0..(vec.len() / 2) {
                let x = vec[2 * j] as f64;
                let y = vec[2 * j + 1] as f64;
                out[2 * j] = (c * x - s * y) as f32;
                out[2 * j + 1] = (s * x + c * y) as f32;
            }
            out
        };
        let v1_g = rot(v1, 0.7);
        let v3_g = rot(v3, -1.1);
        let (_, _, _, p1) = bargmann_cycle_paired(&[v0, &v1_g, v2, &v3_g]);
        let gauge_err = (p0 - p1).sin().abs();

        let truth = [0.0, 0.5, 1.2, 2.0, -0.8, 0.3];
        let mut sync_edges = Vec::new();
        for i in 0..truth.len() {
            let j = (i + 1) % truth.len();
            sync_edges.push(SyncEdge {
                u: i,
                v: j,
                delta_uv_rad: truth[i] - truth[j],
                weight: 1.0,
            });
        }
        let sy = spectral_angular_sync(truth.len(), &sync_edges, 200);
        let sync_conc = circular_concentration(&sy.phases_rad, &truth);

        reports.push(KernelBenchReport {
            contract: "orbital.rust-kernel-benchmark.v1".into(),
            model_id: model_id.into(),
            dim,
            corpus_spans: ds.spans.len(),
            query_count: qvecs.len(),
            cosine_exhaustive_mean_us: cos_us,
            projective_exhaustive_mean_us: proj_us,
            aperture_m8_l20_mean_us: m8_us,
            aperture_m8_l20_recall10: m8_rec,
            aperture_m8_l20_cert_rate: m8_cert,
            aperture_m8_l20_mean_union: m8_uni,
            aperture_m16_l10_mean_us: m16_us,
            aperture_m16_l10_recall10: m16_rec,
            aperture_m16_l10_cert_rate: m16_cert,
            aperture_m16_l10_mean_union: m16_uni,
            tq4_m8_shortlist_recall10: tq_rec / (qvecs.len() as f64),
            tq4_m8_mean_us: tq_us,
            orbit_local_rank16_apply_ns: loc_ns,
            orbit_subspace_residuals: sub_res,
            triangulation_bound_max_err: max_bnd_excess,
            compiled_ref_op_max_err: max_comp_err,
            holonomy_4cycle_gauge_err: gauge_err,
            sync_ring_concentration: sync_conc,
        });
    }
    Ok(reports)
}
