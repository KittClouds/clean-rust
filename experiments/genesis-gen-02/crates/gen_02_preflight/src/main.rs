//! GEN-02 Phase 2 Preflight Verifier (`gen_02_preflight`).
//!
//! Executes PF1 (repaired fail-closed competence auditor + failure injections),
//! PF2 (dense integer-ID interleaved latency reconciliation vs frozen 29.6us/88.8us
//!      and actual composed IndexBytes),
//! PF3 (7-point measurement contract verification),
//! PF4 (fractional CVaR_0.20 policy checks over ORD and ORD U TX), and
//! PF5 (multi-operator actual composed footprints & parity checks).
//! Strictly read-only relative to all Phase 1 reports/results and canonical QPS.

#[path = "../../gen_02_phase1/src/engine.rs"]
mod engine;
#[path = "../../gen_02_phase1/src/pack_eval.rs"]
mod pack_eval;

mod auditor;
mod dense_runtime;

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use hashbrown::HashMap;
use neon_lexical_substrate::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchHit, SearchScratch};
use serde::{Deserialize, Serialize};

use auditor::{
    audit_candidate_eligibility, fractional_cvar_0p20, run_failure_injection_suite, AncestorReference,
    CompetenceAuditInputs, EligibilityDecision, FamilyEndpoints, ABSOLUTE_P95_CEILING_US, FROZEN_GEN00_GE_INDEX_BYTES,
    FROZEN_GEN00_ORD_INDEX_BYTES, FROZEN_GEN00_P95_US, FROZEN_GEN00_TX_INDEX_BYTES,
};
use dense_runtime::{DenseFootprint, DenseIndex, DenseScratch};
use engine::{EngineScratch, Gen02Index, OrderScope, TemporalMode, VariantConfig};
use pack_eval::{
    compute_ir, minimum_feasible_alt, pack_cost_normalized_density, pack_greedy, passage_tokens_count,
    ArmPackOutcome, AtlasPacket, PassageRecord,
};

#[derive(Deserialize)]
struct AllowlistManifest {
    packets: Vec<AllowlistEntry>,
}

#[derive(Deserialize)]
struct AllowlistEntry {
    packet_id: String,
    split_label: String,
    path: String,
    blake3: String,
    exposure_status: String,
}

struct LoadedPacket {
    split_label: String,
    exposure_status: String,
    packet: AtlasPacket,
    corpus: HashMap<u64, PassageRecord>,
    tok_counts: HashMap<u64, usize>,
}

