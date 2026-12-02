//! GENESIS-GEN · GEN-02 Phase 2 Comparative Discovery Runner (`gen_02_phase2`).
//!
//! Executes frozen discovery policy `GEN-02-DISCOVERY-POLICY-LOCK-V02` cleanly across:
//! - Primary Bracket (`NAKED_LEXICAL_POS`): `OPT-DEV-ORD`, `OPT-DEV-POOLED`, `OPT-GEN`
//! - Secondary Bracket (`OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META`):
//!   `OPT-DEV-ORD+META`, `OPT-DEV-POOLED+META`, `OPT-GEN+META`
//!
//! Enforces strict physical selection-time split containment (`verify_split_containment_before_round_1`),
//! evaluates frozen terminal descendants on `diagnostic_ge_v02` strictly AFTER all trajectories freeze,
//! verifies `DenseIndex` vs `Gen02Index` behavioral parity, and emits compact JSON artifacts (<= 2 MiB).

#[allow(dead_code)]
#[path = "../../gen_02_phase1/src/engine.rs"]
mod engine;
#[allow(dead_code)]
#[path = "../../gen_02_phase1/src/pack_eval.rs"]
mod pack_eval;
#[allow(dead_code)]
#[path = "../../gen_02_preflight/src/auditor.rs"]
mod auditor;

mod containment;
mod dense_runtime;
mod policy;

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

use auditor::{fractional_cvar_0p20, family_active_utility, FamilyEndpoints};
use containment::{
    audit_arm_scoped, validate_selection_packets, verify_split_containment_before_round_1, ArmAncestorReference,
    ArmAuditInputs, ArmEligibilityDecision, ArmKind, ContainmentVerificationReport, ScopedEndpoint,
    ABSOLUTE_P95_CEILING_US, FROZEN_GEN00_GE_INDEX_BYTES, FROZEN_GEN00_ORD_INDEX_BYTES, FROZEN_GEN00_TX_INDEX_BYTES,
};
use dense_runtime::{DenseIndex, DenseScratch};
use engine::{EngineScratch, Gen02Index, VariantConfig};
use pack_eval::{
    compute_ir, minimum_feasible_alt, pack_cost_normalized_density, pack_greedy, passage_tokens_count, tokenize_qps_exact,
    ArmPackOutcome, AtlasPacket, PassageRecord,
};
use policy::{generate_round_proposals, BracketKind, CandidateState};

const MAX_ROUNDS: usize = 5;
const EARLY_STOP_MIN_DELTA_J: f64 = 0.005;
const TRANSFER_GAP_WEIGHT: f64 = 0.30;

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

#[derive(Clone)]
struct LoadedPacket {
    packet_id: String,
    split_label: String,
    exposure_status: String,
    blake3: String,
    packet: AtlasPacket,
    corpus: HashMap<u64, PassageRecord>,
    tok_counts: HashMap<u64, usize>,
}

/// Physical compile-time partition ensuring `ge` cannot be passed into selection trajectories.
struct PartitionedSplits {
    ord: LoadedPacket,
    tx: LoadedPacket,
    ge: LoadedPacket,
    sentinels: LoadedPacket,
    unobservable: LoadedPacket,
}

#[derive(Clone, Debug, Default, Serialize)]
struct FoilTelemetry {
    n_queries: usize,
    foils_packed_total: usize,
    non_foils_packed_total: usize,
    packed_items_total: usize,
    queries_with_any_foil: usize,
    slot_foil_rate_macro: f64,
    slot_foil_rate_micro: f64,
    any_foil_pack_rate: f64,
}

#[derive(Default)]
struct FoilAcc {
    n_queries: usize,
    foils_packed: usize,
    non_foils_packed: usize,
    packed_items: usize,
    any_foil_queries: usize,
    slot_rate_sum: f64,
}

impl FoilAcc {
    fn record(&mut self, pack: &ArmPackOutcome) {
        let p = pack.packed_text.len();
        let f = pack.n_foils_packed.min(p);
        self.n_queries += 1;
        self.foils_packed += f;
        self.non_foils_packed += p - f;
        self.packed_items += p;
        if f > 0 {
            self.any_foil_queries += 1;
        }
        if p > 0 {
            self.slot_rate_sum += f as f64 / p as f64;
        }
    }

    fn finish(&self) -> FoilTelemetry {
        let q = self.n_queries.max(1) as f64;
        let it = self.packed_items.max(1) as f64;
        FoilTelemetry {
            n_queries: self.n_queries,
            foils_packed_total: self.foils_packed,
            non_foils_packed_total: self.non_foils_packed,
            packed_items_total: self.packed_items,
            queries_with_any_foil: self.any_foil_queries,
            slot_foil_rate_macro: round4(self.slot_rate_sum / q),
            slot_foil_rate_micro: round4(self.foils_packed as f64 / it),
            any_foil_pack_rate: round4(self.any_foil_queries as f64 / q),
        }
    }
}

#[derive(Clone, Debug, Serialize)]
struct ArmMetricsSnapshot {
    e_macro_arm: f64,
    e_macro_ord: f64,
    e_macro_tx: Option<f64>,
    cvar_0p20_arm: f64,
    cvar_0p20_ord: f64,
    macro_comp_arm: f64,
    macro_ndcg10_arm: f64,
    macro_sens_arm: Option<f64>,
    macro_excl_arm: f64,
    g2_adjacent_both_top1: Option<f64>,
    g2_nonadj_both_top1: Option<f64>,
    g2_clause_cond_both_top1: Option<f64>,
    g2_negation_scope_both_top1: Option<f64>,
    g2_passive_both_top1: Option<f64>,
    tx_sens_pairs_checked: Option<usize>,
    invariance_flip_rate: f64,
    g1_ident_ord_comp: f64,
    g1_ident_ord_ndcg10: f64,
    g4_comp: Option<f64>,
    g4_ndcg10: Option<f64>,
    g5_len_comp: f64,
    g5_len_ndcg10: f64,
    g6_explicit_comp: f64,
    g6_explicit_ndcg10: f64,
    g_a_comp: f64,
    g_a_ndcg10: f64,
    foils_ord: FoilTelemetry,
    foils_tx: Option<FoilTelemetry>,
    foils_g4: Option<FoilTelemetry>,
    foils_g5_len: FoilTelemetry,
    dense_index_bytes_ord: usize,
    dense_index_bytes_tx: Option<usize>,
    dense_search_p95_us: f64,
    pack_p95_us: f64,
    dense_e2e_p95_us: f64,
    warm_alloc_grew_count: usize,
    determinism_ok: bool,
    sentinels_hard_ok: bool,
    unobservable_comp_rate: f64,
    funnel_conservation_ok: bool,
    det_blake3_ord: String,
    config_sha256: String,
}

#[derive(Clone)]
struct CandidateArmEval {
    state: CandidateState,
    metrics: ArmMetricsSnapshot,
    eligibility: ArmEligibilityDecision,
}

#[derive(Clone, Debug, Serialize)]
struct TransitionLedgerRow {
    trajectory_id: String,
    arm_id: String,
    observability_bracket: String,
    round: usize,
    parent_id: String,
    op_id: String,
    candidate_id: String,
    params: BTreeMap<String, String>,
    active_dof: usize,
    j_score: Option<f64>,
    parent_j_score: f64,
    delta_j_over_parent: Option<f64>,
    p_tail: Option<f64>,
    p_gap: Option<f64>,
    p_cost: f64,
    e_macro_arm: Option<f64>,
    marginal_comp: Option<f64>,
    marginal_ndcg10: Option<f64>,
    marginal_sens: Option<f64>,
    cvar_0p20: Option<f64>,
    composed_index_bytes_ord_tx: Vec<Option<usize>>,
    dense_search_p95_us: Option<f64>,
    pack_p95_us: Option<f64>,
    dense_p95_us: Option<f64>,
    warm_alloc_grew: Option<bool>,
    eligible: bool,
    accepted: bool,
    disposition: String,
    rejection_reasons: Vec<String>,
    composition_interaction_tag: String,
    foils_ord: Option<FoilTelemetry>,
    foils_tx: Option<FoilTelemetry>,
}

#[derive(Clone, Debug, Serialize)]
struct RoundSummary {
    round: usize,
    parent_id: String,
    parent_j_score: f64,
    proposals_total: usize,
    proposals_compatible: usize,
    proposals_eligible: usize,
    winner_candidate_id: String,
    winner_op_id: String,
    winner_j_score: f64,
    winner_delta_j: f64,
    accepted: bool,
    stop_reason: Option<String>,
    parity_verified: bool,
}

#[derive(Clone, Debug, Serialize)]
struct FrozenDescendant {
    trajectory_id: String,
    arm_id: String,
    observability_bracket: String,
    terminal_candidate_id: String,
    rounds_completed: usize,
    stop_reason: String,
    active_dof: usize,
    config_sha256: String,
    det_blake3_ord: String,
    parity_verified_against_proto: bool,
    selection_metrics: ArmMetricsSnapshot,
    final_j_score: f64,
    lineage_ops: Vec<String>,
    candidate_state: CandidateState,
}

#[derive(Clone, Debug, Serialize)]
struct PostFreezeGeEval {
    trajectory_id: String,
    arm_id: String,
    observability_bracket: String,
    terminal_candidate_id: String,
    config_sha256: String,
    ge_n_queries: usize,
    ge_n_families: usize,
    ge_sens_pairs_checked: usize,
    ge_comp: f64,
    ge_ndcg10: f64,
    ge_mrr10: f64,
    ge_recall24: f64,
    ge_stale_excl_rate: f64,
    ge_cvar_0p20: f64,
    ge_e_macro: f64,
    ge_foils: FoilTelemetry,
    ge_g2_adjacent_both_top1: f64,
    ge_g2_nonadj_both_top1: f64,
    ge_g2_clause_cond_both_top1: f64,
    ge_g2_negation_scope_both_top1: f64,
    ge_g2_passive_both_top1: f64,
    ge_g5_flood_comp: f64,
    ge_g5_flood_ndcg10: f64,
    ge_g4_cleanroom_comp: f64,
    ge_g4_cleanroom_ndcg10: f64,
    ge_dense_index_bytes: usize,
    ge_index_bytes_ratio_vs_frozen: f64,
    ge_dense_search_p95_us: f64,
    ge_pack_p95_us: f64,
    ge_dense_e2e_p95_us: f64,
    ge_warm_alloc_grew: usize,
    ge_parity_verified: bool,
    ge_det_blake3: String,
    ge_family_breakdown: Vec<GeFamilyRow>,
}

