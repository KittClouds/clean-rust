use std::collections::BTreeMap;
use std::f64::consts::PI;
use std::path::Path;
use std::time::Instant;

use anyhow::{Context, Result};
use orbital_fusion::cooperation::{
    reciprocal_rank_fusion, select_acquisition_policy, ObservableQueryDiagnostics, SelectedMechanism,
};
use orbital_fusion::warped_query::{
    CandidateNormSidecar, FusionWorkspace, TwoBandWeights, WoodburyMetricW,
};
use orbital_kernels_v2::orbit::{dot_f64, normalize_f32};
use phoenix_turboquant::{
    write_quantized_artifact_new, ArtifactAuthority, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex,
};
use serde::Serialize;

use crate::bench_stream1::{load_ops_pack, GenericItemsFile};
use crate::corpus_io::load_phxe1_dataset;

#[derive(Clone, Debug, Serialize)]
pub struct MultiScaleRow {
    pub scale_name: String,
    pub model_id: String,
    pub corpus_n: usize,
    pub index_bytes: u64,
    pub sidecar_fp16_bytes: usize,
    pub ordinary_tq4_cold_us: f64,
    pub ordinary_tq4_warm_mean_us: f64,
    pub warped_tq4_sidecar_cold_us: f64,
    pub warped_tq4_sidecar_warm_mean_us: f64,
    pub warped_tq4_sidecar_warm_p95_us: f64,
    pub anchored_m4_tq4_warm_mean_us: f64,
    pub exhaustive_w_warm_mean_us: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct SelectorTraceSummary {
    pub model_id: String,
    pub split: String,
    pub count: usize,
    pub counts_by_mechanism: BTreeMap<String, usize>,
}

#[derive(Clone, Debug, Serialize)]
pub struct CrossProducerFusionRow {
    pub split: String,
    pub count: usize,
    pub method: String,
    pub hit1_entity_role: f64,
    pub hit1_exact: f64,
    pub hit10_exact: f64,
    pub stayed_root_rate: f64,
    pub wrong_entity_rate: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct Stream5Report {
    pub contract: String,
    pub multiscale_economics: Vec<MultiScaleRow>,
    pub selector_trace: Vec<SelectorTraceSummary>,
    pub cross_producer_rrf: Vec<CrossProducerFusionRow>,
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

fn mean_p95(v: &[f64]) -> (f64, f64) {
    let mut s = v.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len().max(1);
    (
        s.iter().sum::<f64>() / (n as f64),
        s[((0.95 * ((n - 1) as f64)).round() as usize).min(n - 1)],
    )
}

type SplitRankedLists = Vec<Vec<Vec<(usize, f64)>>>;

pub fn run_stream5_benchmarks(fusion_root: &Path, hybrid_dir: &Path) -> Result<Stream5Report> {
    let gf2_root = fusion_root.parent().context("parent")?.join("orbital-greenfield-02");
    let fact_corp: GenericItemsFile =
        serde_json::from_slice(&std::fs::read(gf2_root.join("data/factorial_corpus.json"))?)?;
    let fresh_corp: GenericItemsFile =
        serde_json::from_slice(&std::fs::read(fusion_root.join("data/fresh_holdout_corpus.json"))?)?;

    let mut ms_rows = Vec::new();
    let mut sel_rows = Vec::new();
    let mut per_model_scores: BTreeMap<String, SplitRankedLists> = BTreeMap::new();
    let mut merged_items_shared = fact_corp.items.clone();
    merged_items_shared.extend(fresh_corp.items.iter().cloned());

    let eval_splits = ["eval_entity", "eval_campaign", "eval_template", "eval_natural", "fresh_holdout"];
    let rel_names = ["impl", "sup", "ref", "hyp", "corr"];
    let mut etr_map = BTreeMap::new();
    for (i, it) in merged_items_shared.iter().enumerate() {
        etr_map.insert((it.split.clone(), it.entity_id.clone(), it.template_id.clone(), it.role.clone()), i);
    }

    struct QMeta {
        src_idx: usize,
        tgt_idx: usize,
        rel_idx: usize,
        ent_id: String,
    }
    let mut split_qs: BTreeMap<String, Vec<QMeta>> = BTreeMap::new();
    for sp in &eval_splits {
        let mut qs = Vec::new();
        for (i, it) in merged_items_shared.iter().enumerate() {
            if it.split != *sp || it.role != "root_concept" {
                continue;
            }
            for (ri, rname) in rel_names.iter().enumerate() {
                if let Some(&ti) = etr_map.get(&(sp.to_string(), it.entity_id.clone(), it.template_id.clone(), rname.to_string())) {
                    qs.push(QMeta {
                        src_idx: i,
                        tgt_idx: ti,
                        rel_idx: ri,
                        ent_id: it.entity_id.clone(),
                    });
                }
            }
        }
        split_qs.insert((*sp).to_string(), qs);
    }

    for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"] {
        let ops = load_ops_pack(fusion_root, model_id)?;
        let dim = ops.dim;
        let w_full_j = &ops.woodbury_tiers["full_exact"];
        let w_full = WoodburyMetricW::from_eigen(dim, ops.eta, w_full_j.u_rows.clone(), &w_full_j.eigvals)?;
        let w_r32_j = &ops.woodbury_tiers["rank32"];
        let w_r32 = WoodburyMetricW::from_eigen(dim, ops.eta, w_r32_j.u_rows.clone(), &w_r32_j.eigvals)?;
        let tw = TwoBandWeights {
            lambda_par: 2.0,
            lambda_perp: 0.5,
        };

        // Load H0 (324), Merged Eval (1,520), and H0-SCALE (5,040)
        let ds_h0 = load_phxe1_dataset(hybrid_dir, "h0", model_id)?;
        let h0_phxq = fusion_root.join("data").join(format!("h0_{model_id}.b4.phxq1"));
        if h0_phxq.exists() {
            std::fs::remove_file(&h0_phxq)?;
        }
        let h0_vecs: Vec<f32> = (0..ds_h0.spans.len())
            .flat_map(|r| normalize_f32(&ds_h0.span_vecs_flat[r * dim..(r + 1) * dim]))
            .collect();
        let h0_ids: Vec<u64> = (1..=(ds_h0.spans.len() as u64)).collect();
        let h0_auth = ArtifactAuthority {
            source_artifact_hash: *blake3::hash(format!("orbital-fusion-01-h0-{model_id}").as_bytes()).as_bytes(),
            ..ArtifactAuthority::default()
        };
        write_quantized_artifact_new(&h0_phxq, h0_auth, &h0_ids, &h0_vecs, dim, 4)?;

        let ds_h0s = load_phxe1_dataset(hybrid_dir, "h0_scale", model_id)?;
        let h0s_vecs: Vec<f32> = (0..ds_h0s.spans.len())
            .flat_map(|r| normalize_f32(&ds_h0s.span_vecs_flat[r * dim..(r + 1) * dim]))
            .collect();
        let h0s_qs: Vec<Vec<f32>> = ds_h0s
            .queries
            .iter()
            .enumerate()
            .filter(|(_, q)| !q.is_abstention_probe)
            .map(|(i, _)| normalize_f32(&ds_h0s.query_vecs_flat[i * dim..(i + 1) * dim]))
            .collect();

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
        let merged_phxq = fusion_root.join("data").join(format!("merged_eval_{model_id}.b4.phxq1"));
        let h0s_phxq = hybrid_dir.join("indexes/h0_scale/phxq1").join(format!("{model_id}.b4.phxq1"));

        let scales: Vec<(&str, &Path, &[f32])> = vec![
            ("h0_324", &h0_phxq, &h0_vecs),
            ("merged_1520", &merged_phxq, &merged_vecs),
            ("h0_scale_5040", &h0s_phxq, &h0s_vecs),
        ];

        for (sname, p_phxq, vecs) in scales {
            let n = vecs.len() / dim;
            let idx = VerifiedQuantizedIndex::open(p_phxq)?;
            let idx_bytes = std::fs::metadata(p_phxq)?.len();
            let sc_fp16 = CandidateNormSidecar::from_woodbury(&w_r32, vecs, true);
            let mut ws = FusionWorkspace::new(dim, ops.relational_model.rank, w_r32.rank);
            let mut scratch = SearchScratch::new(dim, 40);
            let mut hits = Vec::with_capacity(40);

            let mut t_ord = Vec::with_capacity(h0s_qs.len());
            let mut t_warp = Vec::with_capacity(h0s_qs.len());
            let mut t_anch = Vec::with_capacity(h0s_qs.len());
            let mut t_ex = Vec::with_capacity(h0s_qs.len());

            for q in &h0s_qs {
                let t0 = Instant::now();
                idx.search_into(q, 20, SearchKernel::Auto, &mut scratch, &mut hits)?;
                t_ord.push(t0.elapsed().as_secs_f64() * 1e6);

                let t1 = Instant::now();
                ops.relational_model.prepare_into(q, Some(0), tw, Some(&w_r32), &mut ws);
                idx.search_into(&ws.q_unit_f32, 40, SearchKernel::Auto, &mut scratch, &mut hits)?;
                let mut re: Vec<(usize, f64)> = hits.iter().map(|h| (h.row, (h.score as f64) / sc_fp16.get(h.row))).collect();
                re.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                t_warp.push(t1.elapsed().as_secs_f64() * 1e6);

                let t2 = Instant::now();
                let aq = ops.local_complex_learned.decompose_query(q)?;
                let mut qdir = vec![0.0_f32; dim];
                let mut union = std::collections::HashSet::new();
                for m in 0..4 {
                    aq.build_directional_query(2.0 * PI * (m as f64) / 4.0, 1.0, 1.0, &mut qdir);
                    idx.search_into(&qdir, 20, SearchKernel::Auto, &mut scratch, &mut hits)?;
                    for h in &hits {
                        union.insert(h.row);
                    }
                }
                let mut ra: Vec<(usize, f64)> = union.iter().map(|&r| (r, aq.score_candidate(&vecs[r * dim..(r + 1) * dim], 1.0, 1.0).0)).collect();
                ra.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                t_anch.push(t2.elapsed().as_secs_f64() * 1e6);

                let t3 = Instant::now();
                let (_, qn2, zwn) = ops.relational_model.prepare_into(q, Some(0), tw, Some(&w_r32), &mut ws);
                let scq = qn2 / zwn;
                let mut ex: Vec<(usize, f64)> = (0..n).map(|r| (r, dot_f64(&ws.q_unit_f32, &vecs[r * dim..(r + 1) * dim]) * scq / sc_fp16.get(r))).collect();
                ex.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                t_ex.push(t3.elapsed().as_secs_f64() * 1e6);
            }

            let (ord_m, _) = mean_p95(&t_ord[1..]);
            let (warp_m, warp_p95) = mean_p95(&t_warp[1..]);
            let (anch_m, _) = mean_p95(&t_anch[1..]);
            let (ex_m, _) = mean_p95(&t_ex[1..]);
            ms_rows.push(MultiScaleRow {
                scale_name: sname.into(),
                model_id: model_id.into(),
                corpus_n: n,
                index_bytes: idx_bytes,
                sidecar_fp16_bytes: sc_fp16.byte_len(),
                ordinary_tq4_cold_us: t_ord[0],
                ordinary_tq4_warm_mean_us: ord_m,
                warped_tq4_sidecar_cold_us: t_warp[0],
                warped_tq4_sidecar_warm_mean_us: warp_m,
                warped_tq4_sidecar_warm_p95_us: warp_p95,
                anchored_m4_tq4_warm_mean_us: anch_m,
                exhaustive_w_warm_mean_us: ex_m,
            });
        }

        // Selector trace on merged_eval splits + fresh_unrelated abstain probes
        let mut ws_sel = FusionWorkspace::new(dim, ops.relational_model.rank, w_full.rank);
        for sp in ["eval_entity", "eval_template", "eval_natural", "fresh_holdout", "fresh_unrelated"] {
            let mut cnts: BTreeMap<String, usize> = BTreeMap::new();
            let q_indices: Vec<usize> = if sp == "fresh_unrelated" {
                merged_items_shared.iter().enumerate().filter(|(_, it)| it.split == sp).map(|(i, _)| i).collect()
            } else {
                merged_items_shared.iter().enumerate().filter(|(_, it)| it.split == sp && it.role == "root_concept").map(|(i, _)| i).collect()
            };
            for &qi in &q_indices {
                let x = &merged_vecs[qi * dim..(qi + 1) * dim];
                let (part, _, _) = ops.relational_model.prepare_into(x, Some(0), tw, Some(&w_full), &mut ws_sel);
                let dec = select_acquisition_policy(&ObservableQueryDiagnostics {
                    producer_id: model_id.into(),
                    participation: part,
                    requested_exact_cert: false,
                    role_specified: true,
                    corpus_size: merged_items_shared.len(),
                    top1_margin_est: None,
                    budget_us: Some(1000.0),
                });
                let label = match dec.mechanism {
                    SelectedMechanism::OrdinaryCosineTq4 => "OrdinaryCosineTq4",
                    SelectedMechanism::WarpedRelationalTq4WithNormSidecar => "WarpedRelationalTq4WithNormSidecar",
                    SelectedMechanism::AnchoredProjectiveTq4Empirical => "AnchoredProjectiveTq4Empirical",
                    SelectedMechanism::ExhaustiveExactFallback => "ExhaustiveExactFallback",
                    SelectedMechanism::AbstainPreserveSource => "AbstainPreserveSource",
                };
                *cnts.entry(label.into()).or_insert(0) += 1;
            }
            sel_rows.push(SelectorTraceSummary {
                model_id: model_id.into(),
                split: sp.into(),
                count: q_indices.len(),
                counts_by_mechanism: cnts,
            });
        }

        // Collect ranked lists & exact scores for cross-producer RRF
        let sc_full = CandidateNormSidecar::from_woodbury(&w_full, &merged_vecs, false);
        let n_m = merged_items_shared.len();
        let mut split_lists = Vec::new();
        for sp in &eval_splits {
            let qs = &split_qs[*sp];
            let mut q_lists = Vec::with_capacity(qs.len());
            for tq in qs {
                let x = &merged_vecs[tq.src_idx * dim..(tq.src_idx + 1) * dim];
                let (_, qn2, zwn) = ops.relational_model.prepare_into(x, Some(tq.rel_idx), tw, Some(&w_full), &mut ws_sel);
                let scq = qn2 / zwn;
                let mut sc: Vec<(usize, f64)> = (0..n_m)
                    .map(|r| (r, dot_f64(&ws_sel.q_unit_f32, &merged_vecs[r * dim..(r + 1) * dim]) * scq / sc_full.get(r)))
                    .collect();
                sc.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                sc.truncate(50);
                q_lists.push(sc);
            }
            split_lists.push(q_lists);
        }
        per_model_scores.insert(model_id.into(), split_lists);
    }

    // Bounded Cross-Producer RRF & Score Fusion across splits
    let g_splits = &per_model_scores["gemma300_q4"];
    let j_splits = &per_model_scores["jina_v5_nano_q4f16"];
    let mut rrf_rows = Vec::new();
    for (si, sp) in eval_splits.iter().enumerate() {
        let qs = &split_qs[*sp];
        for method in ["gemma_only", "jina_only", "rrf_equal_1_1", "rrf_gemma_prior_15_05"] {
            let mut h1_er = 0usize;
            let mut h1_ex = 0usize;
            let mut h10_ex = 0usize;
            let mut sr = 0usize;
            let mut we = 0usize;
            for (qi, tq) in qs.iter().enumerate() {
                let g_idx: Vec<usize> = g_splits[si][qi].iter().map(|&(r, _)| r).collect();
                let j_idx: Vec<usize> = j_splits[si][qi].iter().map(|&(r, _)| r).collect();
                let fused_top10: Vec<usize> = match method {
                    "gemma_only" => g_idx[..10].to_vec(),
                    "jina_only" => j_idx[..10].to_vec(),
                    "rrf_equal_1_1" => reciprocal_rank_fusion(&[&g_idx, &j_idx], &[1.0, 1.0], 60.0, 10)
                        .into_iter()
                        .map(|(r, _)| r)
                        .collect(),
                    "rrf_gemma_prior_15_05" => reciprocal_rank_fusion(&[&g_idx, &j_idx], &[1.5, 0.5], 60.0, 10)
                        .into_iter()
                        .map(|(r, _)| r)
                        .collect(),
                    _ => unreachable!(),
                };
                let pred = fused_top10[0];
                if merged_items_shared[pred].entity_id == tq.ent_id && merged_items_shared[pred].role == rel_names[tq.rel_idx] {
                    h1_er += 1;
                }
                if pred == tq.tgt_idx {
                    h1_ex += 1;
                } else if pred == tq.src_idx {
                    sr += 1;
                } else if merged_items_shared[pred].entity_id != tq.ent_id {
                    we += 1;
                }
                if fused_top10.contains(&tq.tgt_idx) {
                    h10_ex += 1;
                }
            }
            let c = qs.len().max(1) as f64;
            rrf_rows.push(CrossProducerFusionRow {
                split: (*sp).to_string(),
                count: qs.len(),
                method: method.into(),
                hit1_entity_role: (h1_er as f64) / c,
                hit1_exact: (h1_ex as f64) / c,
                hit10_exact: (h10_ex as f64) / c,
                stayed_root_rate: (sr as f64) / c,
                wrong_entity_rate: (we as f64) / c,
            });
        }
    }

    Ok(Stream5Report {
        contract: "orbital.fusion-stream5-cooperation/v1".into(),
        multiscale_economics: ms_rows,
        selector_trace: sel_rows,
        cross_producer_rrf: rrf_rows,
    })
}
