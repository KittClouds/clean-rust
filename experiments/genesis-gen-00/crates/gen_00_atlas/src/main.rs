//! GEN-00 Baseline Atlas Runner (`gen_00_atlas`).
//!
//! Isolated standalone crate linking unmodified `neon_lexical_substrate` (phoenix-lexical-qps V2.01).
//! Enforces explicit allowlist + protected-identity guards, verifies frozen substrate hashes,
//! runs `QPS_V201_NAKED`, `QPS_LEXICAL_POOL_ONLY`, independent `BM25F_FULL`, and `BM25_SINGLE_FIELD`,
//! and separates `deterministic_result_blake3` from variable `runtime_telemetry`.

mod bm25_ref;
mod pack_and_oracle;
mod taxonomy;

use std::cmp::Ordering;
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use neon_lexical_substrate::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsError, SearchHit, SearchScratch,
    SearchStageNanos,
};
use serde::{Deserialize, Serialize};

use bm25_ref::{tokenize_qps_exact, Bm25RefIndex};
use pack_and_oracle::{
    alternative_satisfied_by_ids, evaluate_arm_packing, minimum_feasible_alt_bytes,
    passage_tokens_count, ArmPackResult, PassageRecord, SemanticFoil, SpanWitness,
};
use taxonomy::{attribute_case, AttributionResult, PrimaryStatus};

const PROTECTED_IDENTITY_DENY_PATTERNS: &[&str] = &[
    "fob01-p4",
    "gen-0004-p4-c2",
    "fob01-operational",
    "gen-0005-ops",
    "gen-0006-ops",
    "h1-qual",
    "h1_qual",
    "72-query-packet",
    "custody-v01",
    "custody-v02",
    "phase1-5-custody",
    "custody_admission",
    "kammiv3",
    "128-jev",
    "synthetic-sealed-panel",
    "beir_val",
    "beir_held_out",
    "beir-heldout",
    "ff-wtns-",
    "ff-ub-",
    "worker.token",
    "antigravity.token",
    "custody.token",
    "scorer.token",
    "reader.token",
    ".dpapi",
];

#[derive(Deserialize)]
struct AllowlistManifest {
    packets: Vec<AllowlistEntry>,
}

#[derive(Deserialize)]
struct AllowlistEntry {
    packet_id: String,
    path: String,
    blake3: String,
    #[allow(dead_code)]
    exposure_status: String,
}

#[derive(Deserialize)]
struct AtlasPacket {
    schema: String,
    packet_id: String,
    exposure_status: String,
    depths: Vec<usize>,
    primary_depth: usize,
    item_budget: usize,
    byte_budget: usize,
    token_budget: Option<usize>,
    multi_field: bool,
    passages: Vec<PassageRecord>,
    queries: Vec<AtlasQuery>,
}

#[derive(Deserialize)]
struct AtlasQuery {
    query_id: String,
    axis: String,
    cell_id: String,
    novelty_tier: String,
    family_id: String,
    seed: u64,
    intended_property: String,
    #[serde(default)]
    pair_group_id: Option<String>,
    text: String,
    #[serde(default)]
    outcome_insufficient: bool,
    #[serde(default)]
    incomplete_gold: bool,
    #[serde(default)]
    is_matched_collision_case: bool,
    #[serde(default)]
    is_zero_overlap_control: bool,
    #[serde(default)]
    expected_status: Option<String>,
    #[serde(default)]
    expected_cf_rank_rescue: Option<bool>,
    #[serde(default)]
    expected_cf_pack_rescue: Option<bool>,
    #[serde(default)]
    sentinel_role: Option<String>,
    #[serde(default)]
    pair_contrast_type: Option<String>,
    #[serde(default)]
    sub_type: Option<String>,
    witness_alternatives: Vec<Vec<SpanWitness>>,
    #[serde(default)]
    semantic_foils: Vec<SemanticFoil>,
}

#[derive(Serialize)]
struct RankedIrMetrics {
    recall_at_k: f64,
    complete_witness_set_acquired: bool,
    pool_complete_set_acquired: bool,
    ndcg_at_10: f64,
    mrr_at_10: f64,
    top_k_foil_rate: f64,
    top_k_stale_rate: f64,
    top1_score: f64,
    top1_coverage: f32,
}

#[derive(Serialize)]
struct ArmDepthOutcome {
    pack: ArmPackResult,
    ir: RankedIrMetrics,
    attribution: AttributionResult,
}

