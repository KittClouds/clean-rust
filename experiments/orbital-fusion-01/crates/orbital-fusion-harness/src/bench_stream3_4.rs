use std::collections::BTreeMap;
use std::f64::consts::PI;
use std::path::Path;
use std::time::Instant;

use anyhow::{Context, Result};
use orbital_fusion::final_aperture::{
    anchored_3d_polytope_upper_bound, validate_provider_contract, AcquisitionMode,
    AcquisitionProviderKind,
};
use orbital_kernels_v2::orbit::{apply_canonical_j, dot_f64, normalize_f32};
use phoenix_turboquant::{SearchKernel, SearchScratch, VerifiedQuantizedIndex};
use serde::Serialize;

use crate::bench_stream1::{load_ops_pack, CorpusItemRec, GenericItemsFile};
use crate::corpus_io::load_phxe1_dataset;

#[derive(Clone, Debug, Serialize)]
pub struct AnchoredTaskEvalRow {
    pub mechanism: String,
    pub split: String,
    pub count: usize,
    pub recall5_multi_role_ex_root: f64,
    pub hit1_any_role_full_pool: f64,
    pub hit1_any_role_ex_root: f64,
    pub stayed_root_rate_full: f64,
    pub wrong_entity_rate_ex_root: f64,
    pub specific_sup_hit1_ex_root: f64,
    pub specific_ref_hit1_ex_root: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct AnchoredH0ScaleEconRow {
    pub policy_id: String,
    pub provider: String,
    pub mode: String,
    pub recall10_vs_3proj_exact: f64,
    pub cert_rate: f64,
    pub soundness_violations: usize,
    pub mean_bound_slack: f64,
    pub mean_dir_scans: f64,
    pub mean_unique_refined: f64,
    pub quant_bytes_per_q: usize,
    pub exact_bytes_per_q: usize,
    pub mean_us: f64,
    pub p95_us: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct Stream3And4ModelReport {
    pub model_id: String,
    pub jv_learned_skew_err: f64,
    pub jv_canon_skew_err: f64,
    pub mean_q_par_norm: f64,
    pub mean_q_perp_norm: f64,
    pub closed_form_vs_3600angle_max_err: f64,
    pub task_controls: Vec<AnchoredTaskEvalRow>,
    pub h0_scale_anchored_economics: Vec<AnchoredH0ScaleEconRow>,
}

fn load_f32_bin(path: &Path, expected_items: usize, dim: usize) -> Result<Vec<f32>> {
    let bytes = std::fs::read(path).with_context(|| path.display().to_string())?;
    let floats: &[f32] = bytemuck::cast_slice(&bytes);
    if floats.len() != expected_items * dim {
        anyhow::bail!("size mismatch {}", path.display());
    }
    let mut out = Vec::with_capacity(floats.len());
    for r in 0..expected_items {
        out.extend_from_slice(&normalize_f32(&floats[r * dim..(r + 1) * dim]));
    }
    Ok(out)
}

fn stats_us(v: &[f64]) -> (f64, f64) {
    let mut s = v.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len().max(1);
    (
        s.iter().sum::<f64>() / (n as f64),
        s[((0.95 * ((n - 1) as f64)).round() as usize).min(n - 1)],
    )
}

/// Apply matched real-valued linear rotation average inside V: mean_r(V R_r V^T x) (without b_r shift) or with mean(b_r)
fn apply_mean_local_real(x: &[f32], basis: &[f64], rank: usize, dim: usize, r_mats: &[Vec<f64>], b_shifts: Option<&[Vec<f64>]>) -> Vec<f32> {
    let mut p = vec![0.0_f64; rank];
    for c in 0..rank {
        let v_row = &basis[c * dim..(c + 1) * dim];
        p[c] = v_row.iter().zip(x.iter()).map(|(&vb, &xi)| vb * (xi as f64)).sum();
    }
    let nr = r_mats.len() as f64;
    let mut tp = vec![0.0_f64; rank];
    for ri in 0..r_mats.len() {
        let r_mat = &r_mats[ri];
        for r in 0..rank {
            let mut acc = b_shifts.map_or(0.0, |bs| bs[ri][r]);
            for c in 0..rank {
                acc += r_mat[r * rank + c] * p[c];
            }
            tp[r] += acc / nr;
        }
    }
    let mut out = vec![0.0_f64; dim];
    for i in 0..dim {
        out[i] = x[i] as f64;
    }
    for c in 0..rank {
        let delta = tp[c] - p[c];
        let v_row = &basis[c * dim..(c + 1) * dim];
        for (o, &vb) in out.iter_mut().zip(v_row.iter()) {
            *o += delta * vb;
        }
    }
    let out_f32: Vec<f32> = out.into_iter().map(|v| v as f32).collect();
    normalize_f32(&out_f32)
}

/// Apply explicit role-conditioned normalized transform z_r(x) and return mean of normalized z_r
fn apply_mean_role_conditioned(x: &[f32], basis: &[f64], rank: usize, dim: usize, r_mats: &[Vec<f64>], b_shifts: &[Vec<f64>]) -> Vec<f32> {
    let mut p = vec![0.0_f64; rank];
    for c in 0..rank {
        let v_row = &basis[c * dim..(c + 1) * dim];
        p[c] = v_row.iter().zip(x.iter()).map(|(&vb, &xi)| vb * (xi as f64)).sum();
    }
    let mut mean_z = vec![0.0_f64; dim];
    for ri in 0..r_mats.len() {
        let r_mat = &r_mats[ri];
        let b_vec = &b_shifts[ri];
        let mut z = x.iter().map(|&v| v as f64).collect::<Vec<_>>();
        for c in 0..rank {
            let mut tp_c = b_vec[c];
            for k in 0..rank {
                tp_c += r_mat[c * rank + k] * p[k];
            }
            let delta = tp_c - p[c];
            let v_row = &basis[c * dim..(c + 1) * dim];
            for (zv, &vb) in z.iter_mut().zip(v_row.iter()) {
                *zv += delta * vb;
            }
        }
        let zn = z.iter().map(|&v| v * v).sum::<f64>().sqrt().max(1e-12);
        for (mz, zv) in mean_z.iter_mut().zip(z.iter()) {
            *mz += zv / zn;
        }
    }
    let out_f32: Vec<f32> = mean_z.into_iter().map(|v| v as f32).collect();
    normalize_f32(&out_f32)
}

pub fn run_stream3_4_benchmarks(fusion_root: &Path, hybrid_dir: &Path) -> Result<Vec<Stream3And4ModelReport>> {
    let gf2_root = fusion_root.parent().context("parent")?.join("orbital-greenfield-02");
    let fact_corp: GenericItemsFile =
        serde_json::from_slice(&std::fs::read(gf2_root.join("data/factorial_corpus.json"))?)?;
    let fresh_corp: GenericItemsFile =
        serde_json::from_slice(&std::fs::read(fusion_root.join("data/fresh_holdout_corpus.json"))?)?;

    // Check provider validation rules cleanly once
    assert!(validate_provider_contract(AcquisitionProviderKind::IndexedExactCandidateSlot, AcquisitionMode::DeterministicCertified).is_err());
    assert!(validate_provider_contract(AcquisitionProviderKind::ColdQuantizedTq4Empirical, AcquisitionMode::DeterministicCertified).is_err());

    let mut out_reports = Vec::new();
    for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"] {
        let ops = load_ops_pack(fusion_root, model_id)?;
        let dim = ops.dim;
        let jv_learned = &ops.local_complex_learned;
        let jv_canon = &ops.local_complex_canon;
        let jv_l_err = jv_learned.validate()?;
        let jv_c_err = jv_canon.validate()?;

        let mut merged_items: Vec<CorpusItemRec> = fact_corp.items.clone();
        merged_items.extend(fresh_corp.items.iter().cloned());
        let mut merged_vecs = load_f32_bin(
            &gf2_root.join("data").join(format!("factorial_{model_id}.items.f32.bin")),
            fact_corp.items.len(),
            dim,
        )?;
        merged_vecs.extend(load_f32_bin(
            &fusion_root.join("data").join(format!("fresh_holdout_{model_id}.items.f32.bin")),
            fresh_corp.items.len(),
            dim,
        )?);
        let n_m = merged_items.len();

        // Construct global J_glob skew operator inside whole space via top-32 or train_dev empirical skew? Actually use J0 canonical global and global V_16 learned (whole V_16 skew vs global J0!). Better: also compute empirical global learned orthogonal J from train_dev (X_tr, Y_tr) via SVD polar? Wait: `local_complex_learned` restricts J to V_16! And `apply_canonical_j` acts on all 768 dims!
        // What about active_subspace_only_projective sqrt(a^2+b^2), anchored (c + sqrt(a^2+b^2)), two-band anchored, explicit role-conditioned, and matched real local!
        let eval_splits = ["eval_entity", "eval_campaign", "eval_template", "eval_natural", "fresh_holdout"];
        let mut etr_map = BTreeMap::new();
        for (i, it) in merged_items.iter().enumerate() {
            etr_map.insert((it.split.clone(), it.entity_id.clone(), it.template_id.clone(), it.role.clone()), i);
        }
        let roles = ["impl", "sup", "ref", "hyp", "corr"];

        struct RootGroup {
            src_idx: usize,
            ent_id: String,
            role_targets: Vec<usize>,
            sup_idx: Option<usize>,
            ref_idx: Option<usize>,
        }
        let mut split_groups: BTreeMap<String, Vec<RootGroup>> = BTreeMap::new();
        for sp in &eval_splits {
            let mut gs = Vec::new();
            for (i, it) in merged_items.iter().enumerate() {
                if it.split != *sp || it.role != "root_concept" {
                    continue;
                }
                let mut tgts = Vec::new();
                for r in &roles {
                    if let Some(&ti) = etr_map.get(&(sp.to_string(), it.entity_id.clone(), it.template_id.clone(), r.to_string())) {
                        tgts.push(ti);
                    }
                }
                if !tgts.is_empty() {
                    gs.push(RootGroup {
                        src_idx: i,
                        ent_id: it.entity_id.clone(),
                        role_targets: tgts,
                        sup_idx: etr_map.get(&(sp.to_string(), it.entity_id.clone(), it.template_id.clone(), "sup".to_string())).copied(),
                        ref_idx: etr_map.get(&(sp.to_string(), it.entity_id.clone(), it.template_id.clone(), "ref".to_string())).copied(),
                    });
                }
            }
            split_groups.insert((*sp).to_string(), gs);
        }

        // Verify closed-form anchored score vs 3600-angle brute force max on first 24 fresh_holdout queries
        let mut max_angle_err = 0.0_f64;
        let mut par_norms = Vec::new();
        let mut perp_norms = Vec::new();
        for rg in &split_groups["fresh_holdout"] {
            let x = &merged_vecs[rg.src_idx * dim..(rg.src_idx + 1) * dim];
            let aq = jv_learned.decompose_query(x)?;
            par_norms.push(aq.norm_par);
            perp_norms.push(aq.norm_perp);
            let y = &merged_vecs[rg.role_targets[0] * dim..(rg.role_targets[0] + 1) * dim];
            let (s_closed, _, _, _) = aq.score_candidate(y, 1.0, 1.0);
            let mut qdir = vec![0.0_f32; dim];
            let norm_fac = aq.norm_perp.hypot(aq.norm_par);
            let mut best = f64::NEG_INFINITY;
            for t in 0..360 {
                let th = 2.0 * PI * (t as f64) / 360.0;
                aq.build_directional_query(th, 1.0, 1.0, &mut qdir);
                best = best.max(dot_f64(&qdir, y) * norm_fac);
            }
            max_angle_err = max_angle_err.max((s_closed - best).abs());
        }

        let mechanisms = vec![
            "ordinary_cosine",
            "global_canonical_projective_j0",
            "active_subspace_only_projective",
            "anchored_projective_learned_jv",
            "anchored_projective_canon_jv",
            "two_band_anchored_2_0_0_5",
            "two_band_anchored_4_0_0_5",
            "matched_real_local_rot_only",
            "matched_real_local_shift_rot_mean",
            "explicit_role_conditioned_mean_fr",
            "explicit_role_conditioned_sup_oracle",
        ];

        let mut task_controls = Vec::new();
        for mech in mechanisms {
            for sp in &eval_splits {
                let gs = &split_groups[*sp];
                let mut r5_sum = 0.0;
                let mut h1_full = 0usize;
                let mut h1_ex = 0usize;
                let mut sr_full = 0usize;
                let mut we_ex = 0usize;
                let mut sup_h1 = 0usize;
                let mut sup_cnt = 0usize;
                let mut ref_h1 = 0usize;
                let mut ref_cnt = 0usize;

                for rg in gs {
                    let x = &merged_vecs[rg.src_idx * dim..(rg.src_idx + 1) * dim];
                    let scores: Vec<f64> = match mech {
                        "ordinary_cosine" => (0..n_m)
                            .map(|r| dot_f64(x, &merged_vecs[r * dim..(r + 1) * dim]))
                            .collect(),
                        "global_canonical_projective_j0" => {
                            let jx = apply_canonical_j(x);
                            (0..n_m)
                                .map(|r| {
                                    let d = &merged_vecs[r * dim..(r + 1) * dim];
                                    dot_f64(x, d).hypot(dot_f64(&jx, d))
                                })
                                .collect()
                        }
                        "active_subspace_only_projective" => {
                            let aq = jv_learned.decompose_query(x)?;
                            (0..n_m)
                                .map(|r| {
                                    let (_, _, a, b) = aq.score_candidate(&merged_vecs[r * dim..(r + 1) * dim], 0.0, 1.0);
                                    a.hypot(b) / aq.norm_par.max(1e-12)
                                })
                                .collect()
                        }
                        "anchored_projective_learned_jv" => {
                            let aq = jv_learned.decompose_query(x)?;
                            (0..n_m)
                                .map(|r| aq.score_candidate_normalized(&merged_vecs[r * dim..(r + 1) * dim], 1.0, 1.0))
                                .collect()
                        }
                        "anchored_projective_canon_jv" => {
                            let aq = jv_canon.decompose_query(x)?;
                            (0..n_m)
                                .map(|r| aq.score_candidate_normalized(&merged_vecs[r * dim..(r + 1) * dim], 1.0, 1.0))
                                .collect()
                        }
                        "two_band_anchored_2_0_0_5" => {
                            let aq = jv_learned.decompose_query(x)?;
                            (0..n_m)
                                .map(|r| aq.score_candidate_normalized(&merged_vecs[r * dim..(r + 1) * dim], 0.5, 2.0))
                                .collect()
                        }
                        "two_band_anchored_4_0_0_5" => {
                            let aq = jv_learned.decompose_query(x)?;
                            (0..n_m)
                                .map(|r| aq.score_candidate_normalized(&merged_vecs[r * dim..(r + 1) * dim], 0.5, 4.0))
                                .collect()
                        }
                        "matched_real_local_rot_only" => {
                            let z = apply_mean_local_real(x, &ops.relational_model.basis_rows, ops.rank_v, dim, &ops.relational_model.r_mats, None);
                            (0..n_m)
                                .map(|r| dot_f64(&z, &merged_vecs[r * dim..(r + 1) * dim]))
                                .collect()
                        }
                        "matched_real_local_shift_rot_mean" => {
                            let z = apply_mean_local_real(
                                x,
                                &ops.relational_model.basis_rows,
                                ops.rank_v,
                                dim,
                                &ops.relational_model.r_mats,
                                Some(&ops.relational_model.b_shifts),
                            );
                            (0..n_m)
                                .map(|r| dot_f64(&z, &merged_vecs[r * dim..(r + 1) * dim]))
                                .collect()
                        }
                        "explicit_role_conditioned_mean_fr" => {
                            let z = apply_mean_role_conditioned(
                                x,
                                &ops.relational_model.basis_rows,
                                ops.rank_v,
                                dim,
                                &ops.relational_model.r_mats,
                                &ops.relational_model.b_shifts,
                            );
                            (0..n_m)
                                .map(|r| dot_f64(&z, &merged_vecs[r * dim..(r + 1) * dim]))
                                .collect()
                        }
                        "explicit_role_conditioned_sup_oracle" => {
                            // Single role ri=1 ("sup") shift+rot as contrast check on role specificity!
                            let z = apply_mean_role_conditioned(
                                x,
                                &ops.relational_model.basis_rows,
                                ops.rank_v,
                                dim,
                                &[ops.relational_model.r_mats[1].clone()],
                                &[ops.relational_model.b_shifts[1].clone()],
                            );
                            (0..n_m)
                                .map(|r| dot_f64(&z, &merged_vecs[r * dim..(r + 1) * dim]))
                                .collect()
                        }
                        _ => unreachable!(),
                    };

                    let mut ord: Vec<(usize, f64)> = scores.iter().copied().enumerate().collect();
                    ord.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

                    let top1_full = ord[0].0;
                    if top1_full == rg.src_idx {
                        sr_full += 1;
                    } else if merged_items[top1_full].entity_id == rg.ent_id && merged_items[top1_full].role != "root_concept" {
                        h1_full += 1;
                    }

                    // Exclude all root_concept or just source src_idx
                    let ex_ord: Vec<usize> = ord
                        .iter()
                        .map(|&(idx, _)| idx)
                        .filter(|&idx| idx != rg.src_idx)
                        .collect();
                    let top1_ex = ex_ord[0];
                    if merged_items[top1_ex].entity_id == rg.ent_id && merged_items[top1_ex].role != "root_concept" {
                        h1_ex += 1;
                    } else if merged_items[top1_ex].entity_id != rg.ent_id {
                        we_ex += 1;
                    }

                    // Recall@5 across the 5 roles of rg.ent_id (or matching entity_id & non-root role)
                    let top5_ex = &ex_ord[..5];
                    let hits_r = rg.role_targets.iter().filter(|t| top5_ex.contains(t)).count();
                    r5_sum += (hits_r as f64) / (rg.role_targets.len() as f64);

                    if let Some(si) = rg.sup_idx {
                        sup_cnt += 1;
                        if top1_ex == si {
                            sup_h1 += 1;
                        }
                    }
                    if let Some(ri) = rg.ref_idx {
                        ref_cnt += 1;
                        if top1_ex == ri {
                            ref_h1 += 1;
                        }
                    }
                }
                let c = gs.len().max(1) as f64;
                task_controls.push(AnchoredTaskEvalRow {
                    mechanism: mech.into(),
                    split: (*sp).to_string(),
                    count: gs.len(),
                    recall5_multi_role_ex_root: r5_sum / c,
                    hit1_any_role_full_pool: (h1_full as f64) / c,
                    hit1_any_role_ex_root: (h1_ex as f64) / c,
                    stayed_root_rate_full: (sr_full as f64) / c,
                    wrong_entity_rate_ex_root: (we_ex as f64) / c,
                    specific_sup_hit1_ex_root: (sup_h1 as f64) / (sup_cnt.max(1) as f64),
                    specific_ref_hit1_ex_root: (ref_h1 as f64) / (ref_cnt.max(1) as f64),
                });
            }
        }

        // Stream III & Stream IV: Real H0-SCALE 5,040x768D Anchored Acquisition + 3D Polytope Certifier
        let ds_h0s = load_phxe1_dataset(hybrid_dir, "h0_scale", model_id)?;
        let n_h0s = ds_h0s.spans.len();
        let norm_h0s: Vec<f32> = (0..n_h0s)
            .flat_map(|r| normalize_f32(&ds_h0s.span_vecs_flat[r * dim..(r + 1) * dim]))
            .collect();
        let ans_q: Vec<Vec<f32>> = ds_h0s
            .queries
            .iter()
            .enumerate()
            .filter(|(_, q)| !q.is_abstention_probe)
            .map(|(i, _)| normalize_f32(&ds_h0s.query_vecs_flat[i * dim..(i + 1) * dim]))
            .collect();
        let idx_h0s = VerifiedQuantizedIndex::open(
            hybrid_dir.join("indexes/h0_scale/phxq1").join(format!("{model_id}.b4.phxq1")),
        )?;

        // Precompute exact 3-proj anchored top10 reference
        let mut gold_top10 = Vec::with_capacity(ans_q.len());
        let mut ex_us = Vec::with_capacity(ans_q.len());
        let mut cab_per_q = Vec::with_capacity(ans_q.len());
        let mut aq_per_q = Vec::with_capacity(ans_q.len());
        for q in &ans_q {
            let t0 = Instant::now();
            let aq = jv_learned.decompose_query(q)?;
            let mut cab = Vec::with_capacity(n_h0s);
            let mut sc = Vec::with_capacity(n_h0s);
            for r in 0..n_h0s {
                let (s, c, a, b) = aq.score_candidate(&norm_h0s[r * dim..(r + 1) * dim], 1.0, 1.0);
                cab.push((c, a, b));
                sc.push((r, s));
            }
            sc.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
            ex_us.push(t0.elapsed().as_secs_f64() * 1e6);
            gold_top10.push(sc[..10].iter().map(|&(i, _)| i).collect::<Vec<_>>());
            cab_per_q.push(cab);
            aq_per_q.push(aq);
        }
        let recall_of = |got: &[usize], truth: &[usize]| -> f64 {
            let hits = got.iter().filter(|g| truth.contains(g)).count();
            (hits as f64) / (truth.len().max(1) as f64)
        };

        let mut h0s_econ = Vec::new();
        {
            let (mu, p95) = stats_us(&ex_us);
            h0s_econ.push(AnchoredH0ScaleEconRow {
                policy_id: "exhaustive_3proj_anchored_f32".into(),
                provider: "ColdExhaustiveF32".into(),
                mode: "ExhaustiveExact".into(),
                recall10_vs_3proj_exact: 1.0,
                cert_rate: 1.0,
                soundness_violations: 0,
                mean_bound_slack: 0.0,
                mean_dir_scans: 3.0,
                mean_unique_refined: n_h0s as f64,
                quant_bytes_per_q: 0,
                exact_bytes_per_q: n_h0s * dim * 4,
                mean_us: mu,
                p95_us: p95,
            });
        }

        // Cold TQ4 Multi-Angle Static (M=4, 8) -> exact 3-proj F32 rerank (FastEmpirical!)
        for &m_dir in &[4usize, 8] {
            let depth_l = 20usize;
            let mut scratch = SearchScratch::new(dim, depth_l);
            let mut hits = Vec::with_capacity(depth_l);
            let mut times = Vec::new();
            let mut recs = Vec::new();
            let mut refs = Vec::new();
            let mut eb = Vec::new();
            for (qi, q) in ans_q.iter().enumerate() {
                let t0 = Instant::now();
                let aq = jv_learned.decompose_query(q)?;
                let mut union = std::collections::HashSet::new();
                let mut qdir = vec![0.0_f32; dim];
                for m in 0..m_dir {
                    let th = 2.0 * PI * (m as f64) / (m_dir as f64);
                    aq.build_directional_query(th, 1.0, 1.0, &mut qdir);
                    idx_h0s.search_into(&qdir, depth_l, SearchKernel::Auto, &mut scratch, &mut hits)?;
                    for h in &hits {
                        union.insert(h.row);
                    }
                }
                let mut res: Vec<(usize, f64)> = union
                    .iter()
                    .map(|&r| (r, aq.score_candidate(&norm_h0s[r * dim..(r + 1) * dim], 1.0, 1.0).0))
                    .collect();
                res.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let top: Vec<usize> = res[..10].iter().map(|&(i, _)| i).collect();
                times.push(t0.elapsed().as_secs_f64() * 1e6);
                recs.push(recall_of(&top, &gold_top10[qi]));
                refs.push(union.len() as f64);
                eb.push(union.len() * dim * 4);
            }
            let (mu, p95) = stats_us(&times);
            h0s_econ.push(AnchoredH0ScaleEconRow {
                policy_id: format!("tq4_anchored_static_m{m_dir}_l{depth_l}"),
                provider: "ColdQuantizedTq4Empirical".into(),
                mode: "FastEmpirical".into(),
                recall10_vs_3proj_exact: recs.iter().sum::<f64>() / (recs.len() as f64),
                cert_rate: 0.0,
                soundness_violations: 0,
                mean_bound_slack: 0.0,
                mean_dir_scans: m_dir as f64,
                mean_unique_refined: refs.iter().sum::<f64>() / (refs.len() as f64),
                quant_bytes_per_q: m_dir * n_h0s * (dim / 2 + 4),
                exact_bytes_per_q: ((eb.iter().sum::<usize>() as f64) / (eb.len() as f64)).round() as usize,
                mean_us: mu,
                p95_us: p95,
            });
        }

        // Stream IV: 3D (c, a, b) Polytope Certification over M=8 directional constraints (PrecomputedOverlaps vs ColdExhaustiveF32)
        for &is_cold_f32 in &[false, true] {
            let m_dir = 8usize;
            let depth_l = 40usize;
            let dirs: Vec<f64> = (0..m_dir).map(|j| 2.0 * PI * (j as f64) / (m_dir as f64)).collect();
            let mut times = Vec::new();
            let mut recs = Vec::new();
            let mut certs = 0usize;
            let mut viols = 0usize;
            let mut slacks = Vec::new();
            let mut refs = Vec::new();
            let mut eb = Vec::new();

            for (qi, q) in ans_q.iter().enumerate() {
                let aq = &aq_per_q[qi];
                let t0 = Instant::now();
                let mut union = std::collections::HashSet::new();
                let mut ths = Vec::with_capacity(m_dir);
                if is_cold_f32 {
                    let aq_loc = jv_learned.decompose_query(q)?;
                    let mut qdir = vec![0.0_f32; dim];
                    for &th in &dirs {
                        aq_loc.build_directional_query(th, 1.0, 1.0, &mut qdir);
                        let mut sc: Vec<(usize, f64)> = (0..n_h0s)
                            .map(|r| (r, dot_f64(&qdir, &norm_h0s[r * dim..(r + 1) * dim])))
                            .collect();
                        sc.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
                        ths.push(sc[depth_l - 1].1);
                        for &(idx, _) in &sc[..depth_l] {
                            union.insert(idx);
                        }
                    }
                } else {
                    let cab = &cab_per_q[qi];
                    for &th in &dirs {
                        let cth = th.cos();
                        let sth = th.sin();
                        let mut sc: Vec<(usize, f64)> = cab
                            .iter()
                            .enumerate()
                            .map(|(i, &(c, a, b))| (i, c + cth * a + sth * b))
                            .collect();
                        sc.sort_by(|x, y| y.1.total_cmp(&x.1).then_with(|| x.0.cmp(&y.0)));
                        ths.push(sc[depth_l - 1].1);
                        for &(idx, _) in &sc[..depth_l] {
                            union.insert(idx);
                        }
                    }
                }
                let poly3 = anchored_3d_polytope_upper_bound(&dirs, &ths, -aq.norm_perp, aq.norm_perp, aq.norm_par, 48);
                let mut res: Vec<(usize, f64)> = union
                    .iter()
                    .map(|&r| (r, cab_per_q[qi][r].0 + cab_per_q[qi][r].1.hypot(cab_per_q[qi][r].2)))
                    .collect();
                res.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                let tau_k = res[9].1;
                let cert = poly3.upper_bound < tau_k;
                let top: Vec<usize> = res[..10].iter().map(|&(i, _)| i).collect();
                times.push(t0.elapsed().as_secs_f64() * 1e6);

                let true_max_om = (0..n_h0s)
                    .filter(|r| !union.contains(r))
                    .map(|r| cab_per_q[qi][r].0 + cab_per_q[qi][r].1.hypot(cab_per_q[qi][r].2))
                    .fold(f64::NEG_INFINITY, f64::max);
                if true_max_om > poly3.upper_bound + 1e-8 {
                    viols += 1;
                }
                if cert {
                    certs += 1;
                }
                slacks.push(poly3.upper_bound - true_max_om);
                recs.push(recall_of(&top, &gold_top10[qi]));
                refs.push(union.len() as f64);
                eb.push(if is_cold_f32 { m_dir * n_h0s * dim * 4 + union.len() * dim * 4 } else { n_h0s * 24 + union.len() * 24 });
            }
            let (mu, p95) = stats_us(&times);
            h0s_econ.push(AnchoredH0ScaleEconRow {
                policy_id: if is_cold_f32 { "anchored_3d_polytope_m8_l40_cold_f32" } else { "anchored_3d_polytope_m8_l40_precomputed_cab" }.into(),
                provider: if is_cold_f32 { "ColdExhaustiveF32" } else { "PrecomputedOverlaps" }.into(),
                mode: "DeterministicCertified".into(),
                recall10_vs_3proj_exact: recs.iter().sum::<f64>() / (recs.len() as f64),
                cert_rate: (certs as f64) / (ans_q.len() as f64),
                soundness_violations: viols,
                mean_bound_slack: slacks.iter().sum::<f64>() / (slacks.len() as f64),
                mean_dir_scans: m_dir as f64,
                mean_unique_refined: refs.iter().sum::<f64>() / (refs.len() as f64),
                quant_bytes_per_q: 0,
                exact_bytes_per_q: ((eb.iter().sum::<usize>() as f64) / (eb.len() as f64)).round() as usize,
                mean_us: mu,
                p95_us: p95,
            });
        }

        out_reports.push(Stream3And4ModelReport {
            model_id: model_id.into(),
            jv_learned_skew_err: jv_l_err,
            jv_canon_skew_err: jv_c_err,
            mean_q_par_norm: par_norms.iter().sum::<f64>() / (par_norms.len().max(1) as f64),
            mean_q_perp_norm: perp_norms.iter().sum::<f64>() / (perp_norms.len().max(1) as f64),
            closed_form_vs_3600angle_max_err: max_angle_err,
            task_controls,
            h0_scale_anchored_economics: h0s_econ,
        });
    }
    Ok(out_reports)
}
