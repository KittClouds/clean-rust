use std::collections::BTreeMap;
use std::path::Path;
use std::time::Instant;

use anyhow::{Context, Result};
use orbital_fusion::anchored_projective::LocalComplexStructure;
use orbital_fusion::warped_query::{
    CandidateNormSidecar, FusionWorkspace, RelationalSubspaceModel, TwoBandWeights,
    WoodburyMetricW,
};
use orbital_kernels_v2::orbit::{dot_f64, normalize_f32};
use phoenix_turboquant::{
    write_quantized_artifact_new, ArtifactAuthority, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex,
};
use serde::{Deserialize, Serialize};

use crate::corpus_io::load_phxe1_dataset;

#[allow(dead_code)]
#[derive(Clone, Debug, Deserialize)]
pub struct WoodburyJson {
    pub dim: usize,
    pub rank: usize,
    pub eta: f64,
    pub u_rows: Vec<f64>,
    pub eigvals: Vec<f64>,
}

#[allow(dead_code)]
#[derive(Clone, Debug, Deserialize)]
pub struct FusionOpsPackJson {
    pub model_id: String,
    pub dim: usize,
    pub rank_v: usize,
    pub eta: f64,
    pub relational_model: RelationalSubspaceModel,
    pub woodbury_tiers: BTreeMap<String, WoodburyJson>,
    pub local_complex_learned: LocalComplexStructure,
    pub local_complex_canon: LocalComplexStructure,
}

#[allow(dead_code)]
#[derive(Clone, Debug, Deserialize)]
pub struct CorpusItemRec {
    pub item_id: String,
    pub split: String,
    pub entity_id: String,
    pub template_id: String,
    pub role: String,
    pub text: String,
}

#[derive(Clone, Debug, Deserialize)]
pub struct GenericItemsFile {
    pub items: Vec<CorpusItemRec>,
}