#[derive(Serialize)]
struct DepthRecord {
    requested_depth: usize,
    in_corpus: bool,
    corpus_oracle_fit: bool,
    corpus_min_bytes: Option<usize>,
    menu_oracle_fit_qps: bool,
    qps_v201_naked: ArmDepthOutcome,
    qps_lexical_pool_only: ArmDepthOutcome,
    bm25f_full: ArmDepthOutcome,
    bm25_single_field: ArmDepthOutcome,
}

#[derive(Serialize)]
struct CaseRecord {
    query_id: String,
    axis: String,
    cell_id: String,
    novelty_tier: String,
    family_id: String,
    seed: u64,
    intended_property: String,
    pair_group_id: Option<String>,
    pair_contrast_type: Option<String>,
    sub_type: Option<String>,
    outcome_insufficient: bool,
    is_matched_collision_case: bool,
    is_zero_overlap_control: bool,
    expected_status: Option<String>,
    expected_cf_rank_rescue: Option<bool>,
    expected_cf_pack_rescue: Option<bool>,
    sentinel_role: Option<String>,
    admitted: bool,
    admission_error: Option<String>,
    raw_query_tokens: usize,
    query_result_blake3: String,
    depths: Vec<DepthRecord>,
}

#[derive(Serialize)]
struct IndexMemoryFootprint {
    documents: usize,
    terms: usize,
    posting_rows: usize,
    positions: usize,
    index_bytes: usize,
}

#[derive(Serialize)]
struct DeterministicPayload {
    schema: String,
    packet_id: String,
    exposure_status: String,
    packet_blake3: String,
    primary_depth: usize,
    item_budget: usize,
    byte_budget: usize,
    token_budget: Option<usize>,
    index_footprint: IndexMemoryFootprint,
    substrate_14rs_blake3: BTreeMap<String, String>,
    bm25f_parity_max_abs_diff: f32,
    bm25f_parity_checked_hits: usize,
    funnel_conservation_ok: bool,
    cases: Vec<CaseRecord>,
}

#[derive(Default, Serialize)]
struct QueryLatencySample {
    query_id: String,
    qps_p50_ns: u64,
    qps_p95_ns: u64,
    qps_p99_ns: u64,
    stages_median_ns: [u64; 5],
    allocations_grew_warm: bool,
}

#[derive(Serialize)]
struct AtlasReceipt {
    deterministic_result_blake3: String,
    deterministic: DeterministicPayload,
    runtime_telemetry: RuntimeTelemetry,
}

#[derive(Serialize)]
struct RuntimeTelemetry {
    rustc_note: String,
    index_bytes: usize,
    peak_rss_bytes: u64,
    warm_allocations_grew_count: usize,
    qps_warm_iters: usize,
    qps_p50_ns: u64,
    qps_p95_ns: u64,
    qps_p99_ns: u64,
    total_eval_wall_ms: u64,
    per_query_latencies: Vec<QueryLatencySample>,
}

#[cfg(windows)]
fn read_peak_rss_bytes() -> u64 {
    #[repr(C)]
    #[derive(Default)]
    struct ProcessMemoryCounters {
        cb: u32,
        page_fault_count: u32,
        peak_working_set_size: usize,
        working_set_size: usize,
        quota_peak_paged_pool_usage: usize,
        quota_paged_pool_usage: usize,
        quota_peak_non_paged_pool_usage: usize,
        quota_non_paged_pool_usage: usize,
        pagefile_usage: usize,
        peak_pagefile_usage: usize,
    }
    extern "system" {
        fn GetCurrentProcess() -> isize;
        fn K32GetProcessMemoryInfo(
            process: isize,
            ppsmem_counters: *mut ProcessMemoryCounters,
            cb: u32,
        ) -> i32;
    }
    let mut pmc = ProcessMemoryCounters {
        cb: std::mem::size_of::<ProcessMemoryCounters>() as u32,
        ..Default::default()
    };
    let ok = unsafe { K32GetProcessMemoryInfo(GetCurrentProcess(), &mut pmc, pmc.cb) };
    if ok != 0 {
        pmc.peak_working_set_size as u64
    } else {
        0
    }
}

#[cfg(not(windows))]
fn read_peak_rss_bytes() -> u64 {
    0
}

fn check_protected_identity_guard(path: &Path) -> Result<()> {
    let low = path.to_string_lossy().to_lowercase();
    for pat in PROTECTED_IDENTITY_DENY_PATTERNS {
        if low.contains(pat) {
            bail!("ISOLATION_GUARD_BLOCKED: protected pattern `{pat}` in {}", path.display());
        }
    }
    Ok(())
}

