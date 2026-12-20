use std::cmp::Ordering;
use std::path::Path;
use std::time::Instant;

use anyhow::Result;
use orbital_kernels_v2::orbit::{apply_canonical_j, dot_f64, normalize_f32, projective_similarity};
use orbital_kernels_v2::polygon_aperture::{polygon_max_norm_on_unit_disk, run_greedy_polygon_overlaps};
use orbital_kernels_v2::tq_residual::{refine_with_residual_bounds, round_up_f64};
use phoenix_turboquant::{LloydMaxCodebook, Rotation, SearchKernel, SearchScratch, VerifiedQuantizedIndex};
use serde::Serialize;

use crate::corpus_io::load_phxe1_dataset;

const BLOCK_VECTORS: usize = 8;
const LUT_VALUES_PER_GROUP: usize = 32;
const LUT_MAX: f32 = 127.0;

#[derive(Clone, Debug, Serialize)]
pub struct ResidualStats {
    pub min: f64,
    pub p50: f64,
    pub p95: f64,
    pub p99: f64,
    pub max: f64,
    pub mean: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct PolicyEconomics {
    pub policy_id: String,
    pub recall10_vs_exact_proj: f64,
    pub recall10_vs_exact_cosine: f64,
    pub cert_rate: f64,
    pub false_certs: usize,
    pub mean_bound_slack: f64,
    pub mean_dir_scans: f64,
    pub mean_exact_refinements: f64,
    pub exact_refinement_fraction: f64,
    pub quantized_bytes_per_query: usize,
    pub exact_bytes_per_query: usize,
    pub mean_us: f64,
    pub p50_us: f64,
    pub p95_us: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct SubspaceSplitStats {
    pub basis_rank: usize,
    pub corpus_variance_captured: f64,
    pub int8_principal_r_p95: f64,
    pub tq4_comp_r_p95: f64,
    pub j0_q_capture_mean: f64,
    pub j0_jq_capture_mean: f64,
    pub j0_split_bound_p95: f64,
    pub unpartitioned_tq4_bound_p95: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct ModelTqCensusReport {
    pub contract: String,
    pub model_id: String,
    pub corpus_spans: usize,
    pub dim: usize,
    pub query_count_answerable: usize,
    pub tq4_file_bytes: u64,
    pub tq4_reconstruction_l2_residual: ResidualStats,
    pub tq4_adc_dot_abs_error: ResidualStats,
    pub tq4_adc_det_bound_margin_ok: bool,
    pub int8_greenfield_l2_residual: ResidualStats,
    pub principal_subspace_split: SubspaceSplitStats,
    pub policies: Vec<PolicyEconomics>,
}

fn summarize_dist(v: &[f64]) -> ResidualStats {
    let mut s = v.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len().max(1);
    let idx = |q: f64| -> f64 { s[((q * ((n - 1) as f64)).round() as usize).min(n - 1)] };
    ResidualStats {
        min: s[0],
        p50: idx(0.50),
        p95: idx(0.95),
        p99: idx(0.99),
        max: s[n - 1],
        mean: s.iter().sum::<f64>() / (n as f64),
    }
}

fn latency_stats_us(us: &[f64]) -> (f64, f64, f64) {
    let mut s = us.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len().max(1);
    (
        s.iter().sum::<f64>() / (n as f64),
        s[((0.50 * ((n - 1) as f64)).round() as usize).min(n - 1)],
        s[((0.95 * ((n - 1) as f64)).round() as usize).min(n - 1)],
    )
}

fn reconstruct_tq4_rotated(
    raw: &[u8],
    index: &VerifiedQuantizedIndex,
    centroids: &[f32],
) -> (Vec<f32>, Vec<f32>, Vec<u8>) {
    let h = index.header();
    let n = index.len();
    let dim = index.dimension();
    let groups = dim / 2;
    let codes = &raw[h.codes_offset as usize..(h.codes_offset + h.codes_len) as usize];
    let scales_bytes = &raw[h.scales_offset as usize..(h.scales_offset + h.scales_len) as usize];
    let scales: &[f32] = bytemuck::cast_slice(scales_bytes);

    let mut d_hat_rot = vec![0.0_f32; n * dim];
    for row in 0..n {
        let block = row / BLOCK_VECTORS;
        let lane = row % BLOCK_VECTORS;
        let sc = scales[row];
        let out_row = &mut d_hat_rot[row * dim..(row + 1) * dim];
        for g in 0..groups {
            let packed = codes[(block * groups + g) * BLOCK_VECTORS + lane];
            let c0 = packed & 0x0f;
            let c1 = packed >> 4;
            out_row[2 * g] = sc * centroids[c0 as usize];
            out_row[2 * g + 1] = sc * centroids[c1 as usize];
        }
    }
    (d_hat_rot, scales.to_vec(), codes.to_vec())
}

fn build_compact_lut_4bit(q_rot: &[f32], centroids: &[f32]) -> (Vec<u8>, f32, f32) {
    let dim = q_rot.len();
    let groups = dim / 2;
    let mut max_span = 0.0_f32;
    let mut bias = 0.0_f32;
    for g in 0..groups {
        let s = g * 2;
        let mut lo_min = f32::INFINITY;
        let mut lo_max = f32::NEG_INFINITY;
        let mut hi_min = f32::INFINITY;
        let mut hi_max = f32::NEG_INFINITY;
        for &cv in centroids.iter().take(16) {
            let v0 = q_rot[s] * cv;
            let v1 = q_rot[s + 1] * cv;
            lo_min = lo_min.min(v0);
            lo_max = lo_max.max(v0);
            hi_min = hi_min.min(v1);
            hi_max = hi_max.max(v1);
        }
        bias += lo_min + hi_min;
        max_span = max_span.max(lo_max - lo_min).max(hi_max - hi_min);
    }
    let scale = if max_span / LUT_MAX >= f32::MIN_POSITIVE {
        max_span / LUT_MAX
    } else {
        1.0
    };
    let inv = scale.recip();
    let mut bytes = vec![0_u8; groups * LUT_VALUES_PER_GROUP];
    for g in 0..groups {
        let s = g * 2;
        let mut lo_min = f32::INFINITY;
        let mut hi_min = f32::INFINITY;
        let mut v0s = [0.0_f32; 16];
        let mut v1s = [0.0_f32; 16];
        for c in 0..16 {
            v0s[c] = q_rot[s] * centroids[c];
            v1s[c] = q_rot[s + 1] * centroids[c];
            lo_min = lo_min.min(v0s[c]);
            hi_min = hi_min.min(v1s[c]);
        }
        let dst = &mut bytes[g * LUT_VALUES_PER_GROUP..(g + 1) * LUT_VALUES_PER_GROUP];
        for c in 0..16 {
            dst[c] = ((v0s[c] - lo_min) * inv).round().clamp(0.0, LUT_MAX) as u8;
            dst[16 + c] = ((v1s[c] - hi_min) * inv).round().clamp(0.0, LUT_MAX) as u8;
        }
    }
    (bytes, scale, bias)
}

fn score_4bit_all_rows(
    n: usize,
    dim: usize,
    codes: &[u8],
    scales: &[f32],
    lut: &[u8],
    lut_scale: f32,
    lut_bias: f32,
) -> Vec<f64> {
    let groups = dim / 2;
    let padded_blocks = n.div_ceil(BLOCK_VECTORS);
    let mut out = vec![0.0_f64; n];
    for b in 0..padded_blocks {
        let first = b * BLOCK_VECTORS;
        let active = (n - first).min(BLOCK_VECTORS);
        let mut acc = [0_u32; BLOCK_VECTORS];
        for g in 0..groups {
            let src = (b * groups + g) * BLOCK_VECTORS;
            let tbl = &lut[g * LUT_VALUES_PER_GROUP..(g + 1) * LUT_VALUES_PER_GROUP];
            for lane in 0..BLOCK_VECTORS {
                let p = codes[src + lane];
                acc[lane] += tbl[(p & 0x0f) as usize] as u32;
                acc[lane] += tbl[16 + (p >> 4) as usize] as u32;
            }
        }
        for (lane, &ac) in acc.iter().enumerate().take(active) {
            let row = first + lane;
            out[row] = ((lut_bias + lut_scale * (ac as f32)) * scales[row]) as f64;
        }
    }
    out
}

pub fn run_tq_census(hybrid_dir: &Path) -> Result<Vec<ModelTqCensusReport>> {
    let mut reports = Vec::new();
    for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"] {
        let ds = load_phxe1_dataset(hybrid_dir, "h0_scale", model_id)?;
        let n = ds.spans.len();
        let dim = ds.dim;
        let phxq_path = hybrid_dir
            .join("indexes/h0_scale/phxq1")
            .join(format!("{model_id}.b4.phxq1"));
        let raw_phxq = std::fs::read(&phxq_path)?;
        let file_bytes = raw_phxq.len() as u64;
        let index = VerifiedQuantizedIndex::open(&phxq_path)?;
        let codebook = LloydMaxCodebook::new(4, dim)?;
        let rotation = Rotation::new(dim)?;
        let centroids = codebook.centroids();
        let (d_hat_rot, tq4_scales, tq4_codes) = reconstruct_tq4_rotated(&raw_phxq, &index, centroids);

        // Rotate original spans and compute exact r_d = ||R(d) - d_hat_rot||_2
        let mut d_orig_rot = vec![0.0_f32; n * dim];
        let mut r_d = vec![0.0_f64; n];
        let mut scratch = vec![0.0_f32; dim];
        for row in 0..n {
            let orig = normalize_f32(&ds.span_vecs_flat[row * dim..(row + 1) * dim]);
            let rot = &mut d_orig_rot[row * dim..(row + 1) * dim];
            rot.copy_from_slice(&orig);
            scratch.fill(0.0);
            rotation.apply(rot, &mut scratch);
            let hat = &d_hat_rot[row * dim..(row + 1) * dim];
            let sq: f64 = rot
                .iter()
                .zip(hat.iter())
                .map(|(&a, &b)| {
                    let e = (a as f64) - (b as f64);
                    e * e
                })
                .sum();
            r_d[row] = round_up_f64(sq.sqrt());
        }

        // Greenfield INT8 symmetric per-row scalar quantization baseline (not phoenix-turboquant!)
        let mut int8_codes = vec![0_i8; n * dim];
        let mut int8_scales = vec![0.0_f32; n];
        let mut r_int8 = vec![0.0_f64; n];
        for row in 0..n {
            let v = &ds.span_vecs_flat[row * dim..(row + 1) * dim];
            let vmax = v.iter().map(|&x| x.abs()).fold(0.0_f32, f32::max).max(1e-12);
            let sc = vmax / 127.0;
            int8_scales[row] = sc;
            let mut sq = 0.0_f64;
            for j in 0..dim {
                let qv = (v[j] / sc).round().clamp(-127.0, 127.0) as i8;
                int8_codes[row * dim + j] = qv;
                let e = (v[j] as f64) - ((qv as f64) * (sc as f64));
                sq += e * e;
            }
            r_int8[row] = round_up_f64(sq.sqrt());
        }

        // Principal-subspace split analysis using top-32 corpus directions via power iteration
        // over span_vecs_flat covariance (32 directions cleanly extracted in seconds!)
        let rank_p = 32usize;
        let mut basis_p = Vec::with_capacity(dim * rank_p);
        let mut res_vecs: Vec<f64> = ds.span_vecs_flat.iter().map(|&x| x as f64).collect();
        let mut total_var = 0.0_f64;
        for row in 0..n {
            let sl = &res_vecs[row * dim..(row + 1) * dim];
            total_var += sl.iter().map(|&v| v * v).sum::<f64>();
        }
        let mut cap_var = 0.0_f64;
        for pc in 0..rank_p {
            let mut w = vec![0.0_f64; dim];
            w[pc % dim] = 1.0;
            w[(pc * 13 + 7) % dim] += 0.37;
            let wn = w.iter().map(|&x| x * x).sum::<f64>().sqrt();
            for x in &mut w { *x /= wn; }
            for _ in 0..10 {
                let mut nxt = vec![0.0_f64; dim];
                for row in 0..n {
                    let v = &res_vecs[row * dim..(row + 1) * dim];
                    let pr: f64 = v.iter().zip(w.iter()).map(|(&a, &b)| a * b).sum();
                    for j in 0..dim {
                        nxt[j] += pr * v[j];
                    }
                }
                let nn = nxt.iter().map(|&x| x * x).sum::<f64>().sqrt().max(1e-12);
                for j in 0..dim { w[j] = nxt[j] / nn; }
            }
            for col in 0..pc {
                let bcol = &basis_p[col * dim..(col + 1) * dim];
                let d: f64 = w.iter().zip(bcol.iter()).map(|(&a, &b)| a * b).sum();
                for j in 0..dim { w[j] -= d * bcol[j]; }
            }
            let nn = w.iter().map(|&x| x * x).sum::<f64>().sqrt().max(1e-12);
            for x in &mut w { *x /= nn; }
            let mut pc_var = 0.0_f64;
            for row in 0..n {
                let v = &mut res_vecs[row * dim..(row + 1) * dim];
                let pr: f64 = v.iter().zip(w.iter()).map(|(&a, &b)| a * b).sum();
                pc_var += pr * pr;
                for j in 0..dim { v[j] -= pr * w[j]; }
            }
            cap_var += pc_var;
            basis_p.extend_from_slice(&w);
        }

        // Principal-subspace split residuals on same n spans: store top-32 in INT8, rest quantized via 4-bit residual estimate
        let mut r_par_int8 = vec![0.0_f64; n];
        let mut r_perp_tq4_est = vec![0.0_f64; n];
        for row in 0..n {
            let d = &ds.span_vecs_flat[row * dim..(row + 1) * dim];
            let mut par = vec![0.0_f64; rank_p];
            for c in 0..rank_p {
                let bc = &basis_p[c * dim..(c + 1) * dim];
                par[c] = d.iter().zip(bc.iter()).map(|(&a, &b)| (a as f64) * b).sum();
            }
            let pmax = par.iter().map(|&v| v.abs()).fold(0.0_f64, f64::max).max(1e-12);
            let psc = pmax / 127.0;
            let sq_par: f64 = par
                .iter()
                .map(|&pv| {
                    let qv = (pv / psc).round().clamp(-127.0, 127.0) * psc;
                    let e = pv - qv;
                    e * e
                })
                .sum();
            r_par_int8[row] = round_up_f64(sq_par.sqrt());
            // Approximate orthogonal TQ4 fraction assuming variance scales proportional to complement norm ratio
            let d_par_norm_sq: f64 = par.iter().map(|&v| v * v).sum();
            let comp_frac = (1.0 - d_par_norm_sq).clamp(0.0, 1.0).sqrt();
            r_perp_tq4_est[row] = round_up_f64(r_d[row] * comp_frac);
        }

        let ans_queries: Vec<(usize, Vec<f32>)> = ds
            .queries
            .iter()
            .enumerate()
            .filter(|(_, q)| !q.is_abstention_probe)
            .map(|(i, _)| (i, normalize_f32(&ds.query_vecs_flat[i * dim..(i + 1) * dim])))
            .collect();

        // Check exact ADC error & query-plane principal capture across the 24 answerable queries
        let mut adc_errors = Vec::new();
        let mut adc_bound_ok = true;
        let mut q_caps = Vec::new();
        let mut jq_caps = Vec::new();
        let mut split_bounds = Vec::new();
        let unpart_p95 = summarize_dist(&r_d).p95;

        let mut policies: Vec<PolicyEconomics> = Vec::new();
        let top_k = 10usize;
        let normalized_spans: Vec<f32> = (0..n)
            .flat_map(|row| normalize_f32(&ds.span_vecs_flat[row * dim..(row + 1) * dim]))
            .collect();

        // Ground truth references per query
        let mut gold_proj_top = Vec::with_capacity(ans_queries.len());
        let mut gold_cos_top = Vec::with_capacity(ans_queries.len());
        let mut ab_per_q = Vec::with_capacity(ans_queries.len());
        let mut q_and_jq = Vec::with_capacity(ans_queries.len());

        for (_, q) in &ans_queries {
            let jq = apply_canonical_j(q);
            let mut ab = Vec::with_capacity(n);
            for row in 0..n {
                let d = &normalized_spans[row * dim..(row + 1) * dim];
                ab.push((dot_f64(q, d), dot_f64(&jq, d)));
            }
            let mut op: Vec<(usize, f64)> = ab.iter().enumerate().map(|(i, &(a, b))| (i, a.hypot(b))).collect();
            op.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
            gold_proj_top.push(op[..top_k].iter().map(|&(i, _)| i).collect::<Vec<_>>());
            let mut oc: Vec<(usize, f64)> = ab.iter().enumerate().map(|(i, &(a, _))| (i, a)).collect();
            oc.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
            gold_cos_top.push(oc[..top_k].iter().map(|&(i, _)| i).collect::<Vec<_>>());
            ab_per_q.push(ab);

            // Check principal capture for q and Jq
            let qc: f64 = (0..rank_p)
                .map(|c| {
                    let bc = &basis_p[c * dim..(c + 1) * dim];
                    let d: f64 = q.iter().zip(bc.iter()).map(|(&x, &b)| (x as f64) * b).sum();
                    d * d
                })
                .sum();
            let jqc: f64 = (0..rank_p)
                .map(|c| {
                    let bc = &basis_p[c * dim..(c + 1) * dim];
                    let d: f64 = jq.iter().zip(bc.iter()).map(|(&x, &b)| (x as f64) * b).sum();
                    d * d
                })
                .sum();
            q_caps.push(qc.clamp(0.0, 1.0));
            jq_caps.push(jqc.clamp(0.0, 1.0));
            let op_par = qc.max(jqc).sqrt();
            let op_perp = (1.0 - qc.min(jqc)).max(0.0).sqrt();
            let rp_p95 = summarize_dist(&r_par_int8).p95;
            let rperp_p95 = summarize_dist(&r_perp_tq4_est).p95;
            split_bounds.push(op_par * rp_p95 + op_perp * rperp_p95);

            // Check actual ADC error vs analytical LUT slack for q
            let mut q_rot = q.clone();
            scratch.fill(0.0);
            rotation.apply(&mut q_rot, &mut scratch);
            let (lut_b, l_sc, l_bi) = build_compact_lut_4bit(&q_rot, centroids);
            let adc_q = score_4bit_all_rows(n, dim, &tq4_codes, &tq4_scales, &lut_b, l_sc, l_bi);
            // Worst-case deterministic LUT error across dim coordinates: 0.5 * l_sc * sqrt(dim)?
            // Wait: per coord LUT rounds v_g to nearest integer step (error <= 0.5 * l_sc). Across dim coords sum error <= dim * 0.5 * l_sc * |tq4_scale|!
            for row in 0..n {
                let d_rot_hat = &d_hat_rot[row * dim..(row + 1) * dim];
                let exact_recon_dot = dot_f64(&q_rot, d_rot_hat);
                let err = (adc_q[row] - exact_recon_dot).abs();
                adc_errors.push(err);
                let det_adc_bound = (dim as f64) * 0.5 * (l_sc as f64) * (tq4_scales[row].abs() as f64) + 1e-4;
                if err > det_adc_bound {
                    adc_bound_ok = false;
                }
            }
            q_and_jq.push((q.clone(), jq));
        }

        let recall_of = |got: &[usize], truth: &[usize]| -> f64 {
            let hits = got.iter().filter(|id| truth.contains(id)).count();
            (hits as f64) / (truth.len() as f64)
        };

        // Helper to push policy economics
        let push_policy = |policies: &mut Vec<PolicyEconomics>,
                           id: &str,
                           rec_p: &[f64],
                           rec_c: &[f64],
                           certs: &[bool],
                           false_c: usize,
                           slacks: &[f64],
                           scans: &[f64],
                           refs: &[f64],
                           qbytes: usize,
                           ebytes_list: &[usize],
                           us_list: &[f64]| {
            let m = rec_p.len() as f64;
            let (mu, p50, p95) = latency_stats_us(us_list);
            let m_ref = refs.iter().sum::<f64>() / m;
            policies.push(PolicyEconomics {
                policy_id: id.into(),
                recall10_vs_exact_proj: rec_p.iter().sum::<f64>() / m,
                recall10_vs_exact_cosine: rec_c.iter().sum::<f64>() / m,
                cert_rate: (certs.iter().filter(|&&b| b).count() as f64) / m,
                false_certs: false_c,
                mean_bound_slack: slacks.iter().sum::<f64>() / m,
                mean_dir_scans: scans.iter().sum::<f64>() / m,
                mean_exact_refinements: m_ref,
                exact_refinement_fraction: m_ref / (n as f64),
                quantized_bytes_per_query: qbytes,
                exact_bytes_per_query: ((ebytes_list.iter().sum::<usize>() as f64) / m).round() as usize,
                mean_us: mu,
                p50_us: p50,
                p95_us: p95,
            });
        };

        // 1. Exhaustive FP32 cosine
        {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut us = Vec::new();
            let mut eb = Vec::new();
            for (qi, (q, _)) in q_and_jq.iter().enumerate() {
                let t0 = Instant::now();
                let mut sc: Vec<(usize, f64)> = (0..n)
                    .map(|r| (r, dot_f64(q, &normalized_spans[r * dim..(r + 1) * dim])))
                    .collect();
                sc.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let top: Vec<usize> = sc[..top_k].iter().map(|&(i, _)| i).collect();
                us.push(t0.elapsed().as_secs_f64() * 1e6);
                rp.push(recall_of(&top, &gold_proj_top[qi]));
                rc.push(recall_of(&top, &gold_cos_top[qi]));
                eb.push(n * dim * 4);
            }
            push_policy(
                &mut policies,
                "exhaustive_fp32_cosine",
                &rp,
                &rc,
                &vec![true; ans_queries.len()],
                0,
                &vec![0.0; ans_queries.len()],
                &vec![1.0; ans_queries.len()],
                &vec![n as f64; ans_queries.len()],
                0,
                &eb,
                &us,
            );
        }

        // 2. Exhaustive FP32 projective
        {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut us = Vec::new();
            let mut eb = Vec::new();
            for (qi, (q, jq)) in q_and_jq.iter().enumerate() {
                let t0 = Instant::now();
                let mut sc: Vec<(usize, f64)> = (0..n)
                    .map(|r| (r, projective_similarity(q, jq, &normalized_spans[r * dim..(r + 1) * dim])))
                    .collect();
                sc.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let top: Vec<usize> = sc[..top_k].iter().map(|&(i, _)| i).collect();
                us.push(t0.elapsed().as_secs_f64() * 1e6);
                rp.push(recall_of(&top, &gold_proj_top[qi]));
                rc.push(recall_of(&top, &gold_cos_top[qi]));
                eb.push(n * dim * 4);
            }
            push_policy(
                &mut policies,
                "exhaustive_fp32_projective",
                &rp,
                &rc,
                &vec![true; ans_queries.len()],
                0,
                &vec![0.0; ans_queries.len()],
                &vec![2.0; ans_queries.len()],
                &vec![n as f64; ans_queries.len()],
                0,
                &eb,
                &us,
            );
        }

        // 3. Fixed Polygon M=8 L=20 & M=16 L=10 (SOLVER-ONLY over precomputed 2D ab_per_q; excludes cold N*D F32 scan!)
        for (pid, m_dir, l_dep) in [
            ("polygon_fixed_m8_l20_precomputed_ab_solver_only", 8usize, 20usize),
            ("polygon_fixed_m16_l10_precomputed_ab_solver_only", 16usize, 10usize),
        ] {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut certs = Vec::new();
            let mut false_c = 0usize;
            let mut slacks = Vec::new();
            let mut refs = Vec::new();
            let mut us = Vec::new();
            let mut eb = Vec::new();
            let dirs: Vec<f64> = (0..m_dir).map(|j| (2.0 * std::f64::consts::PI * (j as f64)) / (m_dir as f64)).collect();
            for (qi, ab) in ab_per_q.iter().enumerate() {
                let t0 = Instant::now();
                let mut union = std::collections::HashSet::new();
                let mut ths = Vec::with_capacity(m_dir);
                for &th in &dirs {
                    let c = th.cos();
                    let s = th.sin();
                    let mut sc: Vec<(usize, f64)> = ab.iter().enumerate().map(|(i, &(a, b))| (i, c * a + s * b)).collect();
                    sc.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
                    ths.push(sc[l_dep - 1].1);
                    for &(idx, _) in &sc[..l_dep] {
                        union.insert(idx);
                    }
                }
                let poly = polygon_max_norm_on_unit_disk(&dirs, &ths);
                let mut u_sc: Vec<(usize, f64)> = union.iter().map(|&i| (i, ab[i].0.hypot(ab[i].1))).collect();
                u_sc.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
                let tau_k = u_sc[top_k - 1].1;
                let cert = poly.u_poly < tau_k;
                let top: Vec<usize> = u_sc[..top_k].iter().map(|&(i, _)| i).collect();
                us.push(t0.elapsed().as_secs_f64() * 1e6);

                let true_max_om = (0..n)
                    .filter(|i| !union.contains(i))
                    .map(|i| ab[i].0.hypot(ab[i].1))
                    .fold(0.0_f64, f64::max);
                let rec_p = recall_of(&top, &gold_proj_top[qi]);
                if cert && rec_p < 1.0 {
                    false_c += 1;
                }
                rp.push(rec_p);
                rc.push(recall_of(&top, &gold_cos_top[qi]));
                certs.push(cert);
                slacks.push(poly.u_poly - true_max_om);
                refs.push(union.len() as f64);
                // Solver-only over already-materialized 2D (a_i, b_i) overlaps + exact union checks
                eb.push(n * 16 + union.len() * 16);
            }
            push_policy(
                &mut policies,
                pid,
                &rp,
                &rc,
                &certs,
                false_c,
                &slacks,
                &vec![m_dir as f64; ans_queries.len()],
                &refs,
                0,
                &eb,
                &us,
            );
        }

        // 4. Adaptive Greedy Polygon (SOLVER-ONLY over precomputed 2D ab_per_q; excludes cold N*D F32 scan!)
        {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut certs = Vec::new();
            let mut false_c = 0usize;
            let mut slacks = Vec::new();
            let mut scans = Vec::new();
            let mut refs = Vec::new();
            let mut us = Vec::new();
            let mut eb = Vec::new();
            for (qi, ab) in ab_per_q.iter().enumerate() {
                let t0 = Instant::now();
                let out = run_greedy_polygon_overlaps(ab, top_k, 160, 10, Some(12));
                us.push(t0.elapsed().as_secs_f64() * 1e6);
                let r_p = recall_of(&out.top_indices, &gold_proj_top[qi]);
                if out.certified && r_p < 1.0 {
                    false_c += 1;
                }
                rp.push(r_p);
                rc.push(recall_of(&out.top_indices, &gold_cos_top[qi]));
                certs.push(out.certified);
                let tau_k = ab[gold_proj_top[qi][top_k - 1]].0.hypot(ab[gold_proj_top[qi][top_k - 1]].1);
                slacks.push((out.final_bound - tau_k).max(0.0));
                scans.push(out.requests as f64);
                refs.push(out.unique_refined as f64);
                eb.push(out.distinct_dirs * n * 16 + out.unique_refined * 16);
            }
            push_policy(
                &mut policies,
                "polygon_greedy_f32_esc12_precomputed_ab_solver_only",
                &rp,
                &rc,
                &certs,
                false_c,
                &slacks,
                &scans,
                &refs,
                0,
                &eb,
                &us,
            );
        }

        // 4b. TRUE COLD F32 Fixed Polygon M=8 L=20 (forms M directional queries & scans N*dim F32 spans cold inside timer)
        {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut certs = Vec::new();
            let mut false_c = 0usize;
            let mut slacks = Vec::new();
            let mut refs = Vec::new();
            let mut us = Vec::new();
            let mut eb = Vec::new();
            let m_dir = 8usize;
            let l_dep = 20usize;
            let dirs: Vec<f64> = (0..m_dir).map(|j| (2.0 * std::f64::consts::PI * (j as f64)) / (m_dir as f64)).collect();
            for (qi, (q, jq)) in q_and_jq.iter().enumerate() {
                let t0 = Instant::now();
                let mut union = std::collections::HashSet::new();
                let mut ths = Vec::with_capacity(m_dir);
                for &th in &dirs {
                    let c = th.cos();
                    let s = th.sin();
                    let qdir = normalize_f32(
                        &q.iter()
                            .zip(jq.iter())
                            .map(|(&a, &b)| (c * (a as f64) + s * (b as f64)) as f32)
                            .collect::<Vec<_>>(),
                    );
                    let mut sc: Vec<(usize, f64)> = (0..n)
                        .map(|r| (r, dot_f64(&qdir, &normalized_spans[r * dim..(r + 1) * dim])))
                        .collect();
                    sc.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
                    ths.push(sc[l_dep - 1].1);
                    for &(idx, _) in &sc[..l_dep] {
                        union.insert(idx);
                    }
                }
                let poly = polygon_max_norm_on_unit_disk(&dirs, &ths);
                let mut res: Vec<(usize, f64)> = union
                    .iter()
                    .map(|&r| (r, projective_similarity(q, jq, &normalized_spans[r * dim..(r + 1) * dim])))
                    .collect();
                res.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let tau_k = res[top_k - 1].1;
                let cert = poly.u_poly < tau_k;
                let top: Vec<usize> = res[..top_k].iter().map(|&(i, _)| i).collect();
                us.push(t0.elapsed().as_secs_f64() * 1e6);

                let true_max_om = (0..n)
                    .filter(|i| !union.contains(i))
                    .map(|i| ab_per_q[qi][i].0.hypot(ab_per_q[qi][i].1))
                    .fold(0.0_f64, f64::max);
                let rec_p = recall_of(&top, &gold_proj_top[qi]);
                if cert && rec_p < 1.0 {
                    false_c += 1;
                }
                rp.push(rec_p);
                rc.push(recall_of(&top, &gold_cos_top[qi]));
                certs.push(cert);
                slacks.push(poly.u_poly - true_max_om);
                refs.push(union.len() as f64);
                eb.push(m_dir * n * dim * 4 + union.len() * dim * 4);
            }
            push_policy(
                &mut policies,
                "polygon_fixed_m8_l20_cold_f32_scans",
                &rp,
                &rc,
                &certs,
                false_c,
                &slacks,
                &vec![m_dir as f64; ans_queries.len()],
                &refs,
                0,
                &eb,
                &us,
            );
        }

        // 4c. TRUE COLD F32 Greedy Polygon (budget=160, step=10, escape=12; each new direction scans N*dim F32 spans cold)
        {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut certs = Vec::new();
            let mut false_c = 0usize;
            let mut slacks = Vec::new();
            let mut scans = Vec::new();
            let mut refs = Vec::new();
            let mut us = Vec::new();
            let mut eb = Vec::new();
            for (qi, (q, jq)) in q_and_jq.iter().enumerate() {
                let t0 = Instant::now();
                let mut dirs: Vec<f64> = Vec::new();
                let mut depths: Vec<usize> = Vec::new();
                let mut orders: Vec<Vec<usize>> = Vec::new();
                let mut thresholds_all: Vec<Vec<f64>> = Vec::new();
                let mut union: std::collections::HashSet<usize> = std::collections::HashSet::new();
                let mut union_scores: std::collections::HashMap<usize, f64> = std::collections::HashMap::new();
                let mut requests = 0usize;
                let near_tol = 3.0_f64.to_radians();
                let step_depth = 10usize;
                let budget_depth = 160usize;
                let escape_max = 12usize;

                for th_init in [
                    0.0,
                    0.5 * std::f64::consts::PI,
                    std::f64::consts::PI,
                    1.5 * std::f64::consts::PI,
                ] {
                    if depths.iter().sum::<usize>() + step_depth <= budget_depth {
                        let c = th_init.cos();
                        let s = th_init.sin();
                        let qdir = normalize_f32(
                            &q.iter()
                                .zip(jq.iter())
                                .map(|(&a, &b)| (c * (a as f64) + s * (b as f64)) as f32)
                                .collect::<Vec<_>>(),
                        );
                        let mut scored: Vec<(usize, f64)> = (0..n)
                            .map(|r| (r, dot_f64(&qdir, &normalized_spans[r * dim..(r + 1) * dim])))
                            .collect();
                        scored.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
                        let new_d = step_depth.min(n);
                        let ord: Vec<usize> = scored.iter().map(|&(i, _)| i).collect();
                        let scv: Vec<f64> = scored.iter().map(|&(_, sc)| sc).collect();
                        for &row in &ord[..new_d] {
                            if union.insert(row) {
                                union_scores.insert(
                                    row,
                                    projective_similarity(q, jq, &normalized_spans[row * dim..(row + 1) * dim]),
                                );
                            }
                        }
                        dirs.push(th_init);
                        depths.push(new_d);
                        orders.push(ord);
                        thresholds_all.push(scv);
                        requests += 1;
                    }
                }

                let mut best_bound = 1.0_f64;
                let mut certified = false;
                let mut escaped = false;
                loop {
                    let mut u_vals: Vec<f64> = union_scores.values().copied().collect();
                    u_vals.sort_by(|a, b| b.total_cmp(a));
                    let tau_k = if u_vals.len() >= top_k { u_vals[top_k - 1] } else { 0.0 };
                    let cur_th: Vec<f64> = depths
                        .iter()
                        .zip(thresholds_all.iter())
                        .map(|(&d, scv)| scv[d - 1])
                        .collect();
                    let poly = polygon_max_norm_on_unit_disk(&dirs, &cur_th);
                    best_bound = best_bound.min(poly.u_poly);
                    if best_bound < tau_k {
                        certified = true;
                        break;
                    }
                    if depths.iter().sum::<usize>() + step_depth > budget_depth {
                        break;
                    }
                    if requests >= escape_max {
                        escaped = true;
                        certified = true;
                        for r in 0..n {
                            if union.insert(r) {
                                union_scores.insert(
                                    r,
                                    projective_similarity(q, jq, &normalized_spans[r * dim..(r + 1) * dim]),
                                );
                            }
                        }
                        break;
                    }
                    let target_th = poly.worst_vertex_xy[1].atan2(poly.worst_vertex_xy[0]);
                    let mut near_idx = None;
                    let mut best_diff = near_tol;
                    for (i, &dth) in dirs.iter().enumerate() {
                        let diff = ((target_th - dth + std::f64::consts::PI).rem_euclid(2.0 * std::f64::consts::PI)
                            - std::f64::consts::PI)
                            .abs();
                        if diff < best_diff && depths[i] + step_depth <= n {
                            best_diff = diff;
                            near_idx = Some(i);
                        }
                    }
                    requests += 1;
                    if let Some(idx) = near_idx {
                        let old_d = depths[idx];
                        let new_d = (old_d + step_depth).min(n);
                        depths[idx] = new_d;
                        for &row in &orders[idx][old_d..new_d] {
                            if union.insert(row) {
                                union_scores.insert(
                                    row,
                                    projective_similarity(q, jq, &normalized_spans[row * dim..(row + 1) * dim]),
                                );
                            }
                        }
                    } else {
                        let c = target_th.cos();
                        let s = target_th.sin();
                        let qdir = normalize_f32(
                            &q.iter()
                                .zip(jq.iter())
                                .map(|(&a, &b)| (c * (a as f64) + s * (b as f64)) as f32)
                                .collect::<Vec<_>>(),
                        );
                        let mut scored: Vec<(usize, f64)> = (0..n)
                            .map(|r| (r, dot_f64(&qdir, &normalized_spans[r * dim..(r + 1) * dim])))
                            .collect();
                        scored.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
                        let new_d = step_depth.min(n);
                        let ord: Vec<usize> = scored.iter().map(|&(i, _)| i).collect();
                        let scv: Vec<f64> = scored.iter().map(|&(_, sc)| sc).collect();
                        for &row in &ord[..new_d] {
                            if union.insert(row) {
                                union_scores.insert(
                                    row,
                                    projective_similarity(q, jq, &normalized_spans[row * dim..(row + 1) * dim]),
                                );
                            }
                        }
                        dirs.push(target_th);
                        depths.push(new_d);
                        orders.push(ord);
                        thresholds_all.push(scv);
                    }
                }

                let mut res: Vec<(usize, f64)> = union_scores.iter().map(|(&r, &s)| (r, s)).collect();
                res.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let top: Vec<usize> = res[..top_k].iter().map(|&(i, _)| i).collect();
                us.push(t0.elapsed().as_secs_f64() * 1e6);

                let r_p = recall_of(&top, &gold_proj_top[qi]);
                if certified && r_p < 1.0 {
                    false_c += 1;
                }
                rp.push(r_p);
                rc.push(recall_of(&top, &gold_cos_top[qi]));
                certs.push(certified);
                let ab = &ab_per_q[qi];
                let tau_gold = ab[gold_proj_top[qi][top_k - 1]].0.hypot(ab[gold_proj_top[qi][top_k - 1]].1);
                slacks.push((best_bound - tau_gold).max(0.0));
                scans.push(requests as f64);
                refs.push(union.len() as f64);
                let total_f32_bytes = dirs.len() * n * dim * 4
                    + if escaped {
                        n * dim * 4
                    } else {
                        union.len() * dim * 4
                    };
                eb.push(total_f32_bytes);
            }
            push_policy(
                &mut policies,
                "polygon_greedy_f32_cold_scans",
                &rp,
                &rc,
                &certs,
                false_c,
                &slacks,
                &scans,
                &refs,
                0,
                &eb,
                &us,
            );
        }

        // 4d. TRUE COLD TQ4-Backed Greedy Polygon (empirical shortlist using VerifiedQuantizedIndex::search_into -> exact F32 rerank)
        {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut slacks = Vec::new();
            let mut scans = Vec::new();
            let mut refs = Vec::new();
            let mut us = Vec::new();
            let mut qbytes_list = Vec::new();
            let mut eb = Vec::new();
            let step_depth = 10usize;
            let budget_depth = 160usize;
            let max_requests = 12usize;
            let near_tol = 3.0_f64.to_radians();
            let mut scratch_g = SearchScratch::new(dim, budget_depth);
            let mut hits = Vec::with_capacity(budget_depth);

            for (qi, (q, jq)) in q_and_jq.iter().enumerate() {
                let t0 = Instant::now();
                let mut dirs: Vec<f64> = Vec::new();
                let mut depths: Vec<usize> = Vec::new();
                let mut cut_ths: Vec<f64> = Vec::new();
                let mut union: std::collections::HashSet<usize> = std::collections::HashSet::new();
                let mut union_scores: std::collections::HashMap<usize, f64> = std::collections::HashMap::new();
                let mut requests = 0usize;

                for th_init in [
                    0.0,
                    0.5 * std::f64::consts::PI,
                    std::f64::consts::PI,
                    1.5 * std::f64::consts::PI,
                ] {
                    if depths.iter().sum::<usize>() + step_depth <= budget_depth {
                        let c = th_init.cos();
                        let s = th_init.sin();
                        let qdir = normalize_f32(
                            &q.iter()
                                .zip(jq.iter())
                                .map(|(&a, &b)| (c * (a as f64) + s * (b as f64)) as f32)
                                .collect::<Vec<_>>(),
                        );
                        let new_d = step_depth.min(n);
                        index.search_into(&qdir, new_d, SearchKernel::Auto, &mut scratch_g, &mut hits)?;
                        requests += 1;
                        for h in &hits {
                            if union.insert(h.row) {
                                union_scores.insert(
                                    h.row,
                                    projective_similarity(q, jq, &normalized_spans[h.row * dim..(h.row + 1) * dim]),
                                );
                            }
                        }
                        let last_exact_cut = hits
                            .last()
                            .map(|h| dot_f64(&qdir, &normalized_spans[h.row * dim..(h.row + 1) * dim]))
                            .unwrap_or(0.0);
                        dirs.push(th_init);
                        depths.push(new_d);
                        cut_ths.push(last_exact_cut);
                    }
                }

                let mut best_bound = 1.0_f64;
                loop {
                    let mut u_vals: Vec<f64> = union_scores.values().copied().collect();
                    u_vals.sort_by(|a, b| b.total_cmp(a));
                    let tau_k = if u_vals.len() >= top_k { u_vals[top_k - 1] } else { 0.0 };
                    let poly = polygon_max_norm_on_unit_disk(&dirs, &cut_ths);
                    best_bound = best_bound.min(poly.u_poly);
                    if best_bound < tau_k {
                        break;
                    }
                    if depths.iter().sum::<usize>() + step_depth > budget_depth || requests >= max_requests {
                        break;
                    }
                    let target_th = poly.worst_vertex_xy[1].atan2(poly.worst_vertex_xy[0]);
                    let mut near_idx = None;
                    let mut best_diff = near_tol;
                    for (i, &dth) in dirs.iter().enumerate() {
                        let diff = ((target_th - dth + std::f64::consts::PI).rem_euclid(2.0 * std::f64::consts::PI)
                            - std::f64::consts::PI)
                            .abs();
                        if diff < best_diff && depths[i] + step_depth <= budget_depth {
                            best_diff = diff;
                            near_idx = Some(i);
                        }
                    }
                    let (scan_th, new_d, slot) = if let Some(idx) = near_idx {
                        (dirs[idx], (depths[idx] + step_depth).min(n), Some(idx))
                    } else {
                        (target_th, step_depth.min(n), None)
                    };
                    let c = scan_th.cos();
                    let s = scan_th.sin();
                    let qdir = normalize_f32(
                        &q.iter()
                            .zip(jq.iter())
                            .map(|(&a, &b)| (c * (a as f64) + s * (b as f64)) as f32)
                            .collect::<Vec<_>>(),
                    );
                    index.search_into(&qdir, new_d, SearchKernel::Auto, &mut scratch_g, &mut hits)?;
                    requests += 1;
                    for h in &hits {
                        if union.insert(h.row) {
                            union_scores.insert(
                                h.row,
                                projective_similarity(q, jq, &normalized_spans[h.row * dim..(h.row + 1) * dim]),
                            );
                        }
                    }
                    let last_exact_cut = hits
                        .last()
                        .map(|h| dot_f64(&qdir, &normalized_spans[h.row * dim..(h.row + 1) * dim]))
                        .unwrap_or(0.0);
                    if let Some(idx) = slot {
                        depths[idx] = new_d;
                        cut_ths[idx] = last_exact_cut;
                    } else {
                        dirs.push(scan_th);
                        depths.push(new_d);
                        cut_ths.push(last_exact_cut);
                    }
                }

                let mut res: Vec<(usize, f64)> = union_scores.iter().map(|(&r, &s)| (r, s)).collect();
                res.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let top: Vec<usize> = res[..top_k].iter().map(|&(i, _)| i).collect();
                us.push(t0.elapsed().as_secs_f64() * 1e6);

                rp.push(recall_of(&top, &gold_proj_top[qi]));
                rc.push(recall_of(&top, &gold_cos_top[qi]));
                let ab = &ab_per_q[qi];
                let tau_gold = ab[gold_proj_top[qi][top_k - 1]].0.hypot(ab[gold_proj_top[qi][top_k - 1]].1);
                slacks.push((best_bound - tau_gold).max(0.0));
                scans.push(requests as f64);
                refs.push(union.len() as f64);
                qbytes_list.push(requests * n * (dim / 2 + 4));
                eb.push(union.len() * dim * 4);
            }
            push_policy(
                &mut policies,
                "polygon_greedy_tq4_cold_empirical",
                &rp,
                &rc,
                &vec![false; ans_queries.len()],
                0,
                &slacks,
                &scans,
                &refs,
                ((qbytes_list.iter().sum::<usize>() as f64) / (ans_queries.len() as f64)).round() as usize,
                &eb,
                &us,
            );
        }

        // 5. Real TQ4 Empirical Shortlist (M=8, L=20 via VerifiedQuantizedIndex::search_into -> exact FP32 rerank)
        {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut refs = Vec::new();
            let mut us = Vec::new();
            let mut eb = Vec::new();
            let mut scratch_q = SearchScratch::new(dim, 20);
            let mut hits = Vec::with_capacity(20);
            for (qi, (q, jq)) in q_and_jq.iter().enumerate() {
                let t0 = Instant::now();
                let mut union = std::collections::HashSet::new();
                for m in 0..8 {
                    let th = (2.0 * std::f64::consts::PI * (m as f64)) / 8.0;
                    let qdir = normalize_f32(
                        &q.iter()
                            .zip(jq.iter())
                            .map(|(&a, &b)| (th.cos() * (a as f64) + th.sin() * (b as f64)) as f32)
                            .collect::<Vec<_>>(),
                    );
                    index.search_into(&qdir, 20, SearchKernel::Auto, &mut scratch_q, &mut hits)?;
                    for h in &hits {
                        union.insert(h.row);
                    }
                }
                let mut rescored: Vec<(usize, f64)> = union
                    .iter()
                    .map(|&r| (r, projective_similarity(q, jq, &normalized_spans[r * dim..(r + 1) * dim])))
                    .collect();
                rescored.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let top: Vec<usize> = rescored[..top_k].iter().map(|&(i, _)| i).collect();
                us.push(t0.elapsed().as_secs_f64() * 1e6);
                rp.push(recall_of(&top, &gold_proj_top[qi]));
                rc.push(recall_of(&top, &gold_cos_top[qi]));
                refs.push(union.len() as f64);
                eb.push(union.len() * dim * 4);
            }
            push_policy(
                &mut policies,
                "tq4_m8_empirical_shortlist",
                &rp,
                &rc,
                &vec![false; ans_queries.len()],
                0,
                &vec![0.0; ans_queries.len()],
                &vec![8.0; ans_queries.len()],
                &refs,
                8 * n * (dim / 2 + 4),
                &eb,
                &us,
            );
        }

        // 6. Deterministic TQ4 Two-Projection Residual-Certified Acquisition (real r_d + ADC LUT bound!)
        {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut certs = Vec::new();
            let mut false_c = 0usize;
            let mut slacks = Vec::new();
            let mut refs = Vec::new();
            let mut us = Vec::new();
            let mut eb = Vec::new();
            for (qi, (q, jq)) in q_and_jq.iter().enumerate() {
                let t0 = Instant::now();
                let mut q_rot = q.clone();
                let mut jq_rot = jq.clone();
                scratch.fill(0.0);
                rotation.apply(&mut q_rot, &mut scratch);
                scratch.fill(0.0);
                rotation.apply(&mut jq_rot, &mut scratch);
                let (lut1, s1, b1) = build_compact_lut_4bit(&q_rot, centroids);
                let (lut2, s2, b2) = build_compact_lut_4bit(&jq_rot, centroids);
                let sc1 = score_4bit_all_rows(n, dim, &tq4_codes, &tq4_scales, &lut1, s1, b1);
                let sc2 = score_4bit_all_rows(n, dim, &tq4_codes, &tq4_scales, &lut2, s2, b2);

                let approx_g: Vec<f64> = sc1.iter().zip(sc2.iter()).map(|(&x, &y)| x.hypot(y)).collect();
                // Analytical upper slack: r_d + sqrt((eps_adc_1)^2 + (eps_adc_2)^2)
                let lut_coeff = ((dim as f64) * 0.5) * ((s1 as f64).hypot(s2 as f64));
                let total_slack: Vec<f64> = (0..n)
                    .map(|r| r_d[r] + lut_coeff * (tq4_scales[r].abs() as f64) + 2e-4)
                    .collect();
                let out = refine_with_residual_bounds(q, Some(jq), &normalized_spans, dim, &approx_g, &total_slack, top_k);
                us.push(t0.elapsed().as_secs_f64() * 1e6);

                let r_p = recall_of(&out.top_indices, &gold_proj_top[qi]);
                if out.certified_all_omitted && r_p < 1.0 {
                    false_c += 1;
                }
                rp.push(r_p);
                rc.push(recall_of(&out.top_indices, &gold_cos_top[qi]));
                certs.push(out.certified_all_omitted);
                slacks.push(total_slack.iter().sum::<f64>() / (n as f64));
                refs.push(out.exact_refinements as f64);
                eb.push(out.exact_refinements * dim * 4);
            }
            push_policy(
                &mut policies,
                "tq4_two_proj_residual_certified",
                &rp,
                &rc,
                &certs,
                false_c,
                &slacks,
                &vec![2.0; ans_queries.len()],
                &refs,
                2 * n * (dim / 2 + 4),
                &eb,
                &us,
            );
        }

        // 7. Greenfield TQ4 -> INT8 -> FP32 Residual Cascade (explicitly greenfield INT8 second tier!)
        {
            let mut rp = Vec::new();
            let mut rc = Vec::new();
            let mut certs = Vec::new();
            let mut false_c = 0usize;
            let mut slacks = Vec::new();
            let mut refs = Vec::new();
            let mut us = Vec::new();
            let mut eb = Vec::new();
            let mut qbytes_list = Vec::new();
            for (qi, (q, jq)) in q_and_jq.iter().enumerate() {
                let t0 = Instant::now();
                let mut q_rot = q.clone();
                let mut jq_rot = jq.clone();
                scratch.fill(0.0);
                rotation.apply(&mut q_rot, &mut scratch);
                scratch.fill(0.0);
                rotation.apply(&mut jq_rot, &mut scratch);
                let (lut1, s1, b1) = build_compact_lut_4bit(&q_rot, centroids);
                let (lut2, s2, b2) = build_compact_lut_4bit(&jq_rot, centroids);
                let sc1 = score_4bit_all_rows(n, dim, &tq4_codes, &tq4_scales, &lut1, s1, b1);
                let sc2 = score_4bit_all_rows(n, dim, &tq4_codes, &tq4_scales, &lut2, s2, b2);
                let lut_coeff = ((dim as f64) * 0.5) * ((s1 as f64).hypot(s2 as f64));

                // Stage 1: TQ4 lower bounds from top-K, prune those with TQ4 upper < best lower
                let mut lbs = Vec::with_capacity(n);
                let mut ubs_tq4 = Vec::with_capacity(n);
                for r in 0..n {
                    let g_hat = sc1[r].hypot(sc2[r]);
                    let sl = r_d[r] + lut_coeff * (tq4_scales[r].abs() as f64) + 2e-4;
                    lbs.push((g_hat - sl).max(0.0));
                    ubs_tq4.push(g_hat + sl);
                }
                let mut lb_sorted = lbs.clone();
                lb_sorted.sort_by(|a, b| b.total_cmp(a));
                let tau_lb_tq4 = lb_sorted[top_k - 1];

                // Stage 2: Survivors evaluated with greenfield INT8 scalar vectors!
                let survivors: Vec<usize> = (0..n).filter(|&r| ubs_tq4[r] >= tau_lb_tq4).collect();
                let mut int8_cands: Vec<(usize, f64, f64)> = Vec::with_capacity(survivors.len());
                for &r in &survivors {
                    let qc = &int8_codes[r * dim..(r + 1) * dim];
                    let sc = int8_scales[r] as f64;
                    let mut d1 = 0.0_f64;
                    let mut d2 = 0.0_f64;
                    for j in 0..dim {
                        let dhat = (qc[j] as f64) * sc;
                        d1 += (q[j] as f64) * dhat;
                        d2 += (jq[j] as f64) * dhat;
                    }
                    let g8 = d1.hypot(d2);
                    int8_cands.push((r, g8 - r_int8[r], g8 + r_int8[r]));
                }
                int8_cands.sort_by(|a, b| b.2.total_cmp(&a.2));
                // Stage 3: Refine descending INT8 upper until next INT8 upper < exact k-th!
                let mut heap_exact: Vec<(usize, f64)> = Vec::new();
                let mut exact_cnt = 0usize;
                for (r, _lb8, ub8) in &int8_cands {
                    if heap_exact.len() >= top_k {
                        heap_exact.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                        let tau_ex = heap_exact[top_k - 1].1;
                        if *ub8 < tau_ex {
                            break;
                        }
                    }
                    let sc = projective_similarity(q, jq, &normalized_spans[r * dim..(r + 1) * dim]);
                    heap_exact.push((*r, sc));
                    exact_cnt += 1;
                }
                heap_exact.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let top: Vec<usize> = heap_exact[..top_k].iter().map(|&(i, _)| i).collect();
                us.push(t0.elapsed().as_secs_f64() * 1e6);

                let r_p = recall_of(&top, &gold_proj_top[qi]);
                if r_p < 1.0 {
                    false_c += 1;
                }
                rp.push(r_p);
                rc.push(recall_of(&top, &gold_cos_top[qi]));
                certs.push(true);
                slacks.push(r_int8.iter().sum::<f64>() / (n as f64));
                refs.push(exact_cnt as f64);
                eb.push(exact_cnt * dim * 4 + survivors.len() * (dim + 4));
                qbytes_list.push(2 * n * (dim / 2 + 4));
            }
            push_policy(
                &mut policies,
                "tq4_int8_fp32_cascade",
                &rp,
                &rc,
                &certs,
                false_c,
                &slacks,
                &vec![2.0; ans_queries.len()],
                &refs,
                qbytes_list[0],
                &eb,
                &us,
            );
        }

        // 8. Matched TQ4 Ordinary Cosine (empirical top-20 -> exact vs certified residual!)
        {
            let mut rp_emp = Vec::new();
            let mut rc_emp = Vec::new();
            let mut us_emp = Vec::new();
            let mut eb_emp = Vec::new();
            let mut rp_cert = Vec::new();
            let mut rc_cert = Vec::new();
            let mut refs_cert = Vec::new();
            let mut us_cert = Vec::new();
            let mut eb_cert = Vec::new();
            let mut false_cos = 0usize;
            let mut scratch_q = SearchScratch::new(dim, 20);
            let mut hits = Vec::with_capacity(20);
            for (qi, (q, _)) in q_and_jq.iter().enumerate() {
                let t0 = Instant::now();
                index.search_into(q, 20, SearchKernel::Auto, &mut scratch_q, &mut hits)?;
                let mut res: Vec<(usize, f64)> = hits
                    .iter()
                    .map(|h| (h.row, dot_f64(q, &normalized_spans[h.row * dim..(h.row + 1) * dim])))
                    .collect();
                res.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let top_e: Vec<usize> = res[..top_k].iter().map(|&(i, _)| i).collect();
                us_emp.push(t0.elapsed().as_secs_f64() * 1e6);
                rp_emp.push(recall_of(&top_e, &gold_proj_top[qi]));
                rc_emp.push(recall_of(&top_e, &gold_cos_top[qi]));
                eb_emp.push(20 * dim * 4);

                let t1 = Instant::now();
                let mut q_rot = q.clone();
                scratch.fill(0.0);
                rotation.apply(&mut q_rot, &mut scratch);
                let (lut1, s1, b1) = build_compact_lut_4bit(&q_rot, centroids);
                let sc1 = score_4bit_all_rows(n, dim, &tq4_codes, &tq4_scales, &lut1, s1, b1);
                let slack1: Vec<f64> = (0..n)
                    .map(|r| r_d[r] + (dim as f64) * 0.5 * (s1 as f64) * (tq4_scales[r].abs() as f64) + 1e-4)
                    .collect();
                let out = refine_with_residual_bounds(q, None, &normalized_spans, dim, &sc1, &slack1, top_k);
                us_cert.push(t1.elapsed().as_secs_f64() * 1e6);
                let r_c = recall_of(&out.top_indices, &gold_cos_top[qi]);
                if r_c < 1.0 {
                    false_cos += 1;
                }
                rp_cert.push(recall_of(&out.top_indices, &gold_proj_top[qi]));
                rc_cert.push(r_c);
                refs_cert.push(out.exact_refinements as f64);
                eb_cert.push(out.exact_refinements * dim * 4);
            }
            push_policy(
                &mut policies,
                "tq4_ordinary_cosine_top20",
                &rp_emp,
                &rc_emp,
                &vec![false; ans_queries.len()],
                0,
                &vec![0.0; ans_queries.len()],
                &vec![1.0; ans_queries.len()],
                &vec![20.0; ans_queries.len()],
                n * (dim / 2 + 4),
                &eb_emp,
                &us_emp,
            );
            push_policy(
                &mut policies,
                "tq4_ordinary_cosine_certified",
                &rp_cert,
                &rc_cert,
                &vec![true; ans_queries.len()],
                false_cos,
                &vec![unpart_p95; ans_queries.len()],
                &vec![1.0; ans_queries.len()],
                &refs_cert,
                n * (dim / 2 + 4),
                &eb_cert,
                &us_cert,
            );
        }

        let _ = Ordering::Equal;
        reports.push(ModelTqCensusReport {
            contract: "orbital.stream-a-tq-census.v1".into(),
            model_id: model_id.into(),
            corpus_spans: n,
            dim,
            query_count_answerable: ans_queries.len(),
            tq4_file_bytes: file_bytes,
            tq4_reconstruction_l2_residual: summarize_dist(&r_d),
            tq4_adc_dot_abs_error: summarize_dist(&adc_errors),
            tq4_adc_det_bound_margin_ok: adc_bound_ok,
            int8_greenfield_l2_residual: summarize_dist(&r_int8),
            principal_subspace_split: SubspaceSplitStats {
                basis_rank: rank_p,
                corpus_variance_captured: cap_var / total_var.max(1e-12),
                int8_principal_r_p95: summarize_dist(&r_par_int8).p95,
                tq4_comp_r_p95: summarize_dist(&r_perp_tq4_est).p95,
                j0_q_capture_mean: q_caps.iter().sum::<f64>() / (q_caps.len() as f64),
                j0_jq_capture_mean: jq_caps.iter().sum::<f64>() / (jq_caps.len() as f64),
                j0_split_bound_p95: summarize_dist(&split_bounds).p95,
                unpartitioned_tq4_bound_p95: unpart_p95,
            },
            policies,
        });
    }
    Ok(reports)
}
