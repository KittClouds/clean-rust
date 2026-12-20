use anyhow::{bail, Result};
use phoenix_turboquant::{
    exact_search_into, ExactSearchScratch, SearchKernel, SearchScratch, VerifiedQuantizedIndex,
};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs;
use std::path::Path;
use std::time::Instant;
use transit_kernels::info::{greedy_select_budgeted, CandidateProbe, ImplicitPosteriorWoodbury};
use transit_kernels::region::{RegionDescriptorF16, RegionDescriptorF32};
use transit_kernels::spectral::SpectralChannel;

#[derive(Deserialize)]
struct BenchMeta {
    n_spans: usize,
    n_queries: usize,
    spans: Vec<BenchSpan>,
}

#[derive(Deserialize)]
struct BenchSpan {
    idx: usize,
    doc_id: String,
}

#[derive(Serialize)]
struct T07RegionResult {
    model_id: String,
    partition_kind: String,
    n_regions: usize,
    rank: usize,
    top_k: usize,
    f32_desc_total_bytes: usize,
    f16_desc_total_bytes: usize,
    tq4_file_bytes: usize,
    exhaustive_f32_warm_us_p50: f64,
    exhaustive_f32_warm_us_mean: f64,
    tq4_warm_us_p50: f64,
    tq4_warm_us_mean: f64,
    tq4_top10_agreement: f64,
    region_f32_cold_us_p50: f64,
    region_f32_warm_us_p50: f64,
    region_f32_warm_us_mean: f64,
    region_f16_warm_us_p50: f64,
    region_f16_warm_us_mean: f64,
    sphere_only_kept_frac: f64,
    split_and_sphere_kept_frac: f64,
    split_tightens_query_region_frac: f64,
    f32_violations: usize,
    f16_violations: usize,
    f32_exact_topk_match: f64,
    f16_exact_topk_match: f64,
}

#[derive(Serialize)]
struct NativeBenchReport {
    t07_regions: Vec<T07RegionResult>,
    kernel_ops_us: BTreeMap<String, f64>,
}

fn read_f32_bin(path: &Path, expected_len: usize) -> Result<Vec<f32>> {
    let bytes = fs::read(path)?;
    if bytes.len() != expected_len * 4 {
        bail!("unexpected size for {}: got {} bytes, expected {}", path.display(), bytes.len(), expected_len * 4);
    }
    let mut out = Vec::with_capacity(expected_len);
    for ch in bytes.chunks_exact(4) {
        out.push(f32::from_le_bytes([ch[0], ch[1], ch[2], ch[3]]));
    }
    Ok(out)
}

fn normalize_rows(v: &mut [f32], dim: usize) {
    for row in v.chunks_exact_mut(dim) {
        let s: f64 = row.iter().map(|&x| (x as f64) * (x as f64)).sum();
        let inv = (s.sqrt().max(1e-12)).recip();
        for x in row.iter_mut() {
            *x = ((*x as f64) * inv) as f32;
        }
    }
}