fn blake3_file(path: &Path) -> Result<String> {
    let bytes = fs::read(path).with_context(|| format!("Failed reading {}", path.display()))?;
    Ok(blake3::hash(&bytes).to_hex().to_string())
}

fn verify_and_hash_substrate(repo_root: &Path) -> Result<BTreeMap<String, String>> {
    let sub_src = repo_root.join("experiments/neon-standalone/crates/neon_lexical_substrate/src");
    let qps_src = repo_root.join("phoenix-native/crates/phoenix-lexical-qps/src");
    let mut map = BTreeMap::new();
    let mut count = 0_usize;
    for entry in fs::read_dir(&sub_src).with_context(|| format!("Missing {}", sub_src.display()))? {
        let entry = entry?;
        let p = entry.path();
        if p.extension().and_then(|e| e.to_str()) == Some("rs") {
            let name = p.file_name().unwrap().to_string_lossy().to_string();
            let h_sub = blake3_file(&p)?;
            let orig = qps_src.join(&name);
            if orig.exists() {
                let h_orig = blake3_file(&orig)?;
                ensure!(
                    h_sub == h_orig,
                    "SUBSTRATE_PARITY_MISMATCH for {name}: sub={h_sub} vs orig={h_orig}"
                );
            }
            map.insert(name, h_sub);
            count += 1;
        }
    }
    ensure!(count == 14, "Expected 14 .rs files in neon_lexical_substrate/src, got {count}");
    Ok(map)
}

fn compute_ir_metrics(
    order: &[u64],
    pool_ids: &[u64],
    scores_by_id: &HashMap<u64, f32>,
    top1_coverage: f32,
    alts: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
    corpus: &HashMap<u64, &PassageRecord>,
    depth_k: usize,
) -> RankedIrMetrics {
    let mut all_rel: HashSet<u64> = HashSet::new();
    for alt in alts {
        for w in alt {
            all_rel.insert(w.passage_id);
        }
    }
    let top_n: Vec<u64> = order.iter().copied().take(depth_k).collect();
    let top_10: Vec<u64> = order.iter().copied().take(10).collect();

    let recall_at_k = if all_rel.is_empty() {
        0.0
    } else {
        let hits = top_n.iter().filter(|&&id| all_rel.contains(&id)).count();
        hits as f64 / all_rel.len() as f64
    };
    let complete_witness_set_acquired = alternative_satisfied_by_ids(alts, &top_n);
    let pool_complete_set_acquired = alternative_satisfied_by_ids(alts, pool_ids);

    let dcg10: f64 = top_10
        .iter()
        .enumerate()
        .map(|(idx, id)| {
            if all_rel.contains(id) {
                1.0 / ((idx as f64) + 2.0).log2()
            } else {
                0.0
            }
        })
        .sum();
    let ideal_n = all_rel.len().min(10);
    let idcg10: f64 = (0..ideal_n)
        .map(|idx| 1.0 / ((idx as f64) + 2.0).log2())
        .sum();
    let ndcg_at_10 = if idcg10 > 0.0 { dcg10 / idcg10 } else { 0.0 };

    let mrr_at_10 = top_10
        .iter()
        .position(|id| all_rel.contains(id))
        .map_or(0.0, |pos| 1.0 / (pos as f64 + 1.0));

    let foil_ids: HashSet<u64> = foils.iter().map(|f| f.passage_id).collect();
    let top_k_foil_rate = if top_n.is_empty() {
        0.0
    } else {
        top_n.iter().filter(|&&id| foil_ids.contains(&id)).count() as f64 / top_n.len() as f64
    };
    let top_k_stale_rate = if top_n.is_empty() {
        0.0
    } else {
        top_n
            .iter()
            .filter(|&&id| {
                corpus[&id].is_stale_revision
                    || foils.iter().any(|f| f.passage_id == id && f.stale_revision)
            })
            .count() as f64
            / top_n.len() as f64
    };
    let top1_score = order
        .first()
        .and_then(|id| scores_by_id.get(id))
        .copied()
        .unwrap_or(0.0) as f64;

    RankedIrMetrics {
        recall_at_k,
        complete_witness_set_acquired,
        pool_complete_set_acquired,
        ndcg_at_10,
        mrr_at_10,
        top_k_foil_rate,
        top_k_stale_rate,
        top1_score,
        top1_coverage,
    }
}

fn pct_u64(sorted: &[u64], p: f64) -> u64 {
    if sorted.is_empty() {
        return 0;
    }
    let idx = ((sorted.len() as f64 - 1.0) * p)
        .round()
        .clamp(0.0, (sorted.len() - 1) as f64) as usize;
    sorted[idx]
}

