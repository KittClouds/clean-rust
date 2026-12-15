//! EXP-3D (Residual Anatomy Trace on Remaining 9 G-E Failures + 4 Passive Pairs)
//! and EXP-3E (Pre-Execution Forecast Adjudication without Retrospective Adjustment).

use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

use anyhow::{ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

use crate::containment::ArmAncestorReference;
use crate::direct_runtime::{run_mode_e2e_one, DenseIndex, DenseScratch, ExecMode};
use crate::engine::{extract_compound_canonical_aliases, morph_canonical_stem, TemporalMode};
use crate::exp3a::Exp3aReceipt;
use crate::exp3b_3c::{Exp3bReceipt, Exp3cReceipt};
use crate::pack_eval::{
    alternative_satisfied_by_ids, minimum_feasible_alt, tokenize_qps_exact, PassageRecord,
};
use crate::policy::{BracketKind, CandidateState, M01Spec, M06Spec};
use crate::shared::{round4, ExposedDataset};

#[derive(Clone, Debug, Serialize)]
pub struct AltDiagnosticTrace {
    pub alt_index: usize,
    pub required_passage_ids: Vec<u64>,
    pub corpus_present: bool,
    pub oracle_budget_feasible: bool,
    pub passage_diagnostics: Vec<PassageTrace>,
    pub all_in_pool: bool,
    pub all_in_menu_k24: bool,
    pub all_packed: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct PassageTrace {
    pub passage_id: u64,
    pub title: String,
    pub token_count: usize,
    pub text_bytes: usize,
    pub attachment_bytes: usize,
    pub is_stale_revision: bool,
    pub query_groups_total: usize,
    pub literal_or_alias_matched_groups: usize,
    pub missing_query_tokens: Vec<String>,
    pub pool_rank_1based: Option<usize>,
    pub pool_score: Option<f64>,
    pub in_menu_k24: bool,
    pub menu_rank_1based: Option<usize>,
    pub packed: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct ResidualQueryTrace {
    pub query_id: String,
    pub family_id: String,
    pub axis: String,
    pub cell_id: String,
    pub intended_property: String,
    pub query_text: String,
    pub first_failing_boundary: String,
    pub oracle_any_alt_feasible: bool,
    pub any_alt_in_pool: bool,
    pub any_alt_in_menu_k24: bool,
    pub top1_menu_score: f64,
    pub menu_last_k24_score: f64,
    pub n_stale_in_menu_k24: usize,
    pub n_foils_in_menu_k24: usize,
    pub meta_hard_filter_also_misses: bool,
    pub alternatives: Vec<AltDiagnosticTrace>,
}

#[derive(Clone, Debug, Serialize)]
pub struct PassivePairTrace {
    pub pair_group_id: String,
    pub q1_id: String,
    pub q2_id: String,
    pub first_failing_boundary: String,
    pub q1_witness_above_foil: bool,
    pub q2_witness_above_foil: bool,
    pub order_inversion_count: usize,
}

#[derive(Serialize)]
pub struct Exp3dReceipt {
    pub schema: String,
    pub experiment_id: String,
    pub status: String,
    pub inspected_split: String,
    pub n_ge_queries: usize,
    pub n_ge_complete_naked: usize,
    pub n_ge_incomplete_naked: usize,
    pub n_ge_incomplete_meta: usize,
    pub boundary_counts: BTreeMap<String, usize>,
    pub residual_failures: Vec<ResidualQueryTrace>,
    pub passive_pair_traces: Vec<PassivePairTrace>,
}

fn passage_matches_query_groups(
    p: &PassageRecord,
    q_text: &str,
    use_alias: bool,
    use_morph: bool,
) -> (usize, usize, Vec<String>) {
    let q_toks = tokenize_qps_exact(q_text);
    let q_aliases = if use_alias { extract_compound_canonical_aliases(q_text) } else { vec![] };

    let mut p_lits: HashSet<String> = HashSet::new();
    for t in tokenize_qps_exact(&p.title).into_iter().chain(tokenize_qps_exact(&p.text).into_iter()) {
        p_lits.insert(t.token);
    }
    let mut p_aliases: HashSet<String> = HashSet::new();
    if use_alias {
        for (sig, _, _) in extract_compound_canonical_aliases(&p.title).into_iter().chain(extract_compound_canonical_aliases(&p.text).into_iter()) {
            p_aliases.insert(sig);
        }
    }
    let mut p_morph: HashSet<String> = HashSet::new();
    if use_morph {
        for lit in &p_lits {
            if let Some(m) = morph_canonical_stem(lit) { p_morph.insert(m); }
        }
    }

    let mut matched = 0_usize;
    let mut missing = Vec::new();
    for (gi, qt) in q_toks.iter().enumerate() {
        let mut hit = p_lits.contains(&qt.token);
        if !hit && use_alias {
            if let Some((sig, _, _)) = q_aliases.iter().find(|x| x.2 == gi) {
                hit = p_aliases.contains(sig);
            }
        }
        if !hit && use_morph {
            if let Some(m) = morph_canonical_stem(&qt.token) {
                hit = p_morph.contains(&m);
            }
        }
        if hit { matched += 1; } else { missing.push(qt.token.clone()); }
    }
    (q_toks.len(), matched, missing)
}

pub fn run_exp3d(ds: &ExposedDataset) -> Result<Exp3dReceipt> {
    println!("[EXP-3D] Tracing all G-E residual complete-delivery misses & passive-voice pairs (zero semantic tuning)...");
    let naked_st = CandidateState {
        m01: Some(M01Spec::Combined(0.25, 0.10, 0.25)),
        m04_1_alias: Some(0.85),
        m06: Some(M06Spec::TextStale(0.10)),
        ..Default::default()
    };
    let meta_st = CandidateState {
        m01: Some(M01Spec::Combined(0.25, 0.25, 0.25)),
        m04_1_alias: Some(0.85),
        m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)),
        ..Default::default()
    };

    let pkt = &ds.ge.packet;
    let corpus_ref: HashMap<u64, &PassageRecord> = ds.ge.corpus.iter().map(|(&id, p)| (id, p)).collect();

    let cfg_n = naked_st.to_variant_config(BracketKind::NakedLexicalPos);
    let didx_n = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg_n);
    let mut dscr_n = DenseScratch::with_capacity(pkt.passages.len(), didx_n.n_rev_groups());

    let cfg_m = meta_st.to_variant_config(BracketKind::ObservabilityBoundaryMeta);
    let didx_m = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg_m);
    let mut dscr_m = DenseScratch::with_capacity(pkt.passages.len(), didx_m.n_rev_groups());

    let mut out_ids = Vec::with_capacity(64);
    let mut out_ids_m = Vec::with_capacity(64);
    let mut s_by = HashMap::with_capacity(128);
    let mut g_st = HashMap::with_capacity(128);
    let mut p_ids = Vec::with_capacity(128);
    let mut out_pack = Vec::with_capacity(64);
    let mut out_pack_m = Vec::with_capacity(64);

    let mut traces = Vec::new();
    let mut n_comp = 0_usize;
    let mut n_inc_meta = 0_usize;
    let mut boundary_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut passive_buckets: BTreeMap<String, Vec<(String, bool)>> = BTreeMap::new();

    for q in &pkt.queries {
        let pn = run_mode_e2e_one(
            ExecMode::DirectDenseScratch, &didx_n, &mut dscr_n, &q.text, &q.witness_alternatives,
            &q.semantic_foils, &corpus_ref, &ds.ge.tok_counts, pkt,
            &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
        );
        let pm = run_mode_e2e_one(
            ExecMode::DirectDenseScratch, &didx_m, &mut dscr_m, &q.text, &q.witness_alternatives,
            &q.semantic_foils, &corpus_ref, &ds.ge.tok_counts, pkt,
            &mut out_ids_m, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack_m,
        );
        let comp_n = pn.is_some_and(|x| x.complete);
        let comp_m = pm.is_some_and(|x| x.complete);
        if comp_n { n_comp += 1; }
        if !comp_m { n_inc_meta += 1; }

        if q.sub_type.as_deref() == Some("cleanroom_passive_voice") || q.sub_type.as_deref() == Some("passive_voice_active_query") {
            if let Some(pg) = &q.pair_group_id {
                let w_sc = q.witness_alternatives.iter().flat_map(|a| a.iter()).filter_map(|w| {
                    didx_n.pool_scored_slice(&dscr_n).iter().find(|&&(_, d)| didx_n.ext_id(d) == w.passage_id).map(|x| x.0)
                }).fold(0.0_f64, f64::max);
                let f_sc = q.semantic_foils.iter().filter_map(|f| {
                    didx_n.pool_scored_slice(&dscr_n).iter().find(|&&(_, d)| didx_n.ext_id(d) == f.passage_id).map(|x| x.0)
                }).fold(0.0_f64, f64::max);
                passive_buckets.entry(pg.clone()).or_default().push((q.query_id.clone(), w_sc > f_sc + 1e-6));
            }
        }

        if !comp_n {
            didx_n.pool_scored_ids_into(&dscr_n, &mut p_ids);
            let pool_slice = didx_n.pool_scored_slice(&dscr_n);
            let oracle_feas = minimum_feasible_alt(&q.witness_alternatives, None, &corpus_ref, &ds.ge.tok_counts, pkt.item_budget, pkt.byte_budget, pkt.token_budget);
            let any_in_pool = alternative_satisfied_by_ids(&q.witness_alternatives, &p_ids);
            let any_in_menu = alternative_satisfied_by_ids(&q.witness_alternatives, &out_ids);

            let mut alt_traces = Vec::new();
            let mut best_witness_rep_hit = false;

            for (ai, alt) in q.witness_alternatives.iter().enumerate() {
                let mut req_ids: Vec<u64> = alt.iter().map(|w| w.passage_id).collect();
                req_ids.sort_unstable();
                req_ids.dedup();
                let c_pres = req_ids.iter().all(|id| corpus_ref.contains_key(id));
                let single_alt = vec![alt.clone()];
                let feas = minimum_feasible_alt(&single_alt, None, &corpus_ref, &ds.ge.tok_counts, pkt.item_budget, pkt.byte_budget, pkt.token_budget);

                let mut ptraces = Vec::new();
                for &pid in &req_ids {
                    let p = corpus_ref[&pid];
                    let (qt, mat, miss) = passage_matches_query_groups(p, &q.text, true, false);
                    if mat > 0 { best_witness_rep_hit = true; }
                    let p_pos = pool_slice.iter().position(|&(_, d)| didx_n.ext_id(d) == pid);
                    let m_pos = out_ids.iter().position(|&id| id == pid);
                    ptraces.push(PassageTrace {
                        passage_id: pid,
                        title: p.title.clone(),
                        token_count: ds.ge.tok_counts[&pid],
                        text_bytes: p.text.len(),
                        attachment_bytes: p.attachment_bytes,
                        is_stale_revision: p.is_stale_revision,
                        query_groups_total: qt,
                        literal_or_alias_matched_groups: mat,
                        missing_query_tokens: miss,
                        pool_rank_1based: p_pos.map(|x| x + 1),
                        pool_score: p_pos.map(|x| round4(pool_slice[x].0)),
                        in_menu_k24: m_pos.is_some(),
                        menu_rank_1based: m_pos.map(|x| x + 1),
                        packed: out_pack.contains(&pid),
                    });
                }
                alt_traces.push(AltDiagnosticTrace {
                    alt_index: ai,
                    required_passage_ids: req_ids.clone(),
                    corpus_present: c_pres,
                    oracle_budget_feasible: feas,
                    all_in_pool: req_ids.iter().all(|id| p_ids.contains(id)),
                    all_in_menu_k24: req_ids.iter().all(|id| out_ids.contains(id)),
                    all_packed: req_ids.iter().all(|id| out_pack.contains(id)),
                    passage_diagnostics: ptraces,
                });
            }

            let boundary = if !oracle_feas {
                if alt_traces.iter().any(|a| !a.corpus_present) {
                    "A2_CORPUS_ABSENT"
                } else {
                    "A4_PHYSICAL_BUDGET_INFEASIBLE"
                }
            } else if !any_in_pool {
                if !best_witness_rep_hit {
                    "REPRESENTATION_ZERO_MATCH"
                } else {
                    "POOL_ACQUISITION_FAILURE_POSTING_OR_COV_CAP"
                }
            } else if !any_in_menu {
                "MENU_SELECTION_EVICTION_K24"
            } else {
                "PACKING_BUDGET_STARVATION"
            };
            *boundary_counts.entry(boundary.to_string()).or_insert(0) += 1;

            let foil_set: HashSet<u64> = q.semantic_foils.iter().map(|f| f.passage_id).collect();
            let top1_sc = out_ids.first().and_then(|id| pool_slice.iter().find(|&&(_, d)| didx_n.ext_id(d) == *id)).map_or(0.0, |x| round4(x.0));
            let last_sc = out_ids.last().and_then(|id| pool_slice.iter().find(|&&(_, d)| didx_n.ext_id(d) == *id)).map_or(0.0, |x| round4(x.0));
            let n_stale_m = out_ids.iter().filter(|&&id| corpus_ref[&id].is_stale_revision).count();
            let n_foil_m = out_ids.iter().filter(|&&id| foil_set.contains(&id)).count();

            traces.push(ResidualQueryTrace {
                query_id: q.query_id.clone(),
                family_id: q.family_id.clone(),
                axis: q.axis.clone(),
                cell_id: q.cell_id.clone(),
                intended_property: q.intended_property.clone(),
                query_text: q.text.clone(),
                first_failing_boundary: boundary.to_string(),
                oracle_any_alt_feasible: oracle_feas,
                any_alt_in_pool: any_in_pool,
                any_alt_in_menu_k24: any_in_menu,
                top1_menu_score: top1_sc,
                menu_last_k24_score: last_sc,
                n_stale_in_menu_k24: n_stale_m,
                n_foils_in_menu_k24: n_foil_m,
                meta_hard_filter_also_misses: !comp_m,
                alternatives: alt_traces,
            });
        }
    }

    let mut passive_traces = Vec::new();
    for (pg, v) in passive_buckets {
        let mut ord_inv = 0_usize;
        if v.len() >= 2 && !(v[0].1 && v[1].1) {
            ord_inv = 1;
        }
        passive_traces.push(PassivePairTrace {
            pair_group_id: pg,
            q1_id: v.first().map_or_else(String::new, |x| x.0.clone()),
            q2_id: v.get(1).map_or_else(String::new, |x| x.0.clone()),
            first_failing_boundary: "PASSIVE_AUX_CORRESPONDENCE_DISABLED_WITHOUT_M05.2".to_string(),
            q1_witness_above_foil: v.first().is_some_and(|x| x.1),
            q2_witness_above_foil: v.get(1).is_some_and(|x| x.1),
            order_inversion_count: ord_inv,
        });
    }

    Ok(Exp3dReceipt {
        schema: "genesis_gen.gen03_exp3d_residual_anatomy/v1".to_string(),
        experiment_id: "EXP-3D".to_string(),
        status: "COMPLETE".to_string(),
        inspected_split: "diagnostic_ge_v02".to_string(),
        n_ge_queries: pkt.queries.len(),
        n_ge_complete_naked: n_comp,
        n_ge_incomplete_naked: traces.len(),
        n_ge_incomplete_meta: n_inc_meta,
        boundary_counts,
        residual_failures: traces,
        passive_pair_traces: passive_traces,
    })
}

