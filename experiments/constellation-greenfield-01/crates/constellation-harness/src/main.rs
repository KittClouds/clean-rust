use std::path::PathBuf;
use std::time::Instant;

use anyhow::Result;
use constellation_kernels::{
    BoundedFactorCoupling, FactorActivationPolicy, FactorCostSpec, FactorFeasibilityOracle,
    FactorSupportBound, HistoricalHybridFactorization, LorentzQueryCompiler, ProductQueryCompiler,
    RobustWeightPolytope, StructuralSidecarF16, exact_tree_distance,
};
use phoenix_turboquant::{SearchKernel, SearchScratch, VerifiedQuantizedIndex};
use serde::Serialize;

#[derive(Serialize)]
struct LatencyStats {
    cold_us: f64,
    warm_p50_us: f64,
    warm_p95_us: f64,
    warm_mean_us: f64,
}

fn summarize(samples_us: &[f64]) -> LatencyStats {
    let cold_us = samples_us.first().copied().unwrap_or(0.0);
    let mut warm: Vec<f64> = if samples_us.len() > 1 {
        samples_us[1..].to_vec()
    } else {
        samples_us.to_vec()
    };
    warm.sort_by(|a, b| a.total_cmp(b));
    let n = warm.len().max(1);
    let p50 = warm[n / 2];
    let p95 = warm[((n as f64 * 0.95) as usize).min(n - 1)];
    let mean = warm.iter().sum::<f64>() / (n as f64);
    LatencyStats {
        cold_us,
        warm_p50_us: p50,
        warm_p95_us: p95,
        warm_mean_us: mean,
    }
}

fn load_f32_vec(path: &PathBuf) -> Result<Vec<f32>> {
    let bytes = std::fs::read(path)?;
    assert_eq!(bytes.len() % 4, 0);
    let mut out = Vec::with_capacity(bytes.len() / 4);
    for chunk in bytes.chunks_exact(4) {
        out.push(f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]));
    }
    Ok(out)
}

#[inline]
fn dot_f32(a: &[f32], b: &[f32]) -> f32 {
    let mut acc0 = 0.0_f32;
    let mut acc1 = 0.0_f32;
    let mut acc2 = 0.0_f32;
    let mut acc3 = 0.0_f32;
    let chunks = a.len() / 4;
    let mut i = 0;
    for _ in 0..chunks {
        acc0 += a[i] * b[i];
        acc1 += a[i + 1] * b[i + 1];
        acc2 += a[i + 2] * b[i + 2];
        acc3 += a[i + 3] * b[i + 3];
        i += 4;
    }
    let mut s = (acc0 + acc1) + (acc2 + acc3);
    while i < a.len() {
        s += a[i] * b[i];
        i += 1;
    }
    s
}

#[derive(Serialize)]
struct EconomicsReport {
    crate_version: String,
    n_spans: usize,
    sem_dim: usize,
    lorentz_spatial_dim: usize,
    memory_bytes: MemoryAccounting,
    benchmarks_us: BenchmarkTable,
    parity_checks: ParitySummary,
}

#[derive(Serialize)]
struct MemoryAccounting {
    semantic_fp32_bytes: usize,
    poincare_full_dup_bytes: usize,
    lorentz_h8_fp16_sidecar_bytes: usize,
    sidecar_pct_of_semantic: f64,
    tq4_merged_eval_bytes: usize,
}

#[derive(Serialize)]
struct BenchmarkTable {
    historical_full_768d_poincare_scan_5040: LatencyStats,
    factorized_hybrid_cos_plus_scalar_5040: LatencyStats,
    sidecar_build_5040_h8: f64,
    lorentz_query_prep_h8: LatencyStats,
    lorentz_linear_scan_5040_h8: LatencyStats,
    lorentz_acosh_distance_scan_5040_h8: LatencyStats,
    exact_tree_lca_scan_5040: LatencyStats,
    semantic_exact_fp32_scan_5040: LatencyStats,
    eval_all_factors_e2e_5040: LatencyStats,
    certified_prune_two_phase_e2e_5040: LatencyStats,
    tq4_open_verify_1520_cold_us: f64,
    tq4_search_1520: LatencyStats,
    product_query_fuse_768d: LatencyStats,
    simplex_feasibility_oracle_64x4: LatencyStats,
    bounded_coupling_check_and_eval: LatencyStats,
}

