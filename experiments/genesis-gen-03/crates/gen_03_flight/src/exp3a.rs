//! EXP-3A Execution Equivalence:
//! 1) Bit-for-bit parity across all 488 exposed queries (`BaselineMaterialized` vs `DeadExtractionElim` vs `DirectDenseScratch` vs `Gen02Index`).
//! 2) Full-operation GlobalAlloc allocation accounting across warm 488 queries.
//! 3) Matched 11-sweep atomic E2E metrology under BOTH per-query interleaving and sweep-level interleaving.

use std::time::Instant;

use anyhow::{ensure, Result};
use hashbrown::HashMap;
use serde::Serialize;

use crate::alloc_audit::{with_alloc_audit, AllocStats};
use crate::containment::ABSOLUTE_P95_CEILING_US;
use crate::direct_runtime::{run_mode_e2e_one, DenseIndex, DenseScratch, ExecMode};
use crate::engine::{EngineScratch, Gen02Index, TemporalMode};
use crate::pack_eval::{pack_cost_normalized_density, pack_greedy, PassageRecord};
use crate::policy::{BracketKind, CandidateState, M01Spec, M06Spec};
use crate::shared::{pct_u64, round4, summarize_sweep_matrix, ExposedDataset, SweepDistStats};

#[derive(Clone, Debug, Serialize)]
pub struct Exp3aTargetReport {
    pub label: String,
    pub bracket: String,
    pub descriptor: String,
    pub mode: String,
    pub parity_488_exact: bool,
    pub full_op_alloc_488q: AllocStats,
    pub mean_alloc_calls_per_query: f64,
    pub mean_alloc_bytes_per_query: f64,
    pub dscratch_capacity_grew_count: usize,
    pub per_query_interleaved: SweepDistStats,
    pub sweep_level_interleaved: SweepDistStats,
    pub schedule_delta_perq_minus_sweep_p95_us: f64,
    pub passes_88p8_per_query: bool,
    pub passes_88p8_sweep_level: bool,
}

#[derive(Serialize)]
pub struct Exp3aReceipt {
    pub schema: String,
    pub experiment_id: String,
    pub status: String,
    pub exposed_queries_checked: usize,
    pub matched_dev_queries_timed: usize,
    pub sweeps: usize,
    pub ceiling_us: f64,
    pub all_488_parity_exact: bool,
    pub targets: Vec<Exp3aTargetReport>,
    pub decomposition_summary: Vec<ModeEffectRow>,
}

#[derive(Serialize)]
pub struct ModeEffectRow {
    pub label: String,
    pub baseline_perq_p95_us: f64,
    pub dead_elim_perq_p95_us: f64,
    pub direct_perq_p95_us: f64,
    pub direct_sweep_p95_us: f64,
    pub dead_elim_speedup_us: f64,
    pub direct_pack_additional_speedup_us: f64,
    pub total_repr_speedup_us: f64,
    pub baseline_allocs_per_q: f64,
    pub dead_elim_allocs_per_q: f64,
    pub direct_allocs_per_q: f64,
    pub passes_88p8_direct_perq: bool,
}

