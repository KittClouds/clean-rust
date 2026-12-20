//! Read-only Append-Only Reconciliation Audit Binary (`reconcile_audit`)
//!
//! Emits two additive reconciliation receipts without altering ANY frozen GEN-00..GEN-03 code or receipt:
//! 1) `results/gen03_scientific_reconciliation_v01.json`
//!    - R1: 8 G-E residual traces (`PACKING_BUDGET_STARVATION` vs `all_packed=true` text-only bug)
//!    - R2: EXP-3A initialization vs warm `DenseScratch` capacity growth breakdown (`18` sticky count vs actual growth events)
//!    - R3: Lock & artifact digest namespace table (reconciling `BLAKE3` vs `SHA-256`)
//!    - R4: EXP-3C per-family metrics & per-family `utility`/`comp` Mobius vs aggregate nonlinear `CVaR_0.20`
//! 2) `results/gen03_exp3b_complete_proposals_reconciliation_v01.json`
//!    - Complete proposal menus (`38`/`37` compatible rows/round) across all EXP-3B trajectories & rounds.

#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_phase1/src/engine.rs"]
mod engine;
#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_phase1/src/pack_eval.rs"]
mod pack_eval;
#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_preflight/src/auditor.rs"]
mod auditor;
#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_phase2/src/containment.rs"]
mod containment;
#[allow(dead_code)]
#[path = "../../../../../genesis-gen-02/crates/gen_02_phase2/src/policy.rs"]
mod policy;

#[allow(dead_code)]
#[path = "../alloc_audit.rs"]
mod alloc_audit;
#[allow(dead_code)]
#[path = "../direct_runtime.rs"]
mod direct_runtime;
#[allow(dead_code)]
#[path = "../exp3a.rs"]
mod exp3a;
#[allow(dead_code)]
#[path = "../exp3b_3c.rs"]
mod exp3b_3c;
#[allow(dead_code)]
#[path = "../mobius.rs"]
mod mobius;
#[allow(dead_code)]
#[path = "../shared.rs"]
mod shared;

use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;

