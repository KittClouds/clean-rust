//! GEN-02b Bounded End-to-End Search-and-Pack Latency Metrology (`gen_02b_metrology`).
//!
//! Strictly executes bound protocol `GEN_02B_METROLOGY_PROTOCOL_LOCK_V01.json`:
//! - Preserves exact algorithmic behavior (`DenseIndex`, `pack_cost_normalized_density`, `pack_greedy`,
//!   all Phase 2 parameters, information brackets, and 272-query `ORD U TX` workload scope).
//! - Measures TRUE atomic per-query end-to-end search+extract+pack duration (`Instant::now` around
//!   the full operation) across 11 matched, interleaved cyclic-rotated sweeps after 1 warmup sweep.
//! - Verifies 100% `DenseIndex` vs `Gen02Index` parity, 0 warm `DenseScratch` alloc growth,
//!   structural/semantic/integrity floors, cumulative `IndexBytes`, and replays Round 4 decisions
//!   under `OPT-DEV-POOLED`, `OPT-GEN`, `OPT-DEV-POOLED+META`, and `OPT-GEN+META` using frozen
//!   `GEN-02-DISCOVERY-POLICY-LOCK-V02` objectives and the locked `88.8 us` ceiling.
//! - Rejects empty-slice aggregation fail-closed (`ensure!(count > 0)`).

#[allow(dead_code)]
#[path = "../../gen_02_phase1/src/engine.rs"]
mod engine;
#[allow(dead_code)]
#[path = "../../gen_02_phase1/src/pack_eval.rs"]
mod pack_eval;
#[allow(dead_code)]
#[path = "../../gen_02_preflight/src/auditor.rs"]
mod auditor;
#[allow(dead_code)]
#[path = "../../gen_02_phase2/src/containment.rs"]
mod containment;
#[allow(dead_code)]
#[path = "../../gen_02_phase2/src/dense_runtime.rs"]
mod dense_runtime;
#[allow(dead_code)]
#[path = "../../gen_02_phase2/src/policy.rs"]
mod policy;

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

use auditor::{fractional_cvar_0p20, family_active_utility, FamilyEndpoints};
use containment::{
    audit_arm_scoped, validate_selection_packets, ArmAncestorReference, ArmAuditInputs, ArmKind, ScopedEndpoint,
    ABSOLUTE_P95_CEILING_US, FROZEN_GEN00_ORD_INDEX_BYTES, FROZEN_GEN00_TX_INDEX_BYTES,
};
use dense_runtime::{DenseIndex, DenseScratch};
use engine::{EngineScratch, Gen02Index, VariantConfig};
use pack_eval::{
    minimum_feasible_alt, pack_cost_normalized_density, pack_greedy, passage_tokens_count, tokenize_qps_exact,
    ArmPackOutcome, AtlasPacket, PassageRecord,
};
use policy::{BracketKind, CandidateState, M01Spec, M06Spec};

const EARLY_STOP_MIN_DELTA_J: f64 = 0.005;
const TRANSFER_GAP_WEIGHT: f64 = 0.30;

#[derive(Deserialize)]
struct ProtocolLock {
    protocol_id: String,
    status: String,
    execution_authorized: bool,
    measurement_definition: ProtocolMeasDef,
    workload_scope: ProtocolWorkload,
    candidates_locked_count: usize,
}

#[derive(Deserialize)]
struct ProtocolMeasDef {
    warmup_sweeps: usize,
    measured_interleaved_sweeps: usize,
    absolute_p95_ceiling_us: f64,
}

#[derive(Deserialize)]
struct ProtocolWorkload {
    n_queries: usize,
    diagnostic_ge_excluded_from_replay: bool,
}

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
}

struct LoadedPacket {
    split_label: String,
    packet: AtlasPacket,
    corpus: HashMap<u64, PassageRecord>,
    tok_counts: HashMap<u64, usize>,
}

struct TargetSpec {
    label: String,
    role: String,
    arm_scope: ArmKind,
    bracket: BracketKind,
    state: CandidateState,
    parent_ref_label: Option<String>,
}

#[derive(Clone, Debug, Serialize)]
struct VariabilitySummary {
    n_queries: usize,
    n_sweeps: usize,
    per_query_median_p50_us: f64,
    per_query_median_p95_us: f64,
    per_query_median_p99_us: f64,
    sweep_p95_values_us: Vec<f64>,
    sweep_p95_mean_us: f64,
    sweep_p95_std_us: f64,
    sweep_p95_median_us: f64,
    sweep_p95_iqr_us: f64,
    sweep_p95_min_us: f64,
    sweep_p95_max_us: f64,
    pooled_all_sweeps_p95_us: f64,
    marginal_search_p95_us: f64,
    marginal_pack_p95_us: f64,
    marginal_sum_p95_us: f64,
    sum_minus_paired_p95_us: f64,
}

#[derive(Clone, Debug, Serialize)]
struct TargetMetrologyResult {
    label: String,
    role: String,
    bracket: String,
    candidate_id: String,
    active_dof: usize,
    parent_ref_label: Option<String>,
    config_sha256: String,
    det_blake3_ord: String,
    parity_verified: bool,
    warm_alloc_grew_count: usize,
    non_latency_floors_ok: bool,
    non_latency_failures: Vec<String>,
    passes_88p8_paired_p95: bool,
    e2e_eligible_in_arm: bool,
    all_failures_with_paired_p95: Vec<String>,
    e_macro_arm: f64,
    e_macro_ord: f64,
    e_macro_tx: f64,
    cvar_0p20_arm: f64,
    macro_comp_arm: f64,
    macro_ndcg10_arm: f64,
    macro_sens_arm: f64,
    index_bytes_ord: usize,
    index_bytes_tx: usize,
    latency: VariabilitySummary,
}