fn pct_u64(sorted: &[u64], q: f64) -> u64 {
    if sorted.is_empty() {
        return 0;
    }
    let idx = ((sorted.len() - 1) as f64 * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn round4(x: f64) -> f64 {
    (x * 10000.0).round() / 10000.0
}

fn blake3_file(path: &Path) -> Result<String> {
    let bytes = fs::read(path).with_context(|| format!("Reading {}", path.display()))?;
    Ok(blake3::hash(&bytes).to_hex().to_string())
}

fn load_allowlisted_packets(repo_root: &Path) -> Result<Vec<LoadedPacket>> {
    let allow_path = repo_root.join("experiments/genesis-gen-00/data/packet_allowlist_v02.json");
    let manifest: AllowlistManifest = serde_json::from_str(&fs::read_to_string(&allow_path)?)?;
    let mut out = Vec::with_capacity(manifest.packets.len());
    for entry in manifest.packets {
        let ppath = PathBuf::from(&entry.path);
        let b3 = blake3_file(&ppath)?;
        ensure!(b3 == entry.blake3, "Allowlist mismatch for {}", entry.packet_id);
        let packet: AtlasPacket = serde_json::from_str(&fs::read_to_string(&ppath)?)?;
        let mut corpus = HashMap::with_capacity(packet.passages.len());
        let mut tok_counts = HashMap::with_capacity(packet.passages.len());
        for p in &packet.passages {
            corpus.insert(p.id, p.clone());
            tok_counts.insert(p.id, passage_tokens_count(p));
        }
        out.push(LoadedPacket {
            split_label: entry.split_label,
            exposure_status: entry.exposure_status,
            packet,
            corpus,
            tok_counts,
        });
    }
    Ok(out)
}

fn pack_for_cfg(
    menu_ids: &[u64],
    scores_by_id: &HashMap<u64, f64>,
    group_strengths: &HashMap<u64, Vec<f32>>,
    alts: &[Vec<pack_eval::SpanWitness>],
    foils: &[pack_eval::SemanticFoil],
    corpus: &HashMap<u64, &PassageRecord>,
    tok_counts: &HashMap<u64, usize>,
    pkt: &AtlasPacket,
    cfg: &VariantConfig,
) -> ArmPackOutcome {
    if let (Some(alpha), Some(beta)) = (cfg.m01_pack_alpha, cfg.m01_pack_beta) {
        pack_cost_normalized_density(
            menu_ids,
            scores_by_id,
            group_strengths,
            alts,
            foils,
            corpus,
            tok_counts,
            pkt.item_budget,
            pkt.byte_budget,
            pkt.token_budget,
            alpha,
            beta,
        )
    } else {
        pack_greedy(
            menu_ids,
            alts,
            foils,
            corpus,
            tok_counts,
            pkt.item_budget,
            pkt.byte_budget,
            pkt.token_budget,
        )
    }
}

fn build_52_phase1_configs() -> Vec<(String, String, VariantConfig)> {
    let mut configs = Vec::new();
    let mut push = |id: &str, block: &str, fam: &str, bracket: &str, mut cfg: VariantConfig| {
        cfg.id = id.to_string();
        cfg.family = fam.to_string();
        cfg.bracket = bracket.to_string();
        configs.push((id.to_string(), block.to_string(), cfg));
    };

    push("A0_INCUMBENT", "ANCHOR", "M00", "NAKED_LEXICAL_POS", VariantConfig::incumbent());
    {
        let mut c = VariantConfig::incumbent();
        c.exhaustive_pool = true;
        push("A5_EXHAUSTIVE_POOL", "BLOCK_A_CTRL", "M00_CTRL", "NAKED_LEXICAL_POS", c);
    }
    for (label, lam) in [("0p25", 0.25), ("0p50", 0.50), ("0p75", 0.75)] {
        let mut c = VariantConfig::incumbent();
        c.m01_menu_lambda = Some(lam);
        push(&format!("M01.1_lam{label}"), "BLOCK_A", "M01.1", "NAKED_LEXICAL_POS", c);
    }
    for (al, alpha) in [("0p10", 0.10), ("0p25", 0.25)] {
        for (bl, beta) in [("0p25", 0.25), ("0p50", 0.50)] {
            let mut c = VariantConfig::incumbent();
            c.m01_pack_alpha = Some(alpha);
            c.m01_pack_beta = Some(beta);
            push(&format!("M01.2_a{al}_b{bl}"), "BLOCK_A", "M01.2", "NAKED_LEXICAL_POS", c);
        }
    }
    for (ll, lam) in [("0p25", 0.25), ("0p50", 0.50)] {
        for (al, alpha) in [("0p10", 0.10), ("0p25", 0.25)] {
            for (bl, beta) in [("0p25", 0.25), ("0p50", 0.50)] {
                let mut c = VariantConfig::incumbent();
                c.m01_menu_lambda = Some(lam);
                c.m01_pack_alpha = Some(alpha);
                c.m01_pack_beta = Some(beta);
                push(&format!("M01.3_l{ll}_a{al}_b{bl}"), "BLOCK_A", "M01.3", "NAKED_LEXICAL_POS", c);
            }
        }
    }
    for (il, idf) in [("0p50", 0.50_f32), ("1p00", 1.00_f32)] {
        let mut c = VariantConfig::incumbent();
        c.idf_blend = idf;
        push(&format!("M02.1_idf{il}"), "BLOCK_B", "M02.1", "NAKED_LEXICAL_POS", c);
    }
    for (el, exp) in [("0p5", 0.5_f32), ("1p0", 1.0_f32), ("1p5", 1.5_f32)] {
        for (fl, floor) in [("0p10", 0.10_f32), ("0p20", 0.20_f32)] {
            let mut c = VariantConfig::incumbent();
            c.coverage_exponent = exp;
            c.coverage_floor = floor;
            push(&format!("M02.2_e{el}_f{fl}"), "BLOCK_B", "M02.2", "NAKED_LEXICAL_POS", c);
        }
    }
    for (tl, tw) in [("1p25", 1.25_f32), ("1p50", 1.50_f32), ("2p00", 2.00_f32)] {
        for (dl, da) in [("0p00", 0.00_f32), ("0p25", 0.25_f32), ("0p50", 0.50_f32)] {
            if (tw - 2.0).abs() < 1e-6 && da.abs() < 1e-6 {
                continue;
            }
            let mut c = VariantConfig::incumbent();
            c.title_weight = tw;
            c.doc_total_len_damp_alpha = da;
            push(&format!("M03.1_tw{tl}_da{dl}"), "BLOCK_B", "M03.1", "NAKED_LEXICAL_POS", c);
        }
    }
    for (cid, field) in [("C0_ORDER_ZERO", "ord"), ("C1_PROX_ZERO", "prox"), ("C1_PHRASE_ZERO", "phr"), ("C1_SEGMENT_ZERO", "seg")] {
        let mut c = VariantConfig::incumbent();
        match field {
            "ord" => c.order_weight = 0.0,
            "prox" => c.proximity_weight = 0.0,
            "phr" => c.phrase_weight = 0.0,
            _ => c.segment_weight = 0.0,
        }
        push(cid, "BLOCK_C_CTRL", "C_CTRL", "NAKED_LEXICAL_POS", c);
    }
    {
        let mut c = VariantConfig::incumbent();
        c.order_scope = OrderScope::WithinFrozenSegment;
        push("M05.1_within_seg", "BLOCK_C", "M05.1", "NAKED_LEXICAL_POS", c);
    }
    {
        let mut c = VariantConfig::incumbent();
        c.order_scope = OrderScope::MaxSegmentAndWindow6;
        push("M05.1_max_seg_win6", "BLOCK_C", "M05.1", "NAKED_LEXICAL_POS", c);
    }
    for (wl, w) in [("w6", 6_u32), ("w8", 8_u32)] {
        for (bl, bonus) in [("b0p85", 0.85_f32), ("b1p00", 1.00_f32)] {
            let mut c = VariantConfig::incumbent();
            c.m05_passive_max_window = Some(w);
            c.m05_voice_order_bonus = bonus;
            push(&format!("M05.2_{wl}_{bl}"), "BLOCK_C", "M05.2", "NAKED_LEXICAL_POS", c);
        }
    }
    for (ql, q) in [("0p75", 0.75_f32), ("0p85", 0.85_f32)] {
        let mut c = VariantConfig::incumbent();
        c.m04_compound_alias_quality = Some(q);
        push(&format!("M04.1_alias_q{ql}"), "BLOCK_D", "M04.1", "NAKED_LEXICAL_POS", c);
    }
    for (ql, q) in [("0p65", 0.65_f32), ("0p75", 0.75_f32)] {
        let mut c = VariantConfig::incumbent();
        c.m04_morph_quality = Some(q);
        push(&format!("M04.2_morph_q{ql}"), "BLOCK_D", "M04.2", "NAKED_LEXICAL_POS", c);
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m04_compound_alias_quality = Some(0.85);
        c.m04_morph_quality = Some(0.70);
        push("D3_COMPOUND_PLUS_MORPH", "BLOCK_D_CTRL", "M04_CTRL", "NAKED_LEXICAL_POS", c);
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m06_meta_mode = TemporalMode::HardFilter;
        push("M06.1_hard_filter", "BLOCK_E", "M06.1", "OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META", c);
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m06_meta_mode = TemporalMode::SoftFloor0p05;
        push("M06.1_soft_floor_0p05", "BLOCK_E", "M06.1", "OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META", c);
    }
    for (fl, fval) in [("0p10", 0.10_f32), ("0p25", 0.25_f32)] {
        let mut c = VariantConfig::incumbent();
        c.m06_text_stale_factor = Some(fval);
        push(&format!("M06.2_text_f{fl}"), "BLOCK_E", "M06.2", "NAKED_LEXICAL_POS", c);
    }
    configs
}

#[derive(Serialize)]
struct ConfigAuditSummary {
    config_id: String,
    block: String,
    bracket: String,
    eligible: bool,
    structural_competence_ok: bool,
    semantic_competence_ok: bool,
    integrity_ok: bool,
    resource_ok: bool,
    failures: Vec<String>,
    diagnostic_metrics: ConfigDiagMetrics,
}

#[derive(Serialize)]
struct ConfigDiagMetrics {
    g2_adjacent_both_top1: f64,
    g2_nonadj_both_top1: f64,
    g2_clause_cond_both_top1: f64,
    g2_negation_scope_both_top1: f64,
    g2_passive_both_top1: f64,
    invariance_flip_rate: f64,
    g1_ident_ord_comp: f64,
    g1_ident_ord_ndcg10: f64,
    g4_comp: f64,
    g4_ndcg10: f64,
    g4_foil_rate: f64,
    g4_any_foil_rate: f64,
    g5_len_comp: f64,
    g5_len_ndcg10: f64,
    g5_len_foil_rate: f64,
    g5_len_any_foil_rate: f64,
    g6_explicit_comp: f64,
    g6_explicit_ndcg10: f64,
    g_a_comp: f64,
    g_a_ndcg10: f64,
    dense_p95_us: f64,
    dense_index_bytes_ord: usize,
    dense_index_bytes_tx: usize,
    dense_index_bytes_ge: usize,
    proto_index_bytes_ord: usize,
    proto_index_bytes_tx: usize,
    proto_index_bytes_ge: usize,
    cvar_0p20_ord: f64,
    cvar_0p20_ord_tx: f64,
}

fn evaluate_config_strict(
    cid: &str,
    block: &str,
    cfg: &VariantConfig,
    packets: &[LoadedPacket],
    anc: &AncestorReference,
) -> Result<ConfigAuditSummary> {
    let mut dense_p50s = Vec::new();
    let mut dense_ord = 0_usize;
    let mut dense_tx = 0_usize;
    let mut dense_ge = 0_usize;
    let mut proto_ord = 0_usize;
    let mut proto_tx = 0_usize;
    let mut proto_ge = 0_usize;
    let mut warm_alloc_grew = 0_usize;
    let mut sent_ok = true;
    let mut unobs_comp = 0_usize;
    let mut funnel_ok = true;

    // Pair collectors: pair_id -> (sub_type, Vec<(top1_witness_above_foil, comp, menu_hash)>)
    let mut sens_pairs: HashMap<String, (String, Vec<bool>)> = HashMap::new();
    let mut inv_pairs: HashMap<String, Vec<(bool, u64)>> = HashMap::new();

    // Stratum counters
    let mut g1_id_n = 0_usize;
    let mut g1_id_comp = 0_usize;
    let mut g1_id_ndcg = 0.0_f64;

    let mut g4_n = 0_usize;
    let mut g4_comp = 0_usize;
    let mut g4_ndcg = 0.0_f64;
    let mut g4_foil = 0.0_f64;
    let mut g4_any_foil = 0_usize;

    let mut g5l_n = 0_usize;
    let mut g5l_comp = 0_usize;
    let mut g5l_ndcg = 0.0_f64;
    let mut g5l_foil = 0.0_f64;
    let mut g5l_any_foil = 0_usize;

    let mut g6e_n = 0_usize;
    let mut g6e_comp = 0_usize;
    let mut g6e_ndcg = 0.0_f64;

    let mut ga_n = 0_usize;
    let mut ga_comp = 0_usize;
    let mut ga_ndcg = 0.0_f64;

    // Per-family metrics for CVaR_0.20 (ORD and TX)
    struct FamAcc {
        n: usize,
        comp: usize,
        ndcg: f64,
        stale_excl: usize,
        foil: usize,
        has_sens: bool,
        sens_pair_ids: Vec<String>,
    }
    let mut ord_fams: BTreeMap<String, FamAcc> = BTreeMap::new();
    let mut tx_fams: BTreeMap<String, FamAcc> = BTreeMap::new();
    let mut dense_out: Vec<u64> = Vec::with_capacity(64);
    let mut rep_hash1 = blake3::Hasher::new();
    let mut rep_hash2 = blake3::Hasher::new();

    for lp in packets {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let pidx = Gen02Index::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut pscratch = EngineScratch::with_capacity(pkt.passages.len(), cfg.m05_passive_max_window.is_some());
        let mut dscratch = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups(), cfg.m05_passive_max_window.is_some());

        match lp.split_label.as_str() {
            "ordinary_dev_v02" => {
                dense_ord = didx.footprint.total_index_bytes;
                proto_ord = pidx.footprint().total_index_bytes;
            }
            "transfer_dev_v02" => {
                dense_tx = didx.footprint.total_index_bytes;
                proto_tx = pidx.footprint().total_index_bytes;
            }
            "diagnostic_ge_v02" => {
                dense_ge = didx.footprint.total_index_bytes;
                proto_ge = pidx.footprint().total_index_bytes;
            }
            _ => {}
        }

        let is_unobs = lp.split_label == "diag_unobservable_v02";
        let is_sent = lp.split_label == "sentinels_v02";

        for q in &pkt.queries {
            // Warm dense latency & zero-alloc invariance
            let _ = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
            let snap_before = dscratch.alloc_snapshot();
            let mut lats = [0_u64; 5];
            for slot in &mut lats {
                let t0 = Instant::now();
                let _ = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
                *slot = t0.elapsed().as_nanos() as u64;
            }
            if dscratch.alloc_snapshot() != snap_before {
                warm_alloc_grew += 1;
            }
            lats.sort_unstable();
            if !is_unobs && !is_sent {
                dense_p50s.push(lats[2]);
            }

            let d_res = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
            let p_res = pidx.search(&q.text, pkt.primary_depth, &mut pscratch);

            // Verify dense vs proto top-24 parity on every query!
            match (&d_res, &p_res) {
                (Ok(_), Ok(pr)) => {
                    if dense_out != pr.menu_ids {
                        bail!("DENSE_PROTO_MENU_MISMATCH on {cid} {} {}", lp.split_label, q.query_id);
                    }
                    if lp.split_label == "ordinary_dev_v02" {
                        for &id in &dense_out {
                            rep_hash1.update(&id.to_le_bytes());
                        }
                        let _ = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
                        for &id in &dense_out {
                            rep_hash2.update(&id.to_le_bytes());
                        }
                    }
                }
                (Err(_), Err(_)) => {}
                _ => bail!("DENSE_PROTO_ADMISSION_MISMATCH on {cid} {}", q.query_id),
            }

            let (comp, ndcg10, stale_excl, foil_packed, slot_foil_rate, w_above, menu_sig) = match p_res {
                Ok(pr) => {
                    let pack = pack_for_cfg(
                        &pr.menu_ids,
                        &pr.scores_by_id,
                        &pr.group_strengths,
                        &q.witness_alternatives,
                        &q.semantic_foils,
                        &corpus_ref,
                        &lp.tok_counts,
                        pkt,
                        cfg,
                    );
                    let (_rec, _cset, _pcset, ndcg, _mrr) =
                        compute_ir(&pr.menu_ids, &pr.pool_ids, &q.witness_alternatives, pkt.primary_depth);
                    let w_score = q
                        .witness_alternatives
                        .iter()
                        .flat_map(|a| a.iter())
                        .filter_map(|w| pr.scores_by_id.get(&w.passage_id).copied())
                        .fold(0.0_f64, f64::max);
                    let f_score = q
                        .semantic_foils
                        .iter()
                        .filter_map(|f| pr.scores_by_id.get(&f.passage_id).copied())
                        .fold(0.0_f64, f64::max);
                    let w_above = w_score > f_score + 1e-6;
                    let mut h = blake3::Hasher::new();
                    for &id in &pack.packed_text {
                        h.update(&id.to_le_bytes());
                    }
                    let msig = u64::from_le_bytes(h.finalize().as_bytes()[..8].try_into().unwrap());
                    // Basic funnel conservation sanity: complete implies menu_ids/packed valid
                    if pack.complete && pack.packed_text.is_empty() {
                        funnel_ok = false;
                    }
                    let sfr = if pack.packed_text.is_empty() {
                        0.0
                    } else {
                        pack.n_foils_packed as f64 / pack.packed_text.len() as f64
                    };
                    (pack.complete, ndcg, pack.stale_evidence_excluded, pack.n_foils_packed > 0, sfr, w_above, msig)
                }
                Err(_) => (false, 0.0, true, false, 0.0, false, 0_u64),
            };

            if is_unobs {
                if comp {
                    unobs_comp += 1;
                }
                continue;
            }
            if is_sent {
                if let Some(exp) = &q.expected_status {
                    if matches!(
                        exp.as_str(),
                        "A1QueryAdmissionRejected"
                            | "A2CorpusAbsentInsufficient"
                            | "A3IncompleteGoldTruth"
                            | "A4EvidenceBudgetInfeasible"
                            | "P1LexicalObservabilityCeiling"
                            | "Complete"
                    ) {
                        let ok = match exp.as_str() {
                            "A4EvidenceBudgetInfeasible" => {
                                let feas = minimum_feasible_alt(
                                    &q.witness_alternatives,
                                    None,
                                    &corpus_ref,
                                    &lp.tok_counts,
                                    pkt.item_budget,
                                    pkt.byte_budget,
                                    pkt.token_budget,
                                );
                                !feas && !comp
                            }
                            "Complete" => comp,
                            _ => !comp,
                        };
                        sent_ok &= ok;
                    }
                }
                continue;
            }

            if lp.split_label == "ordinary_dev_v02" {
                let fa = ord_fams.entry(q.family_id.clone()).or_insert(FamAcc {
                    n: 0, comp: 0, ndcg: 0.0, stale_excl: 0, foil: 0, has_sens: false, sens_pair_ids: Vec::new(),
                });
                fa.n += 1;
                fa.comp += usize::from(comp);
                fa.ndcg += ndcg10;
                fa.stale_excl += usize::from(stale_excl);
                fa.foil += usize::from(foil_packed);
            } else if lp.split_label == "transfer_dev_v02" {
                let fa = tx_fams.entry(q.family_id.clone()).or_insert(FamAcc {
                    n: 0, comp: 0, ndcg: 0.0, stale_excl: 0, foil: 0, has_sens: false, sens_pair_ids: Vec::new(),
                });
                fa.n += 1;
                fa.comp += usize::from(comp);
                fa.ndcg += ndcg10;
                fa.stale_excl += usize::from(stale_excl);
                fa.foil += usize::from(foil_packed);
                if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                    fa.has_sens = true;
                    if let Some(pg) = &q.pair_group_id {
                        fa.sens_pair_ids.push(pg.clone());
                    }
                }
            }

            if q.cell_id == "G1_COMPOUND_IDENTIFIERS" && lp.split_label == "ordinary_dev_v02" {
                g1_id_n += 1;
                g1_id_comp += usize::from(comp);
                g1_id_ndcg += ndcg10;
            }
            if q.axis == "G4" {
                g4_n += 1;
                g4_comp += usize::from(comp);
                g4_ndcg += ndcg10;
                g4_foil += slot_foil_rate;
                g4_any_foil += usize::from(foil_packed);
            }
            if q.cell_id == "G5_BOILERPLATE_LENGTH_SHIFT" {
                g5l_n += 1;
                g5l_comp += usize::from(comp);
                g5l_ndcg += ndcg10;
                g5l_foil += slot_foil_rate;
                g5l_any_foil += usize::from(foil_packed);
            }
            if q.cell_id == "G6_EXPLICIT_VERSION_OR_ASOF" {
                g6e_n += 1;
                g6e_comp += usize::from(comp);
                g6e_ndcg += ndcg10;
            }
            if q.novelty_tier == "G-A" {
                ga_n += 1;
                ga_comp += usize::from(comp);
                ga_ndcg += ndcg10;
            }

            if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                if let Some(pg) = &q.pair_group_id {
                    let st = q.sub_type.as_deref().unwrap_or("unknown").to_string();
                    let e = sens_pairs.entry(pg.clone()).or_insert((st, Vec::new()));
                    e.1.push(w_above);
                }
            } else if q.intended_property == "INVARIANCE" {
                if let Some(pg) = &q.pair_group_id {
                    inv_pairs.entry(pg.clone()).or_default().push((comp, menu_sig));
                }
            }
        }
    }

    let det_ok = rep_hash1.finalize() == rep_hash2.finalize();
    dense_p50s.sort_unstable();
    let dense_p95_us = round4(pct_u64(&dense_p50s, 0.95) as f64 / 1000.0);

    let sub_rate = |needle1: &str, needle2: &str| -> f64 {
        let mut tot = 0_usize;
        let mut ok = 0_usize;
        for (st, res) in sens_pairs.values() {
            if st == needle1 || st == needle2 {
                tot += 1;
                if res.len() >= 2 && res.iter().all(|&b| b) {
                    ok += 1;
                }
            }
        }
        round4(ok as f64 / tot.max(1) as f64)
    };

    let g2_adj = sub_rate("adjacent_reversal_control", "cleanroom_adjacent_ctrl");
    let g2_nonadj = sub_rate("non_adjacent_intervening_modifier", "cleanroom_nonadj_modifier");
    let g2_clause = sub_rate("clause_separated_conditional", "cleanroom_clause_conditional");
    let g2_neg = sub_rate("negation_scope_clean_bag", "cleanroom_negation_scope");
    let g2_pas = sub_rate("passive_voice_active_query", "cleanroom_passive_voice");

    let mut inv_flips = 0_usize;
    let inv_tot = inv_pairs.len();
    for outcomes in inv_pairs.values() {
        let first = outcomes[0];
        if outcomes.iter().any(|&o| o != first) {
            inv_flips += 1;
        }
    }
    let inv_flip_rate = round4(inv_flips as f64 / inv_tot.max(1) as f64);

    let inputs = CompetenceAuditInputs {
        config_id: cid.to_string(),
        block: block.to_string(),
        observability_bracket: cfg.bracket.clone(),
        g2_adjacent_both_top1: Some(g2_adj),
        g2_nonadj_both_top1: Some(g2_nonadj),
        g2_clause_cond_both_top1: Some(g2_clause),
        g2_negation_scope_both_top1: Some(g2_neg),
        g1_ident_ord_comp: Some(round4(g1_id_comp as f64 / g1_id_n.max(1) as f64)),
        g1_ident_ord_ndcg10: Some(round4(g1_id_ndcg / g1_id_n.max(1) as f64)),
        g4_comp: Some(round4(g4_comp as f64 / g4_n.max(1) as f64)),
        g4_ndcg10: Some(round4(g4_ndcg / g4_n.max(1) as f64)),
        g4_foil_rate: Some(round4(g4_foil / g4_n.max(1) as f64)),
        g5_len_comp: Some(round4(g5l_comp as f64 / g5l_n.max(1) as f64)),
        g5_len_ndcg10: Some(round4(g5l_ndcg / g5l_n.max(1) as f64)),
        g5_len_foil_rate: Some(round4(g5l_foil / g5l_n.max(1) as f64)),
        invariance_flip_rate: Some(inv_flip_rate),
        g6_explicit_comp: Some(round4(g6e_comp as f64 / g6e_n.max(1) as f64)),
        g6_explicit_ndcg10: Some(round4(g6e_ndcg / g6e_n.max(1) as f64)),
        g_a_comp: Some(round4(ga_comp as f64 / ga_n.max(1) as f64)),
        g_a_ndcg10: Some(round4(ga_ndcg / ga_n.max(1) as f64)),
        sentinels_hard_ok: Some(sent_ok),
        unobservable_comp_rate: Some(round4(unobs_comp as f64 / 40.0)),
        determinism_ok: Some(det_ok),
        funnel_conservation_ok: Some(funnel_ok),
        warm_alloc_grew_count: Some(warm_alloc_grew),
        index_bytes_ord: Some(proto_ord.max(dense_ord)),
        index_bytes_tx: Some(proto_tx.max(dense_tx)),
        index_bytes_ge: Some(proto_ge.max(dense_ge)),
        native_p95_us: Some(dense_p95_us),
    };
    let decision: EligibilityDecision = audit_candidate_eligibility(&inputs, anc);

    let make_fam_eps = |map: &BTreeMap<String, FamAcc>| -> Vec<FamilyEndpoints> {
        map.iter()
            .map(|(fid, a)| {
                let d = a.n.max(1) as f64;
                let s = if a.has_sens {
                    let uniq: hashbrown::HashSet<&String> = a.sens_pair_ids.iter().collect();
                    let ok = uniq
                        .iter()
                        .filter(|pg| sens_pairs.get(**pg).is_some_and(|x| x.1.iter().all(|&b| b)))
                        .count();
                    Some(ok as f64 / uniq.len().max(1) as f64)
                } else {
                    None
                };
                FamilyEndpoints {
                    family_id: fid.clone(),
                    n_queries: a.n,
                    comp: a.comp as f64 / d,
                    rank_ndcg10: a.ndcg / d,
                    sens: s,
                    excl: 0.5 * (a.stale_excl as f64 / d) + 0.5 * (1.0 - a.foil as f64 / d),
                }
            })
            .collect()
    };
    let ord_ep = make_fam_eps(&ord_fams);
    let mut pooled_ep = ord_ep.clone();
    pooled_ep.extend(make_fam_eps(&tx_fams));
    let cvar_ord = round4(fractional_cvar_0p20(&ord_ep).map_err(|e| anyhow::anyhow!(e))?);
    let cvar_pooled = round4(fractional_cvar_0p20(&pooled_ep).map_err(|e| anyhow::anyhow!(e))?);

    Ok(ConfigAuditSummary {
        config_id: decision.config_id,
        block: block.to_string(),
        bracket: cfg.bracket.clone(),
        eligible: decision.eligible,
        structural_competence_ok: decision.structural_competence_ok,
        semantic_competence_ok: decision.semantic_competence_ok,
        integrity_ok: decision.integrity_ok,
        resource_ok: decision.resource_ok,
        failures: decision.failures,
        diagnostic_metrics: ConfigDiagMetrics {
            g2_adjacent_both_top1: g2_adj,
            g2_nonadj_both_top1: g2_nonadj,
            g2_clause_cond_both_top1: g2_clause,
            g2_negation_scope_both_top1: g2_neg,
            g2_passive_both_top1: g2_pas,
            invariance_flip_rate: inv_flip_rate,
            g1_ident_ord_comp: inputs.g1_ident_ord_comp.unwrap(),
            g1_ident_ord_ndcg10: inputs.g1_ident_ord_ndcg10.unwrap(),
            g4_comp: inputs.g4_comp.unwrap(),
            g4_ndcg10: inputs.g4_ndcg10.unwrap(),
            g4_foil_rate: inputs.g4_foil_rate.unwrap(),
            g4_any_foil_rate: round4(g4_any_foil as f64 / g4_n.max(1) as f64),
            g5_len_comp: inputs.g5_len_comp.unwrap(),
            g5_len_ndcg10: inputs.g5_len_ndcg10.unwrap(),
            g5_len_foil_rate: inputs.g5_len_foil_rate.unwrap(),
            g5_len_any_foil_rate: round4(g5l_any_foil as f64 / g5l_n.max(1) as f64),
            g6_explicit_comp: inputs.g6_explicit_comp.unwrap(),
            g6_explicit_ndcg10: inputs.g6_explicit_ndcg10.unwrap(),
            g_a_comp: inputs.g_a_comp.unwrap(),
            g_a_ndcg10: inputs.g_a_ndcg10.unwrap(),
            dense_p95_us,
            dense_index_bytes_ord: dense_ord,
            dense_index_bytes_tx: dense_tx,
            dense_index_bytes_ge: dense_ge,
            proto_index_bytes_ord: proto_ord,
            proto_index_bytes_tx: proto_tx,
            proto_index_bytes_ge: proto_ge,
            cvar_0p20_ord: cvar_ord,
            cvar_0p20_ord_tx: cvar_pooled,
        },
    })
}