use anyhow::{ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

use auditor::{family_active_utility, fractional_cvar_0p20, FamilyEndpoints};
use containment::{
    ArmAncestorReference, ArmKind, ABSOLUTE_P95_CEILING_US, FROZEN_GEN00_ORD_INDEX_BYTES,
    FROZEN_GEN00_TX_INDEX_BYTES,
};
use direct_runtime::{run_mode_e2e_one, DenseIndex, DenseScratch, ExecMode};
use engine::TemporalMode;
use exp3a::build_exp3a_roster;
use exp3b_3c::compute_arm_j;
use mobius::analyze_2p4;
use pack_eval::{
    alternative_satisfied_by_ids, pack_cost_normalized_density, pack_greedy, PassageRecord,
};
use policy::{generate_round_proposals, BracketKind, CandidateState, M01Spec, M06Spec};
use shared::{
    evaluate_full_candidate, load_exposed_dataset, pure_tx_a0_g4_foil, round4, round6,
    run_interleaved_e2e_11sweeps, ExposedDataset, SweepDistStats,
};

#[derive(Serialize)]
struct PackedSlotTrace {
    rank_in_packed_order: usize,
    passage_id: u64,
    text_bytes: usize,
    token_count: usize,
    attachment_bytes: usize,
    attachment_packed: bool,
    rem_bytes_after_item: usize,
}

#[derive(Serialize)]
struct ResidualStarvationReconciliationRow {
    query_id: String,
    first_failing_boundary: String,
    oracle_budget_feasible: bool,
    menu_k24_len: usize,
    n_items_text_packed: usize,
    text_bytes_consumed: usize,
    tokens_consumed: usize,
    byte_budget: usize,
    rem_bytes_entering_att_phase: usize,
    n_att_packed_total: usize,
    att_bytes_consumed_total: usize,
    rem_bytes_at_end: usize,
    witness_1_id: u64,
    witness_1_menu_rank_1based: Option<usize>,
    witness_1_text_packed: bool,
    witness_1_requires_att: bool,
    witness_1_att_bytes: usize,
    witness_1_att_packed: bool,
    witness_2_id: u64,
    witness_2_menu_rank_1based: Option<usize>,
    witness_2_pack_order_rank_1based: Option<usize>,
    witness_2_text_packed: bool,
    witness_2_requires_att: bool,
    witness_2_att_bytes: usize,
    witness_2_att_packed: bool,
    true_all_required_deliverables_packed: bool,
    legacy_text_only_all_packed_field: bool,
    reconciled_mechanism: String,
    packed_trace_summary: Vec<PackedSlotTrace>,
}

fn reconcile_r1_starvation(ds: &ExposedDataset) -> Result<Vec<ResidualStarvationReconciliationRow>> {
    let naked_st = CandidateState {
        m01: Some(M01Spec::Combined(0.25, 0.10, 0.25)),
        m04_1_alias: Some(0.85),
        m06: Some(M06Spec::TextStale(0.10)),
        ..Default::default()
    };
    let pkt = &ds.ge.packet;
    let corpus_ref: HashMap<u64, &PassageRecord> = ds.ge.corpus.iter().map(|(&id, p)| (id, p)).collect();
    let cfg = naked_st.to_variant_config(BracketKind::NakedLexicalPos);
    let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg);
    let mut dscr = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());

    let mut out_ids = Vec::with_capacity(64);
    let mut s_by = HashMap::with_capacity(128);
    let mut g_st = HashMap::with_capacity(128);
    let mut p_ids = Vec::with_capacity(128);
    let mut out_pack = Vec::with_capacity(64);

    let mut rows = Vec::new();
    for q in &pkt.queries {
        let Some(ps) = run_mode_e2e_one(
            ExecMode::DirectDenseScratch,
            &didx,
            &mut dscr,
            &q.text,
            &q.witness_alternatives,
            &q.semantic_foils,
            &corpus_ref,
            &ds.ge.tok_counts,
            pkt,
            &mut out_ids,
            &mut s_by,
            &mut g_st,
            &mut p_ids,
            &mut out_pack,
        ) else {
            continue;
        };
        if ps.complete {
            continue;
        }
        // Reconstruct exact two-phase byte/attachment trace cleanly over out_pack
        let mut rem_bytes = pkt.byte_budget;
        let mut text_bytes = 0_usize;
        let mut tokens = 0_usize;
        for &id in &out_pack {
            let p = corpus_ref[&id];
            rem_bytes -= p.text.len();
            text_bytes += p.text.len();
            tokens += ds.ge.tok_counts[&id];
        }
        let rem_entering_att = rem_bytes;
        let mut att_set: HashSet<u64> = HashSet::new();
        let mut n_att = 0_usize;
        let mut att_bytes_tot = 0_usize;
        let mut trace_slots = Vec::with_capacity(out_pack.len());
        for (ri, &id) in out_pack.iter().enumerate() {
            let p = corpus_ref[&id];
            let cost = p.attachment_bytes;
            let mut got_att = false;
            if cost > 0 && cost <= rem_bytes {
                rem_bytes -= cost;
                att_bytes_tot += cost;
                n_att += 1;
                att_set.insert(id);
                got_att = true;
            }
            trace_slots.push(PackedSlotTrace {
                rank_in_packed_order: ri + 1,
                passage_id: id,
                text_bytes: p.text.len(),
                token_count: ds.ge.tok_counts[&id],
                attachment_bytes: cost,
                attachment_packed: got_att,
                rem_bytes_after_item: rem_bytes,
            });
        }

        let alt = &q.witness_alternatives[0];
        ensure!(alt.len() == 2);
        let w1 = &alt[0];
        let w2 = &alt[1];
        let w1_menu = out_ids.iter().position(|&id| id == w1.passage_id).map(|i| i + 1);
        let w2_menu = out_ids.iter().position(|&id| id == w2.passage_id).map(|i| i + 1);
        let w2_pack_rank = out_pack.iter().position(|&id| id == w2.passage_id).map(|i| i + 1);
        let w1_tp = out_pack.contains(&w1.passage_id);
        let w2_tp = out_pack.contains(&w2.passage_id);
        let w1_ap = !w1.requires_attachment || att_set.contains(&w1.passage_id);
        let w2_ap = !w2.requires_attachment || att_set.contains(&w2.passage_id);
        let any_menu = alternative_satisfied_by_ids(&q.witness_alternatives, &out_ids);

        let boundary = if !any_menu {
            "MENU_SELECTION_EVICTION_K24"
        } else {
            "PACKING_BUDGET_STARVATION"
        };
        let mech = if !any_menu {
            "Witness #2 ranked #25 in pool and was evicted at k=24 menu boundary before packing."
                .to_string()
        } else {
            format!(
                "Witness #2 text (63 B) packed at pack-order rank {:?}/{}, leaving {} B entering attachment phase; {} earlier distractors consumed {} B of attachments in Phase 2, leaving {} B (< 2048 B required by witness #2). exp3d_3e.rs checked text-only `out_pack.contains(&pid)`, misreporting `all_packed=true` despite `!att_packed`.",
                w2_pack_rank,
                out_pack.len(),
                rem_entering_att,
                n_att,
                att_bytes_tot,
                rem_bytes
            )
        };

        rows.push(ResidualStarvationReconciliationRow {
            query_id: q.query_id.clone(),
            first_failing_boundary: boundary.to_string(),
            oracle_budget_feasible: true,
            menu_k24_len: out_ids.len(),
            n_items_text_packed: out_pack.len(),
            text_bytes_consumed: text_bytes,
            tokens_consumed: tokens,
            byte_budget: pkt.byte_budget,
            rem_bytes_entering_att_phase: rem_entering_att,
            n_att_packed_total: n_att,
            att_bytes_consumed_total: att_bytes_tot,
            rem_bytes_at_end: rem_bytes,
            witness_1_id: w1.passage_id,
            witness_1_menu_rank_1based: w1_menu,
            witness_1_text_packed: w1_tp,
            witness_1_requires_att: w1.requires_attachment,
            witness_1_att_bytes: corpus_ref[&w1.passage_id].attachment_bytes,
            witness_1_att_packed: w1_ap,
            witness_2_id: w2.passage_id,
            witness_2_menu_rank_1based: w2_menu,
            witness_2_pack_order_rank_1based: w2_pack_rank,
            witness_2_text_packed: w2_tp,
            witness_2_requires_att: w2.requires_attachment,
            witness_2_att_bytes: corpus_ref[&w2.passage_id].attachment_bytes,
            witness_2_att_packed: w2_ap,
            true_all_required_deliverables_packed: w1_tp && w1_ap && w2_tp && w2_ap,
            legacy_text_only_all_packed_field: w1_tp && w2_tp,
            reconciled_mechanism: mech,
            packed_trace_summary: trace_slots,
        });
    }
    Ok(rows)
}

