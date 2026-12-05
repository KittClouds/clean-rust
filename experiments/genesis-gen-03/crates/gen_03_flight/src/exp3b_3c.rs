//! EXP-3B (Execution-Conditioned Discovery Replay: R4 + Conditional Complete R5 under DirectDenseScratch)
//! and EXP-3C (Complete 16-config Primary 2^4 Factorial + Meta/Surgical Probes + Exact Mobius/Shapley).

use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

use anyhow::{ensure, Context, Result};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

use crate::containment::{ArmAncestorReference, ArmKind};
use crate::direct_runtime::ExecMode;
use crate::engine::TemporalMode;
use crate::mobius::{analyze_2p4, MobiusShapleyReport};
use crate::policy::{generate_round_proposals, BracketKind, CandidateState, M01Spec, M06Spec};
use crate::shared::{
    blake3_json, evaluate_full_candidate, round6, run_interleaved_e2e_11sweeps, CandidateEvalFull, ExposedDataset,
    SweepDistStats,
};

const EARLY_STOP_MIN_DELTA_J: f64 = 0.005;
const TRANSFER_GAP_WEIGHT: f64 = 0.30;

pub fn compute_arm_j(arm: ArmKind, ev: &CandidateEvalFull, parent_cvar: f64, st: &CandidateState) -> f64 {
    let p_cost = st.p_cost();
    match arm {
        ArmKind::OptDevOrd | ArmKind::OptDevPooled => round6(ev.ord_tx_e_macro - p_cost),
        ArmKind::OptGen => {
            let p_gap = TRANSFER_GAP_WEIGHT * (ev.ord_e_macro - ev.tx_e_macro).max(0.0);
            let p_tail = 0.25 * (ev.ord_tx_e_macro - ev.ord_tx_cvar_0p20).max(0.0)
                + 0.15 * (parent_cvar - ev.ord_tx_cvar_0p20).max(0.0);
            round6(ev.ord_tx_e_macro - p_tail - p_gap - p_cost)
        }
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct Exp3bProposalRow {
    pub op_id: String,
    pub candidate_id: String,
    pub active_dof: usize,
    pub j_score: f64,
    pub delta_j: f64,
    pub direct_perq_p95_us: f64,
    pub direct_sweep_p95_us: f64,
    pub eligible: bool,
    pub accepted: bool,
    pub failures: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct Exp3bRoundSummary {
    pub round: usize,
    pub parent_id: String,
    pub parent_j: f64,
    pub parent_direct_perq_p95_us: f64,
    pub parent_resource_eligible: bool,
    pub proposals_compatible: usize,
    pub proposals_eligible: usize,
    pub decision: String,
    pub winner_id: String,
    pub winner_delta_j: f64,
    pub top_and_gate_proposals: Vec<Exp3bProposalRow>,
}

#[derive(Clone, Debug, Serialize)]
pub struct Exp3bTrajectoryReport {
    pub trajectory_id: String,
    pub bracket: String,
    pub frozen_gen02_parent_id: String,
    pub gen03_descendant_id: String,
    pub rounds: Vec<Exp3bRoundSummary>,
    pub diverged_from_frozen_gen02: bool,
    pub gen03_ge_eval_if_diverged: Option<CandidateEvalFull>,
}

#[derive(Serialize)]
pub struct Exp3bReceipt {
    pub schema: String,
    pub experiment_id: String,
    pub status: String,
    pub execution_mode: String,
    pub ord_original_r1_stop_preserved: bool,
    pub trajectories: Vec<Exp3bTrajectoryReport>,
}

fn eval_round_under_direct(
    arm: ArmKind,
    bracket: BracketKind,
    round: usize,
    parent_st: &CandidateState,
    parent_ev: &CandidateEvalFull,
    parent_p95: f64,
    parent_elig: bool,
    ds: &ExposedDataset,
    anc: &ArmAncestorReference,
) -> Result<(Exp3bRoundSummary, Option<(CandidateState, CandidateEvalFull, f64)>)> {
    let parent_j = compute_arm_j(arm, parent_ev, parent_ev.ord_tx_cvar_0p20, parent_st);
    let props = generate_round_proposals(parent_st, bracket);
    let compat: Vec<_> = props.into_iter().filter(|p| p.next_state.is_some()).collect();

    if !parent_elig {
        // Explicit policy rule: NEVER continue from a resource-ineligible parent as though qualified!
        return Ok((
            Exp3bRoundSummary {
                round,
                parent_id: parent_st.descriptor_id(),
                parent_j,
                parent_direct_perq_p95_us: parent_p95,
                parent_resource_eligible: false,
                proposals_compatible: compat.len(),
                proposals_eligible: 0,
                decision: "HALT_PARENT_RESOURCE_INELIGIBLE_NO_FORCED_CONTINUATION".to_string(),
                winner_id: parent_st.descriptor_id(),
                winner_delta_j: 0.0,
                top_and_gate_proposals: vec![],
            },
            None,
        ));
    }

    // Evaluate semantics & deltas for all compatible proposals cleanly (NO G-E access during selection!)
    struct CandTmp {
        op_id: String,
        st: CandidateState,
        ev: CandidateEvalFull,
        j: f64,
        dj: f64,
    }
    let mut cands = Vec::with_capacity(compat.len());
    for p in &compat {
        let nst = p.next_state.as_ref().unwrap().clone();
        let ev = evaluate_full_candidate(&nst, bracket, arm, ds, anc, false, false)?;
        let j = compute_arm_j(arm, &ev, parent_ev.ord_tx_cvar_0p20, &nst);
        let dj = round6(j - parent_j);
        cands.push(CandTmp { op_id: p.op_id.clone(), st: nst, ev, j, dj });
    }

    // Run 11-sweep DirectDenseScratch metrology on all semantic-eligible candidates with dJ >= 0.005 (plus all M05.2 & top 4 by dJ)
    let mut indices_to_time = Vec::new();
    let mut ranked_idx: Vec<usize> = (0..cands.len()).collect();
    ranked_idx.sort_by(|&a, &b| cands[b].dj.total_cmp(&cands[a].dj));
    for (pos, &ci) in ranked_idx.iter().enumerate() {
        let c = &cands[ci];
        if (c.ev.eligible_no_latency && c.dj >= EARLY_STOP_MIN_DELTA_J) || c.op_id.starts_with("M05.2") || pos < 6 {
            indices_to_time.push(ci);
        }
    }

    let time_cfgs: Vec<(String, _)> = indices_to_time
        .iter()
        .map(|&ci| (cands[ci].st.descriptor_id(), cands[ci].st.to_variant_config(bracket)))
        .collect();
    let stats_vec = run_interleaved_e2e_11sweeps(&time_cfgs, ExecMode::DirectDenseScratch, &ds.ord, &ds.tx)?;

    let mut stat_map: HashMap<usize, SweepDistStats> = HashMap::new();
    for (&ci, st) in indices_to_time.iter().zip(stats_vec.into_iter()) {
        stat_map.insert(ci, st);
    }

    let mut rows = Vec::new();
    let mut elig_count = 0_usize;
    let mut best_winner: Option<(usize, f64)> = None;

    for (ci, c) in cands.iter().enumerate() {
        let (p95_us, sw_p95_us, elig, mut fails) = if let Some(sm) = stat_map.get(&ci) {
            let (e, f) = c.ev.audit_with_latency(anc, sm.per_query_median_p95_us);
            (sm.per_query_median_p95_us, sm.sweep_p95_mean_us, e, f)
        } else {
            // Candidate didn't reach dJ >= 0.005 and isn't M05.2; verify non-latency floors cleanly
            (0.0, 0.0, false, if c.ev.eligible_no_latency { vec![format!("NOT_TIMED_BELOW_THRESHOLD:{:.6}", c.dj)] } else { c.ev.non_latency_failures.clone() })
        };

        if elig {
            elig_count += 1;
            if c.dj < EARLY_STOP_MIN_DELTA_J {
                fails.push(format!("BELOW_DELTA_J_THRESHOLD:{:.6}<0.005", c.dj));
            } else {
                let take = match best_winner {
                    None => true,
                    Some((bi, bj)) => {
                        if (c.j - bj).abs() > 1e-9 {
                            c.j > bj
                        } else if (c.ev.ord_tx_comp - cands[bi].ev.ord_tx_comp).abs() > 1e-9 {
                            c.ev.ord_tx_comp > cands[bi].ev.ord_tx_comp
                        } else if c.st.active_dof() != cands[bi].st.active_dof() {
                            c.st.active_dof() < cands[bi].st.active_dof()
                        } else {
                            p95_us < stat_map[&bi].per_query_median_p95_us
                        }
                    }
                };
                if take {
                    best_winner = Some((ci, c.j));
                }
            }
        }
        if stat_map.contains_key(&ci) {
            rows.push(Exp3bProposalRow {
                op_id: c.op_id.clone(),
                candidate_id: c.st.descriptor_id(),
                active_dof: c.st.active_dof(),
                j_score: c.j,
                delta_j: c.dj,
                direct_perq_p95_us: p95_us,
                direct_sweep_p95_us: sw_p95_us,
                eligible: elig,
                accepted: false,
                failures: fails,
            });
        }
    }

    if let Some((wi, _)) = best_winner {
        let w = &cands[wi];
        let w_id = w.st.descriptor_id();
        for r in &mut rows {
            if r.candidate_id == w_id {
                r.accepted = true;
            }
        }
        let w_p95 = stat_map[&wi].per_query_median_p95_us;
        Ok((
            Exp3bRoundSummary {
                round,
                parent_id: parent_st.descriptor_id(),
                parent_j,
                parent_direct_perq_p95_us: parent_p95,
                parent_resource_eligible: true,
                proposals_compatible: compat.len(),
                proposals_eligible: elig_count,
                decision: format!("ACCEPT_{}", w.op_id),
                winner_id: w_id,
                winner_delta_j: w.dj,
                top_and_gate_proposals: rows,
            },
            Some((w.st.clone(), w.ev.clone(), w_p95)),
        ))
    } else {
        Ok((
            Exp3bRoundSummary {
                round,
                parent_id: parent_st.descriptor_id(),
                parent_j,
                parent_direct_perq_p95_us: parent_p95,
                parent_resource_eligible: true,
                proposals_compatible: compat.len(),
                proposals_eligible: elig_count,
                decision: "RETAIN_PARENT".to_string(),
                winner_id: parent_st.descriptor_id(),
                winner_delta_j: 0.0,
                top_and_gate_proposals: rows,
            },
            None,
        ))
    }
}

pub fn run_exp3b(ds: &ExposedDataset, anc: &ArmAncestorReference) -> Result<Exp3bReceipt> {
    println!("[EXP-3B] Running execution-conditioned discovery replay (R4 + conditional full R5) under DirectDenseScratch...");
    let m01_pld = Some(M01Spec::Combined(0.25, 0.25, 0.25));
    let m01_gen = Some(M01Spec::Combined(0.25, 0.10, 0.25));
    let m01_pm = Some(M01Spec::Combined(0.25, 0.25, 0.50));

    let starts = [
        ("OPT-DEV-POOLED", ArmKind::OptDevPooled, BracketKind::NakedLexicalPos, CandidateState { m01: m01_pld.clone(), m04_1_alias: Some(0.85), m06: Some(M06Spec::TextStale(0.10)), ..Default::default() }),
        ("OPT-GEN", ArmKind::OptGen, BracketKind::NakedLexicalPos, CandidateState { m01: m01_gen, m04_1_alias: Some(0.85), m06: Some(M06Spec::TextStale(0.10)), ..Default::default() }),
        ("OPT-DEV-POOLED+META", ArmKind::OptDevPooled, BracketKind::ObservabilityBoundaryMeta, CandidateState { m01: m01_pm, m04_1_alias: Some(0.85), m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)), ..Default::default() }),
        ("OPT-GEN+META", ArmKind::OptGen, BracketKind::ObservabilityBoundaryMeta, CandidateState { m01: m01_pld, m04_1_alias: Some(0.85), m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)), ..Default::default() }),
    ];

    let p_cfgs: Vec<_> = starts.iter().map(|(tid, _, br, st)| ((*tid).to_string(), st.to_variant_config(*br))).collect();
    let p_stats = run_interleaved_e2e_11sweeps(&p_cfgs, ExecMode::DirectDenseScratch, &ds.ord, &ds.tx)?;

    let mut traj_reports = Vec::new();
    for ((tid, arm, br, p_st), pst) in starts.into_iter().zip(p_stats.into_iter()) {
        let p_ev = evaluate_full_candidate(&p_st, br, arm, ds, anc, false, true)?;
        let (p_elig, _) = p_ev.audit_with_latency(anc, pst.per_query_median_p95_us);
        let mut rounds = Vec::new();

        let (r4_sum, r4_next) = eval_round_under_direct(arm, br, 4, &p_st, &p_ev, pst.per_query_median_p95_us, p_elig, ds, anc)?;
        println!(
            "  -> {tid} R4: parent_p95={:.2}us (elig={p_elig}) -> {} ({}, dJ={:.6})",
            pst.per_query_median_p95_us, r4_sum.decision, r4_sum.winner_id, r4_sum.winner_delta_j
        );
        rounds.push(r4_sum);

        let mut term_st = p_st.clone();
        let mut diverged = false;
        let mut ge_post = None;

        if let Some((w4_st, w4_ev, w4_p95)) = r4_next {
            diverged = true;
            term_st = w4_st.clone();
            let (r5_sum, r5_next) = eval_round_under_direct(arm, br, 5, &w4_st, &w4_ev, w4_p95, true, ds, anc)?;
            println!(
                "     R5 (full menu): {} ({}, dJ={:.6})",
                r5_sum.decision, r5_sum.winner_id, r5_sum.winner_delta_j
            );
            rounds.push(r5_sum);
            if let Some((w5_st, _, _)) = r5_next {
                term_st = w5_st;
            }
            // Evaluate newly frozen GEN-03 descendant on G-E post-freeze (0 feedback!)
            ge_post = Some(evaluate_full_candidate(&term_st, br, arm, ds, anc, true, true)?);
        }

        traj_reports.push(Exp3bTrajectoryReport {
            trajectory_id: tid.to_string(),
            bracket: br.as_str().to_string(),
            frozen_gen02_parent_id: p_st.descriptor_id(),
            gen03_descendant_id: term_st.descriptor_id(),
            rounds,
            diverged_from_frozen_gen02: diverged,
            gen03_ge_eval_if_diverged: ge_post,
        });
    }

    Ok(Exp3bReceipt {
        schema: "genesis_gen.gen03_exp3b_execution_conditioned_discovery/v1".to_string(),
        experiment_id: "EXP-3B".to_string(),
        status: "COMPLETE".to_string(),
        execution_mode: ExecMode::DirectDenseScratch.as_str().to_string(),
        ord_original_r1_stop_preserved: true,
        trajectories: traj_reports,
    })
}