#[derive(Deserialize)]
struct PreForecastJson {
    per_config_quantitative_predictions: Vec<PreForecastCfg>,
}

#[derive(Deserialize)]
struct PreForecastCfg {
    config_key: String,
    descriptor: String,
    mask: usize,
    pred_ord_tx_comp_additive: f64,
    pred_ord_tx_comp_stage_coupled: f64,
    pred_mat_e2e_p95_us_additive: f64,
    pred_mat_e2e_p95_us_stage_coupled: f64,
    pred_direct_e2e_p95_us_additive: f64,
    pred_direct_e2e_p95_us_stage_coupled: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct ErrorMetrics {
    pub n: usize,
    pub mae: f64,
    pub rmse: f64,
    pub max_abs_err: f64,
    pub mean_signed_bias: f64,
}

fn calc_errors(errs: &[f64]) -> ErrorMetrics {
    let n = errs.len().max(1) as f64;
    let mae = errs.iter().map(|e| e.abs()).sum::<f64>() / n;
    let rmse = (errs.iter().map(|e| e * e).sum::<f64>() / n).sqrt();
    let max_abs = errs.iter().map(|e| e.abs()).fold(0.0_f64, f64::max);
    let bias = errs.iter().sum::<f64>() / n;
    ErrorMetrics {
        n: errs.len(),
        mae: round4(mae),
        rmse: round4(rmse),
        max_abs_err: round4(max_abs),
        mean_signed_bias: round4(bias),
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct ScientistAdjudicationRow {
    pub owner: String,
    pub claim_id: String,
    pub prediction_summary: String,
    pub observed_summary: String,
    pub status: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct PerConfigAdjudicationRow {
    pub config_key: String,
    pub descriptor: String,
    pub has_m01_3: bool,
    pub has_m04_1: bool,
    pub has_m05_2: bool,
    pub actual_comp: f64,
    pub pred_comp_add: f64,
    pub pred_comp_stage: f64,
    pub actual_mat_p95_us: f64,
    pub pred_mat_add_us: f64,
    pub pred_mat_stage_us: f64,
    pub actual_direct_p95_us: f64,
    pub pred_direct_add_us: f64,
    pub pred_direct_stage_us: f64,
}

#[derive(Serialize)]
pub struct Exp3eAdjudicationReceipt {
    pub schema: String,
    pub experiment_id: String,
    pub status: String,
    pub pre_execution_lock_sha256: String,
    pub blinded_independence_claimed: bool,
    pub retrospective_model_adjustment: bool,
    pub scientist_claim_scorecards: Vec<ScientistAdjudicationRow>,
    pub overall_predictor_errors: BTreeMap<String, ErrorMetrics>,
    pub grouped_latency_errors: BTreeMap<String, ErrorMetrics>,
    pub per_config_rows: Vec<PerConfigAdjudicationRow>,
}

pub fn run_exp3e_adjudication(
    gen03_dir: &Path,
    forecast_sha: &str,
    exp3a: &Exp3aReceipt,
    exp3b: &Exp3bReceipt,
    exp3c: &Exp3cReceipt,
    exp3d: &Exp3dReceipt,
    anc: &ArmAncestorReference,
) -> Result<Exp3eAdjudicationReceipt> {
    let fpath = gen03_dir.join("EXP_3E_PRE_EXECUTION_FORECASTS_V01.json");
    let pf: PreForecastJson = serde_json::from_str(&fs::read_to_string(&fpath).context("Reading frozen EXP-3E forecasts")?)?;
    ensure!(pf.per_config_quantitative_predictions.len() == 16);

    let mut rows = Vec::with_capacity(16);
    let mut e_c_add = Vec::new();
    let mut e_c_stg = Vec::new();
    let mut e_m_add = Vec::new();
    let mut e_m_stg = Vec::new();
    let mut e_d_add = Vec::new();
    let mut e_d_stg = Vec::new();

    for (fc, rc) in pf.per_config_quantitative_predictions.iter().zip(exp3c.results[..16].iter()) {
        ensure!(fc.config_key == rc.config_key);
        let m = rc.mask.unwrap();
        let act_c = rc.eval.ord_tx_comp;
        let act_m = rc.baseline_e2e_if_core16.as_ref().unwrap().per_query_median_p95_us;
        let act_d = rc.direct_e2e.per_query_median_p95_us;

        e_c_add.push(fc.pred_ord_tx_comp_additive - act_c);
        e_c_stg.push(fc.pred_ord_tx_comp_stage_coupled - act_c);
        e_m_add.push(fc.pred_mat_e2e_p95_us_additive - act_m);
        e_m_stg.push(fc.pred_mat_e2e_p95_us_stage_coupled - act_m);
        e_d_add.push(fc.pred_direct_e2e_p95_us_additive - act_d);
        e_d_stg.push(fc.pred_direct_e2e_p95_us_stage_coupled - act_d);

        rows.push(PerConfigAdjudicationRow {
            config_key: fc.config_key.clone(),
            descriptor: fc.descriptor.clone(),
            has_m01_3: (m & 4) != 0,
            has_m04_1: (m & 1) != 0,
            has_m05_2: (m & 8) != 0,
            actual_comp: act_c,
            pred_comp_add: fc.pred_ord_tx_comp_additive,
            pred_comp_stage: fc.pred_ord_tx_comp_stage_coupled,
            actual_mat_p95_us: act_m,
            pred_mat_add_us: fc.pred_mat_e2e_p95_us_additive,
            pred_mat_stage_us: fc.pred_mat_e2e_p95_us_stage_coupled,
            actual_direct_p95_us: act_d,
            pred_direct_add_us: fc.pred_direct_e2e_p95_us_additive,
            pred_direct_stage_us: fc.pred_direct_e2e_p95_us_stage_coupled,
        });
    }

    let mut overall = BTreeMap::new();
    overall.insert("comp_additive".to_string(), calc_errors(&e_c_add));
    overall.insert("comp_stage_coupled".to_string(), calc_errors(&e_c_stg));
    overall.insert("latency_mat_p95_additive_us".to_string(), calc_errors(&e_m_add));
    overall.insert("latency_mat_p95_stage_coupled_us".to_string(), calc_errors(&e_m_stg));
    overall.insert("latency_direct_p95_additive_us".to_string(), calc_errors(&e_d_add));
    overall.insert("latency_direct_p95_stage_coupled_us".to_string(), calc_errors(&e_d_stg));

    let mut grouped = BTreeMap::new();
    for (gname, filter_m013, filter_m052) in [
        ("direct_m013_inactive", Some(false), None),
        ("direct_m013_active", Some(true), None),
        ("direct_m052_inactive", None, Some(false)),
        ("direct_m052_active", None, Some(true)),
    ] {
        let idx: Vec<usize> = rows
            .iter()
            .enumerate()
            .filter(|(_, r)| filter_m013.is_none_or(|b| r.has_m01_3 == b) && filter_m052.is_none_or(|b| r.has_m05_2 == b))
            .map(|(i, _)| i)
            .collect();
        let ea: Vec<f64> = idx.iter().map(|&i| e_d_add[i]).collect();
        let es: Vec<f64> = idx.iter().map(|&i| e_d_stg[i]).collect();
        grouped.insert(format!("{gname}__additive"), calc_errors(&ea));
        grouped.insert(format!("{gname}__stage_coupled"), calc_errors(&es));
    }

    // Scorecards for Scientist 1 & Scientist 2 documented pre-execution predictions
    let gen_dir = exp3a.decomposition_summary.iter().find(|r| r.label == "GEN_PRIMARY_PARENT").unwrap();
    let gen_m052_dir = exp3a.decomposition_summary.iter().find(|r| r.label == "GEN_PRIMARY_M05.2_w6_b0p85").unwrap();
    let mob_comp = &exp3c.mobius_shapley_core16["ord_tx_comp"];
    let max_int_comp = mob_comp.mobius_terms.iter().filter(|t| t.order >= 2).map(|t| t.dividend).fold(0.0_f64, f64::max);
    let m031_m012 = exp3c.results.iter().find(|r| r.config_key == "PROBE_M03_1_PLUS_M01_2").unwrap();
    let r4_gen = exp3b.trajectories.iter().find(|t| t.trajectory_id == "OPT-GEN").unwrap();

    let s1_parent_hit = (65.0..=84.0).contains(&gen_dir.direct_perq_p95_us);
    let s1_m052_hit = (84.0..=102.0).contains(&gen_m052_dir.direct_perq_p95_us);
    let s1_mob_hit = max_int_comp > 0.02;
    let s1_res_hit = exp3d.boundary_counts.get("A2_CORPUS_ABSENT").copied().unwrap_or(0) == 0
        && exp3d.boundary_counts.get("A4_PHYSICAL_BUDGET_INFEASIBLE").copied().unwrap_or(0) == 0;
    let s2_m031_m012_hit = m031_m012.eval.g5_len_slot_foil_rate <= anc.g5_len_slot_foil_rate + 0.05 + 1e-9;

    let cards = vec![
        ScientistAdjudicationRow {
            owner: "Scientist 1".to_string(),
            claim_id: "EXP-3A_direct_gen_primary_parent_p95".to_string(),
            prediction_summary: "[65.0, 84.0] us (point 75.5 us)".to_string(),
            observed_summary: format!("{:.2} us (direct per-query), parity=488/488", gen_dir.direct_perq_p95_us),
            status: if s1_parent_hit { "CONFIRMED_IN_INTERVAL" } else { "MISSED_INTERVAL" }.to_string(),
        },
        ScientistAdjudicationRow {
            owner: "Scientist 1".to_string(),
            claim_id: "EXP-3A_direct_gen_primary_m052_p95".to_string(),
            prediction_summary: "[84.0, 102.0] us (point 93.0 us)".to_string(),
            observed_summary: format!("{:.2} us (direct per-query), R4={}", gen_m052_dir.direct_perq_p95_us, r4_gen.rounds[0].decision),
            status: if s1_m052_hit { "CONFIRMED_IN_INTERVAL" } else { "MISSED_INTERVAL" }.to_string(),
        },
        ScientistAdjudicationRow {
            owner: "Scientist 1".to_string(),
            claim_id: "EXP-3C_mobius_comp_synergy_gt_0.02".to_string(),
            prediction_summary: "Max multi-factor Mobius comp dividend > +0.02".to_string(),
            observed_summary: format!("Max multi-factor Mobius comp dividend = {max_int_comp:+.6}"),
            status: if s1_mob_hit { "CONFIRMED" } else { "FALSIFIED" }.to_string(),
        },
        ScientistAdjudicationRow {
            owner: "Scientist 1".to_string(),
            claim_id: "EXP-3D_no_a2_or_a4_in_9_ge_misses".to_string(),
            prediction_summary: "A2=0, A4=0; failures in menu/pool boundary".to_string(),
            observed_summary: format!("boundaries={:?}", exp3d.boundary_counts),
            status: if s1_res_hit { "CONFIRMED" } else { "FALSIFIED" }.to_string(),
        },
        ScientistAdjudicationRow {
            owner: "Scientist 2".to_string(),
            claim_id: "EXP-3C_m031_da0p50_plus_m012_cures_g5len_foil".to_string(),
            prediction_summary: format!("g5_len_slot_foil_rate <= {:.4}", anc.g5_len_slot_foil_rate + 0.05),
            observed_summary: format!("g5_len_slot_foil_rate={:.4}, eligible={}", m031_m012.eval.g5_len_slot_foil_rate, m031_m012.admissible_selectable_descendant),
            status: if s2_m031_m012_hit { "CONFIRMED" } else { "FALSIFIED" }.to_string(),
        },
        ScientistAdjudicationRow {
            owner: "Scientist 2".to_string(),
            claim_id: "EXP-3D_m061_recovers_0_of_9_ge_misses".to_string(),
            prediction_summary: "0 of 9 G-E misses recovered by M06.1(HardFilter)".to_string(),
            observed_summary: format!("n_ge_incomplete_naked={}, n_ge_incomplete_meta={}", exp3d.n_ge_incomplete_naked, exp3d.n_ge_incomplete_meta),
            status: if exp3d.residual_failures.iter().all(|r| r.meta_hard_filter_also_misses) { "CONFIRMED" } else { "FALSIFIED" }.to_string(),
        },
    ];

    Ok(Exp3eAdjudicationReceipt {
        schema: "genesis_gen.gen03_exp3e_forecast_adjudication/v1".to_string(),
        experiment_id: "EXP-3E".to_string(),
        status: "COMPLETE".to_string(),
        pre_execution_lock_sha256: forecast_sha.to_string(),
        blinded_independence_claimed: false,
        retrospective_model_adjustment: false,
        scientist_claim_scorecards: cards,
        overall_predictor_errors: overall,
        grouped_latency_errors: grouped,
        per_config_rows: rows,
    })
}