#[derive(Clone, Debug, Serialize)]
struct GeFamilyRow {
    family_id: String,
    novelty_tier: String,
    n_queries: usize,
    comp: f64,
    ndcg10: f64,
    sens: Option<f64>,
    excl: f64,
    utility: f64,
    any_foil_pack_rate: f64,
    slot_foil_rate_micro: f64,
}

#[derive(Serialize)]
struct DiscoveryReportJson {
    schema: String,
    policy_id: String,
    disposition: String,
    canonical_qps_commit: String,
    prospective_consumed: bool,
    split_containment_precheck: ContainmentVerificationReport,
    reconciliation_36_vs_40: serde_json::Value,
    trajectories: Vec<FrozenDescendant>,
    round_summaries: BTreeMap<String, Vec<RoundSummary>>,
    post_freeze_diagnostic_ge_eval: Vec<PostFreezeGeEval>,
}

#[derive(Serialize)]
struct TransitionLedgerJson {
    schema: String,
    policy_id: String,
    total_rows: usize,
    rows: Vec<TransitionLedgerRow>,
}

fn round4(x: f64) -> f64 {
    (x * 10000.0).round() / 10000.0
}

fn round6(x: f64) -> f64 {
    (x * 1_000_000.0).round() / 1_000_000.0
}