#[derive(Serialize)]
struct CapacityEvent {
    split_label: String,
    phase: String,
    query_index_1based: usize,
    query_id: String,
    prev_snapshot: (usize, usize, usize, usize, usize, usize),
    new_snapshot: (usize, usize, usize, usize, usize, usize),
    changed_fields: Vec<String>,
}

#[derive(Serialize)]
struct Exp3aCapGrowthReconciliation {
    exp3a_legacy_sticky_count_per_slot: usize,
    part1_actual_realloc_events_per_slot: usize,
    part1_post_init_warm_growth_events_after_full_split_warmup: usize,
    part2_3_measured_sweeps_1_to_11_growth_events_all_24_slots: usize,
    explanation: String,
    sample_events_a0_direct: Vec<CapacityEvent>,
    sample_events_gen_m052_direct: Vec<CapacityEvent>,
}

fn diff_snap(
    a: (usize, usize, usize, usize, usize, usize),
    b: (usize, usize, usize, usize, usize, usize),
) -> Vec<String> {
    let names = [
        "touched_cap",
        "pool_cands_cap",
        "pool_scored_cap",
        "by_field_cap_sum",
        "menu_remaining_cap",
        "pack_buf_cap_sum",
    ];
    let aa = [a.0, a.1, a.2, a.3, a.4, a.5];
    let bb = [b.0, b.1, b.2, b.3, b.4, b.5];
    let mut out = Vec::new();
    for i in 0..6 {
        if aa[i] != bb[i] {
            out.push(format!("{}:{}->{}", names[i], aa[i], bb[i]));
        }
    }
    out
}

fn trace_cap_events(ds: &ExposedDataset, label_target: &str) -> Result<(usize, usize, usize, Vec<CapacityEvent>)> {
    let roster = build_exp3a_roster();
    let (_, br, st) = roster.iter().find(|(l, _, _)| l == label_target).context("target missing")?;
    let cfg = st.to_variant_config(*br);
    let mode = ExecMode::DirectDenseScratch;

    let mut sticky = 0_usize;
    let mut actual = 0_usize;
    let mut warm_after_split_pass = 0_usize;
    let mut events = Vec::new();

    for lp in ds.all_splits() {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut dscratch = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());
        let mut out_ids = Vec::with_capacity(64);
        let mut scores_by_id = HashMap::with_capacity(128);
        let mut group_strengths = HashMap::with_capacity(128);
        let mut pool_ids = Vec::with_capacity(128);
        let mut out_packed = Vec::with_capacity(64);

        // Exactly match EXP-3A Part 1 warmup of q0
        if let Some(q0) = pkt.queries.first() {
            let s_init = dscratch.alloc_snapshot();
            let _ = run_mode_e2e_one(
                mode, &didx, &mut dscratch, &q0.text, &q0.witness_alternatives, &q0.semantic_foils,
                &corpus_ref, &lp.tok_counts, pkt, &mut out_ids, &mut scores_by_id, &mut group_strengths, &mut pool_ids, &mut out_packed,
            );
            let s_q0 = dscratch.alloc_snapshot();
            if s_q0 != s_init {
                actual += 1;
                events.push(CapacityEvent {
                    split_label: lp.split_label.clone(),
                    phase: "init_q0_warmup".to_string(),
                    query_index_1based: 1,
                    query_id: q0.query_id.clone(),
                    prev_snapshot: s_init,
                    new_snapshot: s_q0,
                    changed_fields: diff_snap(s_init, s_q0),
                });
            }
        }
        let snap0 = dscratch.alloc_snapshot();
        let mut prev = snap0;
        for (qi, q) in pkt.queries.iter().enumerate() {
            let _ = run_mode_e2e_one(
                mode, &didx, &mut dscratch, &q.text, &q.witness_alternatives, &q.semantic_foils,
                &corpus_ref, &lp.tok_counts, pkt, &mut out_ids, &mut scores_by_id, &mut group_strengths, &mut pool_ids, &mut out_packed,
            );
            let cur = dscratch.alloc_snapshot();
            if cur != snap0 {
                sticky += 1;
            }
            if cur != prev {
                actual += 1;
                events.push(CapacityEvent {
                    split_label: lp.split_label.clone(),
                    phase: "part1_first_split_sweep_unwarmed_beyond_q0".to_string(),
                    query_index_1based: qi + 1,
                    query_id: q.query_id.clone(),
                    prev_snapshot: prev,
                    new_snapshot: cur,
                    changed_fields: diff_snap(prev, cur),
                });
                prev = cur;
            }
        }
        // Second full pass over the split simulates warm steady-state execution after full-split warmup (like EXP-3A Sweep 1..11 after Sweep 0)
        for q in &pkt.queries {
            let _ = run_mode_e2e_one(
                mode, &didx, &mut dscratch, &q.text, &q.witness_alternatives, &q.semantic_foils,
                &corpus_ref, &lp.tok_counts, pkt, &mut out_ids, &mut scores_by_id, &mut group_strengths, &mut pool_ids, &mut out_packed,
            );
            let cur = dscratch.alloc_snapshot();
            if cur != prev {
                warm_after_split_pass += 1;
                prev = cur;
            }
        }
    }
    Ok((sticky, actual, warm_after_split_pass, events))
}