fn main() -> Result<()> {
    let started = Instant::now();
    let args: Vec<String> = std::env::args().collect();
    let mut repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let mut allowlist_path: Option<PathBuf> = None;
    let mut packet_path: Option<PathBuf> = None;
    let mut out_path: Option<PathBuf> = None;
    let mut warm_iters: usize = 50;

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--repo-root" => {
                i += 1;
                repo_root = PathBuf::from(&args[i]);
            }
            "--allowlist" => {
                i += 1;
                allowlist_path = Some(PathBuf::from(&args[i]));
            }
            "--packet" => {
                i += 1;
                packet_path = Some(PathBuf::from(&args[i]));
            }
            "--out" => {
                i += 1;
                out_path = Some(PathBuf::from(&args[i]));
            }
            "--warm-iters" => {
                i += 1;
                warm_iters = args[i].parse()?;
            }
            other => bail!("Unknown CLI arg: {other}"),
        }
        i += 1;
    }

    let allowlist_path = allowlist_path.context("--allowlist required")?;
    let packet_path = packet_path.context("--packet required")?;
    let out_path = out_path.context("--out required")?;

    check_protected_identity_guard(&allowlist_path)?;
    check_protected_identity_guard(&packet_path)?;

    let substrate_hashes = verify_and_hash_substrate(&repo_root)?;
    let packet_b3 = blake3_file(&packet_path)?;
    let allowlist: AllowlistManifest = serde_json::from_str(&fs::read_to_string(&allowlist_path)?)?;
    let pkt: AtlasPacket = serde_json::from_str(&fs::read_to_string(&packet_path)?)?;

    // Enforce explicit authorized-source allowlist
    let norm_pkt = fs::canonicalize(&packet_path)?;
    let matched_entry = allowlist.packets.iter().find(|e| {
        e.packet_id == pkt.packet_id
            && e.blake3 == packet_b3
            && fs::canonicalize(&e.path).is_ok_and(|p| p == norm_pkt)
    });
    ensure!(
        matched_entry.is_some(),
        "ALLOWLIST_REJECTED: packet_id={} path={} blake3={} not authorized in {}",
        pkt.packet_id,
        packet_path.display(),
        packet_b3,
        allowlist_path.display()
    );

    let mut passages = pkt.passages.clone();
    passages.sort_unstable_by_key(|p| p.id);
    let corpus: HashMap<u64, &PassageRecord> = passages.iter().map(|p| (p.id, p)).collect();
    let tok_counts: HashMap<u64, usize> =
        passages.iter().map(|p| (p.id, passage_tokens_count(p))).collect();

    let field_configs: Vec<FieldConfig> = if pkt.multi_field {
        vec![
            FieldConfig::new("title", 2.0, 0.75, 0.0),
            FieldConfig::new("body", 1.0, 0.75, 0.0),
        ]
    } else {
        vec![FieldConfig::new("content", 1.0, 0.75, 0.0)]
    };

    let qps_cfg = QpsConfig::default();
    let mut builder = QpsBuilder::new(field_configs.clone(), qps_cfg)?;
    let mut ref_docs_multi: Vec<(u64, Vec<&str>)> = Vec::with_capacity(passages.len());
    let mut single_texts: Vec<String> = Vec::with_capacity(passages.len());

    for p in &passages {
        if pkt.multi_field {
            builder.insert(DocumentInput {
                external_id: p.id,
                fields: &[&p.title, &p.text],
            })?;
            ref_docs_multi.push((p.id, vec![p.title.as_str(), p.text.as_str()]));
            single_texts.push(format!("{}\n{}", p.title, p.text));
        } else {
            builder.insert(DocumentInput {
                external_id: p.id,
                fields: &[&p.text],
            })?;
            ref_docs_multi.push((p.id, vec![p.text.as_str()]));
            single_texts.push(p.text.clone());
        }
    }
    let index = builder.build()?;
    let idx_stats = index.stats();
    let index_footprint = IndexMemoryFootprint {
        documents: idx_stats.documents,
        terms: idx_stats.terms,
        posting_rows: idx_stats.posting_rows,
        positions: idx_stats.positions,
        index_bytes: idx_stats.estimated_bytes,
    };
    let bm25f_idx = Bm25RefIndex::build(&ref_docs_multi, &field_configs, qps_cfg.k1);
    let single_cfg = [FieldConfig::new("content", 1.0, 0.75, 0.0)];
    let ref_docs_single: Vec<(u64, Vec<&str>)> = passages
        .iter()
        .zip(single_texts.iter())
        .map(|(p, txt)| (p.id, vec![txt.as_str()]))
        .collect();
    let bm25_single_idx = Bm25RefIndex::build(&ref_docs_single, &single_cfg, qps_cfg.k1);
    ensure!((bm25f_idx.config_k1() - qps_cfg.k1).abs() < 1e-6);

    let mut scratch = SearchScratch::with_document_capacity(passages.len(), qps_cfg.maximum_query_groups);
    let mut menu: Vec<SearchHit> = Vec::with_capacity(256);
    let mut pool: Vec<SearchHit> = Vec::with_capacity(256);
    let mut exh: Vec<SearchHit> = Vec::with_capacity(passages.len());

    let mut bm25f_parity_max_diff = 0.0_f32;
    let mut bm25f_parity_count = 0_usize;
    let mut cases = Vec::with_capacity(pkt.queries.len());
    let mut per_query_lat = Vec::with_capacity(pkt.queries.len());
    let mut all_p50s = Vec::with_capacity(pkt.queries.len());
    let mut warm_allocations_grew_count = 0_usize;
    let mut funnel_ok = true;

    for q in &pkt.queries {
        let raw_toks = tokenize_qps_exact(&q.text);
        let corpus_min = if q.outcome_insufficient {
            None
        } else {
            minimum_feasible_alt_bytes(
                &q.witness_alternatives,
                None,
                &corpus,
                &tok_counts,
                pkt.item_budget,
                pkt.byte_budget,
                pkt.token_budget,
            )
        };
        let corpus_oracle_fit = corpus_min.is_some();
        let in_corpus = !q.outcome_insufficient && !q.witness_alternatives.is_empty();

        let mut admitted = true;
        let mut admission_error = None;
        let mut depth_records = Vec::with_capacity(pkt.depths.len());

        for &depth_k in &pkt.depths {
            match index.search_into(&q.text, depth_k, &mut scratch, &mut menu) {
                Ok(_) => {}
                Err(err @ (QpsError::EmptyQuery | QpsError::QueryTooLarge)) => {
                    admitted = false;
                    admission_error = Some(format!("{err:?}"));
                    // Record empty rejected outcome cleanly across arms
                    let empty_pack = ArmPackResult {
                        order: vec![],
                        selected: vec![],
                        packed_text: vec![],
                        packed_attachments: vec![],
                        used_bytes: 0,
                        used_tokens: 0,
                        complete: false,
                        matched_alternative_index: None,
                        n_foils_packed: 0,
                        n_stale_packed: 0,
                        stale_evidence_excluded: true,
                        cf_rank_rescue: false,
                        cf_pack_rescue: false,
                    };
                    let empty_ir = RankedIrMetrics {
                        recall_at_k: 0.0,
                        complete_witness_set_acquired: false,
                        pool_complete_set_acquired: false,
                        ndcg_at_10: 0.0,
                        mrr_at_10: 0.0,
                        top_k_foil_rate: 0.0,
                        top_k_stale_rate: 0.0,
                        top1_score: 0.0,
                        top1_coverage: 0.0,
                    };
                    let empty_scores = HashMap::new();
                    let make_empty_attr = |positional: bool| {
                        attribute_case(
                            &q.text,
                            false,
                            q.outcome_insufficient,
                            q.incomplete_gold,
                            corpus_oracle_fit,
                            &q.witness_alternatives,
                            &q.semantic_foils,
                            &corpus,
                            &empty_pack,
                            &[],
                            &[],
                            false,
                            &empty_scores,
                            None,
                            None,
                            q.is_matched_collision_case,
                            positional,
                            &field_configs,
                            None,
                        )
                    };
                    let attr_pos = make_empty_attr(true);
                    let attr_bag = make_empty_attr(false);
                    let empty_outcome = |attr: &AttributionResult| ArmDepthOutcome {
                        pack: empty_pack.clone(),
                        ir: RankedIrMetrics { ..empty_ir },
                        attribution: AttributionResult {
                            primary_status: attr.primary_status,
                            observability: attr.observability.clone(),
                            rep_evidence: attr.rep_evidence.clone(),
                            secondary_factors: attr.secondary_factors.clone(),
                        },
                    };
                    depth_records.push(DepthRecord {
                        requested_depth: depth_k,
                        in_corpus,
                        corpus_oracle_fit,
                        corpus_min_bytes: corpus_min.map(|x| x.0),
                        menu_oracle_fit_qps: false,
                        qps_v201_naked: empty_outcome(&attr_pos),
                        qps_lexical_pool_only: empty_outcome(&attr_bag),
                        bm25f_full: empty_outcome(&attr_bag),
                        bm25_single_field: empty_outcome(&attr_bag),
                    });
                    continue;
                }
                Err(e) => return Err(e.into()),
            }

            index.search_evidence_into(&q.text, depth_k, &mut scratch, &mut pool)?;
            let _ = index.search_exhaustive_into(&q.text, passages.len(), &mut scratch, &mut exh);

            let qps_menu_ids: Vec<u64> = menu.iter().map(|h| h.external_id).collect();
            let qps_pool_ids: Vec<u64> = pool.iter().map(|h| h.external_id).collect();
            let exh_ids: Vec<u64> = exh.iter().map(|h| h.external_id).collect();

            // QPS_LEXICAL_POOL_ONLY: re-sorts QPS's pool by lexical_score descending (bounded by depth_k)
            let mut pool_lex_sorted: Vec<&SearchHit> = pool.iter().collect();
            pool_lex_sorted.sort_unstable_by(|a, b| {
                b.lexical_score
                    .partial_cmp(&a.lexical_score)
                    .unwrap_or(Ordering::Equal)
                    .then_with(|| a.document.cmp(&b.document))
            });
            let qps_lex_menu_ids: Vec<u64> = pool_lex_sorted
                .iter()
                .take(depth_k)
                .map(|h| h.external_id)
                .collect();

            // Independent full-corpus BM25F & Single-Field BM25 (uncapped, zero coverage_floor)
            let bm25f_all = bm25f_idx.search(&q.text, passages.len());
            let bm25f_menu: Vec<u64> = bm25f_all.iter().take(depth_k).map(|h| h.external_id).collect();
            let bm25s_all = bm25_single_idx.search(&q.text, passages.len());
            let bm25s_menu: Vec<u64> = bm25s_all.iter().take(depth_k).map(|h| h.external_id).collect();

            // Independent parity cross-check on shared hits between independent BM25F_FULL and QpsHit.lexical_score
            let bm25f_score_map: HashMap<u64, f32> =
                bm25f_all.iter().map(|h| (h.external_id, h.score)).collect();
            for h in &pool {
                if let Some(&bs) = bm25f_score_map.get(&h.external_id) {
                    let diff = (bs - h.lexical_score).abs();
                    if diff > bm25f_parity_max_diff {
                        bm25f_parity_max_diff = diff;
                    }
                    bm25f_parity_count += 1;
                }
            }

            let eval_arm = |arm_order: &[u64],
                            pool_ctx: &[u64],
                            scores: &HashMap<u64, f32>,
                            top1_cov: f32,
                            cov_killed: Option<bool>,
                            arm_permits_pos: bool,
                            q_hits: Option<&[SearchHit]>|
             -> ArmDepthOutcome {
                let allowed: HashSet<u64> = arm_order.iter().copied().collect();
                let m_fit = minimum_feasible_alt_bytes(
                    &q.witness_alternatives,
                    Some(&allowed),
                    &corpus,
                    &tok_counts,
                    pkt.item_budget,
                    pkt.byte_budget,
                    pkt.token_budget,
                )
                .is_some();
                let pack = evaluate_arm_packing(
                    arm_order,
                    &q.witness_alternatives,
                    &q.semantic_foils,
                    &corpus,
                    &tok_counts,
                    pkt.item_budget,
                    pkt.byte_budget,
                    pkt.token_budget,
                    m_fit,
                );
                let ir = compute_ir_metrics(
                    arm_order,
                    pool_ctx,
                    scores,
                    top1_cov,
                    &q.witness_alternatives,
                    &q.semantic_foils,
                    &corpus,
                    depth_k,
                );
                let attr = attribute_case(
                    &q.text,
                    true,
                    q.outcome_insufficient,
                    q.incomplete_gold,
                    corpus_oracle_fit,
                    &q.witness_alternatives,
                    &q.semantic_foils,
                    &corpus,
                    &pack,
                    arm_order,
                    pool_ctx,
                    m_fit,
                    scores,
                    Some(&exh_ids),
                    cov_killed,
                    q.is_matched_collision_case,
                    arm_permits_pos,
                    &field_configs,
                    q_hits,
                );
                ArmDepthOutcome {
                    pack,
                    ir,
                    attribution: attr,
                }
            };

            let qps_scores: HashMap<u64, f32> = pool.iter().map(|h| (h.external_id, h.score)).collect();
            let qps_lex_scores: HashMap<u64, f32> =
                pool.iter().map(|h| (h.external_id, h.lexical_score)).collect();
            let bm25s_scores: HashMap<u64, f32> =
                bm25s_all.iter().map(|h| (h.external_id, h.score)).collect();
            let qps_top1_cov = menu.first().map_or(0.0, |h| h.coverage);
            let qps_lex_top1_cov = pool_lex_sorted.first().map_or(0.0, |h| h.coverage);

            // Detect coverage-floor death: witness present in BM25F_FULL_ALL yet absent in QPS exhaustive
            let bm25f_all_ids: Vec<u64> = bm25f_all.iter().map(|h| h.external_id).collect();
            let cov_killed = alternative_satisfied_by_ids(&q.witness_alternatives, &bm25f_all_ids)
                && !alternative_satisfied_by_ids(&q.witness_alternatives, &exh_ids);

            let qps_menu_set: HashSet<u64> = qps_menu_ids.iter().copied().collect();
            let menu_oracle_fit_qps = minimum_feasible_alt_bytes(
                &q.witness_alternatives,
                Some(&qps_menu_set),
                &corpus,
                &tok_counts,
                pkt.item_budget,
                pkt.byte_budget,
                pkt.token_budget,
            )
            .is_some();

            let o_qps = eval_arm(&qps_menu_ids, &qps_pool_ids, &qps_scores, qps_top1_cov, Some(cov_killed), true, Some(&menu));
            let o_qps_lex = eval_arm(&qps_lex_menu_ids, &qps_pool_ids, &qps_lex_scores, qps_lex_top1_cov, Some(cov_killed), false, Some(&pool));
            let o_bm25f = eval_arm(&bm25f_menu, &bm25f_all_ids, &bm25f_score_map, 0.0, Some(false), false, None);
            let o_bm25s = eval_arm(&bm25s_menu, &bm25s_all.iter().map(|h| h.external_id).collect::<Vec<_>>(), &bm25s_scores, 0.0, Some(false), false, None);

            // Check funnel accounting conservation for all 4 arms
            for o in [&o_qps, &o_qps_lex, &o_bm25f, &o_bm25s] {
                let s = o.attribution.primary_status;
                let ok_acc = matches!(
                    s,
                    PrimaryStatus::Complete
                        | PrimaryStatus::A1QueryAdmissionRejected
                        | PrimaryStatus::A2CorpusAbsentInsufficient
                        | PrimaryStatus::A3IncompleteGoldTruth
                        | PrimaryStatus::A4EvidenceBudgetInfeasible
                        | PrimaryStatus::P1LexicalObservabilityCeiling
                        | PrimaryStatus::P2RepresentationOrTokenizationFailure
                        | PrimaryStatus::P3AcquisitionOrCandidateRecallFailure
                        | PrimaryStatus::P4RankingFailure
                        | PrimaryStatus::P5PackingFailure
                );
                if !ok_acc {
                    funnel_ok = false;
                }
            }

            depth_records.push(DepthRecord {
                requested_depth: depth_k,
                in_corpus,
                corpus_oracle_fit,
                corpus_min_bytes: corpus_min.map(|x| x.0),
                menu_oracle_fit_qps,
                qps_v201_naked: o_qps,
                qps_lexical_pool_only: o_qps_lex,
                bm25f_full: o_bm25f,
                bm25_single_field: o_bm25s,
            });
        }

        // Warm latency measurement strictly segregated into runtime_telemetry
        let mut lats = Vec::with_capacity(warm_iters);
        let mut accs = Vec::with_capacity(warm_iters);
        let mut sels = Vec::with_capacity(warm_iters);
        let mut cohs = Vec::with_capacity(warm_iters);
        let mut ords = Vec::with_capacity(warm_iters);
        let mut tots = Vec::with_capacity(warm_iters);
        let mut alloc_grew = false;
        if admitted && warm_iters > 0 {
            let _ = index.search_into(&q.text, pkt.primary_depth, &mut scratch, &mut menu);
            for _ in 0..warm_iters {
                let r = index.search_into(&q.text, pkt.primary_depth, &mut scratch, &mut menu)?;
                let st: SearchStageNanos = r.stages;
                lats.push(st.total);
                accs.push(st.accumulation);
                sels.push(st.selection);
                cohs.push(st.coherence);
                ords.push(st.ordering);
                tots.push(st.total);
                if r.allocations_grew {
                    alloc_grew = true;
                }
            }
            lats.sort_unstable();
            accs.sort_unstable();
            sels.sort_unstable();
            cohs.sort_unstable();
            ords.sort_unstable();
            tots.sort_unstable();
        }
        if alloc_grew {
            warm_allocations_grew_count += 1;
        }
        let p50 = pct_u64(&lats, 0.50);
        if admitted {
            all_p50s.push(p50);
        }
        per_query_lat.push(QueryLatencySample {
            query_id: q.query_id.clone(),
            qps_p50_ns: p50,
            qps_p95_ns: pct_u64(&lats, 0.95),
            qps_p99_ns: pct_u64(&lats, 0.99),
            stages_median_ns: [
                pct_u64(&accs, 0.50),
                pct_u64(&sels, 0.50),
                pct_u64(&cohs, 0.50),
                pct_u64(&ords, 0.50),
                pct_u64(&tots, 0.50),
            ],
            allocations_grew_warm: alloc_grew,
        });

        let q_det_bytes = serde_json::to_vec(&depth_records)?;
        let q_det_b3 = blake3::hash(&q_det_bytes).to_hex().to_string();
        cases.push(CaseRecord {
            query_id: q.query_id.clone(),
            axis: q.axis.clone(),
            cell_id: q.cell_id.clone(),
            novelty_tier: q.novelty_tier.clone(),
            family_id: q.family_id.clone(),
            seed: q.seed,
            intended_property: q.intended_property.clone(),
            pair_group_id: q.pair_group_id.clone(),
            pair_contrast_type: q.pair_contrast_type.clone(),
            sub_type: q.sub_type.clone(),
            outcome_insufficient: q.outcome_insufficient,
            is_matched_collision_case: q.is_matched_collision_case,
            is_zero_overlap_control: q.is_zero_overlap_control,
            expected_status: q.expected_status.clone(),
            expected_cf_rank_rescue: q.expected_cf_rank_rescue,
            expected_cf_pack_rescue: q.expected_cf_pack_rescue,
            sentinel_role: q.sentinel_role.clone(),
            admitted,
            admission_error,
            raw_query_tokens: raw_toks.len(),
            query_result_blake3: q_det_b3,
            depths: depth_records,
        });
    }

    ensure!(
        bm25f_parity_max_diff <= 1e-4,
        "BM25F independent implementation diverged from QpsHit::lexical_score: max_diff={bm25f_parity_max_diff}"
    );

    let peak_rss_bytes = read_peak_rss_bytes();
    let idx_bytes_val = index_footprint.index_bytes;
    let det = DeterministicPayload {
        schema: format!("{}.receipt/v2", pkt.schema),
        packet_id: pkt.packet_id,
        exposure_status: pkt.exposure_status,
        packet_blake3: packet_b3,
        primary_depth: pkt.primary_depth,
        item_budget: pkt.item_budget,
        byte_budget: pkt.byte_budget,
        token_budget: pkt.token_budget,
        index_footprint,
        substrate_14rs_blake3: substrate_hashes,
        bm25f_parity_max_abs_diff: bm25f_parity_max_diff,
        bm25f_parity_checked_hits: bm25f_parity_count,
        funnel_conservation_ok: funnel_ok,
        cases,
    };
    let det_json = serde_json::to_vec(&det)?;
    let det_b3 = blake3::hash(&det_json).to_hex().to_string();

    all_p50s.sort_unstable();
    let receipt = AtlasReceipt {
        deterministic_result_blake3: det_b3.clone(),
        deterministic: det,
        runtime_telemetry: RuntimeTelemetry {
            rustc_note: format!("cargo-release-offline; neon_lexical_substrate parity verified"),
            index_bytes: idx_bytes_val,
            peak_rss_bytes,
            warm_allocations_grew_count,
            qps_warm_iters: warm_iters,
            qps_p50_ns: pct_u64(&all_p50s, 0.50),
            qps_p95_ns: pct_u64(&all_p50s, 0.95),
            qps_p99_ns: pct_u64(&all_p50s, 0.99),
            total_eval_wall_ms: started.elapsed().as_millis() as u64,
            per_query_latencies: per_query_lat,
        },
    };

    if let Some(parent) = out_path.parent() {
        fs::create_dir_all(parent)?;
    }
    fs::write(&out_path, serde_json::to_vec_pretty(&receipt)?)?;
    println!(
        "GEN00_ATLAS_OK packet={} queries={} bm25f_parity_max_diff={:.2e} checked_hits={} det_blake3={}",
        receipt.deterministic.packet_id,
        receipt.deterministic.cases.len(),
        receipt.deterministic.bm25f_parity_max_abs_diff,
        receipt.deterministic.bm25f_parity_checked_hits,
        det_b3
    );
    Ok(())
}