#[derive(Clone, Debug, Serialize)]
struct Round4ReplayRow {
    candidate_label: String,
    candidate_id: String,
    active_dof: usize,
    j_score: f64,
    delta_j_over_parent: f64,
    paired_e2e_p95_us: f64,
    marginal_sum_p95_us: f64,
    eligible_with_paired_p95: bool,
    clears_delta_j_0p005: bool,
    failures: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
struct Round4TrajectoryReplay {
    trajectory_id: String,
    bracket: String,
    frozen_phase2_parent_id: String,
    parent_j_score: f64,
    parent_paired_e2e_p95_us: f64,
    parent_marginal_sum_p95_us: f64,
    proposals: Vec<Round4ReplayRow>,
    replayed_decision: String,
    replayed_winner_id: String,
    replayed_winner_delta_j: f64,
    phase2_original_decision: String,
    decision_changed_under_corrected_metrology: bool,
}

#[derive(Serialize)]
struct Gen02bReport {
    schema: String,
    protocol_id: String,
    disposition: String,
    canonical_qps_commit: String,
    canonical_qps_clean: bool,
    prospective_consumed: bool,
    original_phase2_preserved_unmodified: bool,
    tx_sens_pairs_verified: usize,
    a0_tx_g4_slot_foil_rate: f64,
    candidates_measured: Vec<TargetMetrologyResult>,
    round4_replays: Vec<Round4TrajectoryReplay>,
}

fn round4(x: f64) -> f64 {
    (x * 10000.0).round() / 10000.0
}

fn round6(x: f64) -> f64 {
    (x * 1_000_000.0).round() / 1_000_000.0
}

fn pct_u64(sorted: &[u64], q: f64) -> u64 {
    assert!(!sorted.is_empty(), "EMPTY_SLICE_PCT_U64");
    let idx = ((sorted.len() - 1) as f64 * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn pct_f64(sorted: &[f64], q: f64) -> f64 {
    assert!(!sorted.is_empty(), "EMPTY_SLICE_PCT_F64");
    let idx = ((sorted.len() - 1) as f64 * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn blake3_file(path: &Path) -> Result<String> {
    let bytes = fs::read(path).with_context(|| format!("Reading {}", path.display()))?;
    Ok(blake3::hash(&bytes).to_hex().to_string())
}

fn blake3_json<T: Serialize>(val: &T) -> Result<String> {
    Ok(blake3::hash(serde_json::to_string(val)?.as_bytes()).to_hex().to_string())
}

fn ensure_non_empty_div(sum: f64, count: usize, ctx_label: &str) -> Result<f64> {
    ensure!(count > 0, "EMPTY_SLICE_AGGREGATION_REJECTED:{ctx_label}");
    Ok(sum / count as f64)
}

fn load_authorized_dev_splits(repo_root: &Path) -> Result<(LoadedPacket, LoadedPacket, LoadedPacket, LoadedPacket)> {
    let allow_path = repo_root.join("experiments/genesis-gen-00/data/packet_allowlist_v02.json");
    let manifest: AllowlistManifest = serde_json::from_str(&fs::read_to_string(&allow_path)?)?;
    let mut map: HashMap<String, LoadedPacket> = HashMap::new();
    for entry in manifest.packets {
        if entry.split_label == "diagnostic_ge_v02" {
            // Strictly excluded from GEN-02b selection metrology & Round 4 replay!
            continue;
        }
        let ppath = PathBuf::from(&entry.path);
        ensure!(blake3_file(&ppath)? == entry.blake3, "Allowlist mismatch for {}", entry.packet_id);
        let packet: AtlasPacket = serde_json::from_str(&fs::read_to_string(&ppath)?)?;
        let mut corpus = HashMap::with_capacity(packet.passages.len());
        let mut tok_counts = HashMap::with_capacity(packet.passages.len());
        for p in &packet.passages {
            corpus.insert(p.id, p.clone());
            tok_counts.insert(p.id, passage_tokens_count(p));
        }
        map.insert(entry.split_label.clone(), LoadedPacket { split_label: entry.split_label, packet, corpus, tok_counts });
    }
    Ok((
        map.remove("ordinary_dev_v02").context("missing ordinary_dev_v02")?,
        map.remove("transfer_dev_v02").context("missing transfer_dev_v02")?,
        map.remove("sentinels_v02").context("missing sentinels_v02")?,
        map.remove("diag_unobservable_v02").context("missing diag_unobservable_v02")?,
    ))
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
            menu_ids, scores_by_id, group_strengths, alts, foils, corpus, tok_counts,
            pkt.item_budget, pkt.byte_budget, pkt.token_budget, alpha, beta,
        )
    } else {
        pack_greedy(
            menu_ids, alts, foils, corpus, tok_counts,
            pkt.item_budget, pkt.byte_budget, pkt.token_budget,
        )
    }
}

fn m01_trio(l: f64, a: f64, b: f64) -> Option<M01Spec> {
    Some(M01Spec::Combined(l, a, b))
}

fn build_locked_targets() -> Vec<TargetSpec> {
    let mut out = Vec::new();
    out.push(TargetSpec {
        label: "A0_ANCHOR".to_string(),
        role: "anchor".to_string(),
        arm_scope: ArmKind::OptDevPooled,
        bracket: BracketKind::NakedLexicalPos,
        state: CandidateState::incumbent(),
        parent_ref_label: None,
    });

    let pooled_primary = CandidateState {
        m01: m01_trio(0.25, 0.25, 0.25),
        m04_1_alias: Some(0.85),
        m06: Some(M06Spec::TextStale(0.10)),
        ..Default::default()
    };
    let gen_primary = CandidateState {
        m01: m01_trio(0.25, 0.10, 0.25),
        m04_1_alias: Some(0.85),
        m06: Some(M06Spec::TextStale(0.10)),
        ..Default::default()
    };
    let pooled_meta = CandidateState {
        m01: m01_trio(0.25, 0.25, 0.50),
        m04_1_alias: Some(0.85),
        m06: Some(M06Spec::MetaValidity(engine::TemporalMode::HardFilter)),
        ..Default::default()
    };
    let gen_meta = CandidateState {
        m01: m01_trio(0.25, 0.25, 0.25),
        m04_1_alias: Some(0.85),
        m06: Some(M06Spec::MetaValidity(engine::TemporalMode::HardFilter)),
        ..Default::default()
    };

    let families = [
        ("POOLED_PRIMARY", ArmKind::OptDevPooled, BracketKind::NakedLexicalPos, pooled_primary),
        ("GEN_PRIMARY", ArmKind::OptGen, BracketKind::NakedLexicalPos, gen_primary),
        ("POOLED_META", ArmKind::OptDevPooled, BracketKind::ObservabilityBoundaryMeta, pooled_meta),
        ("GEN_META", ArmKind::OptGen, BracketKind::ObservabilityBoundaryMeta, gen_meta),
    ];

    for (tag, arm, br, parent) in families {
        let p_label = format!("{tag}_PARENT");
        out.push(TargetSpec {
            label: p_label.clone(),
            role: "frozen_parent".to_string(),
            arm_scope: arm,
            bracket: br,
            state: parent.clone(),
            parent_ref_label: None,
        });
        for &w in &[6_u32, 8] {
            for &b in &[0.85_f32, 1.00] {
                let mut child = parent.clone();
                child.m05_2_passive = Some((w, b));
                let wl = format!("w{w}_b{}", format!("{b:.2}").replace('.', "p"));
                out.push(TargetSpec {
                    label: format!("{tag}_M05.2_{wl}"),
                    role: "r4_m052_proposal".to_string(),
                    arm_scope: arm,
                    bracket: br,
                    state: child,
                    parent_ref_label: Some(p_label.clone()),
                });
            }
        }
    }
    out
}

struct SemanticFloorEval {
    parity_verified: bool,
    warm_alloc_grew_count: usize,
    det_blake3_ord: String,
    audit_inputs: ArmAuditInputs,
    e_macro_arm: f64,
    e_macro_ord: f64,
    e_macro_tx: f64,
    cvar_0p20_arm: f64,
    macro_comp_arm: f64,
    macro_ndcg10_arm: f64,
    macro_sens_arm: f64,
    index_bytes_ord: usize,
    index_bytes_tx: usize,
    tx_sens_pairs_checked: usize,
    g4_slot_foil_rate: f64,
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
        Self { n: 0, comp: 0, ndcg: 0.0, stale_excl: 0, foil: 0, has_sens: false, sens_pair_ids: Vec::new() }
    }
}

fn verify_semantics_and_floors(
    target: &TargetSpec,
    ord: &LoadedPacket,
    tx: &LoadedPacket,
    sentinels: &LoadedPacket,
    unobservable: &LoadedPacket,
    anc_g4_foil: Option<f64>,
) -> Result<SemanticFloorEval> {
    validate_selection_packets(target.arm_scope, &[(&ord.split_label, &ord.packet), (&tx.split_label, &tx.packet)])?;
    let cfg = target.state.to_variant_config(target.bracket);
    let use_helpers = cfg.m05_passive_max_window.is_some();

    let mut warm_alloc_grew = 0_usize;
    let mut sent_ok = true;
    let mut unobs_comp = 0_usize;
    let mut funnel_ok = true;
    let mut sens_pairs: HashMap<String, (String, Vec<bool>)> = HashMap::new();
    let mut inv_pairs: HashMap<String, Vec<(bool, u64)>> = HashMap::new();

    let (mut g1_n, mut g1_c, mut g1_ndcg) = (0_usize, 0_usize, 0.0_f64);
    let (mut g4_n, mut g4_c, mut g4_ndcg, mut g4_foil) = (0_usize, 0_usize, 0.0_f64, 0.0_f64);
    let (mut g5_n, mut g5_c, mut g5_ndcg, mut g5_foil) = (0_usize, 0_usize, 0.0_f64, 0.0_f64);
    let (mut g6_n, mut g6_c, mut g6_ndcg) = (0_usize, 0_usize, 0.0_f64);
    let (mut ga_n, mut ga_c, mut ga_ndcg) = (0_usize, 0_usize, 0.0_f64);

    let mut ord_fams: BTreeMap<String, FamAcc> = BTreeMap::new();
    let mut tx_fams: BTreeMap<String, FamAcc> = BTreeMap::new();
    let mut idx_ord = 0_usize;
    let mut idx_tx = 0_usize;

    let mut dense_out = Vec::with_capacity(64);
    let mut scores_by_id = HashMap::with_capacity(128);
    let mut group_strengths = HashMap::with_capacity(128);
    let mut pool_ids = Vec::with_capacity(128);
    let mut rep_h1 = blake3::Hasher::new();
    let mut rep_h2 = blake3::Hasher::new();

    for lp in [ord, tx, sentinels, unobservable] {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut dscratch = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups(), use_helpers);
        let pidx = Gen02Index::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut pscratch = EngineScratch::with_capacity(pkt.passages.len(), use_helpers);

        match lp.split_label.as_str() {
            "ordinary_dev_v02" => idx_ord = didx.footprint.total_index_bytes,
            "transfer_dev_v02" => idx_tx = didx.footprint.total_index_bytes,
            _ => {}
        }
        let is_unobs = lp.split_label == "diag_unobservable_v02";
        let is_sent = lp.split_label == "sentinels_v02";

        for q in &pkt.queries {
            // Warmup & strict zero-alloc verification on DenseScratch
            let _ = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
            let snap0 = dscratch.alloc_snapshot();
            let d_res = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
            if dscratch.alloc_snapshot() != snap0 {
                warm_alloc_grew += 1;
            }
            let p_res = pidx.search(&q.text, pkt.primary_depth, &mut pscratch);
            match (&d_res, &p_res) {
                (Ok(_), Ok(pr)) => ensure!(dense_out == pr.menu_ids, "PARITY_MISMATCH {} {}", target.label, q.query_id),
                (Err(_), Err(_)) => {}
                _ => bail!("ADMISSION_MISMATCH {} {}", target.label, q.query_id),
            }

            let (comp, ndcg10, stale_excl, foil_packed, slot_rate, w_above, msig) = match d_res {
                Ok(_) => {
                    let gcount = tokenize_qps_exact(&q.text).len();
                    didx.extract_pool_evidence(&dscratch, gcount, &mut scores_by_id, &mut group_strengths, &mut pool_ids);
                    if lp.split_label == "ordinary_dev_v02" {
                        for &id in &dense_out { rep_h1.update(&id.to_le_bytes()); }
                        let _ = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
                        for &id in &dense_out { rep_h2.update(&id.to_le_bytes()); }
                    }
                    let pack = pack_for_cfg(
                        &dense_out, &scores_by_id, &group_strengths,
                        &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt, &cfg,
                    );
                    if pack.complete && pack.packed_text.is_empty() {
                        funnel_ok = false;
                    }
                    let (_, _, _, ndcg, _) = pack_eval::compute_ir(&dense_out, &pool_ids, &q.witness_alternatives, pkt.primary_depth);
                    let w_sc = q.witness_alternatives.iter().flat_map(|a| a.iter()).filter_map(|w| scores_by_id.get(&w.passage_id).copied()).fold(0.0_f64, f64::max);
                    let f_sc = q.semantic_foils.iter().filter_map(|f| scores_by_id.get(&f.passage_id).copied()).fold(0.0_f64, f64::max);
                    let mut h = blake3::Hasher::new();
                    for &id in &pack.packed_text { h.update(&id.to_le_bytes()); }
                    let sig = u64::from_le_bytes(h.finalize().as_bytes()[..8].try_into().unwrap());
                    let sr = if pack.packed_text.is_empty() { 0.0 } else { pack.n_foils_packed as f64 / pack.packed_text.len() as f64 };
                    (pack.complete, ndcg, pack.stale_evidence_excluded, pack.n_foils_packed > 0, sr, w_sc > f_sc + 1e-6, sig)
                }
                Err(_) => (false, 0.0, true, false, 0.0, false, 0_u64),
            };

            if is_unobs {
                if comp { unobs_comp += 1; }
                continue;
            }
            if is_sent {
                if let Some(exp) = &q.expected_status {
                    if matches!(exp.as_str(), "A1QueryAdmissionRejected" | "A2CorpusAbsentInsufficient" | "A3IncompleteGoldTruth" | "A4EvidenceBudgetInfeasible" | "P1LexicalObservabilityCeiling" | "Complete") {
                        let ok = match exp.as_str() {
                            "A4EvidenceBudgetInfeasible" => !minimum_feasible_alt(&q.witness_alternatives, None, &corpus_ref, &lp.tok_counts, pkt.item_budget, pkt.byte_budget, pkt.token_budget) && !comp,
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
                fa.n += 1; fa.comp += usize::from(comp); fa.ndcg += ndcg10; fa.stale_excl += usize::from(stale_excl); fa.foil += usize::from(foil_packed);
                if q.cell_id == "G1_COMPOUND_IDENTIFIERS" { g1_n += 1; g1_c += usize::from(comp); g1_ndcg += ndcg10; }
                if q.cell_id == "G5_BOILERPLATE_LENGTH_SHIFT" { g5_n += 1; g5_c += usize::from(comp); g5_ndcg += ndcg10; g5_foil += slot_rate; }
                if q.cell_id == "G6_EXPLICIT_VERSION_OR_ASOF" { g6_n += 1; g6_c += usize::from(comp); g6_ndcg += ndcg10; }
                if q.novelty_tier == "G-A" { ga_n += 1; ga_c += usize::from(comp); ga_ndcg += ndcg10; }
                if q.intended_property == "INVARIANCE" {
                    if let Some(pg) = &q.pair_group_id { inv_pairs.entry(pg.clone()).or_default().push((comp, msig)); }
                }
            } else if lp.split_label == "transfer_dev_v02" {
                let fa = tx_fams.entry(q.family_id.clone()).or_insert_with(FamAcc::new);
                fa.n += 1; fa.comp += usize::from(comp); fa.ndcg += ndcg10; fa.stale_excl += usize::from(stale_excl); fa.foil += usize::from(foil_packed);
                if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                    fa.has_sens = true;
                    if let Some(pg) = &q.pair_group_id {
                        fa.sens_pair_ids.push(pg.clone());
                        let st = q.sub_type.as_deref().unwrap_or("unknown").to_string();
                        sens_pairs.entry(pg.clone()).or_insert((st, Vec::new())).1.push(w_above);
                    }
                }
                if q.axis == "G4" { g4_n += 1; g4_c += usize::from(comp); g4_ndcg += ndcg10; g4_foil += slot_rate; }
            }
        }
    }

    let h1 = rep_h1.finalize().to_hex().to_string();
    let h2 = rep_h2.finalize().to_hex().to_string();
    ensure!(h1 == h2, "NONDETERMINISTIC_MENU on {}", target.label);

    let sub_rate = |s1: &str, s2: &str| -> Result<f64> {
        let mut tot = 0_usize;
        let mut ok = 0_usize;
        for (st, res) in sens_pairs.values() {
            if st == s1 || st == s2 {
                tot += 1;
                if res.len() >= 2 && res.iter().all(|&b| b) { ok += 1; }
            }
        }
        ensure!(tot > 0, "EMPTY_SENS_SUBSTRATUM:{s1}/{s2}");
        Ok(round4(ok as f64 / tot as f64))
    };

    ensure!(!inv_pairs.is_empty(), "EMPTY_INVARIANCE_PAIRS");
    let inv_flips = inv_pairs.values().filter(|v| v.iter().any(|&o| o != v[0])).count();
    let inv_flip_rate = round4(inv_flips as f64 / inv_pairs.len() as f64);

    let build_eps = |map: &BTreeMap<String, FamAcc>| -> Vec<FamilyEndpoints> {
        map.iter().map(|(fid, a)| {
            let d = a.n.max(1) as f64;
            let s = if a.has_sens {
                let uniq: HashSet<&String> = a.sens_pair_ids.iter().collect();
                let ok = uniq.iter().filter(|pg| sens_pairs.get(**pg).is_some_and(|x| x.1.len() >= 2 && x.1.iter().all(|&b| b))).count();
                Some(ok as f64 / uniq.len().max(1) as f64)
            } else { None };
            FamilyEndpoints {
                family_id: fid.clone(), n_queries: a.n, comp: a.comp as f64 / d, rank_ndcg10: a.ndcg / d, sens: s,
                excl: 0.5 * (a.stale_excl as f64 / d) + 0.5 * (1.0 - a.foil as f64 / d),
            }
        }).collect()
    };

    let ord_ep = build_eps(&ord_fams);
    let tx_ep = build_eps(&tx_fams);
    let e_ord = ensure_non_empty_div(ord_ep.iter().map(family_active_utility).collect::<Result<Vec<_>, _>>().map_err(|e| anyhow::anyhow!(e))?.iter().sum::<f64>(), ord_ep.len(), "ord_ep")?;
    let e_tx = ensure_non_empty_div(tx_ep.iter().map(family_active_utility).collect::<Result<Vec<_>, _>>().map_err(|e| anyhow::anyhow!(e))?.iter().sum::<f64>(), tx_ep.len(), "tx_ep")?;

    let mut arm_ep = ord_ep;
    arm_ep.extend(tx_ep);
    let e_arm = ensure_non_empty_div(arm_ep.iter().map(family_active_utility).collect::<Result<Vec<_>, _>>().map_err(|e| anyhow::anyhow!(e))?.iter().sum::<f64>(), arm_ep.len(), "arm_ep")?;
    let cvar_arm = fractional_cvar_0p20(&arm_ep).map_err(|e| anyhow::anyhow!(e))?;
    let macro_comp = ensure_non_empty_div(arm_ep.iter().map(|f| f.comp).sum::<f64>(), arm_ep.len(), "comp")?;
    let macro_ndcg = ensure_non_empty_div(arm_ep.iter().map(|f| f.rank_ndcg10).sum::<f64>(), arm_ep.len(), "ndcg")?;
    let sens_vals: Vec<f64> = arm_ep.iter().filter_map(|f| f.sens).collect();
    let macro_sens = ensure_non_empty_div(sens_vals.iter().sum::<f64>(), sens_vals.len(), "sens")?;

    let g4_sfr = round4(ensure_non_empty_div(g4_foil, g4_n, "G4")?);
    let g5_sfr = round4(ensure_non_empty_div(g5_foil, g5_n, "G5_LEN")?);
    let audit_inputs = ArmAuditInputs {
        arm: target.arm_scope,
        candidate_id: cfg.id.clone(),
        g2_adjacent_both_top1: ScopedEndpoint::Present(sub_rate("adjacent_reversal_control", "cleanroom_adjacent_ctrl")?),
        g2_nonadj_both_top1: ScopedEndpoint::Present(sub_rate("non_adjacent_intervening_modifier", "cleanroom_nonadj_modifier")?),
        g2_clause_cond_both_top1: ScopedEndpoint::Present(sub_rate("clause_separated_conditional", "cleanroom_clause_conditional")?),
        g2_negation_scope_both_top1: ScopedEndpoint::Present(sub_rate("negation_scope_clean_bag", "cleanroom_negation_scope")?),
        tx_sens_pairs_checked: ScopedEndpoint::Present(sens_pairs.len()),
        g4_comp: ScopedEndpoint::Present(round4(ensure_non_empty_div(g4_c as f64, g4_n, "G4")?)),
        g4_ndcg10: ScopedEndpoint::Present(round4(ensure_non_empty_div(g4_ndcg, g4_n, "G4")?)),
        g4_slot_foil_rate: ScopedEndpoint::Present(g4_sfr),
        index_bytes_tx: ScopedEndpoint::Present(idx_tx),
        g1_ident_ord_comp: ScopedEndpoint::Present(round4(ensure_non_empty_div(g1_c as f64, g1_n, "G1")?)),
        g1_ident_ord_ndcg10: ScopedEndpoint::Present(round4(ensure_non_empty_div(g1_ndcg, g1_n, "G1")?)),
        g5_len_comp: ScopedEndpoint::Present(round4(ensure_non_empty_div(g5_c as f64, g5_n, "G5_LEN")?)),
        g5_len_ndcg10: ScopedEndpoint::Present(round4(ensure_non_empty_div(g5_ndcg, g5_n, "G5_LEN")?)),
        g5_len_slot_foil_rate: ScopedEndpoint::Present(g5_sfr),
        invariance_flip_rate: ScopedEndpoint::Present(inv_flip_rate),
        g6_explicit_comp: ScopedEndpoint::Present(round4(ensure_non_empty_div(g6_c as f64, g6_n, "G6")?)),
        g6_explicit_ndcg10: ScopedEndpoint::Present(round4(ensure_non_empty_div(g6_ndcg, g6_n, "G6")?)),
        g_a_comp: ScopedEndpoint::Present(round4(ensure_non_empty_div(ga_c as f64, ga_n, "G-A")?)),
        g_a_ndcg10: ScopedEndpoint::Present(round4(ensure_non_empty_div(ga_ndcg, ga_n, "G-A")?)),
        index_bytes_ord: ScopedEndpoint::Present(idx_ord),
        index_bytes_ge_selection: ScopedEndpoint::NotApplicableInArmScope,
        sentinels_hard_ok: ScopedEndpoint::Present(sent_ok),
        unobservable_comp_rate: ScopedEndpoint::Present(round4(ensure_non_empty_div(unobs_comp as f64, unobservable.packet.queries.len(), "UNOBS")?)),
        determinism_ok: ScopedEndpoint::Present(true),
        funnel_conservation_ok: ScopedEndpoint::Present(funnel_ok),
        warm_alloc_grew_count: ScopedEndpoint::Present(warm_alloc_grew),
        dense_p95_us: ScopedEndpoint::Present(0.0), // Placeholder; re-evaluated with true paired e2e p95 below!
    };
    let _ = anc_g4_foil;

    Ok(SemanticFloorEval {
        parity_verified: true,
        warm_alloc_grew_count: warm_alloc_grew,
        det_blake3_ord: h1,
        audit_inputs,
        e_macro_arm: round6(e_arm),
        e_macro_ord: round6(e_ord),
        e_macro_tx: round6(e_tx),
        cvar_0p20_arm: round6(cvar_arm),
        macro_comp_arm: round6(macro_comp),
        macro_ndcg10_arm: round6(macro_ndcg),
        macro_sens_arm: round6(macro_sens),
        index_bytes_ord: idx_ord,
        index_bytes_tx: idx_tx,
        tx_sens_pairs_checked: sens_pairs.len(),
        g4_slot_foil_rate: g4_sfr,
    })
}

fn summarize_variability(
    e2e_samples: &[Vec<u64>], // [sweep][q_idx]
    marg_search: &[u64],
    marg_pack: &[u64],
) -> Result<VariabilitySummary> {
    let n_sweeps = e2e_samples.len();
    ensure!(n_sweeps > 0, "EMPTY_SWEEPS");
    let n_queries = e2e_samples[0].len();
    ensure!(n_queries > 0, "EMPTY_QUERIES");

    let mut per_q_medians = Vec::with_capacity(n_queries);
    let mut pooled = Vec::with_capacity(n_sweeps * n_queries);
    for q_idx in 0..n_queries {
        let mut q_vals: Vec<u64> = e2e_samples.iter().map(|sw| sw[q_idx]).collect();
        pooled.extend_from_slice(&q_vals);
        q_vals.sort_unstable();
        per_q_medians.push(q_vals[n_sweeps / 2]);
    }
    per_q_medians.sort_unstable();
    pooled.sort_unstable();

    let mut sweep_p95s: Vec<f64> = Vec::with_capacity(n_sweeps);
    for sw in e2e_samples {
        let mut sorted = sw.clone();
        sorted.sort_unstable();
        sweep_p95s.push(round4(pct_u64(&sorted, 0.95) as f64 / 1000.0));
    }

    let mean = sweep_p95s.iter().sum::<f64>() / n_sweeps as f64;
    let var = sweep_p95s.iter().map(|&v| (v - mean).powi(2)).sum::<f64>() / (n_sweeps.max(2) - 1) as f64;
    let mut sw_sorted = sweep_p95s.clone();
    sw_sorted.sort_by(|a, b| a.total_cmp(b));
    let q25 = pct_f64(&sw_sorted, 0.25);
    let q75 = pct_f64(&sw_sorted, 0.75);

    let mut ms = marg_search.to_vec();
    let mut mp = marg_pack.to_vec();
    ms.sort_unstable();
    mp.sort_unstable();
    let ms_p95 = round4(pct_u64(&ms, 0.95) as f64 / 1000.0);
    let mp_p95 = round4(pct_u64(&mp, 0.95) as f64 / 1000.0);
    let paired_p95 = round4(pct_u64(&per_q_medians, 0.95) as f64 / 1000.0);

    Ok(VariabilitySummary {
        n_queries,
        n_sweeps,
        per_query_median_p50_us: round4(pct_u64(&per_q_medians, 0.50) as f64 / 1000.0),
        per_query_median_p95_us: paired_p95,
        per_query_median_p99_us: round4(pct_u64(&per_q_medians, 0.99) as f64 / 1000.0),
        sweep_p95_values_us: sweep_p95s,
        sweep_p95_mean_us: round4(mean),
        sweep_p95_std_us: round4(var.sqrt()),
        sweep_p95_median_us: round4(pct_f64(&sw_sorted, 0.50)),
        sweep_p95_iqr_us: round4(q75 - q25),
        sweep_p95_min_us: round4(sw_sorted[0]),
        sweep_p95_max_us: round4(*sw_sorted.last().unwrap()),
        pooled_all_sweeps_p95_us: round4(pct_u64(&pooled, 0.95) as f64 / 1000.0),
        marginal_search_p95_us: ms_p95,
        marginal_pack_p95_us: mp_p95,
        marginal_sum_p95_us: round4(ms_p95 + mp_p95),
        sum_minus_paired_p95_us: round4((ms_p95 + mp_p95) - paired_p95),
    })
}

fn compute_j(arm: ArmKind, e_macro: f64, e_ord: f64, e_tx: f64, cvar: f64, parent_cvar: f64, st: &CandidateState) -> f64 {
    let p_cost = st.p_cost();
    match arm {
        ArmKind::OptDevOrd | ArmKind::OptDevPooled => round6(e_macro - p_cost),
        ArmKind::OptGen => {
            let p_gap = TRANSFER_GAP_WEIGHT * (e_ord - e_tx).max(0.0);
            let p_tail = 0.25 * (e_macro - cvar).max(0.0) + 0.15 * (parent_cvar - cvar).max(0.0);
            round6(e_macro - p_tail - p_gap - p_cost)
        }
    }
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let exp_dir = repo_root.join("experiments/genesis-gen-02");

    // Verify canonical QPS clean
    let qps_clean = std::process::Command::new("git")
        .args(["-C", &repo_root.to_string_lossy(), "status", "--porcelain", "phoenix-native/crates/phoenix-lexical-qps"])
        .output()?;
    ensure!(qps_clean.status.success() && String::from_utf8_lossy(&qps_clean.stdout).trim().is_empty(), "Canonical QPS dirty");

    // Load bound protocol lock BEFORE running any timings
    let proto_path = exp_dir.join("GEN_02B_METROLOGY_PROTOCOL_LOCK_V01.json");
    let proto: ProtocolLock = serde_json::from_str(&fs::read_to_string(&proto_path)?)?;
    ensure!(proto.status == "BOUND_BEFORE_TIMING_OWNER_GO_AUTHORIZED" && proto.execution_authorized);
    ensure!(proto.workload_scope.diagnostic_ge_excluded_from_replay);
    ensure!((proto.measurement_definition.absolute_p95_ceiling_us - ABSOLUTE_P95_CEILING_US).abs() < 1e-9);

    let targets = build_locked_targets();
    ensure!(targets.len() == proto.candidates_locked_count, "Target count mismatch");

    let (ord, tx, sentinels, unobservable) = load_authorized_dev_splits(&repo_root)?;
    let n_dev_queries = ord.packet.queries.len() + tx.packet.queries.len();
    ensure!(n_dev_queries == proto.workload_scope.n_queries, "Expected {} dev queries, got {n_dev_queries}", proto.workload_scope.n_queries);

    // 1. Verify A0 pure TX G4 baseline & full semantics/parity/floors for all 21 targets
    println!("[STEP 1/3] Verifying Dense vs Proto parity, determinism, alloc stability & non-latency floors for {} targets...", targets.len());
    let a0_sem = verify_semantics_and_floors(&targets[0], &ord, &tx, &sentinels, &unobservable, None)?;
    let anc_tx = ArmAncestorReference {
        g_a_comp: 1.0,
        g_a_ndcg10: 0.9416,
        g4_slot_foil_rate: Some(a0_sem.g4_slot_foil_rate),
        g5_len_slot_foil_rate: 0.7500,
        ord_index_bytes: FROZEN_GEN00_ORD_INDEX_BYTES,
        tx_index_bytes: Some(FROZEN_GEN00_TX_INDEX_BYTES),
        p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
    };
    let mut sem_results = Vec::with_capacity(targets.len());
    sem_results.push(a0_sem);
    for t in targets.iter().skip(1) {
        sem_results.push(verify_semantics_and_floors(t, &ord, &tx, &sentinels, &unobservable, anc_tx.g4_slot_foil_rate)?);
    }

    // 2. Matched Interleaved E2E Sweeps (`search_into + extract_pool_evidence + pack_for_cfg` in ONE Instant::now bracket!)
    let n_tgt = targets.len();
    let n_warm = proto.measurement_definition.warmup_sweeps;
    let n_sweeps = proto.measurement_definition.measured_interleaved_sweeps;
    println!("[STEP 2/3] Running {n_warm} warmup + {n_sweeps} matched interleaved E2E sweeps across {n_tgt} configs x {n_dev_queries} queries...");

    let splits = [&ord, &tx];
    let mut e2e_ns: Vec<Vec<Vec<u64>>> = vec![vec![Vec::with_capacity(n_dev_queries); n_sweeps]; n_tgt];
    let mut marg_search_ns: Vec<Vec<u64>> = vec![Vec::with_capacity(n_dev_queries); n_tgt];
    let mut marg_pack_ns: Vec<Vec<u64>> = vec![Vec::with_capacity(n_dev_queries); n_tgt];

    for lp in splits {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let mut cfgs = Vec::with_capacity(n_tgt);
        let mut didxs = Vec::with_capacity(n_tgt);
        let mut dscratches = Vec::with_capacity(n_tgt);
        for t in &targets {
            let c = t.state.to_variant_config(t.bracket);
            let di = DenseIndex::build(&pkt.passages, pkt.multi_field, c.clone());
            let ds = DenseScratch::with_capacity(pkt.passages.len(), di.n_rev_groups(), c.m05_passive_max_window.is_some());
            cfgs.push(c);
            didxs.push(di);
            dscratches.push(ds);
        }

        let mut out_ids = Vec::with_capacity(64);
        let mut scores_by_id = HashMap::with_capacity(128);
        let mut group_strengths = HashMap::with_capacity(128);
        let mut pool_ids = Vec::with_capacity(128);

        // Paired E2E atomic sweep series (`warmup + S=11`)
        for sw in 0..(n_warm + n_sweeps) {
            let is_meas = sw >= n_warm;
            let sw_idx = sw.saturating_sub(n_warm);
            for (q_idx, q) in pkt.queries.iter().enumerate() {
                let gcount = tokenize_qps_exact(&q.text).len();
                for rot in 0..n_tgt {
                    let ti = (sw + q_idx + rot) % n_tgt;
                    let didx = &didxs[ti];
                    let dscratch = &mut dscratches[ti];
                    let cfg = &cfgs[ti];

                    let t0 = Instant::now();
                    let d_res = didx.search_into(&q.text, pkt.primary_depth, dscratch, &mut out_ids);
                    if d_res.is_ok() {
                        didx.extract_pool_evidence(dscratch, gcount, &mut scores_by_id, &mut group_strengths, &mut pool_ids);
                        let _pack = pack_for_cfg(
                            &out_ids, &scores_by_id, &group_strengths,
                            &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt, cfg,
                        );
                    }
                    let el = t0.elapsed().as_nanos() as u64;
                    if is_meas {
                        e2e_ns[ti][sw_idx].push(el);
                    }
                }
            }
        }

        // Marginal comparison series (`1 warmup + 5 sweeps`, taking per-query median of search & pack separately)
        let mut q_ms: Vec<Vec<Vec<u64>>> = vec![vec![Vec::with_capacity(5); pkt.queries.len()]; n_tgt];
        let mut q_mp: Vec<Vec<Vec<u64>>> = vec![vec![Vec::with_capacity(5); pkt.queries.len()]; n_tgt];
        for sw in 0..6 {
            for (q_idx, q) in pkt.queries.iter().enumerate() {
                let gcount = tokenize_qps_exact(&q.text).len();
                for rot in 0..n_tgt {
                    let ti = (sw + q_idx + rot) % n_tgt;
                    let didx = &didxs[ti];
                    let dscratch = &mut dscratches[ti];
                    let cfg = &cfgs[ti];

                    let ts = Instant::now();
                    let d_res = didx.search_into(&q.text, pkt.primary_depth, dscratch, &mut out_ids);
                    let ls = ts.elapsed().as_nanos() as u64;

                    let mut lp_ns = 0_u64;
                    if d_res.is_ok() {
                        didx.extract_pool_evidence(dscratch, gcount, &mut scores_by_id, &mut group_strengths, &mut pool_ids);
                        let tp = Instant::now();
                        let _pack = pack_for_cfg(
                            &out_ids, &scores_by_id, &group_strengths,
                            &q.witness_alternatives, &q.semantic_foils, &corpus_ref, &lp.tok_counts, pkt, cfg,
                        );
                        lp_ns = tp.elapsed().as_nanos() as u64;
                    }
                    if sw >= 1 {
                        q_ms[ti][q_idx].push(ls);
                        if d_res.is_ok() {
                            q_mp[ti][q_idx].push(lp_ns);
                        }
                    }
                }
            }
        }
        for ti in 0..n_tgt {
            for q_idx in 0..pkt.queries.len() {
                let s = &mut q_ms[ti][q_idx];
                s.sort_unstable();
                marg_search_ns[ti].push(s[s.len() / 2]);
                let p = &mut q_mp[ti][q_idx];
                if !p.is_empty() {
                    p.sort_unstable();
                    marg_pack_ns[ti].push(p[p.len() / 2]);
                }
            }
        }
    }

    // 3. Assemble Metrology Results & Replay Round 4 Decisions
    let mut results = Vec::with_capacity(n_tgt);
    for (ti, (t, sem)) in targets.iter().zip(sem_results.iter()).enumerate() {
        let var = summarize_variability(&e2e_ns[ti], &marg_search_ns[ti], &marg_pack_ns[ti])?;
        let mut non_lat_in = sem.audit_inputs.clone();
        non_lat_in.dense_p95_us = ScopedEndpoint::Present(25.0);
        let non_lat_dec = audit_arm_scoped(&non_lat_in, &anc_tx);

        let mut paired_in = sem.audit_inputs.clone();
        paired_in.dense_p95_us = ScopedEndpoint::Present(var.per_query_median_p95_us);
        let paired_dec = audit_arm_scoped(&paired_in, &anc_tx);

        results.push(TargetMetrologyResult {
            label: t.label.clone(),
            role: t.role.clone(),
            bracket: t.bracket.as_str().to_string(),
            candidate_id: t.state.descriptor_id(),
            active_dof: t.state.active_dof(),
            parent_ref_label: t.parent_ref_label.clone(),
            config_sha256: blake3_json(&t.state)?,
            det_blake3_ord: sem.det_blake3_ord.clone(),
            parity_verified: sem.parity_verified,
            warm_alloc_grew_count: sem.warm_alloc_grew_count,
            non_latency_floors_ok: non_lat_dec.eligible,
            non_latency_failures: non_lat_dec.failures,
            passes_88p8_paired_p95: var.per_query_median_p95_us <= ABSOLUTE_P95_CEILING_US + 1e-9,
            e2e_eligible_in_arm: paired_dec.eligible,
            all_failures_with_paired_p95: paired_dec.failures,
            e_macro_arm: sem.e_macro_arm,
            e_macro_ord: sem.e_macro_ord,
            e_macro_tx: sem.e_macro_tx,
            cvar_0p20_arm: sem.cvar_0p20_arm,
            macro_comp_arm: sem.macro_comp_arm,
            macro_ndcg10_arm: sem.macro_ndcg10_arm,
            macro_sens_arm: sem.macro_sens_arm,
            index_bytes_ord: sem.index_bytes_ord,
            index_bytes_tx: sem.index_bytes_tx,
            latency: var,
        });
    }

    // Round 4 Replay for all 4 pooled/gen trajectories
    let mut replays = Vec::new();
    let replay_defs = [
        ("OPT-DEV-POOLED", "POOLED_PRIMARY_PARENT", ArmKind::OptDevPooled, "RETAIN_PARENT"),
        ("OPT-GEN", "GEN_PRIMARY_PARENT", ArmKind::OptGen, "RETAIN_PARENT"),
        ("OPT-DEV-POOLED+META", "POOLED_META_PARENT", ArmKind::OptDevPooled, "RETAIN_PARENT"),
        ("OPT-GEN+META", "GEN_META_PARENT", ArmKind::OptGen, "RETAIN_PARENT"),
    ];
    for (traj_id, p_label, arm, orig_dec) in replay_defs {
        let p_idx = targets.iter().position(|t| t.label == p_label).unwrap();
        let p_res = &results[p_idx];
        let p_st = &targets[p_idx].state;
        let parent_j = compute_j(arm, p_res.e_macro_arm, p_res.e_macro_ord, p_res.e_macro_tx, p_res.cvar_0p20_arm, p_res.cvar_0p20_arm, p_st);

        let mut props = Vec::new();
        let mut best_idx: Option<usize> = None;
        let mut best_j = f64::NEG_INFINITY;

        for (ci, (ct, cr)) in targets.iter().zip(results.iter()).enumerate() {
            if ct.parent_ref_label.as_deref() != Some(p_label) {
                continue;
            }
            let cj = compute_j(arm, cr.e_macro_arm, cr.e_macro_ord, cr.e_macro_tx, cr.cvar_0p20_arm, p_res.cvar_0p20_arm, &ct.state);
            let dj = round6(cj - parent_j);
            let clears = dj >= EARLY_STOP_MIN_DELTA_J;
            let mut fl = cr.all_failures_with_paired_p95.clone();
            if cr.e2e_eligible_in_arm && !clears {
                fl.push(format!("BELOW_DELTA_J_THRESHOLD:{dj:.6}<0.005"));
            }
            if cr.e2e_eligible_in_arm && clears {
                let take = match best_idx {
                    None => true,
                    Some(bi) => {
                        let br = &results[bi];
                        if (cj - best_j).abs() > 1e-9 {
                            cj > best_j
                        } else if (cr.macro_comp_arm - br.macro_comp_arm).abs() > 1e-9 {
                            cr.macro_comp_arm > br.macro_comp_arm
                        } else if cr.active_dof != br.active_dof {
                            cr.active_dof < br.active_dof
                        } else if (cr.index_bytes_ord + cr.index_bytes_tx) != (br.index_bytes_ord + br.index_bytes_tx) {
                            (cr.index_bytes_ord + cr.index_bytes_tx) < (br.index_bytes_ord + br.index_bytes_tx)
                        } else if (cr.latency.per_query_median_p95_us - br.latency.per_query_median_p95_us).abs() > 1e-6 {
                            cr.latency.per_query_median_p95_us < br.latency.per_query_median_p95_us
                        } else {
                            cr.candidate_id < br.candidate_id
                        }
                    }
                };
                if take {
                    best_idx = Some(ci);
                    best_j = cj;
                }
            }
            props.push(Round4ReplayRow {
                candidate_label: cr.label.clone(),
                candidate_id: cr.candidate_id.clone(),
                active_dof: cr.active_dof,
                j_score: cj,
                delta_j_over_parent: dj,
                paired_e2e_p95_us: cr.latency.per_query_median_p95_us,
                marginal_sum_p95_us: cr.latency.marginal_sum_p95_us,
                eligible_with_paired_p95: cr.e2e_eligible_in_arm,
                clears_delta_j_0p005: clears,
                failures: fl,
            });
        }

        let (rep_dec, rep_win, rep_dj) = if let Some(bi) = best_idx {
            let br = &results[bi];
            ("ACCEPT_M05.2_WOULD_HAVE_PASSED_R4".to_string(), br.candidate_id.clone(), round6(best_j - parent_j))
        } else {
            ("RETAIN_PARENT".to_string(), p_res.candidate_id.clone(), 0.0)
        };
        let changed = rep_dec != orig_dec;
        println!(
            "  [REPLAY] {traj_id}: parent paired_p95={:.2}us (sum={:.2}us) | R4 -> {rep_dec} ({rep_win}, dJ={rep_dj:.6}, changed={changed})",
            p_res.latency.per_query_median_p95_us,
            p_res.latency.marginal_sum_p95_us
        );
        replays.push(Round4TrajectoryReplay {
            trajectory_id: traj_id.to_string(),
            bracket: p_res.bracket.clone(),
            frozen_phase2_parent_id: p_res.candidate_id.clone(),
            parent_j_score: parent_j,
            parent_paired_e2e_p95_us: p_res.latency.per_query_median_p95_us,
            parent_marginal_sum_p95_us: p_res.latency.marginal_sum_p95_us,
            proposals: props,
            replayed_decision: rep_dec,
            replayed_winner_id: rep_win,
            replayed_winner_delta_j: rep_dj,
            phase2_original_decision: orig_dec.to_string(),
            decision_changed_under_corrected_metrology: changed,
        });
    }

    let report = Gen02bReport {
        schema: "genesis_gen.gen02b_matched_e2e_metrology/v1".to_string(),
        protocol_id: proto.protocol_id,
        disposition: "GEN_02B_MATCHED_E2E_METROLOGY_COMPLETE_READY_FOR_REVIEW".to_string(),
        canonical_qps_commit: "4daf48d04c9930255f2df05139f97343cc0c0f04".to_string(),
        canonical_qps_clean: true,
        prospective_consumed: false,
        original_phase2_preserved_unmodified: true,
        tx_sens_pairs_verified: sem_results[0].tx_sens_pairs_checked,
        a0_tx_g4_slot_foil_rate: sem_results[0].g4_slot_foil_rate,
        candidates_measured: results,
        round4_replays: replays,
    };

    let out_path = exp_dir.join("results/gen02b_matched_e2e_metrology_v01.json");
    fs::write(&out_path, serde_json::to_string_pretty(&report)?)?;
    let sz = fs::metadata(&out_path)?.len();
    ensure!(sz <= 2 * 1024 * 1024, "Output JSON exceeds 2 MiB: {sz}");
    println!("[DONE] Wrote {} ({sz} B)", out_path.display());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_reject_empty_slice_aggregation() {
        assert!(ensure_non_empty_div(0.0, 0, "empty_flood").is_err());
        assert!((ensure_non_empty_div(24.0, 24, "flood").unwrap() - 1.0).abs() < 1e-9);
    }

    #[test]
    fn test_sum_of_marginals_can_differ_from_joint_p95() {
        // Case 1: Disjoint upper tails -> Q_0.95(X + Y) < Q_0.95(X) + Q_0.95(Y)
        // Out of 20 items, rank 18 is Q_0.95. Put 2 highs in X and 2 disjoint highs in Y:
        let mut xs = vec![10_u64; 20];
        let mut ys = vec![10_u64; 20];
        xs[0] = 100;
        xs[1] = 100;
        ys[2] = 100;
        ys[3] = 100;
        let mut e2e: Vec<u64> = xs.iter().zip(ys.iter()).map(|(a, b)| a + b).collect();
        xs.sort_unstable();
        ys.sort_unstable();
        e2e.sort_unstable();
        let sum_marg = pct_u64(&xs, 0.95) + pct_u64(&ys, 0.95);
        let joint_p95 = pct_u64(&e2e, 0.95);
        assert_eq!(sum_marg, 200);
        assert_eq!(joint_p95, 110);
        assert!(joint_p95 < sum_marg);

        // Case 2: Single non-overlapping tail spike each (<5%) combining into >5% joint tail -> Q_0.95(X + Y) > Q_0.95(X) + Q_0.95(Y)
        let mut a = vec![10_u64; 20];
        let mut b = vec![10_u64; 20];
        a[19] = 100;
        b[18] = 100;
        let mut j2: Vec<u64> = a.iter().zip(b.iter()).map(|(x, y)| x + y).collect();
        a.sort_unstable();
        b.sort_unstable();
        j2.sort_unstable();
        assert_eq!(pct_u64(&a, 0.95), 10);
        assert_eq!(pct_u64(&b, 0.95), 10);
        assert_eq!(pct_u64(&j2, 0.95), 110);
        assert!(pct_u64(&j2, 0.95) > pct_u64(&a, 0.95) + pct_u64(&b, 0.95));
    }
}
