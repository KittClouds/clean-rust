//! Stage V: Native end-to-end acquisition economics benchmark for Transit Greenfield II.
//! Measures cold/warm operator prep, path compilation, residual transport, exit weighting,
//! M5 single-vector fusion, TQ4 shortlist scan, exact reranking, and conditional GLS scoring.

use anyhow::{bail, Result};
use phoenix_turboquant::{
    exact_rerank_candidates_into, ExactSearchScratch, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex,
};
use serde::Serialize;
use std::collections::BTreeMap;
use std::fs;
use std::path::Path;
use std::time::Instant;
use transit_ii_kernels::conditional_gls::{
    conditional_gls_select, CandidateObs, ResidualCovarianceModel,
};
use transit_ii_kernels::identity_residual::{
    normalize_vec, CenteredResidualTransport, FactoredQueryCompiler, RelationalExitBand,
    SharedSubspacePath,
};
use transit_kernels::spectral::DenseMap;

#[derive(Serialize)]
struct EconomicsReport {
    crate_version: String,
    h0_scale_rows: usize,
    dim: usize,
    cold_us: BTreeMap<String, f64>,
    warm_p50_us: BTreeMap<String, f64>,
    warm_mean_us: BTreeMap<String, f64>,
    memory_bytes: BTreeMap<String, usize>,
}

fn read_f32_bin(path: &Path) -> Result<Vec<f32>> {
    let bytes = fs::read(path)?;
    if bytes.len() % 4 != 0 {
        bail!("invalid byte len for {}", path.display());
    }
    Ok(bytes
        .chunks_exact(4)
        .map(|c| f32::from_le_bytes([c[0], c[1], c[2], c[3]]))
        .collect())
}

fn percentile_sorted(vals: &mut [f64], q: f64) -> f64 {
    vals.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let idx = ((vals.len() - 1) as f64 * q).round() as usize;
    vals[idx]
}

fn make_orthonormal_basis(rank: usize, dim: usize) -> Vec<f64> {
    let mut b = vec![0.0_f64; rank * dim];
    for r in 0..rank {
        b[r * dim + (r * 29 + 3) % dim] = 1.0;
        b[r * dim + (r * 13 + 17) % dim] += 0.3;
        for p in 0..r {
            let dot: f64 = (0..dim).map(|j| b[r * dim + j] * b[p * dim + j]).sum();
            for j in 0..dim {
                let pv = b[p * dim + j];
                b[r * dim + j] -= dot * pv;
            }
        }
        let nrm = b[r * dim..(r + 1) * dim].iter().map(|v| v * v).sum::<f64>().sqrt().max(1e-12);
        for j in 0..dim {
            b[r * dim + j] /= nrm;
        }
    }
    b
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    if args.get(1).map(|s| s.as_str()) == Some("bench-economics") {
        let out_path = Path::new("artifacts/stage5_native_economics.json");
        run_economics_bench(out_path)?;
    } else {
        println!("transit-ii-harness v{} (use `bench-economics`)", transit_ii_kernels::crate_version());
    }
    Ok(())
}