/// Fast power-iteration / deflation SVD on centered region rows (m x d -> rank x d orthonormal basis)
fn region_pca_basis(rows: &[f32], dim: usize, rank: usize) -> Vec<f32> {
    let m = rows.len() / dim;
    let mut mean = vec![0.0_f64; dim];
    for r in 0..m {
        for j in 0..dim {
            mean[j] += rows[r * dim + j] as f64;
        }
    }
    for v in &mut mean {
        *v /= m as f64;
    }
    let mut xc = vec![0.0_f64; m * dim];
    for r in 0..m {
        for j in 0..dim {
            xc[r * dim + j] = (rows[r * dim + j] as f64) - mean[j];
        }
    }

    let eff_r = rank.min(m);
    let mut basis = vec![0.0_f32; rank * dim];
    let mut xw = vec![0.0_f64; m];
    let mut v = vec![0.0_f64; dim];

    for k in 0..eff_r {
        // Deterministic init from first non-zero residual row or canonical vector
        v.fill(0.0);
        v[(k * 17 + 3) % dim] = 1.0;
        for j in 0..dim {
            v[j] += xc[(k % m) * dim + j];
        }
        let vn = v.iter().map(|x| x * x).sum::<f64>().sqrt().max(1e-12);
        for x in &mut v {
            *x /= vn;
        }
        for _ in 0..12 {
            for r in 0..m {
                let mut dot = 0.0;
                for j in 0..dim {
                    dot += xc[r * dim + j] * v[j];
                }
                xw[r] = dot;
            }
            v.fill(0.0);
            for r in 0..m {
                let wr = xw[r];
                for j in 0..dim {
                    v[j] += wr * xc[r * dim + j];
                }
            }
            for prev in 0..k {
                let mut ddot = 0.0;
                for j in 0..dim {
                    ddot += v[j] * (basis[prev * dim + j] as f64);
                }
                for j in 0..dim {
                    v[j] -= ddot * (basis[prev * dim + j] as f64);
                }
            }
            let norm = v.iter().map(|x| x * x).sum::<f64>().sqrt();
            if norm < 1e-12 {
                break;
            }
            for x in &mut v {
                *x /= norm;
            }
        }
        // Deflate xc along v
        for j in 0..dim {
            basis[k * dim + j] = v[j] as f32;
        }
        for r in 0..m {
            let mut dot = 0.0;
            for j in 0..dim {
                dot += xc[r * dim + j] * v[j];
            }
            for j in 0..dim {
                xc[r * dim + j] -= dot * v[j];
            }
        }
    }
    // Fill any remaining basis rows orthogonal to existing
    for k in eff_r..rank {
        v.fill(0.0);
        v[(k * 31 + 7) % dim] = 1.0;
        for prev in 0..k {
            let mut ddot = 0.0;
            for j in 0..dim {
                ddot += v[j] * (basis[prev * dim + j] as f64);
            }
            for j in 0..dim {
                v[j] -= ddot * (basis[prev * dim + j] as f64);
            }
        }
        let norm = v.iter().map(|x| x * x).sum::<f64>().sqrt().max(1e-12);
        for j in 0..dim {
            basis[k * dim + j] = (v[j] / norm) as f32;
        }
    }
    basis
}

fn percentile_sorted(vals: &mut [f64], q: f64) -> f64 {
    vals.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let idx = ((vals.len() - 1) as f64 * q).round() as usize;
    vals[idx]
}