pub fn build_exp3a_roster() -> Vec<(String, BracketKind, CandidateState)> {
    let m01_gen = Some(M01Spec::Combined(0.25, 0.10, 0.25));
    let m01_pld = Some(M01Spec::Combined(0.25, 0.25, 0.25));
    let m01_pmeta = Some(M01Spec::Combined(0.25, 0.25, 0.50));
    let p_pld = CandidateState { m01: m01_pld.clone(), m04_1_alias: Some(0.85), m06: Some(M06Spec::TextStale(0.10)), ..Default::default() };
    let mut p_pld_m = p_pld.clone();
    p_pld_m.m05_2_passive = Some((6, 0.85));

    let p_gen = CandidateState { m01: m01_gen, m04_1_alias: Some(0.85), m06: Some(M06Spec::TextStale(0.10)), ..Default::default() };
    let mut p_gen_m = p_gen.clone();
    p_gen_m.m05_2_passive = Some((6, 0.85));

    let p_pmeta = CandidateState { m01: m01_pmeta, m04_1_alias: Some(0.85), m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)), ..Default::default() };
    let p_gmeta = CandidateState { m01: m01_pld, m04_1_alias: Some(0.85), m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)), ..Default::default() };
    let mut p_gmeta_m = p_gmeta.clone();
    p_gmeta_m.m05_2_passive = Some((6, 0.85));

    vec![
        ("A0_ANCHOR".to_string(), BracketKind::NakedLexicalPos, CandidateState::incumbent()),
        ("POOLED_PRIMARY_PARENT".to_string(), BracketKind::NakedLexicalPos, p_pld),
        ("POOLED_PRIMARY_M05.2_w6_b0p85".to_string(), BracketKind::NakedLexicalPos, p_pld_m),
        ("GEN_PRIMARY_PARENT".to_string(), BracketKind::NakedLexicalPos, p_gen),
        ("GEN_PRIMARY_M05.2_w6_b0p85".to_string(), BracketKind::NakedLexicalPos, p_gen_m),
        ("POOLED_META_PARENT".to_string(), BracketKind::ObservabilityBoundaryMeta, p_pmeta),
        ("GEN_META_PARENT".to_string(), BracketKind::ObservabilityBoundaryMeta, p_gmeta),
        ("GEN_META_M05.2_w6_b0p85".to_string(), BracketKind::ObservabilityBoundaryMeta, p_gmeta_m),
    ]
}