#[derive(Deserialize)]
struct FactorialLockJson {
    configs: Vec<FactorialConfigEntry>,
}

#[derive(Deserialize)]
struct FactorialConfigEntry {
    config_key: String,
    group: String,
    bracket: String,
    mask: Option<usize>,
    descriptor: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct Exp3cConfigResult {
    pub config_key: String,
    pub group: String,
    pub bracket: String,
    pub mask: Option<usize>,
    pub descriptor: String,
    pub active_dof: usize,
    pub config_blake3: String,
    pub admissible_selectable_descendant: bool,
    pub diagnostic_only_inadmissible: bool,
    pub eligibility_failures: Vec<String>,
    pub eval: CandidateEvalFull,
    pub direct_e2e: SweepDistStats,
    pub baseline_e2e_if_core16: Option<SweepDistStats>,
}

#[derive(Serialize)]
pub struct Exp3cReceipt {
    pub schema: String,
    pub experiment_id: String,
    pub status: String,
    pub lock_sha256_expected: String,
    pub configs_evaluated: usize,
    pub results: Vec<Exp3cConfigResult>,
    pub mobius_shapley_core16: BTreeMap<String, MobiusShapleyReport>,
}

fn build_state_for_key(key: &str, mask: Option<usize>) -> Result<(BracketKind, CandidateState)> {
    if let Some(m) = mask {
        let mut st = CandidateState::incumbent();
        if (m & 1) != 0 { st.m04_1_alias = Some(0.85); }
        if (m & 2) != 0 { st.m06 = Some(M06Spec::TextStale(0.10)); }
        if (m & 4) != 0 { st.m01 = Some(M01Spec::Combined(0.25, 0.10, 0.25)); }
        if (m & 8) != 0 { st.m05_2_passive = Some((6, 0.85)); }
        return Ok((BracketKind::NakedLexicalPos, st));
    }
    let m01_gen = Some(M01Spec::Combined(0.25, 0.10, 0.25));
    let m01_meta = Some(M01Spec::Combined(0.25, 0.25, 0.25));
    match key {
        "META_01" => Ok((BracketKind::ObservabilityBoundaryMeta, CandidateState { m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)), ..Default::default() })),
        "META_02" => Ok((BracketKind::ObservabilityBoundaryMeta, CandidateState { m04_1_alias: Some(0.85), m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)), ..Default::default() })),
        "META_03" => Ok((BracketKind::ObservabilityBoundaryMeta, CandidateState { m01: m01_meta, m04_1_alias: Some(0.85), m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)), ..Default::default() })),
        "META_04" => Ok((BracketKind::ObservabilityBoundaryMeta, CandidateState { m01: m01_meta, m04_1_alias: Some(0.85), m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)), m05_2_passive: Some((6, 0.85)), ..Default::default() })),
        "PROBE_M01_1" => Ok((BracketKind::NakedLexicalPos, CandidateState { m01: Some(M01Spec::MenuOnly(0.25)), ..Default::default() })),
        "PROBE_M01_2" => Ok((BracketKind::NakedLexicalPos, CandidateState { m01: Some(M01Spec::PackOnly(0.10, 0.25)), ..Default::default() })),
        "PROBE_M03_1" => Ok((BracketKind::NakedLexicalPos, CandidateState { m03_1_field: Some((1.25, 0.50)), ..Default::default() })),
        "PROBE_M03_1_PLUS_M01_2" => Ok((BracketKind::NakedLexicalPos, CandidateState { m03_1_field: Some((1.25, 0.50)), m01: Some(M01Spec::PackOnly(0.10, 0.25)), ..Default::default() })),
        "PROBE_M03_1_PLUS_M01_3" => Ok((BracketKind::NakedLexicalPos, CandidateState { m03_1_field: Some((1.25, 0.50)), m01: m01_gen, ..Default::default() })),
        "PROBE_OPT_GEN_PLUS_M03_1" => Ok((BracketKind::NakedLexicalPos, CandidateState { m03_1_field: Some((1.25, 0.50)), m01: m01_gen, m04_1_alias: Some(0.85), m06: Some(M06Spec::TextStale(0.10)), ..Default::default() })),
        other => anyhow::bail!("Unknown factorial key {other}"),
    }
}