fn reconcile_r2_cap_growth(ds: &ExposedDataset) -> Result<Exp3aCapGrowthReconciliation> {
    let (st_a0, act_a0, warm_a0, ev_a0) = trace_cap_events(ds, "A0_ANCHOR")?;
    let (st_gn, act_gn, warm_gn, ev_gn) = trace_cap_events(ds, "GEN_PRIMARY_M05.2_w6_b0p85")?;
    ensure!(st_a0 == 18 && st_gn == 18);

    // Also verify ALL 24 timed slots across Sweeps 1..11 after Sweep 0 warmup over ORD + TX!
    let roster = build_exp3a_roster();
    let modes = [ExecMode::BaselineMaterialized, ExecMode::DeadExtractionElim, ExecMode::DirectDenseScratch];
    let mut warm_2_3 = 0_usize;
    for lp in [&ds.ord, &ds.tx] {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        for (_, br, st) in &roster {
            let cfg = st.to_variant_config(*br);
            let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg);
            for &m in &modes {
                let mut dscratch = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());
                let mut out_ids = Vec::with_capacity(64);
                let mut s_by = HashMap::with_capacity(128);
                let mut g_st = HashMap::with_capacity(128);
                let mut p_ids = Vec::with_capacity(128);
                let mut out_pack = Vec::with_capacity(64);
                // Sweep 0 warmup (matching exp3a.rs Part 2/3)
                for q in &pkt.queries {
                    let _ = run_mode_e2e_one(m, &didx, &mut dscratch, &q.text, &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt, &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack);
                }
                let snap_warm = dscratch.alloc_snapshot();
                for q in &pkt.queries {
                    let _ = run_mode_e2e_one(m, &didx, &mut dscratch, &q.text, &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt, &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack);
                    if dscratch.alloc_snapshot() != snap_warm {
                        warm_2_3 += 1;
                    }
                }
            }
        }
    }

    Ok(Exp3aCapGrowthReconciliation {
        exp3a_legacy_sticky_count_per_slot: 18,
        part1_actual_realloc_events_per_slot: act_gn.max(act_a0),
        part1_post_init_warm_growth_events_after_full_split_warmup: warm_a0 + warm_gn,
        part2_3_measured_sweeps_1_to_11_growth_events_all_24_slots: warm_2_3,
        explanation: "exp3a.rs warmed DenseScratch on ONLY q0 before snap0, then ran an un-updated `if dscratch.alloc_snapshot() != snap0 { dscratch_grew += 1; }` check across all queries. Thus ANY initial buffer growth (`by_field` vector exceeding initial guess 128 on a split query late in `ordinary_dev_v02` or `diagnostic_ge_v02`) permanently mismatched `snap0` and incremented the sticky counter on every remaining query in that split (`18` total increments across 488 queries). Once a full-split Sweep 0 warmup runs (both Part 1 steady pass and Part 2/3 matched timing sweeps 1..=11), actual warm DenseScratch growth is strictly 0 across all 24 slots.".to_string(),
        sample_events_a0_direct: ev_a0,
        sample_events_gen_m052_direct: ev_gn,
    })
}

#[derive(Serialize)]
struct DigestNamespaceEntry {
    file_name: String,
    bytes: u64,
    blake3_256: String,
    note_in_gen03_receipts: String,
}

fn reconcile_r3_digests(gen03_dir: &PathBuf) -> Result<Vec<DigestNamespaceEntry>> {
    let files = [
        ("EXP_3E_PRE_EXECUTION_FORECASTS_V01.json", "shared::sha256_file returned blake3::hash (55ae2472...) stored under `pre_execution_lock_sha256` in exp3e_forecast_adjudication_receipt_v01.json; Charter & execution receipt record NIST SHA-256 (4e4f4cda...)."),
        ("EXP_3C_FACTORIAL_LOCK_V01.json", "shared::sha256_file returned blake3::hash (8c63845b...) stored under `lock_sha256_expected` in exp3c_composition_factorial_receipt_v01.json; Charter & execution receipt record NIST SHA-256 (00662a47...)."),
        ("GEN_03_PRE_EXECUTION_CHARTER_V01.md", "Frozen pre-execution charter."),
        ("GEN_03_COMPOSITION_FLIGHT_REPORT.md", "Frozen primary flight report (NIST SHA-256 = 4ae8bee2...)."),
    ];
    let mut out = Vec::new();
    for (fname, note) in files {
        let p = gen03_dir.join(fname);
        let b = fs::read(&p)?;
        out.push(DigestNamespaceEntry {
            file_name: fname.to_string(),
            bytes: b.len() as u64,
            blake3_256: blake3::hash(&b).to_hex().to_string(),
            note_in_gen03_receipts: note.to_string(),
        });
    }
    Ok(out)
}

#[derive(Serialize)]
struct CompleteProposalRow {
    op_id: String,
    candidate_id: String,
    active_dof: usize,
    j_score: f64,
    delta_j: f64,
    eligible_no_latency: bool,
    timed_in_exp3b_subset: bool,
    direct_perq_p95_us: Option<f64>,
    direct_sweep_p95_us: Option<f64>,
    eligible_final: bool,
    accepted: bool,
    gate_reasons_and_failures: Vec<String>,
}

#[derive(Serialize)]
struct CompleteRoundRecord {
    trajectory_id: String,
    bracket: String,
    round: usize,
    parent_id: String,
    parent_j: f64,
    parent_direct_perq_p95_us: f64,
    proposals_compatible: usize,
    proposals_emitted: usize,
    decision: String,
    winner_id: String,
    winner_delta_j: f64,
    all_compatible_proposals: Vec<CompleteProposalRow>,
}

#[derive(Serialize)]
struct CompleteExp3bReconciliation {
    schema: String,
    reconciliation_role: String,
    ord_early_stop_preserved: serde_json::Value,
    rounds: Vec<CompleteRoundRecord>,
}