pub fn run_exp3a(ds: &ExposedDataset) -> Result<Exp3aReceipt> {
    let roster = build_exp3a_roster();
    let modes = [ExecMode::BaselineMaterialized, ExecMode::DeadExtractionElim, ExecMode::DirectDenseScratch];
    let n_slots = roster.len() * modes.len();

    let mut parity_ok = vec![true; n_slots];
    let mut dscratch_grew = vec![0_usize; n_slots];
    let mut alloc_totals = vec![AllocStats::default(); n_slots];

    let n_dev = ds.ord.packet.queries.len() + ds.tx.packet.queries.len();
    let mut perq_ns: Vec<Vec<Vec<u64>>> = vec![vec![Vec::with_capacity(n_dev); 11]; n_slots];
    let mut sweep_ns: Vec<Vec<Vec<u64>>> = vec![vec![Vec::with_capacity(n_dev); 11]; n_slots];

    // 1. Parity across ALL 488 exposed queries + full-operation GlobalAlloc audit
    println!("[EXP-3A 1/3] Checking 488/488 exact parity & complete-operation heap allocs across {} (target,mode) slots...", n_slots);
    for lp in ds.all_splits() {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();

        for (ti, (lbl, br, st)) in roster.iter().enumerate() {
            let cfg = st.to_variant_config(*br);
            let pidx = Gen02Index::build(&pkt.passages, pkt.multi_field, cfg.clone());
            let mut pscratch = EngineScratch::with_capacity(pkt.passages.len(), cfg.m05_passive_max_window.is_some());
            let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());

            // Precompute exact reference outcome per query once
            let mut ref_outcomes = Vec::with_capacity(pkt.queries.len());
            for q in &pkt.queries {
                let pr = pidx.search(&q.text, pkt.primary_depth, &mut pscratch).ok();
                let pk = pr.map(|res| {
                    let pack = if let (Some(a), Some(b)) = (cfg.m01_pack_alpha, cfg.m01_pack_beta) {
                        pack_cost_normalized_density(
                            &res.menu_ids, &res.scores_by_id, &res.group_strengths,
                            &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts,
                            pkt.item_budget, pkt.byte_budget, pkt.token_budget, a, b,
                        )
                    } else {
                        pack_greedy(&res.menu_ids, &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt.item_budget, pkt.byte_budget, pkt.token_budget)
                    };
                    (res.menu_ids, pack)
                });
                ref_outcomes.push(pk);
            }

            for (mi, &mode) in modes.iter().enumerate() {
                let si = ti * modes.len() + mi;
                let mut dscratch = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());
                let mut out_ids = Vec::with_capacity(64);
                let mut scores_by_id = HashMap::with_capacity(128);
                let mut group_strengths = HashMap::with_capacity(128);
                let mut pool_ids = Vec::with_capacity(128);
                let mut out_packed = Vec::with_capacity(64);

                // Warmup first query so container initialization doesn't count against warm ops
                if let Some(q0) = pkt.queries.first() {
                    let _ = run_mode_e2e_one(
                        mode, &didx, &mut dscratch, &q0.text, &q0.witness_alternatives, &q0.semantic_foils,
                        &corpus_ref, &lp.tok_counts, pkt, &mut out_ids, &mut scores_by_id, &mut group_strengths, &mut pool_ids, &mut out_packed,
                    );
                }
                let snap0 = dscratch.alloc_snapshot();

                for (qi, q) in pkt.queries.iter().enumerate() {
                    let (res_opt, st_alloc) = with_alloc_audit(|| {
                        run_mode_e2e_one(
                            mode, &didx, &mut dscratch, &q.text, &q.witness_alternatives, &q.semantic_foils,
                            &corpus_ref, &lp.tok_counts, pkt, &mut out_ids, &mut scores_by_id, &mut group_strengths, &mut pool_ids, &mut out_packed,
                        )
                    });
                    alloc_totals[si].alloc_calls += st_alloc.alloc_calls;
                    alloc_totals[si].realloc_calls += st_alloc.realloc_calls;
                    alloc_totals[si].dealloc_calls += st_alloc.dealloc_calls;
                    alloc_totals[si].allocated_bytes += st_alloc.allocated_bytes;

                    if dscratch.alloc_snapshot() != snap0 {
                        dscratch_grew[si] += 1;
                    }

                    match (&res_opt, &ref_outcomes[qi]) {
                        (Some(got), Some((ref_menu, ref_pack))) => {
                            let eq = &out_ids == ref_menu
                                && &out_packed == &ref_pack.packed_text
                                && got.used_bytes == ref_pack.used_bytes
                                && got.used_tokens == ref_pack.used_tokens
                                && got.complete == ref_pack.complete
                                && got.n_foils_packed == ref_pack.n_foils_packed
                                && got.n_stale_packed == ref_pack.n_stale_packed;
                            if !eq {
                                parity_ok[si] = false;
                                anyhow::bail!("PARITY_FAIL {lbl} {} {} q={}", mode.as_str(), lp.split_label, q.query_id);
                            }
                        }
                        (None, None) => {}
                        _ => anyhow::bail!("ADMISSION_MISMATCH {lbl} {} q={}", mode.as_str(), q.query_id),
                    }
                }
            }
        }
    }

    // 2 & 3. Dual 11-sweep matched metrology (Per-query interleaved vs Sweep-level interleaved) over 272 ORD U TX queries
    println!("[EXP-3A 2/3] Running dual 11-sweep metrology (per-query vs sweep-level interleaving) across {n_slots} slots x {n_dev} queries...");
    for lp in [&ds.ord, &ds.tx] {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let mut didxs = Vec::with_capacity(n_slots);
        let mut dscratches = Vec::with_capacity(n_slots);
        let mut slot_modes = Vec::with_capacity(n_slots);

        for (_, br, st) in &roster {
            let cfg = st.to_variant_config(*br);
            for &m in &modes {
                let di = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
                let ds = DenseScratch::with_capacity(pkt.passages.len(), di.n_rev_groups());
                didxs.push(di);
                dscratches.push(ds);
                slot_modes.push(m);
            }
        }
        let mut out_ids = Vec::with_capacity(64);
        let mut scores_by_id = HashMap::with_capacity(128);
        let mut group_strengths = HashMap::with_capacity(128);
        let mut pool_ids = Vec::with_capacity(128);
        let mut out_packed = Vec::with_capacity(64);

        // Schedule A: Per-query cyclic interleaving
        for sw in 0..12_usize {
            let meas = sw >= 1;
            let swi = sw.saturating_sub(1);
            for (qi, q) in pkt.queries.iter().enumerate() {
                for rot in 0..n_slots {
                    let si = (sw + qi + rot) % n_slots;
                    let t0 = Instant::now();
                    let _ = run_mode_e2e_one(
                        slot_modes[si], &didxs[si], &mut dscratches[si], &q.text, &q.witness_alternatives,
                        &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt,
                        &mut out_ids, &mut scores_by_id, &mut group_strengths, &mut pool_ids, &mut out_packed,
                    );
                    let el = t0.elapsed().as_nanos() as u64;
                    if meas { perq_ns[si][swi].push(el); }
                }
            }
        }

        // Schedule B: Sweep-level interleaving (full 272q batch per config per sweep, rotated order across sweeps)
        for sw in 0..12_usize {
            let meas = sw >= 1;
            let swi = sw.saturating_sub(1);
            for rot in 0..n_slots {
                let si = (sw + rot) % n_slots;
                for q in &pkt.queries {
                    let t0 = Instant::now();
                    let _ = run_mode_e2e_one(
                        slot_modes[si], &didxs[si], &mut dscratches[si], &q.text, &q.witness_alternatives,
                        &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt,
                        &mut out_ids, &mut scores_by_id, &mut group_strengths, &mut pool_ids, &mut out_packed,
                    );
                    let el = t0.elapsed().as_nanos() as u64;
                    if meas { sweep_ns[si][swi].push(el); }
                }
            }
        }
    }

    let n488 = ds.total_exposed_queries() as f64;
    let mut targets = Vec::with_capacity(n_slots);
    let mut decomp = Vec::with_capacity(roster.len());

    for (ti, (lbl, br, st)) in roster.iter().enumerate() {
        let mut p95_perq_m = [0.0_f64; 3];
        let mut allocs_m = [0.0_f64; 3];
        let mut dir_sw_p95 = 0.0_f64;

        for (mi, &mode) in modes.iter().enumerate() {
            let si = ti * modes.len() + mi;
            let pq = summarize_sweep_matrix(&perq_ns[si])?;
            let sw = summarize_sweep_matrix(&sweep_ns[si])?;
            let ac_per_q = round4((alloc_totals[si].alloc_calls + alloc_totals[si].realloc_calls) as f64 / n488);
            p95_perq_m[mi] = pq.per_query_median_p95_us;
            allocs_m[mi] = ac_per_q;
            if mi == 2 { dir_sw_p95 = sw.per_query_median_p95_us; }

            let _ = pct_u64(&[1, 2], 0.5);
            targets.push(Exp3aTargetReport {
                label: lbl.clone(),
                bracket: br.as_str().to_string(),
                descriptor: st.descriptor_id(),
                mode: mode.as_str().to_string(),
                parity_488_exact: parity_ok[si],
                full_op_alloc_488q: alloc_totals[si],
                mean_alloc_calls_per_query: ac_per_q,
                mean_alloc_bytes_per_query: round4(alloc_totals[si].allocated_bytes as f64 / n488),
                dscratch_capacity_grew_count: dscratch_grew[si],
                passes_88p8_per_query: pq.per_query_median_p95_us <= ABSOLUTE_P95_CEILING_US + 1e-9,
                passes_88p8_sweep_level: sw.per_query_median_p95_us <= ABSOLUTE_P95_CEILING_US + 1e-9,
                schedule_delta_perq_minus_sweep_p95_us: round4(pq.per_query_median_p95_us - sw.per_query_median_p95_us),
                per_query_interleaved: pq,
                sweep_level_interleaved: sw,
            });
        }
        decomp.push(ModeEffectRow {
            label: lbl.clone(),
            baseline_perq_p95_us: p95_perq_m[0],
            dead_elim_perq_p95_us: p95_perq_m[1],
            direct_perq_p95_us: p95_perq_m[2],
            direct_sweep_p95_us: dir_sw_p95,
            dead_elim_speedup_us: round4(p95_perq_m[0] - p95_perq_m[1]),
            direct_pack_additional_speedup_us: round4(p95_perq_m[1] - p95_perq_m[2]),
            total_repr_speedup_us: round4(p95_perq_m[0] - p95_perq_m[2]),
            baseline_allocs_per_q: allocs_m[0],
            dead_elim_allocs_per_q: allocs_m[1],
            direct_allocs_per_q: allocs_m[2],
            passes_88p8_direct_perq: p95_perq_m[2] <= ABSOLUTE_P95_CEILING_US + 1e-9,
        });
    }

    ensure!(parity_ok.iter().all(|&b| b));
    Ok(Exp3aReceipt {
        schema: "genesis_gen.gen03_exp3a_execution_equivalence/v1".to_string(),
        experiment_id: "EXP-3A".to_string(),
        status: "COMPLETE".to_string(),
        exposed_queries_checked: ds.total_exposed_queries(),
        matched_dev_queries_timed: n_dev,
        sweeps: 11,
        ceiling_us: ABSOLUTE_P95_CEILING_US,
        all_488_parity_exact: true,
        targets,
        decomposition_summary: decomp,
    })
}