#[allow(clippy::too_many_arguments)]
fn bench_region_partition(
    model_id: &str,
    partition_kind: &str,
    spans: &[f32],
    queries: &[f32],
    n_spans: usize,
    n_queries: usize,
    dim: usize,
    groups: &[Vec<usize>],
    rank: usize,
    top_k: usize,
    tq_idx: &VerifiedQuantizedIndex,
    tq_bytes: usize,
) -> T07RegionResult {
    let mut descs_f32 = Vec::with_capacity(groups.len());
    let mut descs_f16 = Vec::with_capacity(groups.len());
    for g in groups {
        let mut rvecs = Vec::with_capacity(g.len() * dim);
        for &idx in g {
            rvecs.extend_from_slice(&spans[idx * dim..(idx + 1) * dim]);
        }
        let basis = region_pca_basis(&rvecs, dim, rank);
        let d32 = RegionDescriptorF32::build(&rvecs, dim, &basis, rank, g.clone());
        let d16 = RegionDescriptorF16::from_f32_calibrated(&d32, &rvecs);
        descs_f32.push(d32);
        descs_f16.push(d16);
    }

    let subject_ids: Vec<u64> = (1..=n_spans as u64).collect();
    let mut ex_scratch = ExactSearchScratch::new(top_k);
    let mut tq_scratch = SearchScratch::new(dim, top_k);
    let mut hits = Vec::with_capacity(top_k);

    let mut ground_truth: Vec<Vec<usize>> = Vec::with_capacity(n_queries);
    let mut ex_us = Vec::with_capacity(n_queries);
    let mut tq_us = Vec::with_capacity(n_queries);
    let mut tq_hits_all: Vec<Vec<usize>> = Vec::with_capacity(n_queries);

    // Warm pass for exhaustive and TQ4
    for qi in 0..n_queries {
        let q = &queries[qi * dim..(qi + 1) * dim];
        let t0 = Instant::now();
        exact_search_into(spans, &subject_ids, dim, q, top_k, &mut ex_scratch, &mut hits).unwrap();
        let dt_ex = t0.elapsed().as_secs_f64() * 1e6;
        if qi > 0 {
            ex_us.push(dt_ex);
        }
        ground_truth.push(hits.iter().map(|h| h.row).collect());

        let t1 = Instant::now();
        tq_idx.search_into(q, top_k, SearchKernel::Auto, &mut tq_scratch, &mut hits).unwrap();
        let dt_tq = t1.elapsed().as_secs_f64() * 1e6;
        if qi > 0 {
            tq_us.push(dt_tq);
        }
        tq_hits_all.push(hits.iter().map(|h| h.row).collect());
    }

    let tq_agree: f64 = ground_truth
        .iter()
        .zip(tq_hits_all.iter())
        .map(|(gt, tq)| {
            let match_n = gt.iter().filter(|id| tq.contains(id)).count();
            match_n as f64 / (top_k as f64)
        })
        .sum::<f64>()
        / (n_queries as f64);

    // Measure RegionDescriptorF32 (cold pass + warm repeats) & RegionDescriptorF16 branch-and-bound exact top-k!
    let mut reg_f32_cold = Vec::with_capacity(n_queries);
    let mut reg_f32_warm = Vec::with_capacity(n_queries);
    let mut reg_f16_warm = Vec::with_capacity(n_queries);

    let mut f32_viol = 0usize;
    let mut f16_viol = 0usize;
    let mut total_items_sphere_only = 0usize;
    let mut total_items_split = 0usize;
    let mut split_tightens = 0usize;
    let mut f32_exact_matches = 0.0;
    let mut f16_exact_matches = 0.0;

    let mut reg_bounds_f32 = vec![(0.0_f32, 0usize); descs_f32.len()];
    let mut reg_bounds_f16 = vec![(0.0_f32, 0usize); descs_f16.len()];

    for qi in 0..n_queries {
        let q = &queries[qi * dim..(qi + 1) * dim];

        // Exact branch-and-bound search closure helper for F32 (also tracks soundness and pruning)
        let mut run_f32 = |record_stats: bool| -> (f64, Vec<usize>) {
            let t0 = Instant::now();
            for (ri, d) in descs_f32.iter().enumerate() {
                let (u_min, u_sph, u_spl) = d.upper_bound(q);
                reg_bounds_f32[ri] = (u_min, ri);
                if record_stats {
                    if u_spl < u_sph - 1e-4 {
                        split_tightens += 1;
                    }
                    let mut true_max = -1.0_f32;
                    for &row in &d.item_indices {
                        let dot: f32 = q.iter().zip(spans[row * dim..(row + 1) * dim].iter()).map(|(&a, &b)| a * b).sum();
                        if dot > true_max {
                            true_max = dot;
                        }
                    }
                    if true_max > u_min + 1e-4 {
                        f32_viol += 1;
                    }
                }
            }
            reg_bounds_f32.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap());
            let mut top: Vec<(f32, usize)> = Vec::with_capacity(top_k + 1);
            let mut tau = -1.0_f32;
            let mut evaluated = 0usize;
            for &(ub, ri) in &reg_bounds_f32 {
                if ub < tau - 1e-6 && top.len() == top_k {
                    break;
                }
                for &row in &descs_f32[ri].item_indices {
                    evaluated += 1;
                    let dot: f32 = q.iter().zip(spans[row * dim..(row + 1) * dim].iter()).map(|(&a, &b)| a * b).sum();
                    if top.len() < top_k || dot > tau {
                        top.push((dot, row));
                        top.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap());
                        if top.len() > top_k {
                            top.pop();
                        }
                        if top.len() == top_k {
                            tau = top[top_k - 1].0;
                        }
                    }
                }
            }
            let dt = t0.elapsed().as_secs_f64() * 1e6;
            if record_stats {
                total_items_split += evaluated;
                // Count how many items U_sphere alone would keep above final tau
                let sph_kept: usize = descs_f32
                    .iter()
                    .filter(|d| d.upper_bound(q).1 >= tau - 1e-6)
                    .map(|d| d.item_indices.len())
                    .sum();
                total_items_sphere_only += sph_kept;
            }
            (dt, top.into_iter().map(|x| x.1).collect())
        };

        let (dt_cold, out_f32) = run_f32(true);
        reg_f32_cold.push(dt_cold);
        let gt = &ground_truth[qi];
        f32_exact_matches += gt.iter().filter(|id| out_f32.contains(id)).count() as f64 / (top_k as f64);

        // Warm 3 iterations and take median
        let mut w32 = Vec::with_capacity(3);
        for _ in 0..3 {
            w32.push(run_f32(false).0);
        }
        reg_f32_warm.push(percentile_sorted(&mut w32, 0.5));

        // F16
        let mut w16 = Vec::with_capacity(3);
        let mut out_f16 = Vec::new();
        for rep in 0..3 {
            let t0 = Instant::now();
            for (ri, d) in descs_f16.iter().enumerate() {
                let u = d.upper_bound(q);
                reg_bounds_f16[ri] = (u, ri);
                if rep == 0 {
                    let mut true_max = -1.0_f32;
                    for &row in &d.item_indices {
                        let dot: f32 = q.iter().zip(spans[row * dim..(row + 1) * dim].iter()).map(|(&a, &b)| a * b).sum();
                        if dot > true_max {
                            true_max = dot;
                        }
                    }
                    if true_max > u + 1e-4 {
                        f16_viol += 1;
                    }
                }
            }
            reg_bounds_f16.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap());
            let mut top: Vec<(f32, usize)> = Vec::with_capacity(top_k + 1);
            let mut tau = -1.0_f32;
            for &(ub, ri) in &reg_bounds_f16 {
                if ub < tau - 1e-6 && top.len() == top_k {
                    break;
                }
                for &row in &descs_f16[ri].item_indices {
                    let dot: f32 = q.iter().zip(spans[row * dim..(row + 1) * dim].iter()).map(|(&a, &b)| a * b).sum();
                    if top.len() < top_k || dot > tau {
                        top.push((dot, row));
                        top.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap());
                        if top.len() > top_k {
                            top.pop();
                        }
                        if top.len() == top_k {
                            tau = top[top_k - 1].0;
                        }
                    }
                }
            }
            w16.push(t0.elapsed().as_secs_f64() * 1e6);
            if rep == 0 {
                out_f16 = top.into_iter().map(|x| x.1).collect();
            }
        }
        reg_f16_warm.push(percentile_sorted(&mut w16, 0.5));
        f16_exact_matches += gt.iter().filter(|id| out_f16.contains(id)).count() as f64 / (top_k as f64);
    }

    let f32_bytes: usize = descs_f32.iter().map(|d| d.descriptor_bytes_f32()).sum();
    let f16_bytes: usize = descs_f16.iter().map(|d| d.byte_len()).sum();

    T07RegionResult {
        model_id: model_id.to_string(),
        partition_kind: partition_kind.to_string(),
        n_regions: groups.len(),
        rank,
        top_k,
        f32_desc_total_bytes: f32_bytes,
        f16_desc_total_bytes: f16_bytes,
        tq4_file_bytes: tq_bytes,
        exhaustive_f32_warm_us_p50: percentile_sorted(&mut ex_us.clone(), 0.5),
        exhaustive_f32_warm_us_mean: ex_us.iter().sum::<f64>() / (ex_us.len().max(1) as f64),
        tq4_warm_us_p50: percentile_sorted(&mut tq_us.clone(), 0.5),
        tq4_warm_us_mean: tq_us.iter().sum::<f64>() / (tq_us.len().max(1) as f64),
        tq4_top10_agreement: tq_agree,
        region_f32_cold_us_p50: percentile_sorted(&mut reg_f32_cold.clone(), 0.5),
        region_f32_warm_us_p50: percentile_sorted(&mut reg_f32_warm.clone(), 0.5),
        region_f32_warm_us_mean: reg_f32_warm.iter().sum::<f64>() / (reg_f32_warm.len() as f64),
        region_f16_warm_us_p50: percentile_sorted(&mut reg_f16_warm.clone(), 0.5),
        region_f16_warm_us_mean: reg_f16_warm.iter().sum::<f64>() / (reg_f16_warm.len() as f64),
        sphere_only_kept_frac: (total_items_sphere_only as f64) / ((n_queries * n_spans) as f64),
        split_and_sphere_kept_frac: (total_items_split as f64) / ((n_queries * n_spans) as f64),
        split_tightens_query_region_frac: (split_tightens as f64) / ((n_queries * groups.len()) as f64),
        f32_violations: f32_viol,
        f16_violations: f16_viol,
        f32_exact_topk_match: f32_exact_matches / (n_queries as f64),
        f16_exact_topk_match: f16_exact_matches / (n_queries as f64),
    }
}