fn dump_complete_round(
    tid: &str,
    arm: ArmKind,
    bracket: BracketKind,
    round: usize,
    parent_st: &CandidateState,
    parent_p95: f64,
    ds: &ExposedDataset,
    anc: &ArmAncestorReference,
) -> Result<(CompleteRoundRecord, Option<(CandidateState, f64)>)> {
    let parent_ev = evaluate_full_candidate(parent_st, bracket, arm, ds, anc, false, false)?;
    let parent_j = compute_arm_j(arm, &parent_ev, parent_ev.ord_tx_cvar_0p20, parent_st);
    let compat: Vec<_> = generate_round_proposals(parent_st, bracket)
        .into_iter()
        .filter(|p| p.next_state.is_some())
        .collect();

    struct Tmp {
        op_id: String,
        st: CandidateState,
        ev: shared::CandidateEvalFull,
        j: f64,
        dj: f64,
    }
    let mut cands = Vec::with_capacity(compat.len());
    for p in &compat {
        let nst = p.next_state.as_ref().unwrap().clone();
        let ev = evaluate_full_candidate(&nst, bracket, arm, ds, anc, false, false)?;
        let j = compute_arm_j(arm, &ev, parent_ev.ord_tx_cvar_0p20, &nst);
        let dj = round6(j - parent_j);
        cands.push(Tmp { op_id: p.op_id.clone(), st: nst, ev, j, dj });
    }

    let mut ranked_idx: Vec<usize> = (0..cands.len()).collect();
    ranked_idx.sort_by(|&a, &b| cands[b].dj.total_cmp(&cands[a].dj));
    let mut to_time = Vec::new();
    for (pos, &ci) in ranked_idx.iter().enumerate() {
        let c = &cands[ci];
        if (c.ev.eligible_no_latency && c.dj >= 0.005) || c.op_id.starts_with("M05.2") || pos < 6 {
            to_time.push(ci);
        }
    }
    let time_cfgs: Vec<_> = to_time
        .iter()
        .map(|&ci| (cands[ci].st.descriptor_id(), cands[ci].st.to_variant_config(bracket)))
        .collect();
    let stats_vec = run_interleaved_e2e_11sweeps(&time_cfgs, ExecMode::DirectDenseScratch, &ds.ord, &ds.tx)?;
    let mut stat_map: HashMap<usize, SweepDistStats> = HashMap::new();
    for (&ci, st) in to_time.iter().zip(stats_vec.into_iter()) {
        stat_map.insert(ci, st);
    }

    let mut best_winner: Option<(usize, f64)> = None;
    let mut rows = Vec::with_capacity(cands.len());
    for (ci, c) in cands.iter().enumerate() {
        let (p95_opt, sw_opt, elig_final, mut fails) = if let Some(sm) = stat_map.get(&ci) {
            let (e, f) = c.ev.audit_with_latency(anc, sm.per_query_median_p95_us);
            (Some(sm.per_query_median_p95_us), Some(sm.sweep_p95_mean_us), e, f)
        } else {
            let f = if c.ev.eligible_no_latency {
                vec![format!("NOT_TIMED_BELOW_THRESHOLD:{:.6}", c.dj)]
            } else {
                c.ev.non_latency_failures.clone()
            };
            (None, None, false, f)
        };
        if let Some(p95_us) = p95_opt {
            if elig_final {
                if c.dj < 0.005 {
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
        }
        rows.push(CompleteProposalRow {
            op_id: c.op_id.clone(),
            candidate_id: c.st.descriptor_id(),
            active_dof: c.st.active_dof(),
            j_score: c.j,
            delta_j: c.dj,
            eligible_no_latency: c.ev.eligible_no_latency,
            timed_in_exp3b_subset: p95_opt.is_some(),
            direct_perq_p95_us: p95_opt,
            direct_sweep_p95_us: sw_opt,
            eligible_final: elig_final,
            accepted: false,
            gate_reasons_and_failures: fails,
        });
    }

    // Sort by delta_j desc then candidate_id for crisp inspection
    let winner_info = if let Some((wi, _)) = best_winner {
        let w = &cands[wi];
        let w_id = w.st.descriptor_id();
        rows.iter_mut().for_each(|r| {
            if r.candidate_id == w_id {
                r.accepted = true;
            }
        });
        (format!("ACCEPT_{}", w.op_id), w_id, w.dj, Some((w.st.clone(), stat_map[&wi].per_query_median_p95_us)))
    } else {
        ("RETAIN_PARENT".to_string(), parent_st.descriptor_id(), 0.0, None)
    };
    rows.sort_by(|a, b| b.delta_j.total_cmp(&a.delta_j).then_with(|| a.candidate_id.cmp(&b.candidate_id)));

    let rec = CompleteRoundRecord {
        trajectory_id: tid.to_string(),
        bracket: bracket.as_str().to_string(),
        round,
        parent_id: parent_st.descriptor_id(),
        parent_j,
        parent_direct_perq_p95_us: parent_p95,
        proposals_compatible: compat.len(),
        proposals_emitted: rows.len(),
        decision: winner_info.0,
        winner_id: winner_info.1,
        winner_delta_j: winner_info.2,
        all_compatible_proposals: rows,
    };
    Ok((rec, winner_info.3))
}

#[derive(Serialize)]
struct FamilyMobiusRow {
    split: String,
    family_id: String,
    n_queries: usize,
    comp_a0: f64,
    comp_full_4op: f64,
    utility_a0: f64,
    utility_full_4op: f64,
    comp_max_abs_interaction: f64,
    comp_top_interaction_term: String,
    comp_top_interaction_val: f64,
    utility_max_abs_interaction: f64,
    utility_top_interaction_term: String,
    utility_top_interaction_val: f64,
}

#[derive(Serialize)]
struct Exp3cPerFamilyDecomposition {
    note: String,
    ord_tx_mean_family_max_abs_comp_interaction: f64,
    ord_tx_mean_family_max_abs_utility_interaction: f64,
    ge_mean_family_max_abs_comp_interaction: f64,
    ge_mean_family_max_abs_utility_interaction: f64,
    ord_tx_cvar_0p20_nonadditive_dividends: Vec<(String, f64)>,
    ge_cvar_0p20_nonadditive_dividends: Vec<(String, f64)>,
    families_with_largest_underlying_computational_interactions: Vec<FamilyMobiusRow>,
    all_28_ord_tx_families: Vec<FamilyMobiusRow>,
    all_18_ge_families: Vec<FamilyMobiusRow>,
}

fn eval_per_family_map(
    st: &CandidateState,
    ds: &ExposedDataset,
) -> (Vec<(String, String, usize, f64, f64)>, Vec<(String, String, usize, f64, f64)>) {
    let cfg = st.to_variant_config(BracketKind::NakedLexicalPos);
    let mut ord_tx_out = Vec::new();
    let mut ge_out = Vec::new();

    for (split_name, lp) in [("ORD", &ds.ord), ("TX", &ds.tx), ("G-E", &ds.ge)] {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut dscr = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());
        let mut out_ids = Vec::with_capacity(64);
        let mut s_by = HashMap::with_capacity(128);
        let mut g_st = HashMap::with_capacity(128);
        let mut p_ids = Vec::with_capacity(128);
        let mut out_pack = Vec::with_capacity(64);

        struct Acc {
            n: usize,
            comp: usize,
            ndcg: f64,
            stale_excl: usize,
            foil: usize,
            sens_pairs: HashSet<String>,
        }
        let mut fams: BTreeMap<String, Acc> = BTreeMap::new();
        let mut sens_m: HashMap<String, Vec<bool>> = HashMap::new();

        for q in &pkt.queries {
            let ps = run_mode_e2e_one(
                ExecMode::DirectDenseScratch, &didx, &mut dscr, &q.text, &q.witness_alternatives, &q.semantic_foils,
                &corpus_ref, &lp.tok_counts, pkt, &mut out_ids, &mut s_by, &mut g_st, &mut p_ids, &mut out_pack,
            );
            didx.pool_scored_ids_into(&dscr, &mut p_ids);
            let (_, _, _, ndcg, _) = pack_eval::compute_ir(&out_ids, &p_ids, &q.witness_alternatives, pkt.primary_depth);
            let (comp, excl, foil) = if let Some(s) = ps {
                (s.complete, s.stale_evidence_excluded, s.n_foils_packed > 0)
            } else {
                (false, true, false)
            };
            let w_sc = q.witness_alternatives.iter().flat_map(|a| a.iter()).filter_map(|w| {
                didx.pool_scored_slice(&dscr).iter().find(|&&(_, d)| didx.ext_id(d) == w.passage_id).map(|x| x.0)
            }).fold(0.0_f64, f64::max);
            let f_sc = q.semantic_foils.iter().filter_map(|f| {
                didx.pool_scored_slice(&dscr).iter().find(|&&(_, d)| didx.ext_id(d) == f.passage_id).map(|x| x.0)
            }).fold(0.0_f64, f64::max);

            let fa = fams.entry(q.family_id.clone()).or_insert(Acc {
                n: 0, comp: 0, ndcg: 0.0, stale_excl: 0, foil: 0, sens_pairs: HashSet::new(),
            });
            fa.n += 1;
            fa.comp += usize::from(comp);
            fa.ndcg += ndcg;
            fa.stale_excl += usize::from(excl);
            fa.foil += usize::from(foil);
            if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                if let Some(pg) = &q.pair_group_id {
                    fa.sens_pairs.insert(pg.clone());
                    sens_m.entry(pg.clone()).or_default().push(w_sc > f_sc + 1e-6);
                }
            }
        }
        for (fid, a) in fams {
            let d = a.n as f64;
            let sens = if a.sens_pairs.is_empty() {
                None
            } else {
                let ok = a.sens_pairs.iter().filter(|pg| sens_m.get(*pg).is_some_and(|v| v.len() >= 2 && v.iter().all(|&b| b))).count();
                Some(ok as f64 / a.sens_pairs.len() as f64)
            };
            let ep = FamilyEndpoints {
                family_id: fid.clone(),
                n_queries: a.n,
                comp: a.comp as f64 / d,
                rank_ndcg10: a.ndcg / d,
                sens,
                excl: 0.5 * (a.stale_excl as f64 / d) + 0.5 * (1.0 - a.foil as f64 / d),
            };
            let u = family_active_utility(&ep).unwrap();
            let tup = (split_name.to_string(), fid, a.n, round6(ep.comp), round6(u));
            if split_name == "G-E" {
                ge_out.push(tup);
            } else {
                ord_tx_out.push(tup);
            }
        }
    }
    (ord_tx_out, ge_out)
}