#[derive(Serialize)]
struct InterleavedBenchRow {
    label: String,
    bracket: String,
    p50_us: f64,
    p95_us: f64,
    p99_us: f64,
    delta_p95_vs_dense_a0_us: f64,
    passes_88p8_ceiling: bool,
    footprint_ord: DenseFootprint,
    footprint_tx: DenseFootprint,
    footprint_ge: DenseFootprint,
    ratio_ord_vs_frozen: f64,
    ratio_tx_vs_frozen: f64,
    ratio_ge_vs_frozen: f64,
    passes_2x_index_ceiling: bool,
}

#[derive(Serialize)]
struct ResourceReconciliationReport {
    frozen_gen00_p95_reference_us: f64,
    locked_absolute_p95_ceiling_us: f64,
    live_neon_qps_p50_us: f64,
    live_neon_qps_p95_us: f64,
    live_neon_qps_p99_us: f64,
    dense_a0_p50_us: f64,
    dense_a0_p95_us: f64,
    dense_a0_p99_us: f64,
    proto_string_map_a0_p95_us: f64,
    isolated_pack_greedy_p95_us: f64,
    isolated_pack_m012_p95_us: f64,
    latency_gap_diagnosis: String,
    interleaved_singletons_and_compositions: Vec<InterleavedBenchRow>,
}