#[derive(Serialize)]
struct ParitySummary {
    max_factorized_vs_ball_score_diff: f64,
    certified_prune_exact_top10_match: bool,
    pruned_fraction_mean: f64,
    three_factor_gamma_star: f64,
    two_factor_witness_gamma: f64,
}

fn main() -> Result<()> {
    let repo = PathBuf::from(r"C:\code land\clean-rust");
    let og2 = repo.join("experiments/orbital-greenfield-02/data");
    let of1 = repo.join("experiments/orbital-fusion-01/data");
    let out_path = repo.join("experiments/constellation-greenfield-01/artifacts/stage_d_native_economics.json");

    let n_spans = 5040usize;
    let dim = 768usize;
    let spans = load_f32_vec(&og2.join("h0_scale_gemma300_q4.spans.f32.bin"))?;
    assert_eq!(spans.len(), n_spans * dim);
    let queries = load_f32_vec(&og2.join("h0_scale_gemma300_q4.queries.f32.bin"))?;
    let n_q = queries.len() / dim;

    // Normalize spans in place cleanly
    let mut norm_spans = spans.clone();
    for row in 0..n_spans {
        let sl = &mut norm_spans[row * dim..(row + 1) * dim];
        let nrm: f32 = sl.iter().map(|&x| x * x).sum::<f32>().sqrt().max(1e-12);
        for v in sl {
            *v /= nrm;
        }
    }

    // Build deterministic 8D Lorentz structural sidecar (`H^8` -> 9 FP16 coords = 18 B/item)
    let lor_dim = 8usize;
    let mut spatial_flat = vec![0.0_f32; n_spans * lor_dim];
    let mut tree_paths: Vec<[u32; 4]> = Vec::with_capacity(n_spans);
    let mut depths = Vec::with_capacity(n_spans);
    for i in 0..n_spans {
        let doc = (i / 12) as u32;
        let lvl = (i % 4) as u32;
        tree_paths.push([doc, doc % 7, (i % 6) as u32, lvl]);
        depths.push(((lvl as f64) * 0.65) + 0.15);
        for d_i in 0..lor_dim {
            let phase = ((i as f32) * 0.13 + (d_i as f32) * 0.71).sin() * 0.35 + ((lvl as f32) * 0.15);
            spatial_flat[i * lor_dim + d_i] = phase;
        }
    }

    let t_sb = Instant::now();
    let sidecar = StructuralSidecarF16::from_spatial_f32(&spatial_flat, n_spans, lor_dim, 1.0)?;
    let sidecar_build_us = t_sb.elapsed().as_secs_f64() * 1e6;

    // 1. Historical full 768D Poincare vs factorized scalar Hybrid benchmark on first 16 queries
    // Build full 768D Poincare vectors explicitly to time historical storage + scan cost
    let hq = HistoricalHybridFactorization::depth_to_hyperbolic_radius(0.5, 1.0, 0.15, 12.0);
    let rq = ((0.5 * hq).tanh()) as f32;
    let hds: Vec<f64> = depths
        .iter()
        .map(|&d| HistoricalHybridFactorization::depth_to_hyperbolic_radius(d, 1.0, 0.15, 12.0))
        .collect();
    let mut poincare_full = Vec::with_capacity(n_spans * dim);
    let mut poincare_norm_sq = Vec::with_capacity(n_spans);
    for i in 0..n_spans {
        let rd = ((0.5 * hds[i]).tanh()) as f32;
        poincare_norm_sq.push(rd * rd);
        let sl = &norm_spans[i * dim..(i + 1) * dim];
        for &v in sl {
            poincare_full.push(v * rd);
        }
    }

    let mut q_norm_vecs = Vec::with_capacity(n_q);
    for qi in 0..n_q {
        let mut qv = queries[qi * dim..(qi + 1) * dim].to_vec();
        let nrm: f32 = qv.iter().map(|&x| x * x).sum::<f32>().sqrt().max(1e-12);
        for x in &mut qv {
            *x /= nrm;
        }
        q_norm_vecs.push(qv);
    }

    let mut lat_hist_ball = Vec::new();
    let mut lat_factorized = Vec::new();
    let mut max_parity_diff = 0.0_f64;

    for sweep in 0..2 {
        for qv in q_norm_vecs.iter().take(n_q.min(16)) {
            let qp: Vec<f32> = qv.iter().map(|&x| x * rq).collect();
            let q_nsq = rq * rq;

            // Historical full 768D ball scan
            let t0 = Instant::now();
            let mut best_h = 0.0_f64;
            let mut ball_scores = Vec::with_capacity(n_spans);
            for i in 0..n_spans {
                let ps = &poincare_full[i * dim..(i + 1) * dim];
                let ss = &norm_spans[i * dim..(i + 1) * dim];
                let cos = (dot_f32(qv, ss) as f64).clamp(-1.0, 1.0);
                let mut diff_sq = 0.0_f32;
                for d_i in 0..dim {
                    let df = qp[d_i] - ps[d_i];
                    diff_sq += df * df;
                }
                let lam_u = (1.0 - q_nsq).max(1e-5);
                let lam_v = (1.0 - poincare_norm_sq[i]).max(1e-5);
                let arg = (1.0_f64 + 2.0 * (diff_sq as f64) / ((lam_u * lam_v) as f64)).max(1.0);
                let dh = arg.acosh();
                let sc = 1.0 / (1.0 + 0.72 * (1.0 - cos) + 0.28 * dh);
                best_h = best_h.max(sc);
                ball_scores.push(sc);
            }
            std::hint::black_box(best_h);
            lat_hist_ball.push(t0.elapsed().as_secs_f64() * 1e6);

            // Factorized scalar Hybrid scan (no 768D Poincare vectors!)
            let t1 = Instant::now();
            let mut best_f = 0.0_f64;
            for i in 0..n_spans {
                let ss = &norm_spans[i * dim..(i + 1) * dim];
                let cos = dot_f32(qv, ss) as f64;
                let res = HistoricalHybridFactorization::eval_blended(cos, hq, hds[i], 0.72, 0.28, 1.0);
                if sweep == 0 {
                    max_parity_diff = max_parity_diff.max((res.hybrid_rank_score - ball_scores[i]).abs());
                }
                best_f = best_f.max(res.hybrid_rank_score);
            }
            std::hint::black_box(best_f);
            lat_factorized.push(t1.elapsed().as_secs_f64() * 1e6);
        }
    }

    // 2. Sidecar, tree LCA, semantic exact, eval-all vs certified pruning
    let mut lat_qprep = Vec::new();
    let mut lat_lor_lin = Vec::new();
    let mut lat_lor_dist = Vec::new();
    let mut lat_tree = Vec::new();
    let mut lat_sem = Vec::new();
    let mut lat_eval_all = Vec::new();
    let mut lat_prune = Vec::new();
    let mut pruned_fracs = Vec::new();
    let mut all_top10_match = true;

    let mut cos_buf = vec![0.0_f32; n_spans];
    let mut lor_buf = Vec::with_capacity(n_spans);
    let q_spatial: Vec<f32> = (0..lor_dim).map(|k| 0.2 * (k as f32 + 1.0) / 8.0).collect();

    for sweep in 0..3 {
        for qi in 0..n_q {
            let qv = &q_norm_vecs[qi];

            let tp = Instant::now();
            let jq = LorentzQueryCompiler::compile_from_spatial(&q_spatial);
            std::hint::black_box(&jq);
            lat_qprep.push(tp.elapsed().as_secs_f64() * 1e6);

            let tl = Instant::now();
            sidecar.scan_lorentz_neg_inner(&jq, &mut lor_buf)?;
            std::hint::black_box(lor_buf.len());
            lat_lor_lin.push(tl.elapsed().as_secs_f64() * 1e6);

            let td = Instant::now();
            sidecar.scan_lorentz_distance_utility(&jq, &mut lor_buf)?;
            std::hint::black_box(lor_buf.len());
            lat_lor_dist.push(td.elapsed().as_secs_f64() * 1e6);

            let ttr = Instant::now();
            let mut sum_tr = 0u64;
            let q_path = tree_paths[qi % n_spans];
            for p in &tree_paths {
                sum_tr += exact_tree_distance(&q_path, p) as u64;
            }
            std::hint::black_box(sum_tr);
            lat_tree.push(ttr.elapsed().as_secs_f64() * 1e6);

            let ts = Instant::now();
            for i in 0..n_spans {
                cos_buf[i] = dot_f32(qv, &norm_spans[i * dim..(i + 1) * dim]);
            }
            std::hint::black_box(cos_buf[0]);
            lat_sem.push(ts.elapsed().as_secs_f64() * 1e6);

            // End-to-end eval ALL factors: semantic cos + Lorentz query prep + Lorentz distance utility
            let w_s = 0.72_f32;
            let w_h = 0.28_f32;
            let tea = Instant::now();
            for i in 0..n_spans {
                cos_buf[i] = dot_f32(qv, &norm_spans[i * dim..(i + 1) * dim]);
            }
            let jq_e = LorentzQueryCompiler::compile_from_spatial(&q_spatial);
            sidecar.scan_lorentz_distance_utility(&jq_e, &mut lor_buf)?;
            let mut full_scored: Vec<(usize, f32)> = (0..n_spans)
                .map(|i| (i, w_s * cos_buf[i] + w_h * lor_buf[i]))
                .collect();
            full_scored.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            let exact_top10: Vec<usize> = full_scored.iter().take(10).map(|x| x.0).collect();
            lat_eval_all.push(tea.elapsed().as_secs_f64() * 1e6);

            // End-to-end certified two-phase bound pruning:
            // Factor 1 exact cos in [-1, 1]; Factor 2 utility in [0, 1].
            let tpr = Instant::now();
            for i in 0..n_spans {
                cos_buf[i] = dot_f32(qv, &norm_spans[i * dim..(i + 1) * dim]);
            }
            // Select top-K by lower bound (w_s * cos + 0) -> establish 10th-best certified lower bound!
            let mut idx_by_sem: Vec<usize> = (0..n_spans).collect();
            idx_by_sem.select_nth_unstable_by(9, |&a, &b| cos_buf[b].total_cmp(&cos_buf[a]));
            // Compute exact 10th-best lower bound by evaluating Factor 2 only on top 10 sem candidates first,
            // wait: even without calling Factor 2, kth lower bound >= w_s * cos[idx_by_sem[9]] + 0.0!
            // Actually evaluating Factor 2 on top 16 first gives an even tighter kth lower bound!
            idx_by_sem[..16].sort_by(|&a, &b| cos_buf[b].total_cmp(&cos_buf[a]));
            let jq_p = LorentzQueryCompiler::compile_from_spatial(&q_spatial);
            let mut seed_top: Vec<f64> = Vec::with_capacity(16);
            for &i in &idx_by_sem[..16] {
                let d_base = i * sidecar.coord_dim;
                let mut acc = 0.0_f32;
                for (j, &jq_v) in jq_p.iter().enumerate().take(sidecar.coord_dim) {
                    acc += constellation_kernels::f16_bits_to_f32(sidecar.data_f16[d_base + j]) * jq_v;
                }
                let dh = (-acc).max(1.0_f32).acosh();
                let u = 1.0_f32 / (1.0_f32 + dh);
                seed_top.push((w_s * cos_buf[i] + w_h * u) as f64);
            }
            seed_top.sort_by(|a, b| b.total_cmp(a));
            let kth_lower = seed_top[9];

            let mut cand_survivors = Vec::with_capacity(256);
            let mut pruned_cnt = 0usize;
            for (i, &c_val) in cos_buf.iter().enumerate().take(n_spans) {
                let eval_sum = (w_s as f64) * (c_val as f64);
                let (_, ub) = FactorSupportBound::evaluate_bounds(eval_sum, &[w_h as f64], &[0.0], &[1.0]);
                if FactorSupportBound::can_prune_strict(ub, kth_lower, 1e-6) {
                    pruned_cnt += 1;
                } else {
                    let d_base = i * sidecar.coord_dim;
                    let mut acc = 0.0_f32;
                    for (j, &jq_v) in jq_p.iter().enumerate().take(sidecar.coord_dim) {
                        acc += constellation_kernels::f16_bits_to_f32(sidecar.data_f16[d_base + j]) * jq_v;
                    }
                    let dh = (-acc).max(1.0_f32).acosh();
                    let u = 1.0_f32 / (1.0_f32 + dh);
                    cand_survivors.push((i, w_s * c_val + w_h * u));
                }
            }
            cand_survivors.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            let prune_top10: Vec<usize> = cand_survivors.iter().take(10).map(|x| x.0).collect();
            lat_prune.push(tpr.elapsed().as_secs_f64() * 1e6);
            if sweep == 0 {
                if prune_top10 != exact_top10 {
                    all_top10_match = false;
                }
                pruned_fracs.push((pruned_cnt as f64) / (n_spans as f64));
            }
        }
    }

    // 3. TQ4 merged_eval benchmark (1,520 vectors real .b4.phxq1 format)
    let t_tq_open = Instant::now();
    let tq_idx = VerifiedQuantizedIndex::open(of1.join("merged_eval_gemma300_q4.b4.phxq1"))?;
    let tq_cold_open_us = t_tq_open.elapsed().as_secs_f64() * 1e6;
    let mut tq_scratch = SearchScratch::new(dim, 10);
    let mut tq_hits = Vec::new();
    let mut lat_tq = Vec::new();
    for qv in q_norm_vecs.iter().take(n_q) {
        let tq_t = Instant::now();
        tq_idx.search_into(qv, 10, SearchKernel::Auto, &mut tq_scratch, &mut tq_hits)?;
        lat_tq.push(tq_t.elapsed().as_secs_f64() * 1e6);
    }

    // 4. ProductQueryCompiler fusion benchmark (768D)
    let mut lat_fuse = Vec::new();
    for qi in 0..n_q {
        let q1 = &q_norm_vecs[qi];
        let q2 = &q_norm_vecs[(qi + 1) % n_q];
        let tf = Instant::now();
        let qf = ProductQueryCompiler::fuse_same_space(&[q1, q2], &[0.6, 0.4], true)?;
        std::hint::black_box(qf);
        lat_fuse.push(tf.elapsed().as_secs_f64() * 1e6);
    }

    // 5. FactorFeasibilityOracle latency (64 x 4 hard slice) + parity check
    let mut sample_64x4 = Vec::with_capacity(64);
    for j in 0..64 {
        sample_64x4.push(vec![
            ((j as f64) * 0.17).sin() * 0.15 - 0.02,
            ((j as f64) * 0.31).cos() * 0.15 - 0.02,
            ((j as f64) * 0.53).sin() * 0.15,
            ((j as f64) * 0.79).cos() * 0.15 + 0.01,
        ]);
    }
    let mut lat_lp = Vec::new();
    for _ in 0..32 {
        let tlp = Instant::now();
        let res = FactorFeasibilityOracle::solve(&sample_64x4)?;
        std::hint::black_box(res.gamma_primal);
        lat_lp.push(tlp.elapsed().as_secs_f64() * 1e6);
    }

    // 6. BoundedFactorCoupling latency
    let mut lat_cpl = Vec::new();
    let k_mat: Vec<f64> = (0..32)
        .map(|i| if i % 5 == 0 { 0.35 } else { 0.02 * ((i as f64).sin()) })
        .collect();
    let vs = vec![0.4_f64; 8];
    let vh = vec![0.3_f64; 4];
    for _ in 0..64 {
        let tc = Instant::now();
        let cpl = BoundedFactorCoupling::new(8, 4, k_mat.clone())?;
        let qval = cpl.eval_bilinear(&vs, &vh)?;
        std::hint::black_box(qval);
        lat_cpl.push(tc.elapsed().as_secs_f64() * 1e6);
    }

    // Canonical 3-factor + 2-factor witness numbers
    let d3 = vec![vec![-0.3, 0.2, 0.2], vec![0.2, -0.3, 0.2], vec![0.2, 0.2, -0.3]];
    let sol3 = FactorFeasibilityOracle::solve(&d3)?;
    let _rob3 = RobustWeightPolytope::solve_uniform_eps(&d3, 0.01)?;
    let d2 = vec![vec![-0.3, 0.2], vec![0.2, -0.3]];
    let w2 = FactorFeasibilityOracle::solve(&d2)?;
    let ap = FactorActivationPolicy { min_gain_per_us: 0.01 };
    let _act = ap.decide_next(
        &[FactorCostSpec {
            factor_id: "lorentz_h8".into(),
            cost_us: 10.0,
            expected_marginal_gain: 0.25,
        }],
        &[false],
        true,
    );

    let sem_bytes = n_spans * dim * 4;
    let rep = EconomicsReport {
        crate_version: constellation_kernels::crate_version().to_string(),
        n_spans,
        sem_dim: dim,
        lorentz_spatial_dim: lor_dim,
        memory_bytes: MemoryAccounting {
            semantic_fp32_bytes: sem_bytes,
            poincare_full_dup_bytes: sem_bytes,
            lorentz_h8_fp16_sidecar_bytes: sidecar.raw_bytes(),
            sidecar_pct_of_semantic: 100.0 * (sidecar.raw_bytes() as f64) / (sem_bytes as f64),
            tq4_merged_eval_bytes: std::fs::metadata(of1.join("merged_eval_gemma300_q4.b4.phxq1"))?.len() as usize,
        },
        benchmarks_us: BenchmarkTable {
            historical_full_768d_poincare_scan_5040: summarize(&lat_hist_ball),
            factorized_hybrid_cos_plus_scalar_5040: summarize(&lat_factorized),
            sidecar_build_5040_h8: sidecar_build_us,
            lorentz_query_prep_h8: summarize(&lat_qprep),
            lorentz_linear_scan_5040_h8: summarize(&lat_lor_lin),
            lorentz_acosh_distance_scan_5040_h8: summarize(&lat_lor_dist),
            exact_tree_lca_scan_5040: summarize(&lat_tree),
            semantic_exact_fp32_scan_5040: summarize(&lat_sem),
            eval_all_factors_e2e_5040: summarize(&lat_eval_all),
            certified_prune_two_phase_e2e_5040: summarize(&lat_prune),
            tq4_open_verify_1520_cold_us: tq_cold_open_us,
            tq4_search_1520: summarize(&lat_tq),
            product_query_fuse_768d: summarize(&lat_fuse),
            simplex_feasibility_oracle_64x4: summarize(&lat_lp),
            bounded_coupling_check_and_eval: summarize(&lat_cpl),
        },
        parity_checks: ParitySummary {
            max_factorized_vs_ball_score_diff: max_parity_diff,
            certified_prune_exact_top10_match: all_top10_match,
            pruned_fraction_mean: pruned_fracs.iter().sum::<f64>() / pruned_fracs.len().max(1) as f64,
            three_factor_gamma_star: sol3.gamma_primal,
            two_factor_witness_gamma: w2.gamma_primal,
        },
    };

    let json_text = serde_json::to_string_pretty(&rep)? + "\n";
    std::fs::write(&out_path, json_text)?;
    println!("Wrote {:?}", out_path);
    println!("{}", serde_json::to_string_pretty(&rep)?);
    Ok(())
}