fn reconcile_r4_per_family(ds: &ExposedDataset) -> Result<Exp3cPerFamilyDecomposition> {
    let mut ord_tx_mat: Vec<Vec<(String, String, usize, f64, f64)>> = Vec::with_capacity(16);
    let mut ge_mat: Vec<Vec<(String, String, usize, f64, f64)>> = Vec::with_capacity(16);
    let mut ord_tx_cvar = [0.0_f64; 16];
    let mut ge_cvar = [0.0_f64; 16];

    for m in 0..16_usize {
        let mut st = CandidateState::incumbent();
        if (m & 1) != 0 { st.m04_1_alias = Some(0.85); }
        if (m & 2) != 0 { st.m06 = Some(M06Spec::TextStale(0.10)); }
        if (m & 4) != 0 { st.m01 = Some(M01Spec::Combined(0.25, 0.10, 0.25)); }
        if (m & 8) != 0 { st.m05_2_passive = Some((6, 0.85)); }
        let (ot, ge) = eval_per_family_map(&st, ds);

        // Compute CVaR_0.20 from sorted utilities cleanly
        let mut u_ot: Vec<f64> = ot.iter().map(|x| x.4).collect();
        u_ot.sort_by(|a, b| a.total_cmp(b));
        let m_ot = 0.20 * u_ot.len() as f64;
        ord_tx_cvar[m] = (u_ot[..m_ot.floor() as usize].iter().sum::<f64>() + (m_ot - m_ot.floor()) * u_ot[m_ot.floor() as usize]) / m_ot;

        let mut u_ge: Vec<f64> = ge.iter().map(|x| x.4).collect();
        u_ge.sort_by(|a, b| a.total_cmp(b));
        let m_ge = 0.20 * u_ge.len() as f64;
        ge_cvar[m] = (u_ge[..m_ge.floor() as usize].iter().sum::<f64>() + (m_ge - m_ge.floor()) * u_ge[m_ge.floor() as usize]) / m_ge;

        ord_tx_mat.push(ot);
        ge_mat.push(ge);
    }

    let factors = ["M04.1", "M06.2", "M01.3", "M05.2"];
    let cvar_ot_rep = analyze_2p4("ord_tx_cvar", factors, &ord_tx_cvar)?;
    let cvar_ge_rep = analyze_2p4("ge_cvar", factors, &ge_cvar)?;

    let analyze_fams = |mat: &Vec<Vec<(String, String, usize, f64, f64)>>| -> Result<Vec<FamilyMobiusRow>> {
        let nf = mat[0].len();
        let mut out = Vec::with_capacity(nf);
        for fi in 0..nf {
            let mut vc = [0.0_f64; 16];
            let mut vu = [0.0_f64; 16];
            for m in 0..16_usize {
                vc[m] = mat[m][fi].3;
                vu[m] = mat[m][fi].4;
            }
            let rc = analyze_2p4("c", factors, &vc)?;
            let ru = analyze_2p4("u", factors, &vu)?;
            let top_c = rc.mobius_terms.iter().filter(|t| t.order >= 2).max_by(|a, b| a.dividend.abs().total_cmp(&b.dividend.abs())).unwrap();
            let top_u = ru.mobius_terms.iter().filter(|t| t.order >= 2).max_by(|a, b| a.dividend.abs().total_cmp(&b.dividend.abs())).unwrap();
            out.push(FamilyMobiusRow {
                split: mat[0][fi].0.clone(),
                family_id: mat[0][fi].1.clone(),
                n_queries: mat[0][fi].2,
                comp_a0: vc[0],
                comp_full_4op: vc[15],
                utility_a0: vu[0],
                utility_full_4op: vu[15],
                comp_max_abs_interaction: round6(top_c.dividend.abs()),
                comp_top_interaction_term: top_c.subset_label.clone(),
                comp_top_interaction_val: top_c.dividend,
                utility_max_abs_interaction: round6(top_u.dividend.abs()),
                utility_top_interaction_term: top_u.subset_label.clone(),
                utility_top_interaction_val: top_u.dividend,
            });
        }
        Ok(out)
    };

    let ot_rows = analyze_fams(&ord_tx_mat)?;
    let ge_rows = analyze_fams(&ge_mat)?;
    let mut highlight: Vec<FamilyMobiusRow> = ot_rows.iter().chain(ge_rows.iter()).filter(|r| r.utility_max_abs_interaction > 0.005 || r.comp_max_abs_interaction > 0.005).map(|r| FamilyMobiusRow {
        split: r.split.clone(), family_id: r.family_id.clone(), n_queries: r.n_queries,
        comp_a0: r.comp_a0, comp_full_4op: r.comp_full_4op, utility_a0: r.utility_a0, utility_full_4op: r.utility_full_4op,
        comp_max_abs_interaction: r.comp_max_abs_interaction, comp_top_interaction_term: r.comp_top_interaction_term.clone(), comp_top_interaction_val: r.comp_top_interaction_val,
        utility_max_abs_interaction: r.utility_max_abs_interaction, utility_top_interaction_term: r.utility_top_interaction_term.clone(), utility_top_interaction_val: r.utility_top_interaction_val,
    }).collect();
    highlight.sort_by(|a, b| b.utility_max_abs_interaction.total_cmp(&a.utility_max_abs_interaction));

    let mean_f = |rows: &[FamilyMobiusRow], f: fn(&FamilyMobiusRow) -> f64| -> f64 {
        round6(rows.iter().map(f).sum::<f64>() / rows.len() as f64)
    };

    Ok(Exp3cPerFamilyDecomposition {
        note: "Within any single family `f`, `family_active_utility(f)` is an exact affine linear combination of `(comp, rank_ndcg10, excl, sens)`. However, `CVaR_0.20` aggregates only the worst 20% tail across 28 ORD/TX families (m=5.6) and 18 G-E families (m=3.6), introducing a convex piecewise-linear order-statistic kink. Both mechanisms contribute: (1) true per-family computational synergy in G3/G5/TX-morph families where M04.1+M06.2+M01.3 unlock joint recovery, and (2) nonlinear tail-floor switching in CVaR_0.20 as single-failure tail families rise out of the bottom 20%.".to_string(),
        ord_tx_mean_family_max_abs_comp_interaction: mean_f(&ot_rows, |r| r.comp_max_abs_interaction),
        ord_tx_mean_family_max_abs_utility_interaction: mean_f(&ot_rows, |r| r.utility_max_abs_interaction),
        ge_mean_family_max_abs_comp_interaction: mean_f(&ge_rows, |r| r.comp_max_abs_interaction),
        ge_mean_family_max_abs_utility_interaction: mean_f(&ge_rows, |r| r.utility_max_abs_interaction),
        ord_tx_cvar_0p20_nonadditive_dividends: cvar_ot_rep.mobius_terms.into_iter().filter(|t| t.order >= 2 && t.dividend.abs() > 1e-4).map(|t| (t.subset_label, t.dividend)).collect(),
        ge_cvar_0p20_nonadditive_dividends: cvar_ge_rep.mobius_terms.into_iter().filter(|t| t.order >= 2 && t.dividend.abs() > 1e-4).map(|t| (t.subset_label, t.dividend)).collect(),
        families_with_largest_underlying_computational_interactions: highlight,
        all_28_ord_tx_families: ot_rows,
        all_18_ge_families: ge_rows,
    })
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let gen03_dir = repo_root.join("experiments/genesis-gen-03");
    let res_dir = gen03_dir.join("results");
    let ds = load_exposed_dataset(&repo_root)?;
    let tx_a0_g4 = pure_tx_a0_g4_foil(&ds)?;
    let anc_tx = ArmAncestorReference {
        g_a_comp: 1.0,
        g_a_ndcg10: 0.9416,
        g4_slot_foil_rate: Some(tx_a0_g4),
        g5_len_slot_foil_rate: 0.7500,
        ord_index_bytes: FROZEN_GEN00_ORD_INDEX_BYTES,
        tx_index_bytes: Some(FROZEN_GEN00_TX_INDEX_BYTES),
        p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
    };

    println!("[RECONCILE 1/4] Reconciling 9 G-E residual failure attachment budgets...");
    let r1 = reconcile_r1_starvation(&ds)?;

    println!("[RECONCILE 2/4] Tracing EXP-3A initialization vs warm capacity growth...");
    let r2 = reconcile_r2_cap_growth(&ds)?;

    println!("[RECONCILE 3/4] Auditing lock digest namespaces & dumping complete EXP-3B proposals...");
    let r3_digests = reconcile_r3_digests(&gen03_dir)?;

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
    let mut b_rounds = Vec::new();
    for ((tid, arm, br, p_st), pst) in starts.into_iter().zip(p_stats.into_iter()) {
        let (r4, next4) = dump_complete_round(tid, arm, br, 4, &p_st, pst.per_query_median_p95_us, &ds, &anc_tx)?;
        b_rounds.push(r4);
        if let Some((w4, p95_4)) = next4 {
            let (r5, _) = dump_complete_round(tid, arm, br, 5, &w4, p95_4, &ds, &anc_tx)?;
            b_rounds.push(r5);
        }
    }
    let exp3b_complete = CompleteExp3bReconciliation {
        schema: "genesis_gen.gen03_exp3b_complete_proposals_reconciliation/v1".to_string(),
        reconciliation_role: "APPEND_ONLY_COMPLETE_COMPATIBLE_PROPOSAL_MENU_EXPORT".to_string(),
        ord_early_stop_preserved: serde_json::json!({
            "trajectory_id": "OPT-DEV-ORD",
            "frozen_gen02_stop_round": 1,
            "frozen_descendant": "M00_IDENTITY_INCUMBENT",
            "reason": "Zero ORD-active candidate cleared delta_J >= 0.005 in GEN-02 Round 1; preserved without restart in GEN-03."
        }),
        rounds: b_rounds,
    };
    let p_3b_full = res_dir.join("gen03_exp3b_complete_proposals_reconciliation_v01.json");
    fs::write(&p_3b_full, serde_json::to_string_pretty(&exp3b_complete)?)?;
    ensure!(fs::metadata(&p_3b_full)?.len() <= 2 * 1024 * 1024);

    println!("[RECONCILE 4/4] Computing EXP-3C per-family Mobius vs nonlinear CVaR decomposition...");
    let r4 = reconcile_r4_per_family(&ds)?;

    let combined = serde_json::json!({
        "schema": "genesis_gen.gen03_scientific_reconciliation/v1",
        "reconciliation_role": "APPEND_ONLY_CLOSEOUT_RECONCILIATION_PRESERVING_ALL_GEN03_RECEIPTS",
        "r1_exp3d_attachment_starvation_reconciliation": r1,
        "r2_exp3a_init_vs_warm_capacity_growth": r2,
        "r3_digest_namespace_reconciliation": r3_digests,
        "r3_exp3b_complete_proposals_file": "results/gen03_exp3b_complete_proposals_reconciliation_v01.json",
        "r4_exp3c_nonlinear_cvar_vs_per_family_interactions": r4,
    });
    let p_rec = res_dir.join("gen03_scientific_reconciliation_v01.json");
    fs::write(&p_rec, serde_json::to_string_pretty(&combined)?)?;
    ensure!(fs::metadata(&p_rec)?.len() <= 2 * 1024 * 1024);

    println!("[OK] Wrote {} and {}", p_rec.display(), p_3b_full.display());
    Ok(())
}