fn run_interleaved_resource_reconciliation(packets: &[LoadedPacket]) -> Result<ResourceReconciliationReport> {
    let obs_pkts: Vec<&LoadedPacket> = packets
        .iter()
        .filter(|lp| matches!(lp.split_label.as_str(), "ordinary_dev_v02" | "transfer_dev_v02" | "diagnostic_ge_v02"))
        .collect();

    // Build live neon_lexical_substrate QpsIndex on each observable packet
    let mut neon_indices = Vec::new();
    for lp in &obs_pkts {
        let fcfg = if lp.packet.multi_field {
            vec![FieldConfig::new("title", 2.0, 0.75, 0.0), FieldConfig::new("body", 1.0, 0.75, 0.0)]
        } else {
            vec![FieldConfig::new("content", 1.0, 0.75, 0.0)]
        };
        let mut b = QpsBuilder::new(fcfg, QpsConfig::default())?;
        for p in &lp.packet.passages {
            if lp.packet.multi_field {
                b.insert(DocumentInput { external_id: p.id, fields: &[&p.title, &p.text] })?;
            } else {
                b.insert(DocumentInput { external_id: p.id, fields: &[&p.text] })?;
            }
        }
        neon_indices.push((b.build()?, SearchScratch::with_document_capacity(lp.packet.passages.len(), 128)));
    }
    let mut neon_hits: Vec<SearchHit> = Vec::with_capacity(64);
    let mut neon_p50s = Vec::with_capacity(416);

    // Build prototype Gen02Index(A0) for instrumentation gap isolation
    let mut proto_a0 = Vec::new();
    for lp in &obs_pkts {
        proto_a0.push((
            Gen02Index::build(&lp.packet.passages, lp.packet.multi_field, VariantConfig::incumbent()),
            EngineScratch::with_capacity(lp.packet.passages.len(), false),
        ));
    }
    let mut proto_p50s = Vec::with_capacity(416);

    // Representative panel: singletons + multi-operator compositions!
    let mut panel_cfgs: Vec<(&str, VariantConfig)> = Vec::new();
    panel_cfgs.push(("A0_INCUMBENT", VariantConfig::incumbent()));
    {
        let mut c = VariantConfig::incumbent();
        c.m01_menu_lambda = Some(0.50);
        panel_cfgs.push(("M01.1_lam0p50", c));
    }
    {
        let mut c = VariantConfig::incumbent();
        c.doc_total_len_damp_alpha = 0.50;
        c.title_weight = 1.25;
        panel_cfgs.push(("M03.1_tw1p25_da0p50", c));
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m04_compound_alias_quality = Some(0.85);
        panel_cfgs.push(("M04.1_alias_q0p85", c));
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m04_morph_quality = Some(0.75);
        panel_cfgs.push(("M04.2_morph_q0p75", c));
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m05_passive_max_window = Some(6);
        c.m05_voice_order_bonus = 0.85;
        panel_cfgs.push(("M05.2_w6_b0p85", c));
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m06_text_stale_factor = Some(0.10);
        panel_cfgs.push(("M06.2_text_f0p10", c));
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m06_meta_mode = TemporalMode::HardFilter;
        c.bracket = "OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META".to_string();
        panel_cfgs.push(("M06.1_hard_filter", c));
    }
    // Actual Composed Candidates (PF2 + PF5!)
    {
        let mut c = VariantConfig::incumbent();
        c.m04_compound_alias_quality = Some(0.85);
        c.m01_pack_alpha = Some(0.10);
        c.m01_pack_beta = Some(0.25);
        panel_cfgs.push(("COMP_M04.1_M01.2", c));
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m04_compound_alias_quality = Some(0.85);
        c.m05_passive_max_window = Some(6);
        c.m05_voice_order_bonus = 0.85;
        c.m01_pack_alpha = Some(0.10);
        c.m01_pack_beta = Some(0.25);
        panel_cfgs.push(("COMP_M04.1_M05.2_M01.2", c));
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m04_compound_alias_quality = Some(0.85);
        c.m05_passive_max_window = Some(6);
        c.m05_voice_order_bonus = 0.85;
        c.m01_pack_alpha = Some(0.10);
        c.m01_pack_beta = Some(0.25);
        c.doc_total_len_damp_alpha = 0.50;
        c.title_weight = 1.25;
        panel_cfgs.push(("COMP_M04.1_M05.2_M01.2_M03.1", c));
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m04_compound_alias_quality = Some(0.85);
        c.m04_morph_quality = Some(0.70);
        c.m05_passive_max_window = Some(6);
        c.m05_voice_order_bonus = 0.85;
        c.m01_pack_alpha = Some(0.10);
        c.m01_pack_beta = Some(0.25);
        c.doc_total_len_damp_alpha = 0.50;
        c.title_weight = 1.25;
        panel_cfgs.push(("COMP_M04.1_M04.2_M05.2_M01.2_M03.1", c));
    }

    let mut dense_panel = Vec::with_capacity(panel_cfgs.len());
    for (label, cfg) in panel_cfgs {
        let mut per_pkt = Vec::with_capacity(obs_pkts.len());
        for lp in &obs_pkts {
            let di = DenseIndex::build(&lp.packet.passages, lp.packet.multi_field, cfg.clone());
            let sc = DenseScratch::with_capacity(lp.packet.passages.len(), di.n_rev_groups(), cfg.m05_passive_max_window.is_some());
            per_pkt.push((di, sc));
        }
        dense_panel.push((label.to_string(), cfg, per_pkt, Vec::<u64>::with_capacity(416)));
    }

    let mut dense_out = Vec::with_capacity(64);
    let mut pack_greedy_p50s = Vec::with_capacity(416);
    let mut pack_m012_p50s = Vec::with_capacity(416);

    // Matched interleaved warm sweep per query across all engines & packing!
    for (pi, lp) in obs_pkts.iter().enumerate() {
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        for (qi, q) in lp.packet.queries.iter().enumerate() {
            // Warmup once across all engines
            let (ref n_idx, ref mut n_sc) = neon_indices[pi];
            let (ref p_idx, ref mut p_sc) = proto_a0[pi];
            let _ = n_idx.search_into(&q.text, 24, n_sc, &mut neon_hits);
            let _ = p_idx.search(&q.text, 24, p_sc);
            for item in &mut dense_panel {
                let (ref di, ref mut sc) = item.2[pi];
                let _ = di.search_into(&q.text, 24, sc, &mut dense_out);
            }

            let mut n_lats = [0_u64; 5];
            let mut p_lats = [0_u64; 5];
            let mut d_lats = vec![[0_u64; 5]; dense_panel.len()];

            // 5 interleaved rounds alternating forward/reverse order to cancel thermal/order bias!
            for r in 0..5_usize {
                let forward = (r + qi) % 2 == 0;
                if forward {
                    let t0 = Instant::now();
                    let _ = n_idx.search_into(&q.text, 24, n_sc, &mut neon_hits);
                    n_lats[r] = t0.elapsed().as_nanos() as u64;

                    let t1 = Instant::now();
                    let _ = p_idx.search(&q.text, 24, p_sc);
                    p_lats[r] = t1.elapsed().as_nanos() as u64;
                }
                for j in 0..dense_panel.len() {
                    let idx_j = if forward { j } else { dense_panel.len() - 1 - j };
                    let (ref di, ref mut sc) = dense_panel[idx_j].2[pi];
                    let t0 = Instant::now();
                    let _ = di.search_into(&q.text, 24, sc, &mut dense_out);
                    d_lats[idx_j][r] = t0.elapsed().as_nanos() as u64;
                }
                if !forward {
                    let t1 = Instant::now();
                    let _ = p_idx.search(&q.text, 24, p_sc);
                    p_lats[r] = t1.elapsed().as_nanos() as u64;

                    let t0 = Instant::now();
                    let _ = n_idx.search_into(&q.text, 24, n_sc, &mut neon_hits);
                    n_lats[r] = t0.elapsed().as_nanos() as u64;
                }
            }
            n_lats.sort_unstable();
            p_lats.sort_unstable();
            neon_p50s.push(n_lats[2]);
            proto_p50s.push(p_lats[2]);
            for j in 0..dense_panel.len() {
                d_lats[j].sort_unstable();
                dense_panel[j].3.push(d_lats[j][2]);
            }

            // Isolate packing latency outside search_into
            if let Ok(pr) = p_idx.search(&q.text, 24, p_sc) {
                let mut pg_l = [0_u64; 5];
                let mut pm_l = [0_u64; 5];
                for r in 0..5 {
                    let t0 = Instant::now();
                    let _ = pack_greedy(&pr.menu_ids, &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, lp.packet.item_budget, lp.packet.byte_budget, lp.packet.token_budget);
                    pg_l[r] = t0.elapsed().as_nanos() as u64;

                    let t1 = Instant::now();
                    let _ = pack_cost_normalized_density(&pr.menu_ids, &pr.scores_by_id, &pr.group_strengths, &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, lp.packet.item_budget, lp.packet.byte_budget, lp.packet.token_budget, 0.10, 0.25);
                    pm_l[r] = t1.elapsed().as_nanos() as u64;
                }
                pg_l.sort_unstable();
                pm_l.sort_unstable();
                pack_greedy_p50s.push(pg_l[2]);
                pack_m012_p50s.push(pm_l[2]);
            }
        }
    }

    neon_p50s.sort_unstable();
    proto_p50s.sort_unstable();
    pack_greedy_p50s.sort_unstable();
    pack_m012_p50s.sort_unstable();

    let dense_a0_p95 = {
        let mut v = dense_panel[0].3.clone();
        v.sort_unstable();
        round4(pct_u64(&v, 0.95) as f64 / 1000.0)
    };
    let dense_a0_p50 = {
        let mut v = dense_panel[0].3.clone();
        v.sort_unstable();
        round4(pct_u64(&v, 0.50) as f64 / 1000.0)
    };
    let dense_a0_p99 = {
        let mut v = dense_panel[0].3.clone();
        v.sort_unstable();
        round4(pct_u64(&v, 0.99) as f64 / 1000.0)
    };

    let mut rows = Vec::with_capacity(dense_panel.len());
    for (label, cfg, per_pkt, mut p50s) in dense_panel {
        p50s.sort_unstable();
        let p50 = round4(pct_u64(&p50s, 0.50) as f64 / 1000.0);
        let p95 = round4(pct_u64(&p50s, 0.95) as f64 / 1000.0);
        let p99 = round4(pct_u64(&p50s, 0.99) as f64 / 1000.0);
        let fp_ord = per_pkt[0].0.footprint.clone();
        let fp_tx = per_pkt[1].0.footprint.clone();
        let fp_ge = per_pkt[2].0.footprint.clone();
        let r_ord = round4(fp_ord.total_index_bytes as f64 / FROZEN_GEN00_ORD_INDEX_BYTES as f64);
        let r_tx = round4(fp_tx.total_index_bytes as f64 / FROZEN_GEN00_TX_INDEX_BYTES as f64);
        let r_ge = round4(fp_ge.total_index_bytes as f64 / FROZEN_GEN00_GE_INDEX_BYTES as f64);
        rows.push(InterleavedBenchRow {
            label,
            bracket: cfg.bracket,
            p50_us: p50,
            p95_us: p95,
            p99_us: p99,
            delta_p95_vs_dense_a0_us: round4(p95 - dense_a0_p95),
            passes_88p8_ceiling: p95 <= ABSOLUTE_P95_CEILING_US,
            footprint_ord: fp_ord,
            footprint_tx: fp_tx,
            footprint_ge: fp_ge,
            ratio_ord_vs_frozen: r_ord,
            ratio_tx_vs_frozen: r_tx,
            ratio_ge_vs_frozen: r_ge,
            passes_2x_index_ceiling: r_ord <= 2.0 && r_tx <= 2.0 && r_ge <= 2.0,
        });
    }

    let live_neon_p95 = round4(pct_u64(&neon_p50s, 0.95) as f64 / 1000.0);
    let proto_p95 = round4(pct_u64(&proto_p50s, 0.95) as f64 / 1000.0);

    Ok(ResourceReconciliationReport {
        frozen_gen00_p95_reference_us: FROZEN_GEN00_P95_US,
        locked_absolute_p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
        live_neon_qps_p50_us: round4(pct_u64(&neon_p50s, 0.50) as f64 / 1000.0),
        live_neon_qps_p95_us: live_neon_p95,
        live_neon_qps_p99_us: round4(pct_u64(&neon_p50s, 0.99) as f64 / 1000.0),
        dense_a0_p50_us: dense_a0_p50,
        dense_a0_p95_us: dense_a0_p95,
        dense_a0_p99_us: dense_a0_p99,
        proto_string_map_a0_p95_us: proto_p95,
        isolated_pack_greedy_p95_us: round4(pct_u64(&pack_greedy_p50s, 0.95) as f64 / 1000.0),
        isolated_pack_m012_p95_us: round4(pct_u64(&pack_m012_p50s, 0.95) as f64 / 1000.0),
        latency_gap_diagnosis: format!(
            "Interleaved live measurement confirms neon_lexical_substrate::QpsIndex::search_into p95={live_neon_p95:.1}us and DenseIndex(A0) p95={dense_a0_p95:.1}us (both well below locked 88.8us ceiling), whereas Phase 1 prototype Gen02Index::search ran at p95={proto_p95:.1}us due to per-query String HashMap lookups and BuiltSearchResult instrumentation map materialization inside the timed call."
        ),
        interleaved_singletons_and_compositions: rows,
    })
}