fn pct_u64(sorted: &[u64], q: f64) -> u64 {
    if sorted.is_empty() {
        return 0;
    }
    let idx = ((sorted.len() - 1) as f64 * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn blake3_file(path: &Path) -> Result<String> {
    let bytes = fs::read(path).with_context(|| format!("Reading {}", path.display()))?;
    Ok(blake3::hash(&bytes).to_hex().to_string())
}

fn sha256_hex_json<T: Serialize>(val: &T) -> Result<String> {
    let s = serde_json::to_string(val)?;
    use std::io::Write;
    let mut hasher = blake3::Hasher::new();
    // Deterministic config identity hash using BLAKE3 + explicit serde canonical layout
    hasher.write_all(s.as_bytes())?;
    Ok(hasher.finalize().to_hex().to_string())
}

fn load_partitioned_splits(repo_root: &Path) -> Result<PartitionedSplits> {
    let allow_path = repo_root.join("experiments/genesis-gen-00/data/packet_allowlist_v02.json");
    let manifest: AllowlistManifest = serde_json::from_str(&fs::read_to_string(&allow_path)?)?;
    let mut by_split: HashMap<String, LoadedPacket> = HashMap::new();

    for entry in manifest.packets {
        let ppath = PathBuf::from(&entry.path);
        let b3 = blake3_file(&ppath)?;
        ensure!(b3 == entry.blake3, "Allowlist BLAKE3 mismatch for {}", entry.packet_id);
        let packet: AtlasPacket = serde_json::from_str(&fs::read_to_string(&ppath)?)?;
        let mut corpus = HashMap::with_capacity(packet.passages.len());
        let mut tok_counts = HashMap::with_capacity(packet.passages.len());
        for p in &packet.passages {
            corpus.insert(p.id, p.clone());
            tok_counts.insert(p.id, passage_tokens_count(p));
        }
        by_split.insert(
            entry.split_label.clone(),
            LoadedPacket {
                packet_id: entry.packet_id,
                split_label: entry.split_label,
                exposure_status: entry.exposure_status,
                blake3: b3,
                packet,
                corpus,
                tok_counts,
            },
        );
    }

    Ok(PartitionedSplits {
        ord: by_split.remove("ordinary_dev_v02").context("missing ordinary_dev_v02")?,
        tx: by_split.remove("transfer_dev_v02").context("missing transfer_dev_v02")?,
        ge: by_split.remove("diagnostic_ge_v02").context("missing diagnostic_ge_v02")?,
        sentinels: by_split.remove("sentinels_v02").context("missing sentinels_v02")?,
        unobservable: by_split.remove("diag_unobservable_v02").context("missing diag_unobservable_v02")?,
    })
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

struct FamAcc {
    n: usize,
    comp: usize,
    ndcg: f64,
    stale_excl: usize,
    foil: usize,
    has_sens: bool,
    sens_pair_ids: Vec<String>,
}

impl FamAcc {
    fn new() -> Self {
        Self {
            n: 0,
            comp: 0,
            ndcg: 0.0,
            stale_excl: 0,
            foil: 0,
            has_sens: false,
            sens_pair_ids: Vec::new(),
        }
    }
}

fn sub_rate(sens_pairs: &HashMap<String, (String, Vec<bool>)>, s1: &str, s2: &str) -> f64 {
    let mut tot = 0_usize;
    let mut ok = 0_usize;
    for (st, res) in sens_pairs.values() {
        if st == s1 || st == s2 {
            tot += 1;
            if res.len() >= 2 && res.iter().all(|&b| b) {
                ok += 1;
            }
        }
    }
    round4(ok as f64 / tot.max(1) as f64)
}

fn build_family_endpoints(
    map: &BTreeMap<String, FamAcc>,
    sens_pairs: &HashMap<String, (String, Vec<bool>)>,
) -> Vec<FamilyEndpoints> {
    map.iter()
        .map(|(fid, a)| {
            let d = a.n.max(1) as f64;
            let s = if a.has_sens {
                let uniq: HashSet<&String> = a.sens_pair_ids.iter().collect();
                let ok = uniq
                    .iter()
                    .filter(|pg| {
                        sens_pairs
                            .get(**pg)
                            .is_some_and(|x| x.1.len() >= 2 && x.1.iter().all(|&b| b))
                    })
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
}

/// Evaluates `state` strictly within `arm`'s authorized selection splits (never sees `G-E`, and `OPT-DEV-ORD` never sees `TX`).
fn evaluate_in_arm(
    arm: ArmKind,
    bracket: BracketKind,
    state: &CandidateState,
    ord: &LoadedPacket,
    tx_opt: Option<&LoadedPacket>,
    sentinels: &LoadedPacket,
    unobservable: &LoadedPacket,
    anc: &ArmAncestorReference,
    verify_proto_parity: bool,
) -> Result<CandidateArmEval> {
    let mut sel_packets: Vec<(&str, &AtlasPacket)> = vec![(&ord.split_label, &ord.packet)];
    if arm.requires_tx_floors() {
        let tx = tx_opt.context("TX split required for POOLED/GEN")?;
        sel_packets.push((&tx.split_label, &tx.packet));
    } else if tx_opt.is_some() {
        bail!("ISOLATION_VIOLATION:TX passed to OPT-DEV-ORD");
    }
    validate_selection_packets(arm, &sel_packets)?;

    let cfg = state.to_variant_config(bracket);
    let use_helpers = cfg.m05_passive_max_window.is_some();

    let mut search_p50s: Vec<u64> = Vec::new();
    let mut pack_p50s: Vec<u64> = Vec::new();
    let mut warm_alloc_grew = 0_usize;
    let mut sent_ok = true;
    let mut unobs_comp = 0_usize;
    let mut funnel_ok = true;

    let mut sens_pairs: HashMap<String, (String, Vec<bool>)> = HashMap::new();
    let mut inv_pairs: HashMap<String, Vec<(bool, u64)>> = HashMap::new();

    let mut g1_id_n = 0_usize;
    let mut g1_id_comp = 0_usize;
    let mut g1_id_ndcg = 0.0_f64;

    let mut g4_n = 0_usize;
    let mut g4_comp = 0_usize;
    let mut g4_ndcg = 0.0_f64;
    let mut g4_foils = FoilAcc::default();

    let mut g5l_n = 0_usize;
    let mut g5l_comp = 0_usize;
    let mut g5l_ndcg = 0.0_f64;
    let mut g5l_foils = FoilAcc::default();

    let mut g6e_n = 0_usize;
    let mut g6e_comp = 0_usize;
    let mut g6e_ndcg = 0.0_f64;

    let mut ga_n = 0_usize;
    let mut ga_comp = 0_usize;
    let mut ga_ndcg = 0.0_f64;

    let mut ord_foils = FoilAcc::default();
    let mut tx_foils = FoilAcc::default();

    let mut ord_fams: BTreeMap<String, FamAcc> = BTreeMap::new();
    let mut tx_fams: BTreeMap<String, FamAcc> = BTreeMap::new();

    let mut ord_index_bytes = 0_usize;
    let mut tx_index_bytes: Option<usize> = None;

    let mut dense_out: Vec<u64> = Vec::with_capacity(64);
    let mut scores_by_id: HashMap<u64, f64> = HashMap::with_capacity(128);
    let mut group_strengths: HashMap<u64, Vec<f32>> = HashMap::with_capacity(128);
    let mut pool_ids: Vec<u64> = Vec::with_capacity(128);

    let mut rep_hash1 = blake3::Hasher::new();
    let mut rep_hash2 = blake3::Hasher::new();

    let mut eval_slices: Vec<&LoadedPacket> = vec![ord];
    if let Some(tx) = tx_opt {
        eval_slices.push(tx);
    }
    eval_slices.push(sentinels);
    eval_slices.push(unobservable);

    for lp in eval_slices {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut dscratch = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups(), use_helpers);
        let pidx_opt = if verify_proto_parity {
            Some((
                Gen02Index::build(&pkt.passages, pkt.multi_field, cfg.clone()),
                EngineScratch::with_capacity(pkt.passages.len(), use_helpers),
            ))
        } else {
            None
        };
        let mut pidx_pair = pidx_opt;

        match lp.split_label.as_str() {
            "ordinary_dev_v02" => ord_index_bytes = didx.footprint.total_index_bytes,
            "transfer_dev_v02" => tx_index_bytes = Some(didx.footprint.total_index_bytes),
            _ => {}
        }

        let is_unobs = lp.split_label == "diag_unobservable_v02";
        let is_sent = lp.split_label == "sentinels_v02";

        for q in &pkt.queries {
            // Warm-up + zero-alloc check + 5-iter median timing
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
                search_p50s.push(lats[2]);
            }

            let d_res = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);

            if let Some((ref pidx, ref mut pscratch)) = pidx_pair {
                let p_res = pidx.search(&q.text, pkt.primary_depth, pscratch);
                match (&d_res, &p_res) {
                    (Ok(_), Ok(pr)) => {
                        if dense_out != pr.menu_ids {
                            bail!("DENSE_PROTO_MENU_MISMATCH on {} {} {}", cfg.id, lp.split_label, q.query_id);
                        }
                    }
                    (Err(_), Err(_)) => {}
                    _ => bail!("DENSE_PROTO_ADMISSION_MISMATCH on {} {}", cfg.id, q.query_id),
                }
            }

            let (comp, ndcg10, stale_excl, foil_packed, w_above, menu_sig) = match d_res {
                Ok(_) => {
                    let gcount = tokenize_qps_exact(&q.text).len();
                    didx.extract_pool_evidence(&dscratch, gcount, &mut scores_by_id, &mut group_strengths, &mut pool_ids);
                    if lp.split_label == "ordinary_dev_v02" {
                        for &id in &dense_out {
                            rep_hash1.update(&id.to_le_bytes());
                        }
                        let _ = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
                        for &id in &dense_out {
                            rep_hash2.update(&id.to_le_bytes());
                        }
                    }

                    let mut pack_lats = [0_u64; 5];
                    let mut pack_opt = None;
                    for slot in &mut pack_lats {
                        let tp = Instant::now();
                        let p = pack_for_cfg(
                            &dense_out,
                            &scores_by_id,
                            &group_strengths,
                            &q.witness_alternatives,
                            &q.semantic_foils,
                            &corpus_ref,
                            &lp.tok_counts,
                            pkt,
                            &cfg,
                        );
                        *slot = tp.elapsed().as_nanos() as u64;
                        pack_opt = Some(p);
                    }
                    pack_lats.sort_unstable();
                    if !is_unobs && !is_sent {
                        pack_p50s.push(pack_lats[2]);
                    }
                    let pack = pack_opt.unwrap();

                    let (_rec, _cset, _pcset, ndcg, _mrr) =
                        compute_ir(&dense_out, &pool_ids, &q.witness_alternatives, pkt.primary_depth);
                    let w_score = q
                        .witness_alternatives
                        .iter()
                        .flat_map(|a| a.iter())
                        .filter_map(|w| scores_by_id.get(&w.passage_id).copied())
                        .fold(0.0_f64, f64::max);
                    let f_score = q
                        .semantic_foils
                        .iter()
                        .filter_map(|f| scores_by_id.get(&f.passage_id).copied())
                        .fold(0.0_f64, f64::max);
                    let w_above = w_score > f_score + 1e-6;
                    let mut h = blake3::Hasher::new();
                    for &id in &pack.packed_text {
                        h.update(&id.to_le_bytes());
                    }
                    let msig = u64::from_le_bytes(h.finalize().as_bytes()[..8].try_into().unwrap());
                    if pack.complete && pack.packed_text.is_empty() {
                        funnel_ok = false;
                    }

                    if lp.split_label == "ordinary_dev_v02" {
                        ord_foils.record(&pack);
                    } else if lp.split_label == "transfer_dev_v02" {
                        tx_foils.record(&pack);
                    }
                    if q.axis == "G4" && lp.split_label == "transfer_dev_v02" {
                        g4_foils.record(&pack);
                    }
                    if q.cell_id == "G5_BOILERPLATE_LENGTH_SHIFT" && lp.split_label == "ordinary_dev_v02" {
                        g5l_foils.record(&pack);
                    }

                    (
                        pack.complete,
                        ndcg,
                        pack.stale_evidence_excluded,
                        pack.n_foils_packed > 0,
                        w_above,
                        msig,
                    )
                }
                Err(_) => (false, 0.0, true, false, false, 0_u64),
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
                let fa = ord_fams.entry(q.family_id.clone()).or_insert_with(FamAcc::new);
                fa.n += 1;
                fa.comp += usize::from(comp);
                fa.ndcg += ndcg10;
                fa.stale_excl += usize::from(stale_excl);
                fa.foil += usize::from(foil_packed);
            } else if lp.split_label == "transfer_dev_v02" {
                let fa = tx_fams.entry(q.family_id.clone()).or_insert_with(FamAcc::new);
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
            if q.axis == "G4" && lp.split_label == "transfer_dev_v02" {
                g4_n += 1;
                g4_comp += usize::from(comp);
                g4_ndcg += ndcg10;
            }
            if q.cell_id == "G5_BOILERPLATE_LENGTH_SHIFT" && lp.split_label == "ordinary_dev_v02" {
                g5l_n += 1;
                g5l_comp += usize::from(comp);
                g5l_ndcg += ndcg10;
            }
            if q.cell_id == "G6_EXPLICIT_VERSION_OR_ASOF" && lp.split_label == "ordinary_dev_v02" {
                g6e_n += 1;
                g6e_comp += usize::from(comp);
                g6e_ndcg += ndcg10;
            }
            if q.novelty_tier == "G-A" && lp.split_label == "ordinary_dev_v02" {
                ga_n += 1;
                ga_comp += usize::from(comp);
                ga_ndcg += ndcg10;
            }

            if lp.split_label == "transfer_dev_v02" && q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                if let Some(pg) = &q.pair_group_id {
                    let st = q.sub_type.as_deref().unwrap_or("unknown").to_string();
                    let e = sens_pairs.entry(pg.clone()).or_insert((st, Vec::new()));
                    e.1.push(w_above);
                }
            } else if q.intended_property == "INVARIANCE" && lp.split_label == "ordinary_dev_v02" {
                if let Some(pg) = &q.pair_group_id {
                    inv_pairs.entry(pg.clone()).or_default().push((comp, menu_sig));
                }
            }
        }
    }

    let h1 = rep_hash1.finalize().to_hex().to_string();
    let h2 = rep_hash2.finalize().to_hex().to_string();
    let det_ok = h1 == h2;

    search_p50s.sort_unstable();
    pack_p50s.sort_unstable();
    let dense_search_p95_us = round4(pct_u64(&search_p50s, 0.95) as f64 / 1000.0);
    let pack_p95_us = round4(pct_u64(&pack_p50s, 0.95) as f64 / 1000.0);
    let dense_e2e_p95_us = round4(dense_search_p95_us + pack_p95_us);

    let mut inv_flips = 0_usize;
    let inv_tot = inv_pairs.len();
    for outcomes in inv_pairs.values() {
        let first = outcomes[0];
        if outcomes.iter().any(|&o| o != first) {
            inv_flips += 1;
        }
    }
    let inv_flip_rate = round4(inv_flips as f64 / inv_tot.max(1) as f64);

    let g1_ident_ord_comp = round4(g1_id_comp as f64 / g1_id_n.max(1) as f64);
    let g1_ident_ord_ndcg10 = round4(g1_id_ndcg / g1_id_n.max(1) as f64);
    let g5_len_comp = round4(g5l_comp as f64 / g5l_n.max(1) as f64);
    let g5_len_ndcg10 = round4(g5l_ndcg / g5l_n.max(1) as f64);
    let g5l_tel = g5l_foils.finish();
    let g6_explicit_comp = round4(g6e_comp as f64 / g6e_n.max(1) as f64);
    let g6_explicit_ndcg10 = round4(g6e_ndcg / g6e_n.max(1) as f64);
    let g_a_comp = round4(ga_comp as f64 / ga_n.max(1) as f64);
    let g_a_ndcg10 = round4(ga_ndcg / ga_n.max(1) as f64);
    let unobs_rate = round4(unobs_comp as f64 / unobservable.packet.queries.len().max(1) as f64);

    let (g2_adj, g2_nonadj, g2_clause, g2_neg, g2_pas, tx_pairs, g4_comp_opt, g4_ndcg_opt, g4_tel_opt) =
        if arm.requires_tx_floors() {
            (
                Some(sub_rate(&sens_pairs, "adjacent_reversal_control", "cleanroom_adjacent_ctrl")),
                Some(sub_rate(&sens_pairs, "non_adjacent_intervening_modifier", "cleanroom_nonadj_modifier")),
                Some(sub_rate(&sens_pairs, "clause_separated_conditional", "cleanroom_clause_conditional")),
                Some(sub_rate(&sens_pairs, "negation_scope_clean_bag", "cleanroom_negation_scope")),
                Some(sub_rate(&sens_pairs, "passive_voice_active_query", "cleanroom_passive_voice")),
                Some(sens_pairs.len()),
                Some(round4(g4_comp as f64 / g4_n.max(1) as f64)),
                Some(round4(g4_ndcg / g4_n.max(1) as f64)),
                Some(g4_foils.finish()),
            )
        } else {
            (None, None, None, None, None, None, None, None, None)
        };

    let ord_ep = build_family_endpoints(&ord_fams, &sens_pairs);
    let e_macro_ord = ord_ep.iter().map(family_active_utility).collect::<Result<Vec<_>, _>>().map_err(|e| anyhow::anyhow!(e))?.iter().sum::<f64>()
        / ord_ep.len().max(1) as f64;
    let cvar_ord = fractional_cvar_0p20(&ord_ep).map_err(|e| anyhow::anyhow!(e))?;

    let tx_ep = if arm.requires_tx_floors() {
        Some(build_family_endpoints(&tx_fams, &sens_pairs))
    } else {
        None
    };
    let e_macro_tx = if let Some(ref tep) = tx_ep {
        Some(
            tep.iter()
                .map(family_active_utility)
                .collect::<Result<Vec<_>, _>>()
                .map_err(|e| anyhow::anyhow!(e))?
                .iter()
                .sum::<f64>()
                / tep.len().max(1) as f64,
        )
    } else {
        None
    };

    let mut arm_ep = ord_ep.clone();
    if let Some(tep) = tx_ep {
        arm_ep.extend(tep);
    }
    let e_macro_arm = arm_ep
        .iter()
        .map(family_active_utility)
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| anyhow::anyhow!(e))?
        .iter()
        .sum::<f64>()
        / arm_ep.len().max(1) as f64;
    let cvar_arm = fractional_cvar_0p20(&arm_ep).map_err(|e| anyhow::anyhow!(e))?;

    let macro_comp_arm = arm_ep.iter().map(|f| f.comp).sum::<f64>() / arm_ep.len().max(1) as f64;
    let macro_ndcg10_arm = arm_ep.iter().map(|f| f.rank_ndcg10).sum::<f64>() / arm_ep.len().max(1) as f64;
    let sens_fams: Vec<f64> = arm_ep.iter().filter_map(|f| f.sens).collect();
    let macro_sens_arm = if sens_fams.is_empty() {
        None
    } else {
        Some(round6(sens_fams.iter().sum::<f64>() / sens_fams.len() as f64))
    };
    let macro_excl_arm = arm_ep.iter().map(|f| f.excl).sum::<f64>() / arm_ep.len().max(1) as f64;

    let opt_f64 = |v: Option<f64>| -> ScopedEndpoint<f64> {
        match v {
            Some(x) => ScopedEndpoint::Present(x),
            None => ScopedEndpoint::NotApplicableInArmScope,
        }
    };
    let audit_inp = ArmAuditInputs {
        arm,
        candidate_id: cfg.id.clone(),
        g2_adjacent_both_top1: opt_f64(g2_adj),
        g2_nonadj_both_top1: opt_f64(g2_nonadj),
        g2_clause_cond_both_top1: opt_f64(g2_clause),
        g2_negation_scope_both_top1: opt_f64(g2_neg),
        tx_sens_pairs_checked: match tx_pairs {
            Some(n) => ScopedEndpoint::Present(n),
            None => ScopedEndpoint::NotApplicableInArmScope,
        },
        g4_comp: opt_f64(g4_comp_opt),
        g4_ndcg10: opt_f64(g4_ndcg_opt),
        g4_slot_foil_rate: opt_f64(g4_tel_opt.as_ref().map(|t| t.slot_foil_rate_macro)),
        index_bytes_tx: match tx_index_bytes {
            Some(b) => ScopedEndpoint::Present(b),
            None => ScopedEndpoint::NotApplicableInArmScope,
        },
        g1_ident_ord_comp: ScopedEndpoint::Present(g1_ident_ord_comp),
        g1_ident_ord_ndcg10: ScopedEndpoint::Present(g1_ident_ord_ndcg10),
        g5_len_comp: ScopedEndpoint::Present(g5_len_comp),
        g5_len_ndcg10: ScopedEndpoint::Present(g5_len_ndcg10),
        g5_len_slot_foil_rate: ScopedEndpoint::Present(g5l_tel.slot_foil_rate_macro),
        invariance_flip_rate: ScopedEndpoint::Present(inv_flip_rate),
        g6_explicit_comp: ScopedEndpoint::Present(g6_explicit_comp),
        g6_explicit_ndcg10: ScopedEndpoint::Present(g6_explicit_ndcg10),
        g_a_comp: ScopedEndpoint::Present(g_a_comp),
        g_a_ndcg10: ScopedEndpoint::Present(g_a_ndcg10),
        index_bytes_ord: ScopedEndpoint::Present(ord_index_bytes),
        // G-E is strictly NotApplicableInArmScope throughout selection
        index_bytes_ge_selection: ScopedEndpoint::NotApplicableInArmScope,
        sentinels_hard_ok: ScopedEndpoint::Present(sent_ok),
        unobservable_comp_rate: ScopedEndpoint::Present(unobs_rate),
        determinism_ok: ScopedEndpoint::Present(det_ok),
        funnel_conservation_ok: ScopedEndpoint::Present(funnel_ok),
        warm_alloc_grew_count: ScopedEndpoint::Present(warm_alloc_grew),
        dense_p95_us: ScopedEndpoint::Present(dense_e2e_p95_us),
    };
    let decision = audit_arm_scoped(&audit_inp, anc);

    Ok(CandidateArmEval {
        state: state.clone(),
        metrics: ArmMetricsSnapshot {
            e_macro_arm: round6(e_macro_arm),
            e_macro_ord: round6(e_macro_ord),
            e_macro_tx: e_macro_tx.map(round6),
            cvar_0p20_arm: round6(cvar_arm),
            cvar_0p20_ord: round6(cvar_ord),
            macro_comp_arm: round6(macro_comp_arm),
            macro_ndcg10_arm: round6(macro_ndcg10_arm),
            macro_sens_arm,
            macro_excl_arm: round6(macro_excl_arm),
            g2_adjacent_both_top1: g2_adj,
            g2_nonadj_both_top1: g2_nonadj,
            g2_clause_cond_both_top1: g2_clause,
            g2_negation_scope_both_top1: g2_neg,
            g2_passive_both_top1: g2_pas,
            tx_sens_pairs_checked: tx_pairs,
            invariance_flip_rate: inv_flip_rate,
            g1_ident_ord_comp,
            g1_ident_ord_ndcg10,
            g4_comp: g4_comp_opt,
            g4_ndcg10: g4_ndcg_opt,
            g5_len_comp,
            g5_len_ndcg10,
            g6_explicit_comp,
            g6_explicit_ndcg10,
            g_a_comp,
            g_a_ndcg10,
            foils_ord: ord_foils.finish(),
            foils_tx: if arm.requires_tx_floors() {
                Some(tx_foils.finish())
            } else {
                None
            },
            foils_g4: g4_tel_opt,
            foils_g5_len: g5l_tel,
            dense_index_bytes_ord: ord_index_bytes,
            dense_index_bytes_tx: tx_index_bytes,
            dense_search_p95_us,
            pack_p95_us,
            dense_e2e_p95_us,
            warm_alloc_grew_count: warm_alloc_grew,
            determinism_ok: det_ok,
            sentinels_hard_ok: sent_ok,
            unobservable_comp_rate: unobs_rate,
            funnel_conservation_ok: funnel_ok,
            det_blake3_ord: h1,
            config_sha256: sha256_hex_json(state)?,
        },
        eligibility: decision,
    })
}

/// Computes `(J, P_tail, P_gap, P_cost)` for `cand` relative to `parent` under `arm`.
fn compute_objective(arm: ArmKind, cand: &ArmMetricsSnapshot, cand_state: &CandidateState, parent_cvar: f64) -> (f64, f64, f64, f64) {
    let p_cost = round6(cand_state.p_cost());
    match arm {
        ArmKind::OptDevOrd | ArmKind::OptDevPooled => {
            let j = round6(cand.e_macro_arm - p_cost);
            (j, 0.0, 0.0, p_cost)
        }
        ArmKind::OptGen => {
            let e_tx = cand.e_macro_tx.unwrap_or(0.0);
            let p_gap = round6(TRANSFER_GAP_WEIGHT * (cand.e_macro_ord - e_tx).max(0.0));
            let p_tail = round6(
                0.25 * (cand.e_macro_arm - cand.cvar_0p20_arm).max(0.0)
                    + 0.15 * (parent_cvar - cand.cvar_0p20_arm).max(0.0),
            );
            let j = round6(cand.e_macro_arm - p_tail - p_gap - p_cost);
            (j, p_tail, p_gap, p_cost)
        }
    }
}

fn interaction_tag(
    round: usize,
    eligible: bool,
    step_gain_e: f64,
    standalone_gain_e: f64,
) -> String {
    if round == 1 {
        if !eligible && step_gain_e <= 0.0005 {
            "antagonistic".to_string()
        } else if step_gain_e.abs() < 0.001 {
            "null_standalone".to_string()
        } else if step_gain_e < 0.0 {
            "antagonistic".to_string()
        } else {
            "additive".to_string()
        }
    } else if !eligible || (step_gain_e < -0.002 && step_gain_e < standalone_gain_e - 0.005) {
        "antagonistic".to_string()
    } else if step_gain_e > standalone_gain_e + 0.005 {
        "super_additive".to_string()
    } else if step_gain_e.abs() < 0.0015 && standalone_gain_e.abs() < 0.0015 {
        "null_standalone".to_string()
    } else if standalone_gain_e > 0.002 && step_gain_e < 0.5 * standalone_gain_e {
        "redundant".to_string()
    } else {
        "additive".to_string()
    }
}

fn trajectory_id(arm: ArmKind, bracket: BracketKind) -> String {
    match bracket {
        BracketKind::NakedLexicalPos => arm.name().to_string(),
        BracketKind::ObservabilityBoundaryMeta => format!("{}+META", arm.name()),
    }
}

#[allow(clippy::too_many_arguments)]
fn run_trajectory(
    arm: ArmKind,
    bracket: BracketKind,
    ord: &LoadedPacket,
    tx_opt: Option<&LoadedPacket>,
    sentinels: &LoadedPacket,
    unobservable: &LoadedPacket,
    anc: &ArmAncestorReference,
    ledger_out: &mut Vec<TransitionLedgerRow>,
) -> Result<(FrozenDescendant, Vec<RoundSummary>)> {
    let tid = trajectory_id(arm, bracket);
    let mut cache: HashMap<String, CandidateArmEval> = HashMap::new();

    // Evaluate A0 incumbent (with full proto parity check)
    let a0_state = CandidateState::incumbent();
    let a0_eval = evaluate_in_arm(arm, bracket, &a0_state, ord, tx_opt, sentinels, unobservable, anc, true)?;
    ensure!(
        a0_eval.eligibility.eligible,
        "Incumbent failed arm eligibility for {tid}: {:?}",
        a0_eval.eligibility.failures
    );
    cache.insert(a0_state.descriptor_id(), a0_eval.clone());

    let mut parent = a0_eval;
    let mut round_summaries = Vec::new();
    let mut lineage_ops = Vec::new();
    let mut standalone_e_gains: HashMap<String, f64> = HashMap::new();
    let mut stop_reason = "HORIZON_T5_REACHED".to_string();

    for round in 1..=MAX_ROUNDS {
        let (parent_j, _, _, _) = compute_objective(arm, &parent.metrics, &parent.state, parent.metrics.cvar_0p20_arm);
        let proposals = generate_round_proposals(&parent.state, bracket);
        let mut compatible_count = 0_usize;
        let mut eligible_count = 0_usize;

        struct ScoredWinner {
            op_id: String,
            eval: CandidateArmEval,
            j: f64,
            delta_j: f64,
        }
        let mut best: Option<ScoredWinner> = None;

        for prop in proposals {
            let parent_id = parent.state.descriptor_id();
            let Some(next_st) = prop.next_state.clone() else {
                ledger_out.push(TransitionLedgerRow {
                    trajectory_id: tid.clone(),
                    arm_id: arm.name().to_string(),
                    observability_bracket: bracket.as_str().to_string(),
                    round,
                    parent_id,
                    op_id: prop.op_id,
                    candidate_id: "INCOMPATIBLE_OR_NOOP".to_string(),
                    params: prop.params,
                    active_dof: parent.state.active_dof(),
                    j_score: None,
                    parent_j_score: parent_j,
                    delta_j_over_parent: None,
                    p_tail: None,
                    p_gap: None,
                    p_cost: parent.state.p_cost(),
                    e_macro_arm: None,
                    marginal_comp: None,
                    marginal_ndcg10: None,
                    marginal_sens: None,
                    cvar_0p20: None,
                    composed_index_bytes_ord_tx: vec![],
                    dense_search_p95_us: None,
                    pack_p95_us: None,
                    dense_p95_us: None,
                    warm_alloc_grew: None,
                    eligible: false,
                    accepted: false,
                    disposition: "INCOMPATIBLE".to_string(),
                    rejection_reasons: prop.incompatible_reason.into_iter().collect(),
                    composition_interaction_tag: "null_standalone".to_string(),
                    foils_ord: None,
                    foils_tx: None,
                });
                continue;
            };
            compatible_count += 1;

            let cand_id = next_st.descriptor_id();
            let eval = if let Some(cached) = cache.get(&cand_id) {
                cached.clone()
            } else {
                let ev = evaluate_in_arm(arm, bracket, &next_st, ord, tx_opt, sentinels, unobservable, anc, false)?;
                cache.insert(cand_id.clone(), ev.clone());
                ev
            };

            let (j, p_tail, p_gap, p_cost) =
                compute_objective(arm, &eval.metrics, &next_st, parent.metrics.cvar_0p20_arm);
            let delta_j = round6(j - parent_j);
            let m_comp = round6(eval.metrics.macro_comp_arm - parent.metrics.macro_comp_arm);
            let m_ndcg = round6(eval.metrics.macro_ndcg10_arm - parent.metrics.macro_ndcg10_arm);
            let m_sens = eval
                .metrics
                .macro_sens_arm
                .zip(parent.metrics.macro_sens_arm)
                .map(|(a, b)| round6(a - b));

            let step_e_gain = eval.metrics.e_macro_arm - parent.metrics.e_macro_arm;
            if round == 1 {
                standalone_e_gains.insert(cand_id.clone(), step_e_gain);
            }
            let st_key = CandidateState {
                ..Default::default()
            };
            let _ = st_key;
            // Standalone key matching operator when applied to M00
            let mut single_op = CandidateState::incumbent();
            if next_st.m01 != parent.state.m01 {
                single_op.m01 = next_st.m01.clone();
            }
            if next_st.m02_1_idf != parent.state.m02_1_idf {
                single_op.m02_1_idf = next_st.m02_1_idf;
            }
            if next_st.m02_2_cov != parent.state.m02_2_cov {
                single_op.m02_2_cov = next_st.m02_2_cov;
            }
            if next_st.m03_1_field != parent.state.m03_1_field {
                single_op.m03_1_field = next_st.m03_1_field;
            }
            if next_st.m04_1_alias != parent.state.m04_1_alias {
                single_op.m04_1_alias = next_st.m04_1_alias;
            }
            if next_st.m04_2_morph != parent.state.m04_2_morph {
                single_op.m04_2_morph = next_st.m04_2_morph;
            }
            if next_st.m05_1_scope != parent.state.m05_1_scope {
                single_op.m05_1_scope = next_st.m05_1_scope;
            }
            if next_st.m05_2_passive != parent.state.m05_2_passive {
                single_op.m05_2_passive = next_st.m05_2_passive;
            }
            if next_st.m06 != parent.state.m06 {
                single_op.m06 = next_st.m06.clone();
            }
            let standalone_gain = standalone_e_gains
                .get(&single_op.descriptor_id())
                .copied()
                .unwrap_or(step_e_gain);
            let itag = interaction_tag(round, eval.eligibility.eligible, step_e_gain, standalone_gain);

            let mut rej = eval.eligibility.failures.clone();
            if eval.eligibility.eligible {
                eligible_count += 1;
                if delta_j < EARLY_STOP_MIN_DELTA_J {
                    rej.push(format!("BELOW_DELTA_J_THRESHOLD:{delta_j:.6}<{EARLY_STOP_MIN_DELTA_J:.3}"));
                }
            }

            if eval.eligibility.eligible {
                let replace = match &best {
                    None => true,
                    Some(cur) => {
                        if (j - cur.j).abs() > 1e-9 {
                            j > cur.j
                        } else {
                            // Locked tie-break: comp DESC, dof ASC, index_bytes ASC, dense_p95 ASC, candidate_id ASC
                            let c_ord = eval.metrics.macro_comp_arm.total_cmp(&cur.eval.metrics.macro_comp_arm);
                            if c_ord != std::cmp::Ordering::Equal {
                                c_ord == std::cmp::Ordering::Greater
                            } else {
                                let d1 = eval.state.active_dof();
                                let d2 = cur.eval.state.active_dof();
                                if d1 != d2 {
                                    d1 < d2
                                } else {
                                    let ib1 = eval.metrics.dense_index_bytes_ord + eval.metrics.dense_index_bytes_tx.unwrap_or(0);
                                    let ib2 = cur.eval.metrics.dense_index_bytes_ord + cur.eval.metrics.dense_index_bytes_tx.unwrap_or(0);
                                    if ib1 != ib2 {
                                        ib1 < ib2
                                    } else if (eval.metrics.dense_e2e_p95_us - cur.eval.metrics.dense_e2e_p95_us).abs() > 1e-6 {
                                        eval.metrics.dense_e2e_p95_us < cur.eval.metrics.dense_e2e_p95_us
                                    } else {
                                        cand_id < cur.eval.state.descriptor_id()
                                    }
                                }
                            }
                        }
                    }
                };
                if replace {
                    best = Some(ScoredWinner {
                        op_id: prop.op_id.clone(),
                        eval: eval.clone(),
                        j,
                        delta_j,
                    });
                }
            }

            ledger_out.push(TransitionLedgerRow {
                trajectory_id: tid.clone(),
                arm_id: arm.name().to_string(),
                observability_bracket: bracket.as_str().to_string(),
                round,
                parent_id,
                op_id: prop.op_id,
                candidate_id: cand_id,
                params: prop.params,
                active_dof: next_st.active_dof(),
                j_score: Some(j),
                parent_j_score: parent_j,
                delta_j_over_parent: Some(delta_j),
                p_tail: Some(p_tail),
                p_gap: Some(p_gap),
                p_cost,
                e_macro_arm: Some(eval.metrics.e_macro_arm),
                marginal_comp: Some(m_comp),
                marginal_ndcg10: Some(m_ndcg),
                marginal_sens: m_sens,
                cvar_0p20: Some(eval.metrics.cvar_0p20_arm),
                composed_index_bytes_ord_tx: vec![
                    Some(eval.metrics.dense_index_bytes_ord),
                    eval.metrics.dense_index_bytes_tx,
                ],
                dense_search_p95_us: Some(eval.metrics.dense_search_p95_us),
                pack_p95_us: Some(eval.metrics.pack_p95_us),
                dense_p95_us: Some(eval.metrics.dense_e2e_p95_us),
                warm_alloc_grew: Some(eval.metrics.warm_alloc_grew_count > 0),
                eligible: eval.eligibility.eligible,
                accepted: false, // updated cleanly below for the single accepted winner
                disposition: if eval.eligibility.eligible {
                    "ELIGIBLE_CANDIDATE".to_string()
                } else {
                    "DISQUALIFIED".to_string()
                },
                rejection_reasons: rej,
                composition_interaction_tag: itag,
                foils_ord: Some(eval.metrics.foils_ord),
                foils_tx: eval.metrics.foils_tx,
            });
        }

        let round_start_idx = ledger_out.len();
        let _ = round_start_idx;

        if let Some(w) = best {
            if w.delta_j >= EARLY_STOP_MIN_DELTA_J {
                // Verify Dense vs Proto parity for every accepted move!
                let parity_check = evaluate_in_arm(arm, bracket, &w.eval.state, ord, tx_opt, sentinels, unobservable, anc, true)?;
                ensure!(
                    parity_check.metrics.det_blake3_ord == w.eval.metrics.det_blake3_ord,
                    "Determinism drift during parity check for {tid} round {round}"
                );
                let wid = w.eval.state.descriptor_id();
                for row in ledger_out
                    .iter_mut()
                    .rev()
                    .take_while(|r| r.trajectory_id == tid && r.round == round)
                {
                    if row.candidate_id == wid && row.op_id == w.op_id {
                        row.accepted = true;
                        row.disposition = "ACCEPTED".to_string();
                        break;
                    }
                }
                lineage_ops.push(format!("R{round}: {} -> {}", w.op_id, wid));
                round_summaries.push(RoundSummary {
                    round,
                    parent_id: parent.state.descriptor_id(),
                    parent_j_score: parent_j,
                    proposals_total: compatible_count,
                    proposals_compatible: compatible_count,
                    proposals_eligible: eligible_count,
                    winner_candidate_id: wid,
                    winner_op_id: w.op_id,
                    winner_j_score: w.j,
                    winner_delta_j: w.delta_j,
                    accepted: true,
                    stop_reason: None,
                    parity_verified: true,
                });
                parent = w.eval;
                continue;
            } else {
                // Record M00_IDENTITY_INCUMBENT parent retention & stop early
                stop_reason = format!("EARLY_STOP_DELTA_J_BELOW_0.005 (best_delta={:.6})", w.delta_j);
                round_summaries.push(RoundSummary {
                    round,
                    parent_id: parent.state.descriptor_id(),
                    parent_j_score: parent_j,
                    proposals_total: compatible_count,
                    proposals_compatible: compatible_count,
                    proposals_eligible: eligible_count,
                    winner_candidate_id: parent.state.descriptor_id(),
                    winner_op_id: "M00_IDENTITY_INCUMBENT".to_string(),
                    winner_j_score: parent_j,
                    winner_delta_j: 0.0,
                    accepted: false,
                    stop_reason: Some(stop_reason.clone()),
                    parity_verified: true,
                });
                break;
            }
        } else {
            stop_reason = "EARLY_STOP_NO_ELIGIBLE_CANDIDATE".to_string();
            round_summaries.push(RoundSummary {
                round,
                parent_id: parent.state.descriptor_id(),
                parent_j_score: parent_j,
                proposals_total: compatible_count,
                proposals_compatible: compatible_count,
                proposals_eligible: eligible_count,
                winner_candidate_id: parent.state.descriptor_id(),
                winner_op_id: "M00_IDENTITY_INCUMBENT".to_string(),
                winner_j_score: parent_j,
                winner_delta_j: 0.0,
                accepted: false,
                stop_reason: Some(stop_reason.clone()),
                parity_verified: true,
            });
            break;
        }
    }

    // Final parity & freeze check on terminal descendant
    let final_parity = evaluate_in_arm(arm, bracket, &parent.state, ord, tx_opt, sentinels, unobservable, anc, true)?;
    let (final_j, _, _, _) = compute_objective(arm, &final_parity.metrics, &final_parity.state, final_parity.metrics.cvar_0p20_arm);
    let frozen = FrozenDescendant {
        trajectory_id: tid,
        arm_id: arm.name().to_string(),
        observability_bracket: bracket.as_str().to_string(),
        terminal_candidate_id: final_parity.state.descriptor_id(),
        rounds_completed: lineage_ops.len(),
        stop_reason,
        active_dof: final_parity.state.active_dof(),
        config_sha256: final_parity.metrics.config_sha256.clone(),
        det_blake3_ord: final_parity.metrics.det_blake3_ord.clone(),
        parity_verified_against_proto: true,
        selection_metrics: final_parity.metrics,
        final_j_score: final_j,
        lineage_ops,
        candidate_state: final_parity.state,
    };
    Ok((frozen, round_summaries))
}

/// Evaluates an already-FROZEN terminal descendant on `diagnostic_ge_v02` (`0` feedback into selection!).
fn evaluate_post_freeze_ge(desc: &FrozenDescendant, bracket: BracketKind, ge: &LoadedPacket) -> Result<PostFreezeGeEval> {
    let cfg = desc.candidate_state.to_variant_config(bracket);
    let use_helpers = cfg.m05_passive_max_window.is_some();
    let pkt = &ge.packet;
    let corpus_ref: HashMap<u64, &PassageRecord> = ge.corpus.iter().map(|(&id, p)| (id, p)).collect();
    let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
    let mut dscratch = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups(), use_helpers);
    let pidx = Gen02Index::build(&pkt.passages, pkt.multi_field, cfg.clone());
    let mut pscratch = EngineScratch::with_capacity(pkt.passages.len(), use_helpers);

    let mut dense_out = Vec::with_capacity(64);
    let mut scores_by_id = HashMap::with_capacity(128);
    let mut group_strengths = HashMap::with_capacity(128);
    let mut pool_ids = Vec::with_capacity(128);

    let mut search_p50s = Vec::with_capacity(pkt.queries.len());
    let mut pack_p50s = Vec::with_capacity(pkt.queries.len());
    let mut warm_alloc_grew = 0_usize;

    let mut comp_n = 0_usize;
    let mut ndcg_sum = 0.0_f64;
    let mut mrr_sum = 0.0_f64;
    let mut rec_sum = 0.0_f64;
    let mut stale_excl_n = 0_usize;
    let mut ge_foils = FoilAcc::default();
    let mut sens_pairs: HashMap<String, (String, Vec<bool>)> = HashMap::new();

    struct GeFamExtra {
        acc: FamAcc,
        tier: String,
        foils: FoilAcc,
    }
    let mut fams: BTreeMap<String, GeFamExtra> = BTreeMap::new();
    let mut rep_hash1 = blake3::Hasher::new();
    let mut rep_hash2 = blake3::Hasher::new();

    let mut g5f_n = 0_usize;
    let mut g5f_comp = 0_usize;
    let mut g5f_ndcg = 0.0_f64;
    let mut g4c_n = 0_usize;
    let mut g4c_comp = 0_usize;
    let mut g4c_ndcg = 0.0_f64;

    for q in &pkt.queries {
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
        search_p50s.push(lats[2]);

        let d_res = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
        let p_res = pidx.search(&q.text, pkt.primary_depth, &mut pscratch);
        match (&d_res, &p_res) {
            (Ok(_), Ok(pr)) => ensure!(dense_out == pr.menu_ids, "GE parity mismatch on {} {}", desc.trajectory_id, q.query_id),
            (Err(_), Err(_)) => {}
            _ => bail!("GE admission mismatch on {} {}", desc.trajectory_id, q.query_id),
        }

        let (comp, ndcg10, mrr10, rec24, stale_excl, foil_packed, w_above) = match d_res {
            Ok(_) => {
                let gcount = tokenize_qps_exact(&q.text).len();
                didx.extract_pool_evidence(&dscratch, gcount, &mut scores_by_id, &mut group_strengths, &mut pool_ids);
                for &id in &dense_out {
                    rep_hash1.update(&id.to_le_bytes());
                }
                let _ = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
                for &id in &dense_out {
                    rep_hash2.update(&id.to_le_bytes());
                }
                let mut plats = [0_u64; 5];
                let mut p_opt = None;
                for slot in &mut plats {
                    let tp = Instant::now();
                    let p = pack_for_cfg(
                        &dense_out,
                        &scores_by_id,
                        &group_strengths,
                        &q.witness_alternatives,
                        &q.semantic_foils,
                        &corpus_ref,
                        &ge.tok_counts,
                        pkt,
                        &cfg,
                    );
                    *slot = tp.elapsed().as_nanos() as u64;
                    p_opt = Some(p);
                }
                plats.sort_unstable();
                pack_p50s.push(plats[2]);
                let pack = p_opt.unwrap();
                let (rec, _cset, _pcset, ndcg, mrr) =
                    compute_ir(&dense_out, &pool_ids, &q.witness_alternatives, pkt.primary_depth);
                let w_score = q
                    .witness_alternatives
                    .iter()
                    .flat_map(|a| a.iter())
                    .filter_map(|w| scores_by_id.get(&w.passage_id).copied())
                    .fold(0.0_f64, f64::max);
                let f_score = q
                    .semantic_foils
                    .iter()
                    .filter_map(|f| scores_by_id.get(&f.passage_id).copied())
                    .fold(0.0_f64, f64::max);

                ge_foils.record(&pack);
                let entry = fams.entry(q.family_id.clone()).or_insert_with(|| GeFamExtra {
                    acc: FamAcc::new(),
                    tier: q.novelty_tier.clone(),
                    foils: FoilAcc::default(),
                });
                entry.foils.record(&pack);
                (pack.complete, ndcg, mrr, rec, pack.stale_evidence_excluded, pack.n_foils_packed > 0, w_score > f_score + 1e-6)
            }
            Err(_) => (false, 0.0, 0.0, 0.0, true, false, false),
        };

        comp_n += usize::from(comp);
        ndcg_sum += ndcg10;
        mrr_sum += mrr10;
        rec_sum += rec24;
        stale_excl_n += usize::from(stale_excl);

        if q.cell_id == "G5_MULTI_PASSAGE_AND_LEXICAL_FLOOD" {
            g5f_n += 1;
            g5f_comp += usize::from(comp);
            g5f_ndcg += ndcg10;
        }
        if q.axis == "G4" {
            g4c_n += 1;
            g4c_comp += usize::from(comp);
            g4c_ndcg += ndcg10;
        }

        let entry = fams.entry(q.family_id.clone()).or_insert_with(|| GeFamExtra {
            acc: FamAcc::new(),
            tier: q.novelty_tier.clone(),
            foils: FoilAcc::default(),
        });
        entry.acc.n += 1;
        entry.acc.comp += usize::from(comp);
        entry.acc.ndcg += ndcg10;
        entry.acc.stale_excl += usize::from(stale_excl);
        entry.acc.foil += usize::from(foil_packed);
        if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
            entry.acc.has_sens = true;
            if let Some(pg) = &q.pair_group_id {
                entry.acc.sens_pair_ids.push(pg.clone());
                let st = q.sub_type.as_deref().unwrap_or("unknown").to_string();
                let sp = sens_pairs.entry(pg.clone()).or_insert((st, Vec::new()));
                sp.1.push(w_above);
            }
        }
    }

    let h1 = rep_hash1.finalize().to_hex().to_string();
    let h2 = rep_hash2.finalize().to_hex().to_string();
    ensure!(h1 == h2, "GE non-determinism detected on {}", desc.trajectory_id);

    let fam_map: BTreeMap<String, FamAcc> = fams
        .iter()
        .map(|(k, v)| {
            (
                k.clone(),
                FamAcc {
                    n: v.acc.n,
                    comp: v.acc.comp,
                    ndcg: v.acc.ndcg,
                    stale_excl: v.acc.stale_excl,
                    foil: v.acc.foil,
                    has_sens: v.acc.has_sens,
                    sens_pair_ids: v.acc.sens_pair_ids.clone(),
                },
            )
        })
        .collect();
    let ge_ep = build_family_endpoints(&fam_map, &sens_pairs);
    let ge_cvar = round6(fractional_cvar_0p20(&ge_ep).map_err(|e| anyhow::anyhow!(e))?);
    let ge_utils: Vec<f64> = ge_ep
        .iter()
        .map(family_active_utility)
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| anyhow::anyhow!(e))?;
    let ge_e_macro = round6(ge_utils.iter().sum::<f64>() / ge_utils.len().max(1) as f64);

    let ge_family_breakdown = ge_ep
        .iter()
        .zip(ge_utils.iter())
        .map(|(ep, &u)| {
            let ex = &fams[&ep.family_id];
            let ft = ex.foils.finish();
            GeFamilyRow {
                family_id: ep.family_id.clone(),
                novelty_tier: ex.tier.clone(),
                n_queries: ep.n_queries,
                comp: round4(ep.comp),
                ndcg10: round4(ep.rank_ndcg10),
                sens: ep.sens.map(round4),
                excl: round4(ep.excl),
                utility: round6(u),
                any_foil_pack_rate: ft.any_foil_pack_rate,
                slot_foil_rate_micro: ft.slot_foil_rate_micro,
            }
        })
        .collect();

    search_p50s.sort_unstable();
    pack_p50s.sort_unstable();
    let s_p95 = round4(pct_u64(&search_p50s, 0.95) as f64 / 1000.0);
    let p_p95 = round4(pct_u64(&pack_p50s, 0.95) as f64 / 1000.0);
    let qn = pkt.queries.len().max(1) as f64;

    Ok(PostFreezeGeEval {
        trajectory_id: desc.trajectory_id.clone(),
        arm_id: desc.arm_id.clone(),
        observability_bracket: desc.observability_bracket.clone(),
        terminal_candidate_id: desc.terminal_candidate_id.clone(),
        config_sha256: desc.config_sha256.clone(),
        ge_n_queries: pkt.queries.len(),
        ge_n_families: ge_ep.len(),
        ge_sens_pairs_checked: sens_pairs.len(),
        ge_comp: round4(comp_n as f64 / qn),
        ge_ndcg10: round4(ndcg_sum / qn),
        ge_mrr10: round4(mrr_sum / qn),
        ge_recall24: round4(rec_sum / qn),
        ge_stale_excl_rate: round4(stale_excl_n as f64 / qn),
        ge_cvar_0p20: ge_cvar,
        ge_e_macro,
        ge_foils: ge_foils.finish(),
        ge_g2_adjacent_both_top1: sub_rate(&sens_pairs, "adjacent_reversal_control", "cleanroom_adjacent_ctrl"),
        ge_g2_nonadj_both_top1: sub_rate(&sens_pairs, "non_adjacent_intervening_modifier", "cleanroom_nonadj_modifier"),
        ge_g2_clause_cond_both_top1: sub_rate(&sens_pairs, "clause_separated_conditional", "cleanroom_clause_conditional"),
        ge_g2_negation_scope_both_top1: sub_rate(&sens_pairs, "negation_scope_clean_bag", "cleanroom_negation_scope"),
        ge_g2_passive_both_top1: sub_rate(&sens_pairs, "passive_voice_active_query", "cleanroom_passive_voice"),
        ge_g5_flood_comp: round4(g5f_comp as f64 / g5f_n.max(1) as f64),
        ge_g5_flood_ndcg10: round4(g5f_ndcg / g5f_n.max(1) as f64),
        ge_g4_cleanroom_comp: round4(g4c_comp as f64 / g4c_n.max(1) as f64),
        ge_g4_cleanroom_ndcg10: round4(g4c_ndcg / g4c_n.max(1) as f64),
        ge_dense_index_bytes: didx.footprint.total_index_bytes,
        ge_index_bytes_ratio_vs_frozen: round4(didx.footprint.total_index_bytes as f64 / FROZEN_GEN00_GE_INDEX_BYTES as f64),
        ge_dense_search_p95_us: s_p95,
        ge_pack_p95_us: p_p95,
        ge_dense_e2e_p95_us: round4(s_p95 + p_p95),
        ge_warm_alloc_grew: warm_alloc_grew,
        ge_parity_verified: true,
        ge_det_blake3: h1,
        ge_family_breakdown,
    })
}