/// Deterministic greedy spherical partitioning into ~K coarse regions via farthest/cosine assignment
fn spherical_clusters(spans: &[f32], n_spans: usize, dim: usize, n_clusters: usize) -> Vec<Vec<usize>> {
    let step = (n_spans / n_clusters).max(1);
    let mut centroids: Vec<Vec<f32>> = (0..n_clusters)
        .map(|k| {
            let idx = (k * step).min(n_spans - 1);
            spans[idx * dim..(idx + 1) * dim].to_vec()
        })
        .collect();
    let mut assign = vec![0usize; n_spans];
    for _iter in 0..3 {
        let mut sums = vec![vec![0.0_f64; dim]; n_clusters];
        let mut cnts = vec![0usize; n_clusters];
        for i in 0..n_spans {
            let v = &spans[i * dim..(i + 1) * dim];
            let mut best_c = 0usize;
            let mut best_s = -1e9_f32;
            for (ci, c) in centroids.iter().enumerate() {
                let s: f32 = v.iter().zip(c.iter()).map(|(&a, &b)| a * b).sum();
                if s > best_s {
                    best_s = s;
                    best_c = ci;
                }
            }
            assign[i] = best_c;
            cnts[best_c] += 1;
            for (j, &vj) in v.iter().enumerate() {
                sums[best_c][j] += vj as f64;
            }
        }
        for ci in 0..n_clusters {
            if cnts[ci] > 0 {
                let norm = sums[ci].iter().map(|x| x * x).sum::<f64>().sqrt().max(1e-12);
                for j in 0..dim {
                    centroids[ci][j] = (sums[ci][j] / norm) as f32;
                }
            }
        }
    }
    let mut out = vec![Vec::new(); n_clusters];
    for (i, &ci) in assign.iter().enumerate() {
        out[ci].push(i);
    }
    out.into_iter().filter(|g| !g.is_empty()).collect()
}