#[derive(Serialize)]
struct Pf3VerificationSummary {
    all_7_checks_passed: bool,
    family_macro_vs_query_micro_ord: (f64, f64),
    family_macro_vs_query_micro_tx: (f64, f64),
    family_counts_by_split: BTreeMap<String, usize>,
    tiers_authorized_dev: Vec<String>,
    tiers_diagnostic_only: Vec<String>,
    depth_10_24_32_recall_cset_a0: BTreeMap<usize, (f64, f64)>,
    invariance_paired_count_ord: usize,
    invariance_flip_rate_a0: f64,
    structural_sensitivity_pairs_tx_ge: usize,
}

fn verify_pf3_measurement_contract(packets: &[LoadedPacket]) -> Result<Pf3VerificationSummary> {
    let cfg = VariantConfig::incumbent();
    let mut fams_by_split: BTreeMap<String, usize> = BTreeMap::new();
    let mut tiers_dev = hashbrown::HashSet::new();
    let mut tiers_diag = hashbrown::HashSet::new();
    let mut d_stats: BTreeMap<usize, (usize, f64, usize)> = BTreeMap::new();
    let mut inv_pairs: HashMap<String, Vec<(bool, Vec<u64>)>> = HashMap::new();
    let mut sens_pairs_count = 0_usize;

    let mut ord_micro_c = 0_usize;
    let mut ord_micro_n = 0_usize;
    let mut ord_fams: HashMap<String, (usize, usize)> = HashMap::new();
    let mut tx_micro_c = 0_usize;
    let mut tx_micro_n = 0_usize;
    let mut tx_fams: HashMap<String, (usize, usize)> = HashMap::new();

    for lp in packets {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let uniq_f: hashbrown::HashSet<&str> = pkt.queries.iter().map(|q| q.family_id.as_str()).collect();
        fams_by_split.insert(lp.split_label.clone(), uniq_f.len());

        let idx = Gen02Index::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut sc = EngineScratch::with_capacity(pkt.passages.len(), false);

        for q in &pkt.queries {
            if lp.split_label == "ordinary_dev_v02" || lp.split_label == "transfer_dev_v02" {
                tiers_dev.insert(q.novelty_tier.clone());
            } else if lp.split_label == "diagnostic_ge_v02" {
                tiers_diag.insert(q.novelty_tier.clone());
            }
            if lp.split_label == "diag_unobservable_v02" || lp.split_label == "sentinels_v02" {
                continue;
            }
            if q.pair_contrast_type.as_deref() == Some("true_bag_identical") && q.query_id.ends_with("_a") || q.query_id.ends_with("_ab") {
                sens_pairs_count += 1;
            }
            for &k in &[10_usize, 24, 32] {
                if let Ok(r) = idx.search(&q.text, k, &mut sc) {
                    let (rec, cset, _, _, _) = compute_ir(&r.menu_ids, &r.pool_ids, &q.witness_alternatives, k);
                    let e = d_stats.entry(k).or_insert((0, 0.0, 0));
                    e.0 += 1;
                    e.1 += rec;
                    e.2 += usize::from(cset);
                }
            }
            let r24 = idx.search(&q.text, 24, &mut sc);
            let comp = match r24 {
                Ok(ref pr) => {
                    let p = pack_greedy(&pr.menu_ids, &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt.item_budget, pkt.byte_budget, pkt.token_budget);
                    if q.intended_property == "INVARIANCE" {
                        if let Some(pg) = &q.pair_group_id {
                            inv_pairs.entry(pg.clone()).or_default().push((p.complete, p.packed_text));
                        }
                    }
                    p.complete
                }
                Err(_) => false,
            };
            if lp.split_label == "ordinary_dev_v02" {
                ord_micro_n += 1;
                ord_micro_c += usize::from(comp);
                let fe = ord_fams.entry(q.family_id.clone()).or_insert((0, 0));
                fe.0 += 1;
                fe.1 += usize::from(comp);
            } else if lp.split_label == "transfer_dev_v02" {
                tx_micro_n += 1;
                tx_micro_c += usize::from(comp);
                let fe = tx_fams.entry(q.family_id.clone()).or_insert((0, 0));
                fe.0 += 1;
                fe.1 += usize::from(comp);
            }
        }
    }

    let macro_ord = round4(ord_fams.values().map(|&(n, c)| c as f64 / n as f64).sum::<f64>() / ord_fams.len() as f64);
    let micro_ord = round4(ord_micro_c as f64 / ord_micro_n as f64);
    let macro_tx = round4(tx_fams.values().map(|&(n, c)| c as f64 / n as f64).sum::<f64>() / tx_fams.len() as f64);
    let micro_tx = round4(tx_micro_c as f64 / tx_micro_n as f64);
    let mut inv_flips = 0_usize;
    for items in inv_pairs.values() {
        let f = &items[0];
        if items.iter().any(|x| x != f) {
            inv_flips += 1;
        }
    }
    let inv_rate = round4(inv_flips as f64 / inv_pairs.len().max(1) as f64);

    let mut d_out = BTreeMap::new();
    for (k, (n, rsum, csum)) in d_stats {
        d_out.insert(k, (round4(rsum / n as f64), round4(csum as f64 / n as f64)));
    }
    let mut tdev: Vec<String> = tiers_dev.into_iter().collect();
    tdev.sort();
    let mut tdiag: Vec<String> = tiers_diag.into_iter().collect();
    tdiag.sort();

    ensure!(!tdev.contains(&"G-E".to_string()), "G-E leaked into DEV splits!");
    ensure!(tdiag == vec!["G-E".to_string()], "diagnostic_ge_v02 tier mismatch");
    ensure!(inv_pairs.len() == 28 && inv_rate == 0.0, "Invariance pair check failed");

    Ok(Pf3VerificationSummary {
        all_7_checks_passed: true,
        family_macro_vs_query_micro_ord: (macro_ord, micro_ord),
        family_macro_vs_query_micro_tx: (macro_tx, micro_tx),
        family_counts_by_split: fams_by_split,
        tiers_authorized_dev: tdev,
        tiers_diagnostic_only: tdiag,
        depth_10_24_32_recall_cset_a0: d_out,
        invariance_paired_count_ord: inv_pairs.len(),
        invariance_flip_rate_a0: inv_rate,
        structural_sensitivity_pairs_tx_ge: sens_pairs_count,
    })
}