pub fn run_exp3c(gen03_dir: &Path, ds: &ExposedDataset, anc: &ArmAncestorReference, lock_sha: &str) -> Result<Exp3cReceipt> {
    let lock_path = gen03_dir.join("EXP_3C_FACTORIAL_LOCK_V01.json");
    let lock: FactorialLockJson = serde_json::from_str(&fs::read_to_string(&lock_path).context("Reading EXP_3C_FACTORIAL_LOCK")?)?;
    println!("[EXP-3C] Evaluating {} locked factorial + probe configurations under DirectDenseScratch & computing Mobius/Shapley...", lock.configs.len());

    let mut pairs = Vec::with_capacity(lock.configs.len());
    let mut states = Vec::with_capacity(lock.configs.len());
    for c in &lock.configs {
        let (br, st) = build_state_for_key(&c.config_key, c.mask)?;
        pairs.push((c.config_key.clone(), st.to_variant_config(br)));
        states.push((br, st));
    }

    // 11-sweep matched metrology on all 26 configs (`DirectDenseScratch`) + on 16 core factorial (`BaselineMaterialized` for EXP-3E!)
    let direct_stats = run_interleaved_e2e_11sweeps(&pairs, ExecMode::DirectDenseScratch, &ds.ord, &ds.tx)?;
    let baseline_stats_16 = run_interleaved_e2e_11sweeps(&pairs[..16], ExecMode::BaselineMaterialized, &ds.ord, &ds.tx)?;

    let mut res = Vec::with_capacity(lock.configs.len());
    for (i, ((c, (br, st)), dir_stat)) in lock.configs.iter().zip(states.iter()).zip(direct_stats.into_iter()).enumerate() {
        let ev = evaluate_full_candidate(st, *br, ArmKind::OptGen, ds, anc, true, true)?;
        let (elig, fails) = ev.audit_with_latency(anc, dir_stat.per_query_median_p95_us);
        res.push(Exp3cConfigResult {
            config_key: c.config_key.clone(),
            group: c.group.clone(),
            bracket: br.as_str().to_string(),
            mask: c.mask,
            descriptor: c.descriptor.clone(),
            active_dof: st.active_dof(),
            config_blake3: blake3_json(st)?,
            admissible_selectable_descendant: elig,
            diagnostic_only_inadmissible: !elig,
            eligibility_failures: fails,
            eval: ev,
            direct_e2e: dir_stat,
            baseline_e2e_if_core16: if i < 16 { Some(baseline_stats_16[i].clone()) } else { None },
        });
    }

    // Compute exact Mobius & Shapley on the 16-config primary factorial across all required endpoints
    let factors = ["M04.1", "M06.2", "M01.3", "M05.2"];
    let mut vec_map: [(&str, [f64; 16]); 11] = [
        ("ord_tx_comp", [0.0; 16]),
        ("ord_tx_ndcg10", [0.0; 16]),
        ("ord_tx_sens", [0.0; 16]),
        ("ord_tx_excl", [0.0; 16]),
        ("ord_tx_cvar_0p20", [0.0; 16]),
        ("ord_tx_e_macro", [0.0; 16]),
        ("index_bytes_ord_plus_tx_kib", [0.0; 16]),
        ("direct_e2e_p95_us", [0.0; 16]),
        ("ge_comp", [0.0; 16]),
        ("ge_ndcg10", [0.0; 16]),
        ("ge_cvar_0p20", [0.0; 16]),
    ];
    for i in 0..16_usize {
        ensure!(res[i].mask == Some(i));
        let e = &res[i].eval;
        vec_map[0].1[i] = e.ord_tx_comp;
        vec_map[1].1[i] = e.ord_tx_ndcg10;
        vec_map[2].1[i] = e.ord_tx_sens;
        vec_map[3].1[i] = e.ord_tx_excl;
        vec_map[4].1[i] = e.ord_tx_cvar_0p20;
        vec_map[5].1[i] = e.ord_tx_e_macro;
        vec_map[6].1[i] = (e.index_bytes_ord + e.index_bytes_tx) as f64 / 1024.0;
        vec_map[7].1[i] = res[i].direct_e2e.per_query_median_p95_us;
        vec_map[8].1[i] = e.ge_comp;
        vec_map[9].1[i] = e.ge_ndcg10;
        vec_map[10].1[i] = e.ge_cvar_0p20;
    }

    let mut ms_map = BTreeMap::new();
    for (name, arr) in &vec_map {
        ms_map.insert((*name).to_string(), analyze_2p4(name, factors, arr)?);
    }

    Ok(Exp3cReceipt {
        schema: "genesis_gen.gen03_exp3c_composition_factorial/v1".to_string(),
        experiment_id: "EXP-3C".to_string(),
        status: "COMPLETE".to_string(),
        lock_sha256_expected: lock_sha.to_string(),
        configs_evaluated: res.len(),
        results: res,
        mobius_shapley_core16: ms_map,
    })
}