pub fn run_bench(gf2_data: &Path, local_data: &Path, out_json: &Path) -> Result<()> {
    let mut region_results = Vec::new();
    let specs = [
        ("gemma300_q4", gf2_data.join("h0_scale_gemma300_q4.spans.f32.bin"), gf2_data.join("h0_scale_gemma300_q4.queries.f32.bin"), local_data.join("h0_scale_bge_small_q.meta.json"), 768usize),
        ("jina_v5_nano_q4f16", gf2_data.join("h0_scale_jina_v5_nano_q4f16.spans.f32.bin"), gf2_data.join("h0_scale_jina_v5_nano_q4f16.queries.f32.bin"), local_data.join("h0_scale_bge_small_q.meta.json"), 768usize),
        ("bge_small_q", local_data.join("h0_scale_bge_small_q.spans.f32.bin"), local_data.join("h0_scale_bge_small_q.queries.f32.bin"), local_data.join("h0_scale_bge_small_q.meta.json"), 384usize),
    ];

    for (model_id, sp_path, q_path, meta_path, dim) in specs {
        let meta: BenchMeta = serde_json::from_slice(&fs::read(&meta_path)?)?;
        let mut spans = read_f32_bin(&sp_path, meta.n_spans * dim)?;
        let mut queries = read_f32_bin(&q_path, meta.n_queries * dim)?;
        normalize_rows(&mut spans, dim);
        normalize_rows(&mut queries, dim);

        // Open existing verified TQ4 index directly from phoenix-hybrid-01/indexes/h0_scale/phxq1
        let tq_path = gf2_data.join("../..").join("phoenix-hybrid-01/indexes/h0_scale/phxq1").join(format!("{}.b4.phxq1", model_id));
        let tq_idx = VerifiedQuantizedIndex::open(&tq_path)?;
        let tq_bytes = fs::metadata(&tq_path)?.len() as usize;

        // Partition 1: Document AST groups (natural 469 doc groups)
        let mut doc_map: BTreeMap<String, Vec<usize>> = BTreeMap::new();
        for sp in &meta.spans {
            doc_map.entry(sp.doc_id.clone()).or_default().push(sp.idx);
        }
        let doc_groups: Vec<Vec<usize>> = doc_map.into_values().collect();
        region_results.push(bench_region_partition(
            model_id, "doc_groups_natural", &spans, &queries, meta.n_spans, meta.n_queries, dim, &doc_groups, 4, 10, &tq_idx, tq_bytes,
        ));

        // Partition 2: 64 spherical topic clusters
        let clusters = spherical_clusters(&spans, meta.n_spans, dim, 64);
        region_results.push(bench_region_partition(
            model_id, "spherical_clusters_64", &spans, &queries, meta.n_spans, meta.n_queries, dim, &clusters, 8, 10, &tq_idx, tq_bytes,
        ));
    }

    // Kernel micro-benchmarks (SpectralChannel rank=16, Woodbury dual r=16, greedy selection)
    let mut ops_us = BTreeMap::new();
    let sc = SpectralChannel {
        dy: 768,
        dx: 768,
        rank: 16,
        mu_x: vec![0.01; 768],
        mu_y: vec![0.01; 768],
        u_out: vec![0.02; 768 * 16],
        sigma: vec![0.8; 16],
        vt_in: vec![0.02; 16 * 768],
    };
    let x_test = vec![0.036_f64; 768];
    let t_sc = Instant::now();
    let mut sink = 0.0_f64;
    for _ in 0..1000 {
        let y = sc.apply_centered(&x_test);
        sink += y[0];
    }
    ops_us.insert("spectral_channel_768d_r16_us".into(), t_sc.elapsed().as_secs_f64() * 1e6 / 1000.0);

    let wb = ImplicitPosteriorWoodbury::new(768, 1.0, vec![0.02; 16 * 768]);
    let t_wb = Instant::now();
    for _ in 0..500 {
        let (_, _, ld) = wb.dual_matrix();
        sink += ld;
    }
    ops_us.insert("woodbury_dual_768d_r16_us".into(), t_wb.elapsed().as_secs_f64() * 1e6 / 500.0);

    // Greedy 8-cand 16D selection
    let cands: Vec<CandidateProbe> = (0..8)
        .map(|i| {
            let mut g = vec![0.0; 16 * 16];
            g[(i % 16) * 16 + (i % 16)] = 1.5;
            CandidateProbe { id: format!("c{}", i), cost: 1.0, fisher_gram: g }
        })
        .collect();
    let mut prior = vec![0.0; 16 * 16];
    for i in 0..16 {
        prior[i * 16 + i] = 1.0;
    }
    let t_gs = Instant::now();
    for _ in 0..200 {
        let (_, mi, _) = greedy_select_budgeted(&prior, 16, &cands, 4.0, None);
        sink += mi;
    }
    ops_us.insert("greedy_info_16d_8cand_us".into(), t_gs.elapsed().as_secs_f64() * 1e6 / 200.0);
    let _ = sink;

    let report = NativeBenchReport { t07_regions: region_results, kernel_ops_us: ops_us };
    if let Some(p) = out_json.parent() {
        fs::create_dir_all(p)?;
    }
    fs::write(out_json, serde_json::to_vec_pretty(&report)?)?;
    println!("Wrote benchmark report -> {}", out_json.display());
    Ok(())
}