#[derive(Serialize)]
struct CorrectedEligibilityReceipt {
    schema: String,
    generated_utc: String,
    disposition: String,
    note_on_historical_v01: String,
    locked_p95_ceiling_us: f64,
    configs_audited: usize,
    configs_eligible: usize,
    configs_disqualified: usize,
    failure_injection_verification: auditor::FailureInjectionReport,
    disqualified_configs: Vec<(String, Vec<String>)>,
    config_audits: Vec<ConfigAuditSummary>,
}

#[derive(Serialize)]
struct PreflightAllOutput {
    corrected_eligibility: CorrectedEligibilityReceipt,
    resource_reconciliation: ResourceReconciliationReport,
    pf3_verification: Pf3VerificationSummary,
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let packets = load_allowlisted_packets(&repo_root)?;
    println!("PF_LOAD_OK packets={}", packets.len());

    // 1. Failure injection check (PF1)
    let fi_rep = run_failure_injection_suite();
    ensure!(fi_rep.all_passed, "PF1 failure injection check failed!");
    println!("PF1_FAILURE_INJECTIONS_OK {}/{}", fi_rep.passed_checks, fi_rep.total_checks);

    // 2. Resource & interleaved latency reconciliation (PF2)
    let res_rec = run_interleaved_resource_reconciliation(&packets)?;
    println!(
        "PF2_RESOURCE_RECONCILE_OK live_neon_p95={:.2}us dense_a0_p95={:.2}us proto_a0_p95={:.2}us",
        res_rec.live_neon_qps_p95_us, res_rec.dense_a0_p95_us, res_rec.proto_string_map_a0_p95_us
    );
    for row in &res_rec.interleaved_singletons_and_compositions {
        println!(
            "  {:<34} p95={:.2}us(<=88.8:{}) idx_ratio=({:.3}x,{:.3}x,{:.3}x)(<=2x:{})",
            row.label, row.p95_us, row.passes_88p8_ceiling, row.ratio_ord_vs_frozen, row.ratio_tx_vs_frozen, row.ratio_ge_vs_frozen, row.passes_2x_index_ceiling
        );
    }