fn run_economics_bench(out_path: &Path) -> Result<()> {
    let dim = 768usize;
    let rank = 16usize;
    let n_rows = 5040usize;
    let spans_path = Path::new("../orbital-greenfield-02/data/h0_scale_gemma300_q4.spans.f32.bin");
    let queries_path = Path::new("../orbital-greenfield-02/data/h0_scale_gemma300_q4.queries.f32.bin");
    let tq_path = Path::new("../phoenix-hybrid-01/indexes/h0_scale/phxq1/gemma300_q4.b4.phxq1");

    let spans_raw = read_f32_bin(spans_path)?;
    let queries_raw = read_f32_bin(queries_path)?;
    let n_q = queries_raw.len() / dim;
    let subject_ids: Vec<u64> = (1..=n_rows as u64).collect();

    // Normalized f32 spans slab
    let mut spans = vec![0.0_f32; n_rows * dim];
    for r in 0..n_rows {
        let sl = &spans_raw[r * dim..(r + 1) * dim];
        let nrm = sl.iter().map(|&v| (v as f64) * (v as f64)).sum::<f64>().sqrt().max(1e-12);
        for j in 0..dim {
            spans[r * dim + j] = ((sl[j] as f64) / nrm) as f32;
        }
    }

    let mut cold_us = BTreeMap::new();
    let mut warm_p50_us = BTreeMap::new();
    let mut warm_mean_us = BTreeMap::new();
    let mut mem_bytes = BTreeMap::new();

    // 1. Cold TQ4 open
    let t_open = Instant::now();
    let tq_idx = VerifiedQuantizedIndex::open(tq_path)?;
    cold_us.insert("tq4_open_verify_us".into(), t_open.elapsed().as_secs_f64() * 1e6);
    mem_bytes.insert("tq4_index_file_bytes".into(), fs::metadata(tq_path)?.len() as usize);
    mem_bytes.insert("spans_f32_bytes".into(), spans.len() * 4);

    // 2. Construct 2-hop CenteredResidualTransport & compile SharedSubspacePath
    let basis = make_orthonormal_basis(rank, dim);
    let mut k_orth = vec![0.0_f64; rank * rank];
    for i in 0..rank {
        k_orth[i * rank + i] = if i % 2 == 0 { 0.9 } else { 0.85 };
        if i + 1 < rank {
            k_orth[i * rank + (i + 1)] = 0.1;
        }
    }
    let hops = vec![
        CenteredResidualTransport {
            dim,
            rank,
            basis_v: basis.clone(),
            k_mat: k_orth.clone(),
            mu_in: vec![0.01; dim],
            shift_b: vec![0.005; dim],
        },
        CenteredResidualTransport {
            dim,
            rank,
            basis_v: basis.clone(),
            k_mat: k_orth,
            mu_in: vec![0.015; dim],
            shift_b: vec![0.004; dim],
        },
    ];
    let t_cmp = Instant::now();
    let compiled = SharedSubspacePath::compile(&hops);
    cold_us.insert("shared_path_2hop_compile_us".into(), t_cmp.elapsed().as_secs_f64() * 1e6);
    let band = RelationalExitBand { dim, rank, band_basis: basis };
    mem_bytes.insert("shared_path_state_f64_bytes".into(), (compiled.basis_v.len() + compiled.k_path.len() + compiled.t_path.len()) * 8);
    mem_bytes.insert("shared_path_state_f32_equiv_bytes".into(), (compiled.basis_v.len() + compiled.k_path.len() + compiled.t_path.len()) * 4);

    // 3. Measure warm latency across queries: M4 single-vec prep, M5 fused single-vec prep, TQ4 scan, TQ4+exact rerank(20)!
    let mut tq_scratch = SearchScratch::new(dim, 20);
    let mut ex_scratch = ExactSearchScratch::new(10);
    let mut hits_20 = Vec::with_capacity(20);
    let mut hits_10 = Vec::with_capacity(10);

    let mut lat_m4 = Vec::with_capacity(n_q);
    let mut lat_m5_fuse = Vec::with_capacity(n_q);
    let mut lat_tq4_only = Vec::with_capacity(n_q);
    let mut lat_m4_e2e = Vec::with_capacity(n_q);
    let mut lat_m5_e2e = Vec::with_capacity(n_q);
    let mut lat_shortlist_rerank = Vec::with_capacity(n_q);

    for qi in 0..n_q {
        let q_f32 = &queries_raw[qi * dim..(qi + 1) * dim];
        let q_f64: Vec<f64> = normalize_vec(&q_f32.iter().map(|&v| v as f64).collect::<Vec<_>>());
        let a_f64: Vec<f64> = compiled.apply(&q_f64);

        let t0 = Instant::now();
        let z = compiled.apply(&q_f64);
        let q_m4 = band.apply_exit(&z, 3.0);
        let q_m4_32: Vec<f32> = q_m4.iter().map(|&v| v as f32).collect();
        lat_m4.push(t0.elapsed().as_secs_f64() * 1e6);

        let t1 = Instant::now();
        let q_m5 = FactoredQueryCompiler::fuse(&q_f64, &a_f64, 2.0);
        let q_m5_32: Vec<f32> = q_m5.iter().map(|&v| v as f32).collect();
        lat_m5_fuse.push(t1.elapsed().as_secs_f64() * 1e6);

        let t2 = Instant::now();
        tq_idx.search_into(&q_m5_32, 10, SearchKernel::Auto, &mut tq_scratch, &mut hits_10)?;
        let dt_tq = t2.elapsed().as_secs_f64() * 1e6;
        if qi > 0 {
            lat_tq4_only.push(dt_tq);
            lat_m4_e2e.push(lat_m4[qi] + dt_tq);
            lat_m5_e2e.push(lat_m5_fuse[qi] + dt_tq);
        } else {
            cold_us.insert("tq4_first_query_search_us".into(), dt_tq);
        }

        // Two-stage: anchor TQ4 top-20 shortlist -> exact rerank on f32 slab
        let t3 = Instant::now();
        let q_anc32: Vec<f32> = q_f64.iter().map(|&v| v as f32).collect();
        tq_idx.search_into(&q_anc32, 20, SearchKernel::Auto, &mut tq_scratch, &mut hits_20)?;
        exact_rerank_candidates_into(&spans, &subject_ids, dim, &q_m4_32, &hits_20, 10, &mut ex_scratch, &mut hits_10)?;
        let dt_sl = t3.elapsed().as_secs_f64() * 1e6;
        if qi > 0 {
            lat_shortlist_rerank.push(dt_sl);
        }
    }

    // 4. Stage III Conditional GLS Covariance & Selection Latency (d=8, 7 probes = 56 dims, budget 3.5)
    let total_m = 56usize;
    let d_state = 8usize;
    let res_samples: Vec<f64> = (0..100 * total_m).map(|i| (((i * 37 + 13) % 97) as f64 - 48.0) * 0.01).collect();
    let t_cov = Instant::now();
    let cov_model = ResidualCovarianceModel::fit_shrinkage(&res_samples, 100, total_m, 0.20, 1e-4);
    cold_us.insert("gls_cov_fit_56d_100rows_us".into(), t_cov.elapsed().as_secs_f64() * 1e6);

    let mut prior = vec![0.0_f64; d_state * d_state];
    let mut h_eye = vec![0.0_f64; d_state * d_state];
    for i in 0..d_state {
        prior[i * d_state + i] = 1.0;
        h_eye[i * d_state + i] = 1.0;
    }
    let l_task = DenseMap { rows: 2, cols: d_state, data: vec![1.0; 2 * d_state] };
    let cands: Vec<CandidateObs> = (0..7)
        .map(|p| CandidateObs {
            id: format!("p{}", p),
            cost: 1.0 + 0.15 * (p as f64),
            h_mat: DenseMap { rows: d_state, cols: d_state, data: h_eye.clone() },
            slice_coords: (p * d_state..(p + 1) * d_state).collect(),
        })
        .collect();
    let mut lat_gls = Vec::with_capacity(20);
    for _ in 0..20 {
        let tg = Instant::now();
        let _r = conditional_gls_select(d_state, &prior, &cov_model, &cands, 3.5, Some(&l_task), true);
        lat_gls.push(tg.elapsed().as_secs_f64() * 1e6);
    }

    for (k, v) in [
        ("m4_path_and_twoband_prep_us", &mut lat_m4),
        ("m5_single_vector_fuse_us", &mut lat_m5_fuse),
        ("tq4_search_5040_us", &mut lat_tq4_only),
        ("m4_e2e_single_tq4_us", &mut lat_m4_e2e),
        ("m5_e2e_single_tq4_us", &mut lat_m5_e2e),
        ("m5_shortlist20_plus_rerank_us", &mut lat_shortlist_rerank),
        ("conditional_gls_select_7x8d_us", &mut lat_gls),
    ] {
        warm_p50_us.insert(k.into(), percentile_sorted(v, 0.5));
        warm_mean_us.insert(k.into(), v.iter().sum::<f64>() / (v.len() as f64));
    }

    let report = EconomicsReport {
        crate_version: transit_ii_kernels::crate_version().into(),
        h0_scale_rows: n_rows,
        dim,
        cold_us,
        warm_p50_us,
        warm_mean_us,
        memory_bytes: mem_bytes,
    };
    if let Some(p) = out_path.parent() {
        fs::create_dir_all(p)?;
    }
    fs::write(out_path, serde_json::to_vec_pretty(&report)?)?;
    println!("Wrote {}", out_path.display());
    Ok(())
}