fn verify_canonical_qps_untouched(repo_root: &Path) -> Result<()> {
    let qps_path = repo_root.join("phoenix-native/crates/phoenix-lexical-qps/src/lib.rs");
    ensure!(qps_path.exists(), "canonical QPS lib.rs missing");
    let st = std::process::Command::new("git")
        .args(["-C", &repo_root.to_string_lossy(), "status", "--porcelain", "phoenix-native/crates/phoenix-lexical-qps"])
        .output()
        .context("Running git status on canonical QPS")?;
    ensure!(
        st.status.success() && String::from_utf8_lossy(&st.stdout).trim().is_empty(),
        "Canonical phoenix-lexical-qps must remain clean"
    );
    Ok(())
}

fn exact_sens_pair_audit(pkt: &AtlasPacket) -> (usize, usize, BTreeMap<String, usize>) {
    let mut ids: BTreeSet<String> = BTreeSet::new();
    let mut sub_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut q_count = 0_usize;
    let mut by_sub: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
    for q in &pkt.queries {
        if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
            q_count += 1;
            if let Some(pg) = &q.pair_group_id {
                ids.insert(pg.clone());
                let st = q.sub_type.as_deref().unwrap_or("unknown").to_string();
                by_sub.entry(st).or_default().insert(pg.clone());
            }
        }
    }
    for (k, v) in by_sub {
        sub_counts.insert(k, v.len());
    }
    (ids.len(), q_count, sub_counts)
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let exp_dir = repo_root.join("experiments/genesis-gen-02");
    verify_canonical_qps_untouched(&repo_root)?;

    let splits = load_partitioned_splits(&repo_root)?;

    // Exact 36-vs-40 sensitivity-pair reconciliation before Round 1
    let (ord_p, ord_pq, _) = exact_sens_pair_audit(&splits.ord.packet);
    let (tx_p, tx_pq, tx_subs) = exact_sens_pair_audit(&splits.tx.packet);
    let (ge_p, ge_pq, ge_subs) = exact_sens_pair_audit(&splits.ge.packet);
    ensure!(ord_p == 0 && tx_p == 20 && tx_pq == 40 && ge_p == 20 && ge_pq == 40, "Unexpected sens pair counts");
    let reconciliation = serde_json::json!({
        "root_cause": "gen_02_preflight::verify_pf3_measurement_contract counted structural_sensitivity_pairs_tx_ge = 36 via a query_id suffix heuristic (_a / _ab), omitting 4 true_bag_identical pairs in negation_scope whose query_ids do not use _a/_ab suffixes.",
        "exact_counts_by_pair_group_id": {
            "ordinary_dev_v02": { "pairs": ord_p, "queries": ord_pq },
            "transfer_dev_v02": { "pairs": tx_p, "queries": tx_pq, "by_sub_type": tx_subs },
            "diagnostic_ge_v02": { "pairs": ge_p, "queries": ge_pq, "by_sub_type": ge_subs },
            "tx_plus_ge_total_pairs": tx_p + ge_p,
            "tx_plus_ge_total_queries": tx_pq + ge_pq
        },
        "phase2_enforced_contract": "validate_selection_packets requires exactly 20 TX pair_group_ids (40 queries) in OPT-DEV-POOLED and OPT-GEN before every selection evaluation; post-freeze G-E checks all 20 G-E pair_group_ids (40 queries)."
    });

    // Mandatory failure-injection verification BEFORE Round 1
    let containment_precheck =
        verify_split_containment_before_round_1(&splits.ord.packet, &splits.tx.packet, &splits.ge.packet);
    ensure!(
        containment_precheck.all_passed,
        "Split containment failure-injection suite failed: {containment_precheck:?}"
    );
    println!(
        "[PRECHECK] Split containment & scope verification: {}/{} PASSED",
        containment_precheck.passed_checks, containment_precheck.total_checks
    );

    let anc_ord = ArmAncestorReference {
        g_a_comp: 1.0,
        g_a_ndcg10: 0.9416,
        g4_slot_foil_rate: None,
        g5_len_slot_foil_rate: 0.7500,
        ord_index_bytes: FROZEN_GEN00_ORD_INDEX_BYTES,
        tx_index_bytes: None,
        p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
    };
    // Measure pure TX-scoped A0_INCUMBENT G4 slot foil rate (zero G-E influence in TX ancestor reference!)
    let mut anc_tx_probe = ArmAncestorReference {
        g_a_comp: 1.0,
        g_a_ndcg10: 0.9416,
        g4_slot_foil_rate: Some(1.0), // unbound while measuring A0 itself
        g5_len_slot_foil_rate: 0.7500,
        ord_index_bytes: FROZEN_GEN00_ORD_INDEX_BYTES,
        tx_index_bytes: Some(FROZEN_GEN00_TX_INDEX_BYTES),
        p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
    };
    let a0_tx_ref = evaluate_in_arm(
        ArmKind::OptDevPooled,
        BracketKind::NakedLexicalPos,
        &CandidateState::incumbent(),
        &splits.ord,
        Some(&splits.tx),
        &splits.sentinels,
        &splits.unobservable,
        &anc_tx_probe,
        false,
    )?;
    let tx_only_g4_foil = a0_tx_ref
        .metrics
        .foils_g4
        .as_ref()
        .context("missing A0 TX G4 telemetry")?
        .slot_foil_rate_macro;
    anc_tx_probe.g4_slot_foil_rate = Some(tx_only_g4_foil);
    let anc_tx = anc_tx_probe;
    println!("[PRECHECK] Pure TX-only A0 G4 slot_foil_rate baseline = {tx_only_g4_foil:.4} (floor <= {:.4})", tx_only_g4_foil + 0.05);

    let mut ledger_rows = Vec::new();
    let mut frozen_descendants = Vec::new();
    let mut round_summaries = BTreeMap::new();

    // Note: `splits.ge` is NEVER passed to `run_trajectory`!
    let arms = [
        (ArmKind::OptDevOrd, BracketKind::NakedLexicalPos, None, &anc_ord),
        (ArmKind::OptDevPooled, BracketKind::NakedLexicalPos, Some(&splits.tx), &anc_tx),
        (ArmKind::OptGen, BracketKind::NakedLexicalPos, Some(&splits.tx), &anc_tx),
        (ArmKind::OptDevOrd, BracketKind::ObservabilityBoundaryMeta, None, &anc_ord),
        (ArmKind::OptDevPooled, BracketKind::ObservabilityBoundaryMeta, Some(&splits.tx), &anc_tx),
        (ArmKind::OptGen, BracketKind::ObservabilityBoundaryMeta, Some(&splits.tx), &anc_tx),
    ];

    for (arm, bracket, tx_ref, anc_ref) in arms {
        let tid = trajectory_id(arm, bracket);
        println!("[RUN] Executing trajectory {tid} ...");
        let (desc, rsum) = run_trajectory(
            arm,
            bracket,
            &splits.ord,
            tx_ref,
            &splits.sentinels,
            &splits.unobservable,
            anc_ref,
            &mut ledger_rows,
        )?;
        println!(
            "  -> Frozen {tid}: terminal={}, J={:.4}, E_macro={:.4}, CVaR={:.4}, dof={}, p95={:.2}us, reason={}",
            desc.terminal_candidate_id,
            desc.final_j_score,
            desc.selection_metrics.e_macro_arm,
            desc.selection_metrics.cvar_0p20_arm,
            desc.active_dof,
            desc.selection_metrics.dense_e2e_p95_us,
            desc.stop_reason
        );
        round_summaries.insert(tid, rsum);
        frozen_descendants.push((bracket, desc));
    }

    // All 6 terminal descendants are now frozen; ONLY NOW evaluate `diagnostic_ge_v02`!
    println!("[POST-FREEZE] Evaluating frozen terminal descendants on diagnostic_ge_v02 ...");
    let mut post_freeze_ge = Vec::with_capacity(frozen_descendants.len());
    for (bracket, desc) in &frozen_descendants {
        let ge_ev = evaluate_post_freeze_ge(desc, *bracket, &splits.ge)?;
        println!(
            "  -> Post-Freeze G-E {}: comp={:.4}, ndcg10={:.4}, CVaR={:.4}, E_macro={:.4}, G5_FLOOD={:.4}, GE_bytes={:.3}x",
            ge_ev.trajectory_id,
            ge_ev.ge_comp,
            ge_ev.ge_ndcg10,
            ge_ev.ge_cvar_0p20,
            ge_ev.ge_e_macro,
            ge_ev.ge_g5_flood_comp,
            ge_ev.ge_index_bytes_ratio_vs_frozen
        );
        post_freeze_ge.push(ge_ev);
    }

    let final_trajectories: Vec<FrozenDescendant> = frozen_descendants.into_iter().map(|(_, d)| d).collect();

    let report = DiscoveryReportJson {
        schema: "genesis_gen.gen02_phase2_discovery_report/v1".to_string(),
        policy_id: "GEN-02-DISCOVERY-POLICY-LOCK-V02".to_string(),
        disposition: "GEN_02_PHASE_2_COMPARATIVE_DISCOVERY_COMPLETE_READY_FOR_DUAL_SCIENTIST_REVIEW".to_string(),
        canonical_qps_commit: "4daf48d04c9930255f2df05139f97343cc0c0f04".to_string(),
        prospective_consumed: false,
        split_containment_precheck: containment_precheck,
        reconciliation_36_vs_40: reconciliation,
        trajectories: final_trajectories,
        round_summaries,
        post_freeze_diagnostic_ge_eval: post_freeze_ge,
    };

    let ledger = TransitionLedgerJson {
        schema: "genesis_gen.gen02_phase2_transition_ledger/v1".to_string(),
        policy_id: "GEN-02-DISCOVERY-POLICY-LOCK-V02".to_string(),
        total_rows: ledger_rows.len(),
        rows: ledger_rows,
    };

    let res_dir = exp_dir.join("results");
    fs::create_dir_all(&res_dir)?;
    let report_path = res_dir.join("gen02_phase2_discovery_report_v01.json");
    let ledger_path = res_dir.join("gen02_phase2_transition_ledger_v01.json");
    fs::write(&report_path, serde_json::to_string_pretty(&report)?)?;
    fs::write(&ledger_path, serde_json::to_string_pretty(&ledger)?)?;

    let rep_bytes = fs::metadata(&report_path)?.len();
    let led_bytes = fs::metadata(&ledger_path)?.len();
    ensure!(rep_bytes <= 2 * 1024 * 1024, "Report JSON exceeds 2 MiB: {rep_bytes}");
    ensure!(led_bytes <= 2 * 1024 * 1024, "Ledger JSON exceeds 2 MiB: {led_bytes}");
    println!(
        "[DONE] Wrote {} ({rep_bytes} B) and {} ({led_bytes} B)",
        report_path.display(),
        ledger_path.display()
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use pack_eval::{AtlasQuery, SpanWitness};

    fn dummy_pkt(split_n_sens: usize, tier: &str) -> AtlasPacket {
        let mut queries = Vec::new();
        for i in 0..split_n_sens {
            for j in 0..2 {
                queries.push(AtlasQuery {
                    query_id: format!("q_{i}_{j}"),
                    axis: "G2".to_string(),
                    cell_id: "G2_CELL".to_string(),
                    novelty_tier: tier.to_string(),
                    family_id: format!("fam_{}", i % 4),
                    seed: 1,
                    intended_property: "SENSITIVITY".to_string(),
                    pair_group_id: Some(format!("pg_{i}")),
                    pair_contrast_type: Some("true_bag_identical".to_string()),
                    sub_type: Some("negation_scope_clean_bag".to_string()),
                    text: "a b c".to_string(),
                    outcome_insufficient: false,
                    incomplete_gold: false,
                    is_matched_collision_case: false,
                    is_zero_overlap_control: false,
                    expected_status: None,
                    sentinel_role: None,
                    witness_alternatives: vec![vec![SpanWitness {
                        passage_id: 1,
                        start_byte: 0,
                        end_byte: 5,
                        requires_attachment: false,
                    }]],
                    semantic_foils: vec![],
                });
            }
        }
        AtlasPacket {
            schema: "test".to_string(),
            packet_id: "pkt".to_string(),
            exposure_status: "dev".to_string(),
            depths: vec![24],
            primary_depth: 24,
            item_budget: 6,
            byte_budget: 2048,
            token_budget: Some(512),
            multi_field: true,
            passages: vec![],
            queries,
        }
    }

    #[test]
    fn test_packet_containment_and_20_pair_enforcement() {
        let ord = dummy_pkt(0, "G-A");
        let tx20 = dummy_pkt(20, "G-C");
        let tx18 = dummy_pkt(18, "G-C");
        let ge20 = dummy_pkt(20, "G-E");

        assert!(validate_selection_packets(ArmKind::OptDevOrd, &[("ordinary_dev_v02", &ord)]).is_ok());
        assert!(validate_selection_packets(ArmKind::OptDevOrd, &[("ordinary_dev_v02", &ord), ("transfer_dev_v02", &tx20)]).is_err());
        assert!(validate_selection_packets(ArmKind::OptDevPooled, &[("ordinary_dev_v02", &ord), ("transfer_dev_v02", &tx20)]).is_ok());
        assert!(validate_selection_packets(ArmKind::OptGen, &[("ordinary_dev_v02", &ord), ("transfer_dev_v02", &tx18)]).is_err());
        assert!(validate_selection_packets(ArmKind::OptGen, &[("ordinary_dev_v02", &ord), ("transfer_dev_v02", &tx20), ("diagnostic_ge_v02", &ge20)]).is_err());
    }

    #[test]
    fn test_bracket_exclusion_and_m013_supersession() {
        let p0 = CandidateState::incumbent();
        let prim = generate_round_proposals(&p0, BracketKind::NakedLexicalPos);
        assert!(prim.iter().all(|m| !m.op_id.starts_with("M06.1")));
        assert_eq!(prim.len(), 43);

        let sec = generate_round_proposals(&p0, BracketKind::ObservabilityBoundaryMeta);
        assert_eq!(sec.len(), 45);
        assert_eq!(sec.iter().filter(|m| m.op_id.starts_with("M06.1")).count(), 2);

        // M01.1 + M01.2 supersedes to M01.3 with dof=3
        let mut p_m011 = CandidateState::incumbent();
        p_m011.m01 = Some(policy::M01Spec::MenuOnly(0.50));
        assert_eq!(p_m011.active_dof(), 2);
        let props = generate_round_proposals(&p_m011, BracketKind::NakedLexicalPos);
        let upgraded = props.iter().find(|m| m.op_id.starts_with("M01.2")).unwrap().next_state.as_ref().unwrap();
        assert_eq!(upgraded.active_dof(), 3);
        assert!(upgraded.descriptor_id().starts_with("M01.3("));

        // Mutual exclusion M06.1 vs M06.2 inside Secondary bracket
        let mut p_m061 = CandidateState::incumbent();
        p_m061.m06 = Some(policy::M06Spec::MetaValidity(engine::TemporalMode::HardFilter));
        let props_m6 = generate_round_proposals(&p_m061, BracketKind::ObservabilityBoundaryMeta);
        let m062_moves: Vec<_> = props_m6.iter().filter(|m| m.op_id.starts_with("M06.2")).collect();
        assert_eq!(m062_moves.len(), 2);
        assert!(m062_moves.iter().all(|m| m.next_state.is_none() && m.incompatible_reason.is_some()));
    }

    #[test]
    fn test_audit_arm_scoped_fail_closed_and_na_distinction() {
        let anc = ArmAncestorReference {
            g_a_comp: 1.0,
            g_a_ndcg10: 0.9416,
            g4_slot_foil_rate: Some(0.1526),
            g5_len_slot_foil_rate: 0.7500,
            ord_index_bytes: FROZEN_GEN00_ORD_INDEX_BYTES,
            tx_index_bytes: Some(FROZEN_GEN00_TX_INDEX_BYTES),
            p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
        };
        let mut inp = ArmAuditInputs {
            arm: ArmKind::OptDevOrd,
            candidate_id: "A0".to_string(),
            g2_adjacent_both_top1: ScopedEndpoint::NotApplicableInArmScope,
            g2_nonadj_both_top1: ScopedEndpoint::NotApplicableInArmScope,
            g2_clause_cond_both_top1: ScopedEndpoint::NotApplicableInArmScope,
            g2_negation_scope_both_top1: ScopedEndpoint::NotApplicableInArmScope,
            tx_sens_pairs_checked: ScopedEndpoint::NotApplicableInArmScope,
            g4_comp: ScopedEndpoint::NotApplicableInArmScope,
            g4_ndcg10: ScopedEndpoint::NotApplicableInArmScope,
            g4_slot_foil_rate: ScopedEndpoint::NotApplicableInArmScope,
            index_bytes_tx: ScopedEndpoint::NotApplicableInArmScope,
            g1_ident_ord_comp: ScopedEndpoint::Present(1.0),
            g1_ident_ord_ndcg10: ScopedEndpoint::Present(1.0),
            g5_len_comp: ScopedEndpoint::Present(1.0),
            g5_len_ndcg10: ScopedEndpoint::Present(1.0),
            g5_len_slot_foil_rate: ScopedEndpoint::Present(0.75),
            invariance_flip_rate: ScopedEndpoint::Present(0.0),
            g6_explicit_comp: ScopedEndpoint::Present(1.0),
            g6_explicit_ndcg10: ScopedEndpoint::Present(1.0),
            g_a_comp: ScopedEndpoint::Present(1.0),
            g_a_ndcg10: ScopedEndpoint::Present(0.9416),
            index_bytes_ord: ScopedEndpoint::Present(FROZEN_GEN00_ORD_INDEX_BYTES),
            index_bytes_ge_selection: ScopedEndpoint::NotApplicableInArmScope,
            sentinels_hard_ok: ScopedEndpoint::Present(true),
            unobservable_comp_rate: ScopedEndpoint::Present(0.0),
            determinism_ok: ScopedEndpoint::Present(true),
            funnel_conservation_ok: ScopedEndpoint::Present(true),
            warm_alloc_grew_count: ScopedEndpoint::Present(0),
            dense_p95_us: ScopedEndpoint::Present(30.0),
        };
        assert!(audit_arm_scoped(&inp, &anc).eligible);

        // Missing TX metric in ORD is containment violation (not silently ignored!)
        inp.g2_adjacent_both_top1 = ScopedEndpoint::Missing;
        let d1 = audit_arm_scoped(&inp, &anc);
        assert!(!d1.eligible && !d1.containment_ok);

        // NaN fails closed
        inp.g2_adjacent_both_top1 = ScopedEndpoint::NotApplicableInArmScope;
        inp.g1_ident_ord_comp = ScopedEndpoint::Present(f64::NAN);
        assert!(!audit_arm_scoped(&inp, &anc).eligible);
    }

    #[test]
    fn test_foil_acc_accounting() {
        let mut acc = FoilAcc::default();
        acc.record(&ArmPackOutcome {
            order: vec![1, 2, 3],
            packed_text: vec![1, 2, 3, 4],
            used_bytes: 100,
            used_tokens: 20,
            complete: true,
            n_foils_packed: 1,
            n_stale_packed: 0,
            stale_evidence_excluded: true,
        });
        acc.record(&ArmPackOutcome {
            order: vec![5, 6],
            packed_text: vec![5, 6],
            used_bytes: 50,
            used_tokens: 10,
            complete: true,
            n_foils_packed: 0,
            n_stale_packed: 0,
            stale_evidence_excluded: true,
        });
        let tel = acc.finish();
        assert_eq!(tel.foils_packed_total + tel.non_foils_packed_total, tel.packed_items_total);
        assert_eq!(tel.packed_items_total, 6);
        assert_eq!(tel.foils_packed_total, 1);
        assert_eq!(tel.queries_with_any_foil, 1);
        assert!((tel.any_foil_pack_rate - 0.5).abs() < 1e-6);
        assert!((tel.slot_foil_rate_macro - 0.125).abs() < 1e-6);
    }
}