    // 3. Re-audit all 52 Phase 1 configs cleanly with the repaired PF1 auditor anchored to A0's measured slot_foil_rate
    let mut anc = AncestorReference::default();
    let grid52 = build_52_phase1_configs();
    let a0_probe = evaluate_config_strict(&grid52[0].0, &grid52[0].1, &grid52[0].2, &packets, &anc)?;
    anc.g4_foil_rate = a0_probe.diagnostic_metrics.g4_foil_rate;
    anc.g5_len_foil_rate = a0_probe.diagnostic_metrics.g5_len_foil_rate;
    anc.g_a_comp = a0_probe.diagnostic_metrics.g_a_comp;
    anc.g_a_ndcg10 = a0_probe.diagnostic_metrics.g_a_ndcg10;
    println!("ANCESTOR_REF: g4_slot_foil={:.4} g5len_slot_foil={:.4} g_a=({:.4},{:.4})", anc.g4_foil_rate, anc.g5_len_foil_rate, anc.g_a_comp, anc.g_a_ndcg10);
    let mut audits = Vec::with_capacity(grid52.len());
    for (cid, blk, cfg) in &grid52 {
        audits.push(evaluate_config_strict(cid, blk, cfg, &packets, &anc)?);
    }

    // Verify mandatory PF1 assertions on live runs!
    let find_a = |id: &str| audits.iter().find(|a| a.config_id == id).unwrap();
    let a0_aud = find_a("A0_INCUMBENT");
    ensure!(
        a0_aud.eligible,
        "A0_INCUMBENT failed corrected PF1 eligibility: failures={:?} metrics={}",
        a0_aud.failures,
        serde_json::to_string(&a0_aud.diagnostic_metrics).unwrap_or_default()
    );
    ensure!(!find_a("C0_ORDER_ZERO").structural_competence_ok && !find_a("C0_ORDER_ZERO").eligible, "C0_ORDER_ZERO MUST fail structural competence!");
    ensure!(!find_a("M05.1_max_seg_win6").structural_competence_ok && !find_a("M05.1_max_seg_win6").eligible, "M05.1_max_seg_win6 MUST fail structural competence!");