#[derive(Clone, Debug, Serialize)]
pub struct QueryPrepBenchRow {
    pub tier: String,
    pub rank_w: usize,
    pub cold_first_us: f64,
    pub warm_mean_us: f64,
    pub warm_p50_us: f64,
    pub warm_p95_us: f64,
    pub q_unit_rel_err_vs_dense: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct SidecarPrecisionStats {
    pub corpus_n: usize,
    pub build_ms: f64,
    pub fp32_bytes: usize,
    pub fp16_bytes: usize,
    pub fp16_max_rel_err_vs_fp32: f64,
    pub fp16_p95_rel_err_vs_fp32: f64,
    pub rank32_max_rel_err_vs_exact: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct H0ScaleFusedBenchRow {
    pub policy: String,
    pub woodbury_tier: String,
    pub depth_l: usize,
    pub exact_oracle_r1: f64,
    pub exact_oracle_r10: f64,
    pub cold_first_us: f64,
    pub warm_mean_us: f64,
    pub warm_p50_us: f64,
    pub warm_p95_us: f64,
    pub quantized_bytes_per_query: usize,
    pub exact_or_sidecar_bytes_per_query: usize,
}

#[derive(Clone, Debug, Serialize)]
pub struct TaskArmResult {
    pub arm_id: String,
    pub split: String,
    pub count: usize,
    pub hit1_full: f64,
    pub hit1_entity_role: f64,
    pub hit10_full: f64,
    pub stayed_root_rate: f64,
    pub wrong_entity_rate: f64,
    pub oracle_w_top1_agreement: f64,
    pub mean_us: f64,
    pub p95_us: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct Stream1ModelReport {
    pub model_id: String,
    pub query_prep_bench: Vec<QueryPrepBenchRow>,
    pub h0_scale_sidecar_stats: SidecarPrecisionStats,
    pub h0_scale_fused_latency: Vec<H0ScaleFusedBenchRow>,
    pub merged_task_pool_n: usize,
    pub task_arms: Vec<TaskArmResult>,
}

pub fn load_ops_pack(fusion_root: &Path, model_id: &str) -> Result<FusionOpsPackJson> {
    let p = fusion_root.join("data").join(format!("fusion_ops_{model_id}.json"));
    Ok(serde_json::from_slice(&std::fs::read(&p).with_context(|| p.display().to_string())?)?)
}

fn load_f32_bin(path: &Path, expected_items: usize, dim: usize) -> Result<Vec<f32>> {
    let bytes = std::fs::read(path).with_context(|| path.display().to_string())?;
    let expected_bytes = expected_items * dim * 4;
    if bytes.len() != expected_bytes {
        anyhow::bail!("{} len {} != {}", path.display(), bytes.len(), expected_bytes);
    }
    let floats: &[f32] = bytemuck::cast_slice(&bytes);
    let mut out = Vec::with_capacity(floats.len());
    for row in 0..expected_items {
        out.extend_from_slice(&normalize_f32(&floats[row * dim..(row + 1) * dim]));
    }
    Ok(out)
}

fn stats_us(v: &[f64]) -> (f64, f64, f64) {
    let mut s = v.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len().max(1);
    (
        s.iter().sum::<f64>() / (n as f64),
        s[((0.50 * ((n - 1) as f64)).round() as usize).min(n - 1)],
        s[((0.95 * ((n - 1) as f64)).round() as usize).min(n - 1)],
    )
}

fn dense_mat_from_woodbury(w: &WoodburyMetricW) -> Vec<f64> {
    let d = w.dim;
    let mut mat = vec![0.0_f64; d * d];
    for i in 0..d {
        mat[i * d + i] = w.inv_eta;
    }
    for k in 0..w.rank {
        let u = &w.u_rows[k * d..(k + 1) * d];
        let sc = w.woodbury_scale[k];
        for r in 0..d {
            let sr = sc * u[r];
            for c in 0..d {
                mat[r * d + c] -= sr * u[c];
            }
        }
    }
    mat
}

pub fn run_stream1_benchmarks(fusion_root: &Path, hybrid_dir: &Path) -> Result<Vec<Stream1ModelReport>> {
    let gf2_root = fusion_root.parent().context("parent")?.join("orbital-greenfield-02");
    let fact_corp: GenericItemsFile =
        serde_json::from_slice(&std::fs::read(gf2_root.join("data/factorial_corpus.json"))?)?;
    let fresh_corp: GenericItemsFile =
        serde_json::from_slice(&std::fs::read(fusion_root.join("data/fresh_holdout_corpus.json"))?)?;

    let mut all_reports = Vec::new();
    for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"] {
        let ops = load_ops_pack(fusion_root, model_id)?;
        let dim = ops.dim;
        let rel_model = &ops.relational_model;
        let w_full_j = &ops.woodbury_tiers["full_exact"];
        let w_full = WoodburyMetricW::from_eigen(dim, ops.eta, w_full_j.u_rows.clone(), &w_full_j.eigvals)?;
        let w_dense = dense_mat_from_woodbury(&w_full);
        let w_r64_j = &ops.woodbury_tiers["rank64"];
        let w_r64 = WoodburyMetricW::from_eigen(dim, ops.eta, w_r64_j.u_rows.clone(), &w_r64_j.eigvals)?;
        let w_r32_j = &ops.woodbury_tiers["rank32"];
        let w_r32 = WoodburyMetricW::from_eigen(dim, ops.eta, w_r32_j.u_rows.clone(), &w_r32_j.eigvals)?;
        let w_r16_j = &ops.woodbury_tiers["rank16"];
        let w_r16 = WoodburyMetricW::from_eigen(dim, ops.eta, w_r16_j.u_rows.clone(), &w_r16_j.eigvals)?;

        // Load h0_scale dataset & unmodified TQ4 index
        let ds_h0s = load_phxe1_dataset(hybrid_dir, "h0_scale", model_id)?;
        let n_h0s = ds_h0s.spans.len();
        let norm_h0s: Vec<f32> = (0..n_h0s)
            .flat_map(|r| normalize_f32(&ds_h0s.span_vecs_flat[r * dim..(r + 1) * dim]))
            .collect();
        let ans_q_h0s: Vec<Vec<f32>> = ds_h0s
            .queries
            .iter()
            .enumerate()
            .filter(|(_, q)| !q.is_abstention_probe)
            .map(|(i, _)| normalize_f32(&ds_h0s.query_vecs_flat[i * dim..(i + 1) * dim]))
            .collect();
        let phxq_h0s = hybrid_dir
            .join("indexes/h0_scale/phxq1")
            .join(format!("{model_id}.b4.phxq1"));
        let idx_h0s = VerifiedQuantizedIndex::open(&phxq_h0s)?;

        let weights = TwoBandWeights {
            lambda_par: 2.0,
            lambda_perp: 0.5,
        };

        // 1. Dense 768x768 vs Woodbury query-preparation benchmark
        let mut prep_rows = Vec::new();
        let mut ref_q_units = Vec::with_capacity(ans_q_h0s.len());
        {
            let mut ws_no_w = FusionWorkspace::new(dim, rel_model.rank, 0);
            let mut dense_us = Vec::with_capacity(ans_q_h0s.len() * 10);
            for (qi, q) in ans_q_h0s.iter().enumerate() {
                for rep in 0..10 {
                    let t0 = Instant::now();
                    rel_model.prepare_into(q, Some(0), weights, None, &mut ws_no_w);
                    let mut q_dense = vec![0.0_f64; dim];
                    for r in 0..dim {
                        let row = &w_dense[r * dim..(r + 1) * dim];
                        q_dense[r] = row.iter().zip(ws_no_w.l_vec.iter()).map(|(&m, &lv)| m * lv).sum();
                    }
                    let qn = q_dense.iter().map(|&v| v * v).sum::<f64>().sqrt().max(1e-12);
                    let q_u: Vec<f32> = q_dense.iter().map(|&v| (v / qn) as f32).collect();
                    let el = t0.elapsed().as_secs_f64() * 1e6;
                    std::hint::black_box(&q_u);
                    dense_us.push(el);
                    if qi < ans_q_h0s.len() && rep == 0 {
                        ref_q_units.push(q_u);
                    }
                }
            }
            let (mu, p50, p95) = stats_us(&dense_us[1..]);
            prep_rows.push(QueryPrepBenchRow {
                tier: "dense_768x768".into(),
                rank_w: dim,
                cold_first_us: dense_us[0],
                warm_mean_us: mu,
                warm_p50_us: p50,
                warm_p95_us: p95,
                q_unit_rel_err_vs_dense: 0.0,
            });
        }
        for (tname, wopt) in [
            ("woodbury_full_exact", Some(&w_full)),
            ("woodbury_rank64", Some(&w_r64)),
            ("woodbury_rank32", Some(&w_r32)),
            ("woodbury_rank16", Some(&w_r16)),
            ("no_w_transform_plus_twoband", None),
        ] {
            let r_w = wopt.map_or(0, |w| w.rank);
            let mut ws = FusionWorkspace::new(dim, rel_model.rank, r_w);
            let mut times = Vec::with_capacity(ans_q_h0s.len() * 10);
            let mut errs = Vec::new();
            for (qi, q) in ans_q_h0s.iter().enumerate() {
                for rep in 0..10 {
                    let t0 = Instant::now();
                    rel_model.prepare_into(q, Some(0), weights, wopt, &mut ws);
                    let el = t0.elapsed().as_secs_f64() * 1e6;
                    std::hint::black_box(&ws.q_unit_f32);
                    times.push(el);
                    if rep == 0 {
                        let d_err: f64 = ws
                            .q_unit_f32
                            .iter()
                            .zip(ref_q_units[qi].iter())
                            .map(|(&a, &b)| ((a as f64) - (b as f64)).powi(2))
                            .sum::<f64>()
                            .sqrt();
                        errs.push(d_err);
                    }
                }
            }
            let (mu, p50, p95) = stats_us(&times[1..]);
            prep_rows.push(QueryPrepBenchRow {
                tier: tname.into(),
                rank_w: r_w,
                cold_first_us: times[0],
                warm_mean_us: mu,
                warm_p50_us: p50,
                warm_p95_us: p95,
                q_unit_rel_err_vs_dense: errs.iter().sum::<f64>() / (errs.len() as f64),
            });
        }

        // 2. Sidecar precision & build cost + end-to-end h0_scale sub-ms fused acquisition bench
        let t_sc = Instant::now();
        let sc_fp32 = CandidateNormSidecar::from_woodbury(&w_full, &norm_h0s, false);
        let sc_build_ms = t_sc.elapsed().as_secs_f64() * 1e3;
        let sc_fp16 = CandidateNormSidecar::from_woodbury(&w_full, &norm_h0s, true);
        let sc_r32_fp32 = CandidateNormSidecar::from_woodbury(&w_r32, &norm_h0s, false);
        let mut rel_fp16 = Vec::with_capacity(n_h0s);
        let mut max_r32_err = 0.0_f64;
        for i in 0..n_h0s {
            let ex = sc_fp32.get(i);
            rel_fp16.push((sc_fp16.get(i) - ex).abs() / ex.max(1e-12));
            max_r32_err = max_r32_err.max((sc_r32_fp32.get(i) - ex).abs() / ex.max(1e-12));
        }
        rel_fp16.sort_by(|a, b| a.total_cmp(b));
        let sidecar_stats = SidecarPrecisionStats {
            corpus_n: n_h0s,
            build_ms: sc_build_ms,
            fp32_bytes: sc_fp32.byte_len(),
            fp16_bytes: sc_fp16.byte_len(),
            fp16_max_rel_err_vs_fp32: *rel_fp16.last().unwrap_or(&0.0),
            fp16_p95_rel_err_vs_fp32: rel_fp16[((0.95 * ((n_h0s - 1) as f64)).round() as usize).min(n_h0s - 1)],
            rank32_max_rel_err_vs_exact: max_r32_err,
        };

        // Compute exact s_W oracle top-1 and top-10 on h0_scale (for rel_idx=0 with weights=(2.0, 0.5))
        let mut oracle_top10_h0s = Vec::with_capacity(ans_q_h0s.len());
        let mut oracle_us = Vec::new();
        {
            let mut ws = FusionWorkspace::new(dim, rel_model.rank, w_full.rank);
            for q in &ans_q_h0s {
                let t0 = Instant::now();
                let (_, qn2, zwn) = rel_model.prepare_into(q, Some(0), weights, Some(&w_full), &mut ws);
                let scale = qn2 / zwn;
                let mut sc: Vec<(usize, f64)> = (0..n_h0s)
                    .map(|r| {
                        let dot = dot_f64(&ws.q_unit_f32, &norm_h0s[r * dim..(r + 1) * dim]);
                        (r, (dot * scale) / sc_fp32.get(r))
                    })
                    .collect();
                sc.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let el = t0.elapsed().as_secs_f64() * 1e6;
                oracle_us.push(el);
                oracle_top10_h0s.push(sc[..10].iter().map(|&(i, _)| i).collect::<Vec<_>>());
            }
        }

        let recall_set = |got: &[usize], truth: &[usize]| -> f64 {
            let hits = got.iter().filter(|g| truth.contains(g)).count();
            (hits as f64) / (truth.len().max(1) as f64)
        };

        let mut h0s_rows = Vec::new();
        // Exhaustive oracle row
        {
            let (mu, p50, p95) = stats_us(&oracle_us[1..]);
            h0s_rows.push(H0ScaleFusedBenchRow {
                policy: "exhaustive_w_cosine_oracle".into(),
                woodbury_tier: "full_exact".into(),
                depth_l: n_h0s,
                exact_oracle_r1: 1.0,
                exact_oracle_r10: 1.0,
                cold_first_us: oracle_us[0],
                warm_mean_us: mu,
                warm_p50_us: p50,
                warm_p95_us: p95,
                quantized_bytes_per_query: 0,
                exact_or_sidecar_bytes_per_query: n_h0s * dim * 4 + sc_fp32.byte_len(),
            });
        }
        // Baseline ordinary TQ4 cosine (L=20)
        {
            let mut scratch = SearchScratch::new(dim, 20);
            let mut hits = Vec::with_capacity(20);
            let mut times = Vec::new();
            let mut r1s = Vec::new();
            let mut r10s = Vec::new();
            for (qi, q) in ans_q_h0s.iter().enumerate() {
                let t0 = Instant::now();
                idx_h0s.search_into(q, 20, SearchKernel::Auto, &mut scratch, &mut hits)?;
                let top: Vec<usize> = hits[..10].iter().map(|h| h.row).collect();
                times.push(t0.elapsed().as_secs_f64() * 1e6);
                r1s.push(if top[0] == oracle_top10_h0s[qi][0] { 1.0 } else { 0.0 });
                r10s.push(recall_set(&top, &oracle_top10_h0s[qi]));
            }
            let (mu, p50, p95) = stats_us(&times[1..]);
            h0s_rows.push(H0ScaleFusedBenchRow {
                policy: "ordinary_tq4_top20".into(),
                woodbury_tier: "none".into(),
                depth_l: 20,
                exact_oracle_r1: r1s.iter().sum::<f64>() / (r1s.len() as f64),
                exact_oracle_r10: r10s.iter().sum::<f64>() / (r10s.len() as f64),
                cold_first_us: times[0],
                warm_mean_us: mu,
                warm_p50_us: p50,
                warm_p95_us: p95,
                quantized_bytes_per_query: n_h0s * (dim / 2 + 4),
                exact_or_sidecar_bytes_per_query: 0,
            });
        }

        // Complete fused q* -> unmodified TQ4 sweep (raw_numerator vs sidecar_fp16 vs sidecar_fp32 vs exact_fp32_rerank)
        for (tier_label, w_tier, sc_ref) in [
            ("rank32", &w_r32, &sc_fp16),
            ("full_exact", &w_full, &sc_fp16),
        ] {
            for &depth_l in &[20usize, 40, 80, 120] {
                let mut scratch = SearchScratch::new(dim, depth_l);
                let mut hits = Vec::with_capacity(depth_l);
                let mut ws = FusionWorkspace::new(dim, rel_model.rank, w_tier.rank);
                // Sidecar rerank (0 exact corpus vector reads!)
                let mut t_sidecar = Vec::new();
                let mut r1_side = Vec::new();
                let mut r10_side = Vec::new();
                // Raw TQ4 numerator only (no sidecar!)
                let mut t_raw = Vec::new();
                let mut r1_raw = Vec::new();
                let mut r10_raw = Vec::new();
                // Exact FP32 rerank over TQ4 shortlist
                let mut t_ex = Vec::new();
                let mut r1_ex = Vec::new();
                let mut r10_ex = Vec::new();

                for (qi, q) in ans_q_h0s.iter().enumerate() {
                    if depth_l == 20 {
                        let t0 = Instant::now();
                        rel_model.prepare_into(q, Some(0), weights, Some(w_tier), &mut ws);
                        idx_h0s.search_into(&ws.q_unit_f32, 20, SearchKernel::Auto, &mut scratch, &mut hits)?;
                        let top: Vec<usize> = hits[..10].iter().map(|h| h.row).collect();
                        t_raw.push(t0.elapsed().as_secs_f64() * 1e6);
                        r1_raw.push(if top[0] == oracle_top10_h0s[qi][0] { 1.0 } else { 0.0 });
                        r10_raw.push(recall_set(&top, &oracle_top10_h0s[qi]));
                    }

                    // Sidecar-only weighted rerank (uses TQ4 hit.score / sc_ref.get(hit.row))
                    {
                        let t0 = Instant::now();
                        rel_model.prepare_into(q, Some(0), weights, Some(w_tier), &mut ws);
                        idx_h0s.search_into(&ws.q_unit_f32, depth_l, SearchKernel::Auto, &mut scratch, &mut hits)?;
                        let mut re: Vec<(usize, f64)> = hits
                            .iter()
                            .map(|h| (h.row, (h.score as f64) / sc_ref.get(h.row)))
                            .collect();
                        re.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                        let top: Vec<usize> = re[..10].iter().map(|&(r, _)| r).collect();
                        t_sidecar.push(t0.elapsed().as_secs_f64() * 1e6);
                        r1_side.push(if top[0] == oracle_top10_h0s[qi][0] { 1.0 } else { 0.0 });
                        r10_side.push(recall_set(&top, &oracle_top10_h0s[qi]));
                    }

                    // Exact FP32 dot rerank + sidecar norm over TQ4 top-L
                    {
                        let t0 = Instant::now();
                        rel_model.prepare_into(q, Some(0), weights, Some(w_tier), &mut ws);
                        idx_h0s.search_into(&ws.q_unit_f32, depth_l, SearchKernel::Auto, &mut scratch, &mut hits)?;
                        let mut re: Vec<(usize, f64)> = hits
                            .iter()
                            .map(|h| {
                                let d = dot_f64(&ws.q_unit_f32, &norm_h0s[h.row * dim..(h.row + 1) * dim]);
                                (h.row, d / sc_fp32.get(h.row))
                            })
                            .collect();
                        re.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                        let top: Vec<usize> = re[..10].iter().map(|&(r, _)| r).collect();
                        t_ex.push(t0.elapsed().as_secs_f64() * 1e6);
                        r1_ex.push(if top[0] == oracle_top10_h0s[qi][0] { 1.0 } else { 0.0 });
                        r10_ex.push(recall_set(&top, &oracle_top10_h0s[qi]));
                    }
                }
                if depth_l == 20 {
                    let (mu, p50, p95) = stats_us(&t_raw[1..]);
                    h0s_rows.push(H0ScaleFusedBenchRow {
                        policy: "fused_q_star_tq4_raw_num".into(),
                        woodbury_tier: tier_label.into(),
                        depth_l: 20,
                        exact_oracle_r1: r1_raw.iter().sum::<f64>() / (r1_raw.len() as f64),
                        exact_oracle_r10: r10_raw.iter().sum::<f64>() / (r10_raw.len() as f64),
                        cold_first_us: t_raw[0],
                        warm_mean_us: mu,
                        warm_p50_us: p50,
                        warm_p95_us: p95,
                        quantized_bytes_per_query: n_h0s * (dim / 2 + 4),
                        exact_or_sidecar_bytes_per_query: 0,
                    });
                }
                let (mu_s, p50_s, p95_s) = stats_us(&t_sidecar[1..]);
                h0s_rows.push(H0ScaleFusedBenchRow {
                    policy: "fused_q_star_tq4_sidecar_fp16".into(),
                    woodbury_tier: tier_label.into(),
                    depth_l,
                    exact_oracle_r1: r1_side.iter().sum::<f64>() / (r1_side.len() as f64),
                    exact_oracle_r10: r10_side.iter().sum::<f64>() / (r10_side.len() as f64),
                    cold_first_us: t_sidecar[0],
                    warm_mean_us: mu_s,
                    warm_p50_us: p50_s,
                    warm_p95_us: p95_s,
                    quantized_bytes_per_query: n_h0s * (dim / 2 + 4),
                    exact_or_sidecar_bytes_per_query: depth_l * 2,
                });
                let (mu_e, p50_e, p95_e) = stats_us(&t_ex[1..]);
                h0s_rows.push(H0ScaleFusedBenchRow {
                    policy: "fused_q_star_tq4_exact_fp32_rerank".into(),
                    woodbury_tier: tier_label.into(),
                    depth_l,
                    exact_oracle_r1: r1_ex.iter().sum::<f64>() / (r1_ex.len() as f64),
                    exact_oracle_r10: r10_ex.iter().sum::<f64>() / (r10_ex.len() as f64),
                    cold_first_us: t_ex[0],
                    warm_mean_us: mu_e,
                    warm_p50_us: p50_e,
                    warm_p95_us: p95_e,
                    quantized_bytes_per_query: n_h0s * (dim / 2 + 4),
                    exact_or_sidecar_bytes_per_query: depth_l * (dim * 4 + 4),
                });
            }
        }

        // 3. Factual 1,520-vector task benchmark across all 10 required Stream I arms (raw unmodified TQ4 index!)
        let fact_vecs = load_f32_bin(
            &gf2_root.join("data").join(format!("factorial_{model_id}.items.f32.bin")),
            fact_corp.items.len(),
            dim,
        )?;
        let fresh_vecs = load_f32_bin(
            &fusion_root.join("data").join(format!("fresh_holdout_{model_id}.items.f32.bin")),
            fresh_corp.items.len(),
            dim,
        )?;
        let mut merged_items = fact_corp.items.clone();
        merged_items.extend(fresh_corp.items.iter().cloned());
        let mut merged_vecs = fact_vecs;
        merged_vecs.extend(fresh_vecs);
        let n_m = merged_items.len();

        // Build unmodified raw-vector TQ4 index on merged_vecs (NO W-reindexing!)
        let merged_phxq = fusion_root.join("data").join(format!("merged_eval_{model_id}.b4.phxq1"));
        if merged_phxq.exists() {
            std::fs::remove_file(&merged_phxq)?;
        }
        let ids: Vec<u64> = (1..=(n_m as u64)).collect();
        let auth = ArtifactAuthority {
            source_artifact_hash: *blake3::hash(format!("orbital-fusion-01-merged-{model_id}").as_bytes()).as_bytes(),
            ..ArtifactAuthority::default()
        };
        let idx_m = write_quantized_artifact_new(
            &merged_phxq,
            auth,
            &ids,
            &merged_vecs,
            dim,
            4,
        )?;
        let m_sc_fp32 = CandidateNormSidecar::from_woodbury(&w_full, &merged_vecs, false);
        let m_sc_fp16 = CandidateNormSidecar::from_woodbury(&w_full, &merged_vecs, true);

        // Index lookup by (split, entity_id, template_id, role)
        let mut etr_map = BTreeMap::new();
        for (i, it) in merged_items.iter().enumerate() {
            etr_map.insert((it.split.clone(), it.entity_id.clone(), it.template_id.clone(), it.role.clone()), i);
        }
        let rel_names = ["impl", "sup", "ref", "hyp", "corr"];
        let eval_splits = ["eval_entity", "eval_campaign", "eval_template", "eval_natural", "fresh_holdout"];

        // Prebuild test queries per split
        struct TaskQuery {
            src_idx: usize,
            tgt_idx: usize,
            rel_idx: usize,
            ent_id: String,
        }
        let mut split_queries: BTreeMap<String, Vec<TaskQuery>> = BTreeMap::new();
        for sp in &eval_splits {
            let mut qs = Vec::new();
            for (i, it) in merged_items.iter().enumerate() {
                if it.split != *sp || it.role != "root_concept" {
                    continue;
                }
                for (ri, rname) in rel_names.iter().enumerate() {
                    if let Some(&ti) = etr_map.get(&(sp.to_string(), it.entity_id.clone(), it.template_id.clone(), rname.to_string())) {
                        qs.push(TaskQuery {
                            src_idx: i,
                            tgt_idx: ti,
                            rel_idx: ri,
                            ent_id: it.entity_id.clone(),
                        });
                    }
                }
            }
            split_queries.insert((*sp).to_string(), qs);
        }

        // Compute exhaustive W oracle per query (ground truth for oracle agreement + oracle Hit@1)
        let mut oracle_top1: BTreeMap<String, Vec<usize>> = BTreeMap::new();
        let mut ws_oracle = FusionWorkspace::new(dim, rel_model.rank, w_full.rank);
        for (sp, qs) in &split_queries {
            let mut tops = Vec::with_capacity(qs.len());
            for tq in qs {
                let x = &merged_vecs[tq.src_idx * dim..(tq.src_idx + 1) * dim];
                let (_, qn2, zwn) = rel_model.prepare_into(x, Some(tq.rel_idx), weights, Some(&w_full), &mut ws_oracle);
                let sc_q = qn2 / zwn;
                let mut best_r = 0usize;
                let mut best_s = f64::NEG_INFINITY;
                for r in 0..n_m {
                    let s = (dot_f64(&ws_oracle.q_unit_f32, &merged_vecs[r * dim..(r + 1) * dim]) * sc_q) / m_sc_fp32.get(r);
                    if s > best_s {
                        best_s = s;
                        best_r = r;
                    }
                }
                tops.push(best_r);
            }
            oracle_top1.insert(sp.clone(), tops);
        }

        // Evaluate all Stream I arms across splits!
        // Mode encodings: (arm_id, use_rel, two_band, use_w, tq4_depth_opt, sidecar_fp16, exact_rerank_on_hits)
        let arm_specs = vec![
            ("arm01_ordinary_cosine_exhaustive", false, TwoBandWeights { lambda_par: 1.0, lambda_perp: 1.0 }, false, None, false, false),
            ("arm02_ordinary_tq4_top20", false, TwoBandWeights { lambda_par: 1.0, lambda_perp: 1.0 }, false, Some(20), false, false),
            ("arm03_local_transform_only", true, TwoBandWeights { lambda_par: 1.0, lambda_perp: 1.0 }, false, None, false, false),
            ("arm04_two_band_only", false, weights, false, None, false, false),
            ("arm05_metric_w_only_oracle", false, TwoBandWeights { lambda_par: 1.0, lambda_perp: 1.0 }, true, None, false, true),
            ("arm06_transform_plus_two_band_exhaustive", true, weights, false, None, false, false),
            ("arm07_transform_plus_w_exhaustive", true, TwoBandWeights { lambda_par: 1.0, lambda_perp: 1.0 }, true, None, false, true),
            ("arm08_complete_fusion_tq4_raw_num_top20", true, weights, true, Some(20), false, false),
            ("arm09a_complete_fusion_tq4_sidecar_fp16_l40", true, weights, true, Some(40), true, false),
            ("arm09b_complete_fusion_tq4_sidecar_fp16_l80", true, weights, true, Some(80), true, false),
            ("arm09c_complete_fusion_tq4_exact_rerank_l40", true, weights, true, Some(40), false, true),
            ("arm09d_complete_fusion_tq4_exact_rerank_l80", true, weights, true, Some(80), false, true),
            ("arm10_exhaustive_weighted_cosine_oracle", true, weights, true, None, false, true),
        ];

        let mut task_arms = Vec::new();
        for (arm_id, use_rel, tw, use_w, tq4_l_opt, use_fp16_sc, use_ex_rerank) in arm_specs {
            let mut ws = FusionWorkspace::new(dim, rel_model.rank, w_full.rank);
            let mut scratch = SearchScratch::new(dim, tq4_l_opt.unwrap_or(20));
            let mut hits = Vec::with_capacity(tq4_l_opt.unwrap_or(20));
            let w_ptr = if use_w { Some(&w_full) } else { None };
            for sp in &eval_splits {
                let qs = &split_queries[*sp];
                let o_top1 = &oracle_top1[*sp];
                let mut h1 = 0usize;
                let mut h1_er = 0usize;
                let mut h10 = 0usize;
                let mut sr = 0usize;
                let mut we = 0usize;
                let mut agree = 0usize;
                let mut times = Vec::with_capacity(qs.len());
                for (qi, tq) in qs.iter().enumerate() {
                    let x = &merged_vecs[tq.src_idx * dim..(tq.src_idx + 1) * dim];
                    let rel_opt = if use_rel { Some(tq.rel_idx) } else { None };
                    let t0 = Instant::now();
                    let (_, qn2, zwn) = rel_model.prepare_into(x, rel_opt, tw, w_ptr, &mut ws);
                    let top10: Vec<usize> = if let Some(depth_l) = tq4_l_opt {
                        idx_m.search_into(&ws.q_unit_f32, depth_l, SearchKernel::Auto, &mut scratch, &mut hits)?;
                        if use_w && use_ex_rerank {
                            let mut re: Vec<(usize, f64)> = hits
                                .iter()
                                .map(|h| {
                                    let d = dot_f64(&ws.q_unit_f32, &merged_vecs[h.row * dim..(h.row + 1) * dim]);
                                    (h.row, d / m_sc_fp32.get(h.row))
                                })
                                .collect();
                            re.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                            re[..10].iter().map(|&(r, _)| r).collect()
                        } else if use_w && use_fp16_sc {
                            let mut re: Vec<(usize, f64)> = hits
                                .iter()
                                .map(|h| (h.row, (h.score as f64) / m_sc_fp16.get(h.row)))
                                .collect();
                            re.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                            re[..10].iter().map(|&(r, _)| r).collect()
                        } else {
                            hits[..10].iter().map(|h| h.row).collect()
                        }
                    } else {
                        let scale = if use_w { qn2 / zwn } else { 1.0 };
                        let mut sc: Vec<(usize, f64)> = (0..n_m)
                            .map(|r| {
                                let d = dot_f64(&ws.q_unit_f32, &merged_vecs[r * dim..(r + 1) * dim]);
                                if use_w {
                                    (r, (d * scale) / m_sc_fp32.get(r))
                                } else {
                                    (r, d)
                                }
                            })
                            .collect();
                        sc.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                        sc[..10].iter().map(|&(r, _)| r).collect()
                    };
                    times.push(t0.elapsed().as_secs_f64() * 1e6);

                    let pred = top10[0];
                    if merged_items[pred].entity_id == tq.ent_id && merged_items[pred].role == rel_names[tq.rel_idx] {
                        h1_er += 1;
                    }
                    if pred == tq.tgt_idx {
                        h1 += 1;
                    } else if pred == tq.src_idx {
                        sr += 1;
                    } else if merged_items[pred].entity_id != tq.ent_id {
                        we += 1;
                    }
                    if top10.contains(&tq.tgt_idx) {
                        h10 += 1;
                    }
                    if pred == o_top1[qi] {
                        agree += 1;
                    }
                }
                let cnt = qs.len().max(1);
                let (mu, _, p95) = stats_us(&times);
                task_arms.push(TaskArmResult {
                    arm_id: arm_id.into(),
                    split: (*sp).to_string(),
                    count: qs.len(),
                    hit1_full: (h1 as f64) / (cnt as f64),
                    hit1_entity_role: (h1_er as f64) / (cnt as f64),
                    hit10_full: (h10 as f64) / (cnt as f64),
                    stayed_root_rate: (sr as f64) / (cnt as f64),
                    wrong_entity_rate: (we as f64) / (cnt as f64),
                    oracle_w_top1_agreement: (agree as f64) / (cnt as f64),
                    mean_us: mu,
                    p95_us: p95,
                });
            }
        }

        all_reports.push(Stream1ModelReport {
            model_id: model_id.into(),
            query_prep_bench: prep_rows,
            h0_scale_sidecar_stats: sidecar_stats,
            h0_scale_fused_latency: h0s_rows,
            merged_task_pool_n: n_m,
            task_arms,
        });
    }
    Ok(all_reports)
}