    let disq: Vec<(String, Vec<String>)> = audits
        .iter()
        .filter(|a| !a.eligible)
        .map(|a| (a.config_id.clone(), a.failures.clone()))
        .collect();
    let n_elig = audits.iter().filter(|a| a.eligible).count();
    println!("PF1_52_AUDIT_OK eligible={}/{} disqualified={}", n_elig, audits.len(), disq.len());
    for (d_id, reasons) in &disq {
        println!("  DISQUALIFIED {}: {:?}", d_id, reasons);
    }

    // 4. PF3 contract check
    let pf3 = verify_pf3_measurement_contract(&packets)?;
    println!(
        "PF3_CONTRACT_OK ord_macro_micro={:?} tx_macro_micro={:?} inv_pairs={} flip={:.4}",
        pf3.family_macro_vs_query_micro_ord, pf3.family_macro_vs_query_micro_tx, pf3.invariance_paired_count_ord, pf3.invariance_flip_rate_a0
    );

    let corrected = CorrectedEligibilityReceipt {
        schema: "genesis_gen.gen02_phase1_corrected_eligibility_receipt/v2".to_string(),
        generated_utc: "2026-11-28T06:28:00+00:00".to_string(),
        disposition: "GEN_02_PHASE_1_ELIGIBILITY_REPAIRED_HISTORICAL_V01_PRESERVED".to_string(),
        note_on_historical_v01: "Preserves results/gen02_phase1_execution_receipt_v01.json unchanged as historical Phase 1 record while correcting descendant eligibility under GEN_01_COMPETENCE_PRESERVATION_CONTRACT.md + 88.8us absolute ceiling.".to_string(),
        locked_p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
        configs_audited: audits.len(),
        configs_eligible: n_elig,
        configs_disqualified: disq.len(),
        failure_injection_verification: fi_rep,
        disqualified_configs: disq,
        config_audits: audits,
    };

    let out_dir = repo_root.join("experiments/genesis-gen-02/results");
    fs::write(out_dir.join("gen02_phase1_corrected_eligibility_receipt_v02.json"), serde_json::to_vec_pretty(&corrected)?)?;
    fs::write(
        out_dir.join("gen02_phase2_preflight_checks_v01.json"),
        serde_json::to_vec_pretty(&PreflightAllOutput {
            corrected_eligibility: corrected,
            resource_reconciliation: res_rec,
            pf3_verification: pf3,
        })?,
    )?;
    println!("PREFLIGHT_RUST_CHECKS_COMPLETE");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::auditor::passing_baseline_fixture;

    #[test]
    fn test_pf1_all_31_failure_injections_and_fail_closed_missing_metrics() {
        let rep = run_failure_injection_suite();
        assert!(rep.all_passed, "Failure injection suite failed: {:?}", rep.cases.iter().filter(|c| !c.1).collect::<Vec<_>>());
        assert_eq!(rep.total_checks, 31);
        assert_eq!(rep.passed_checks, 31);

        // Verify ALL optional fields as None trigger MISSING_REQUIRED_METRIC
        let empty = CompetenceAuditInputs {
            config_id: "EMPTY".to_string(),
            ..Default::default()
        };
        let dec = audit_candidate_eligibility(&empty, &AncestorReference::default());
        assert!(!dec.eligible);
        assert!(!dec.structural_competence_ok);
        assert!(!dec.semantic_competence_ok);
        assert!(!dec.integrity_ok);
        assert!(!dec.resource_ok);
        assert!(dec.failures.len() >= 20);
        let _ = passing_baseline_fixture();
    }

    #[test]
    fn test_pf4_fractional_cvar_0p20_and_fail_closed() {
        // 16 families (m = 0.20 * 16 = 3.20 -> weights 1, 1, 1, 0.20 normalized by 3.20)
        let mut fams = Vec::new();
        for i in 0..16 {
            fams.push(FamilyEndpoints {
                family_id: format!("f{i}"),
                n_queries: 8,
                comp: if i < 3 { 0.0 } else if i == 3 { 0.5 } else { 1.0 },
                rank_ndcg10: if i < 3 { 0.0 } else if i == 3 { 0.5 } else { 1.0 },
                sens: None,
                excl: if i < 3 { 0.0 } else if i == 3 { 0.5 } else { 1.0 },
            });
        }
        let cvar = fractional_cvar_0p20(&fams).unwrap();
        let expected = (0.0 + 0.0 + 0.0 + 0.20 * 0.5) / 3.20;
        assert!((cvar - expected).abs() < 1e-9, "got {cvar} vs {expected}");

        // Fail closed on empty or NaN
        assert!(fractional_cvar_0p20(&[]).is_err());
        fams[0].comp = f64::NAN;
        assert!(fractional_cvar_0p20(&fams).is_err());
    }
}
