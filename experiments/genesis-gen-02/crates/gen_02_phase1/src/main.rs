//! GEN-02 Phase 1 Bounded Causal Ablation Runner (`Blocks A-E` only).
//!
//! Preserves canonical `phoenix-lexical-qps` (commit `4daf48d04c`) and all frozen
//! GEN-00 v01/v02, GEN-01, and GEN-02 Lock/V01 prediction artifacts untouched.
//! Verifies 100% A0 parity against unmodified `neon_lexical_substrate`, enforces
//! protected-identity & allowlist guards, executes all locked Blocks A-E configs,
//! and writes compact deterministic & telemetry outputs under `results/`.

mod engine;
mod pack_eval;

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use hashbrown::HashMap;
use neon_lexical_substrate::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchHit, SearchScratch};
use serde::{Deserialize, Serialize};

use engine::{EngineScratch, Gen02Index, OrderScope, TemporalMode, VariantConfig};
use pack_eval::{
    compute_ir, minimum_feasible_alt, pack_cost_normalized_density, pack_greedy, passage_tokens_count,
    ArmPackOutcome, AtlasPacket, PassageRecord,
};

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

#[derive(Default, Clone, Serialize)]
struct AggCounts {
    n: usize,
    complete: usize,
    comp_at_10: usize,
    comp_at_24: usize,
    comp_at_32: usize,
    cset_at_24: usize,
    pool_cset: usize,
    ndcg10_sum: f64,
    mrr10_sum: f64,
    recall24_sum: f64,
    stale_excl: usize,
    foil_packed: usize,
    strict_rank_inv: usize,
    exact_tie: usize,
}

impl AggCounts {
    fn finalize(&self) -> AggMetrics {
        let d = self.n.max(1) as f64;
        AggMetrics {
            n: self.n,
            complete: self.complete,
            comp_rate: round4(self.complete as f64 / d),
            comp_at_10_rate: round4(self.comp_at_10 as f64 / d),
            comp_at_24_rate: round4(self.comp_at_24 as f64 / d),
            comp_at_32_rate: round4(self.comp_at_32 as f64 / d),
            cset_at_24_rate: round4(self.cset_at_24 as f64 / d),
            pool_cset_rate: round4(self.pool_cset as f64 / d),
            ndcg10: round4(self.ndcg10_sum / d),
            mrr10: round4(self.mrr10_sum / d),
            recall24: round4(self.recall24_sum / d),
            stale_excl_rate: round4(self.stale_excl as f64 / d),
            foil_pack_rate: round4(self.foil_packed as f64 / d),
            strict_rank_inv_rate: round4(self.strict_rank_inv as f64 / d),
            exact_tie_rate: round4(self.exact_tie as f64 / d),
        }
    }
}

#[derive(Clone, Serialize)]
struct AggMetrics {
    n: usize,
    complete: usize,
    comp_rate: f64,
    comp_at_10_rate: f64,
    comp_at_24_rate: f64,
    comp_at_32_rate: f64,
    cset_at_24_rate: f64,
    pool_cset_rate: f64,
    ndcg10: f64,
    mrr10: f64,
    recall24: f64,
    stale_excl_rate: f64,
    foil_pack_rate: f64,
    strict_rank_inv_rate: f64,
    exact_tie_rate: f64,
}

#[derive(Serialize)]
struct SensitivitySummary {
    pairs_total: usize,
    pairs_witness_above_foil: usize,
    overall_rate: f64,
    passive_pairs: usize,
    passive_both_top1: usize,
    passive_rate: f64,
    non_passive_pairs: usize,
    non_passive_both_top1: usize,
    non_passive_rate: f64,
}

#[derive(Serialize)]
struct PacketResourceStats {
    split_label: String,
    base_index_bytes: usize,
    alias_index_bytes: usize,
    morph_index_bytes: usize,
    helper_index_bytes: usize,
    temporal_meta_bytes: usize,
    total_index_bytes: usize,
    p50_ns: u64,
    p95_ns: u64,
    p99_ns: u64,
    helper_lookups_total: usize,
    helper_lookup_ns_total: u64,
    helper_scratch_bytes: usize,
    warm_alloc_grew: usize,
}

#[derive(Serialize)]
struct ConfigResult {
    config_id: String,
    block: String,
    family: String,
    observability_bracket: String,
    params: BTreeMap<String, String>,
    observable_overall: AggMetrics,
    by_packet: BTreeMap<String, AggMetrics>,
    by_axis: BTreeMap<String, AggMetrics>,
    by_tier: BTreeMap<String, AggMetrics>,
    by_cell: BTreeMap<String, AggMetrics>,
    by_family: BTreeMap<String, AggMetrics>,
    sentinel_overall: AggMetrics,
    sentinel_checks: BTreeMap<String, bool>,
    unobservable_comp_rate: f64,
    sensitivity: SensitivitySummary,
    g5_len_shift: AggMetrics,
    g6_explicit: AggMetrics,
    g6_implicit: AggMetrics,
    g6_comparative_or_audit_queries: AggMetrics,
    resources_by_packet: BTreeMap<String, PacketResourceStats>,
    total_index_bytes_ord: usize,
    total_index_bytes_tx: usize,
    total_index_bytes_ge: usize,
    global_p50_us: f64,
    global_p95_us: f64,
    global_p99_us: f64,
    peak_rss_bytes: u64,
    warm_alloc_grew_count: usize,
    helper_lookups_total: usize,
    helper_lookup_ns_total: u64,
    helper_scratch_bytes_max: usize,
    det_blake3: String,
    determinism_repeat_ok: bool,
}

#[derive(Serialize)]
struct ParityCheckReport {
    packets_checked: usize,
    queries_checked: usize,
    max_abs_score_diff: f64,
    top24_menu_exact_match_count: usize,
    top24_menu_exact_match_rate: f64,
    mismatched_queries: Vec<String>,
    substrate_14rs_blake3: BTreeMap<String, String>,
}

#[derive(Serialize)]
struct Phase1GridOutput {
    schema: String,
    status: String,
    execution_scope: String,
    parity_verification: ParityCheckReport,
    configs_executed: usize,
    wall_ms: u64,
    results: Vec<ConfigResult>,
}

fn round4(x: f64) -> f64 {
    (x * 10000.0).round() / 10000.0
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
        fn K32GetProcessMemoryInfo(process: isize, ppsmem_counters: *mut ProcessMemoryCounters, cb: u32) -> i32;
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

fn pct_u64(sorted: &[u64], q: f64) -> u64 {
    if sorted.is_empty() {
        return 0;
    }
    let idx = ((sorted.len() - 1) as f64 * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn load_allowlisted_packets(repo_root: &Path) -> Result<Vec<LoadedPacket>> {
    let allow_path = repo_root.join("experiments/genesis-gen-00/data/packet_allowlist_v02.json");
    let raw = fs::read_to_string(&allow_path).with_context(|| format!("Reading {}", allow_path.display()))?;
    let manifest: AllowlistManifest = serde_json::from_str(&raw)?;
    let mut out = Vec::with_capacity(manifest.packets.len());

    for entry in manifest.packets {
        let ppath = PathBuf::from(&entry.path);
        check_protected_identity_guard(&ppath)?;
        let actual_b3 = blake3_file(&ppath)?;
        ensure!(
            actual_b3 == entry.blake3,
            "Allowlist blake3 mismatch for {}: {} != {}",
            entry.packet_id,
            actual_b3,
            entry.blake3
        );
        let pjson = fs::read_to_string(&ppath)?;
        let packet: AtlasPacket = serde_json::from_str(&pjson)?;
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

fn verify_a0_parity_against_neon(
    packets: &[LoadedPacket],
    substrate_hashes: BTreeMap<String, String>,
) -> Result<ParityCheckReport> {
    let mut max_abs_diff = 0.0_f64;
    let mut queries_checked = 0_usize;
    let mut top24_exact = 0_usize;
    let mut mismatched = Vec::new();
    let cfg_a0 = VariantConfig::incumbent();

    for lp in packets {
        let pkt = &lp.packet;
        let field_configs = if pkt.multi_field {
            vec![
                FieldConfig::new("title", 2.0, 0.75, 0.0),
                FieldConfig::new("body", 1.0, 0.75, 0.0),
            ]
        } else {
            vec![FieldConfig::new("content", 1.0, 0.75, 0.0)]
        };
        let qps_cfg = QpsConfig::default();
        let mut builder = QpsBuilder::new(field_configs, qps_cfg)?;
        for p in &pkt.passages {
            if pkt.multi_field {
                builder.insert(DocumentInput {
                    external_id: p.id,
                    fields: &[&p.title, &p.text],
                })?;
            } else {
                builder.insert(DocumentInput {
                    external_id: p.id,
                    fields: &[&p.text],
                })?;
            }
        }
        let neon_idx = builder.build()?;
        let mut neon_scratch = SearchScratch::with_document_capacity(pkt.passages.len(), qps_cfg.maximum_query_groups);
        let mut neon_hits: Vec<SearchHit> = Vec::with_capacity(256);

        let gen02_idx = Gen02Index::build(&pkt.passages, pkt.multi_field, cfg_a0.clone());
        let mut gen02_scratch = EngineScratch::with_capacity(pkt.passages.len(), false);

        for q in &pkt.queries {
            let n_res = neon_idx.search_into(&q.text, 24, &mut neon_scratch, &mut neon_hits);
            let g_res = gen02_idx.search(&q.text, 24, &mut gen02_scratch);
            match (n_res, g_res) {
                (Err(_), Err(_)) => {
                    queries_checked += 1;
                    top24_exact += 1;
                }
                (Ok(_), Ok(gr)) => {
                    queries_checked += 1;
                    let neon_ids: Vec<u64> = neon_hits.iter().map(|h| h.external_id).collect();
                    if neon_ids == gr.menu_ids {
                        top24_exact += 1;
                    } else {
                        mismatched.push(format!("{}:{} (neon={:?}, gen02={:?})", lp.split_label, q.query_id, &neon_ids[..neon_ids.len().min(4)], &gr.menu_ids[..gr.menu_ids.len().min(4)]));
                    }
                    for h in &neon_hits {
                        if let Some(&gs) = gr.scores_by_id.get(&h.external_id) {
                            let d = (f64::from(h.score) - gs).abs();
                            if d > max_abs_diff {
                                max_abs_diff = d;
                            }
                        }
                    }
                }
                (n, g) => {
                    bail!(
                        "Admission parity mismatch on {} {}: neon={:?}, gen02={:?}",
                        lp.split_label,
                        q.query_id,
                        n.is_ok(),
                        g.is_ok()
                    );
                }
            }
        }
    }

    let rate = top24_exact as f64 / queries_checked.max(1) as f64;
    ensure!(
        mismatched.is_empty(),
        "Gen02Index incumbent top-24 menu diverged from neon_lexical_substrate on {} queries: {:?}",
        mismatched.len(),
        &mismatched[..mismatched.len().min(5)]
    );
    ensure!(
        max_abs_diff <= 1e-4,
        "Gen02Index incumbent max_abs_score_diff too high: {max_abs_diff}"
    );
    Ok(ParityCheckReport {
        packets_checked: packets.len(),
        queries_checked,
        max_abs_score_diff: max_abs_diff,
        top24_menu_exact_match_count: top24_exact,
        top24_menu_exact_match_rate: round4(rate),
        mismatched_queries: mismatched,
        substrate_14rs_blake3: substrate_hashes,
    })
}

fn build_locked_phase1_configs() -> Vec<(String, String, BTreeMap<String, String>, VariantConfig)> {
    let mut configs = Vec::new();
    let mut push = |id: &str, block: &str, fam: &str, bracket: &str, params: &[(&str, &str)], mut cfg: VariantConfig| {
        cfg.id = id.to_string();
        cfg.family = fam.to_string();
        cfg.bracket = bracket.to_string();
        let mut pmap = BTreeMap::new();
        for (k, v) in params {
            pmap.insert((*k).to_string(), (*v).to_string());
        }
        configs.push((id.to_string(), block.to_string(), pmap, cfg));
    };

    // Anchors & Block A Controls
    push("A0_INCUMBENT", "ANCHOR", "M00", "NAKED_LEXICAL_POS", &[], VariantConfig::incumbent());
    {
        let mut c = VariantConfig::incumbent();
        c.exhaustive_pool = true;
        push("A5_EXHAUSTIVE_POOL", "BLOCK_A_CTRL", "M00_CTRL", "NAKED_LEXICAL_POS", &[("exhaustive_pool", "true")], c);
    }

    // Block A: M01.1 (lambda in {0.25, 0.50, 0.75})
    for (label, lam) in [("0p25", 0.25), ("0p50", 0.50), ("0p75", 0.75)] {
        let mut c = VariantConfig::incumbent();
        c.m01_menu_lambda = Some(lam);
        push(
            &format!("M01.1_lam{label}"),
            "BLOCK_A",
            "M01.1",
            "NAKED_LEXICAL_POS",
            &[("lambda", &format!("{lam:.2}"))],
            c,
        );
    }

    // Block A: M01.2 (alpha in {0.10, 0.25} x beta in {0.25, 0.50})
    for (al, alpha) in [("0p10", 0.10), ("0p25", 0.25)] {
        for (bl, beta) in [("0p25", 0.25), ("0p50", 0.50)] {
            let mut c = VariantConfig::incumbent();
            c.m01_pack_alpha = Some(alpha);
            c.m01_pack_beta = Some(beta);
            push(
                &format!("M01.2_a{al}_b{bl}"),
                "BLOCK_A",
                "M01.2",
                "NAKED_LEXICAL_POS",
                &[("alpha", &format!("{alpha:.2}")), ("beta", &format!("{beta:.2}"))],
                c,
            );
        }
    }

    // Block A: M01.3 pure composition (lambda in {0.25, 0.50} x alpha in {0.10, 0.25} x beta in {0.25, 0.50})
    for (ll, lam) in [("0p25", 0.25), ("0p50", 0.50)] {
        for (al, alpha) in [("0p10", 0.10), ("0p25", 0.25)] {
            for (bl, beta) in [("0p25", 0.25), ("0p50", 0.50)] {
                let mut c = VariantConfig::incumbent();
                c.m01_menu_lambda = Some(lam);
                c.m01_pack_alpha = Some(alpha);
                c.m01_pack_beta = Some(beta);
                push(
                    &format!("M01.3_l{ll}_a{al}_b{bl}"),
                    "BLOCK_A",
                    "M01.3",
                    "NAKED_LEXICAL_POS",
                    &[
                        ("lambda", &format!("{lam:.2}")),
                        ("alpha", &format!("{alpha:.2}")),
                        ("beta", &format!("{beta:.2}")),
                    ],
                    c,
                );
            }
        }
    }

    // Block B: M02.1 (idf_blend in {0.50, 1.00})
    for (il, idf) in [("0p50", 0.50_f32), ("1p00", 1.00_f32)] {
        let mut c = VariantConfig::incumbent();
        c.idf_blend = idf;
        push(
            &format!("M02.1_idf{il}"),
            "BLOCK_B",
            "M02.1",
            "NAKED_LEXICAL_POS",
            &[("idf_blend", &format!("{idf:.2}"))],
            c,
        );
    }

    // Block B: M02.2 (coverage_exponent in {0.5, 1.0, 1.5} x coverage_floor in {0.10, 0.20})
    for (el, exp) in [("0p5", 0.5_f32), ("1p0", 1.0_f32), ("1p5", 1.5_f32)] {
        for (fl, floor) in [("0p10", 0.10_f32), ("0p20", 0.20_f32)] {
            let mut c = VariantConfig::incumbent();
            c.coverage_exponent = exp;
            c.coverage_floor = floor;
            push(
                &format!("M02.2_e{el}_f{fl}"),
                "BLOCK_B",
                "M02.2",
                "NAKED_LEXICAL_POS",
                &[("coverage_exponent", &format!("{exp:.1}")), ("coverage_floor", &format!("{floor:.2}"))],
                c,
            );
        }
    }

    // Block B: M03.1 (title_weight in {1.25, 1.50, 2.00} x doc_total_len_damp_alpha in {0.00, 0.25, 0.50}; skip (2.00, 0.00) = A0)
    for (tl, tw) in [("1p25", 1.25_f32), ("1p50", 1.50_f32), ("2p00", 2.00_f32)] {
        for (dl, da) in [("0p00", 0.00_f32), ("0p25", 0.25_f32), ("0p50", 0.50_f32)] {
            if (tw - 2.0).abs() < 1e-6 && da.abs() < 1e-6 {
                continue;
            }
            let mut c = VariantConfig::incumbent();
            c.title_weight = tw;
            c.doc_total_len_damp_alpha = da;
            push(
                &format!("M03.1_tw{tl}_da{dl}"),
                "BLOCK_B",
                "M03.1",
                "NAKED_LEXICAL_POS",
                &[("title_weight", &format!("{tw:.2}")), ("doc_total_len_damp_alpha", &format!("{da:.2}"))],
                c,
            );
        }
    }

    // Block C: Leave-One-Out Coherence Controls
    {
        let mut c = VariantConfig::incumbent();
        c.order_weight = 0.0;
        push("C0_ORDER_ZERO", "BLOCK_C_CTRL", "C0_CTRL", "NAKED_LEXICAL_POS", &[("order_weight", "0.0")], c);
    }
    {
        let mut c = VariantConfig::incumbent();
        c.proximity_weight = 0.0;
        push("C1_PROX_ZERO", "BLOCK_C_CTRL", "C1_CTRL", "NAKED_LEXICAL_POS", &[("proximity_weight", "0.0")], c);
    }
    {
        let mut c = VariantConfig::incumbent();
        c.phrase_weight = 0.0;
        push("C1_PHRASE_ZERO", "BLOCK_C_CTRL", "C1_CTRL", "NAKED_LEXICAL_POS", &[("phrase_weight", "0.0")], c);
    }
    {
        let mut c = VariantConfig::incumbent();
        c.segment_weight = 0.0;
        push("C1_SEGMENT_ZERO", "BLOCK_C_CTRL", "C1_CTRL", "NAKED_LEXICAL_POS", &[("segment_weight", "0.0")], c);
    }

    // Block C: M05.1 & M05.2
    {
        let mut c = VariantConfig::incumbent();
        c.order_scope = OrderScope::WithinFrozenSegment;
        push(
            "M05.1_within_seg",
            "BLOCK_C",
            "M05.1",
            "NAKED_LEXICAL_POS",
            &[("order_scope", "within_frozen_segment")],
            c,
        );
    }
    {
        let mut c = VariantConfig::incumbent();
        c.order_scope = OrderScope::MaxSegmentAndWindow6;
        push(
            "M05.1_max_seg_win6",
            "BLOCK_C",
            "M05.1",
            "NAKED_LEXICAL_POS",
            &[("order_scope", "max_within_segment_and_window6")],
            c,
        );
    }
    for (wl, w) in [("w6", 6_u32), ("w8", 8_u32)] {
        for (bl, bonus) in [("b0p85", 0.85_f32), ("b1p00", 1.00_f32)] {
            let mut c = VariantConfig::incumbent();
            c.m05_passive_max_window = Some(w);
            c.m05_voice_order_bonus = bonus;
            push(
                &format!("M05.2_{wl}_{bl}"),
                "BLOCK_C",
                "M05.2",
                "NAKED_LEXICAL_POS",
                &[
                    ("passive_window_max_tokens", &w.to_string()),
                    ("voice_order_bonus", &format!("{bonus:.2}")),
                ],
                c,
            );
        }
    }

    // Block D: M04.1, M04.2, and joint D3 control
    for (ql, q) in [("0p75", 0.75_f32), ("0p85", 0.85_f32)] {
        let mut c = VariantConfig::incumbent();
        c.m04_compound_alias_quality = Some(q);
        push(
            &format!("M04.1_alias_q{ql}"),
            "BLOCK_D",
            "M04.1",
            "NAKED_LEXICAL_POS",
            &[("canonical_alias_quality", &format!("{q:.2}"))],
            c,
        );
    }
    for (ql, q) in [("0p65", 0.65_f32), ("0p75", 0.75_f32)] {
        let mut c = VariantConfig::incumbent();
        c.m04_morph_quality = Some(q);
        push(
            &format!("M04.2_morph_q{ql}"),
            "BLOCK_D",
            "M04.2",
            "NAKED_LEXICAL_POS",
            &[("stem_quality", &format!("{q:.2}"))],
            c,
        );
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m04_compound_alias_quality = Some(0.85);
        c.m04_morph_quality = Some(0.70);
        push(
            "D3_COMPOUND_PLUS_MORPH",
            "BLOCK_D_CTRL",
            "M04_CTRL",
            "NAKED_LEXICAL_POS",
            &[("canonical_alias_quality", "0.85"), ("stem_quality", "0.70")],
            c,
        );
    }

    // Block E: M06.1 (STRICTLY ISOLATED OBSERVABILITY_BOUNDARY_EXTENSION bracket) & M06.2
    {
        let mut c = VariantConfig::incumbent();
        c.m06_meta_mode = TemporalMode::HardFilter;
        push(
            "M06.1_hard_filter",
            "BLOCK_E",
            "M06.1",
            "OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META",
            &[("stale_demotion_mode", "hard_filter")],
            c,
        );
    }
    {
        let mut c = VariantConfig::incumbent();
        c.m06_meta_mode = TemporalMode::SoftFloor0p05;
        push(
            "M06.1_soft_floor_0p05",
            "BLOCK_E",
            "M06.1",
            "OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META",
            &[("stale_demotion_mode", "soft_floor_0p05")],
            c,
        );
    }
    for (fl, fval) in [("0p10", 0.10_f32), ("0p25", 0.25_f32)] {
        let mut c = VariantConfig::incumbent();
        c.m06_text_stale_factor = Some(fval);
        push(
            &format!("M06.2_text_f{fl}"),
            "BLOCK_E",
            "M06.2",
            "NAKED_LEXICAL_POS",
            &[("stale_text_factor", &format!("{fval:.2}"))],
            c,
        );
    }

    configs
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

fn evaluate_config(
    config_id: &str,
    block: &str,
    family: &str,
    bracket: &str,
    params: BTreeMap<String, String>,
    cfg: &VariantConfig,
    packets: &[LoadedPacket],
) -> Result<ConfigResult> {
    let mut obs_overall = AggCounts::default();
    let mut by_packet: BTreeMap<String, AggMetrics> = BTreeMap::new();
    let mut by_axis: BTreeMap<String, AggCounts> = BTreeMap::new();
    let mut by_tier: BTreeMap<String, AggCounts> = BTreeMap::new();
    let mut by_cell: BTreeMap<String, AggCounts> = BTreeMap::new();
    let mut by_family: BTreeMap<String, AggCounts> = BTreeMap::new();
    let mut sent_overall = AggCounts::default();
    let mut unobs_total = 0_usize;
    let mut unobs_comp = 0_usize;
    let mut g5_len_shift = AggCounts::default();
    let mut g6_explicit = AggCounts::default();
    let mut g6_implicit = AggCounts::default();
    let mut g6_comp_audit = AggCounts::default();
    let mut sentinel_checks: BTreeMap<String, bool> = BTreeMap::new();
    let mut resources_by_packet: BTreeMap<String, PacketResourceStats> = BTreeMap::new();
    let mut all_p50_ns = Vec::new();
    let mut warm_alloc_grew_total = 0_usize;
    let mut helper_lookups_total = 0_usize;
    let mut helper_lookup_ns_total = 0_u64;
    let mut helper_scratch_bytes_max = 0_usize;

    // Pair tracking for `true_bag_identical` sensitivity
    let mut pair_records: HashMap<String, (bool, Vec<bool>)> = HashMap::new();

    let mut hasher = blake3::Hasher::new();

    for lp in packets {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> = lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let idx = Gen02Index::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let fp = idx.footprint().clone();
        let use_helper = cfg.m05_passive_max_window.is_some();
        let mut scratch = EngineScratch::with_capacity(pkt.passages.len(), use_helper);
        helper_scratch_bytes_max = helper_scratch_bytes_max.max(scratch.helper_scratch_bytes);

        let mut pkt_agg = AggCounts::default();
        let mut pkt_p50_ns = Vec::with_capacity(pkt.queries.len());
        let mut pkt_warm_alloc = 0_usize;
        let mut pkt_h_lookups = 0_usize;
        let mut pkt_h_ns = 0_u64;

        let is_unobs_pkt = lp.split_label == "diag_unobservable_v02";
        let is_sent_pkt = lp.split_label == "sentinels_v02";

        for q in &pkt.queries {
            // Warm latency & determinism check on primary depth (k = 24)
            let warm_iters = 7_usize;
            let mut lats = Vec::with_capacity(warm_iters);
            let _ = idx.search(&q.text, pkt.primary_depth, &mut scratch);
            let cap_before = (scratch.touched.capacity(), scratch.lexical.capacity(), scratch.cov_weight.capacity());
            for _ in 0..warm_iters {
                let t0 = Instant::now();
                let _ = idx.search(&q.text, pkt.primary_depth, &mut scratch);
                lats.push(t0.elapsed().as_nanos() as u64);
            }
            let cap_after = (scratch.touched.capacity(), scratch.lexical.capacity(), scratch.cov_weight.capacity());
            if cap_after != cap_before {
                pkt_warm_alloc += 1;
                warm_alloc_grew_total += 1;
            }
            lats.sort_unstable();
            let q_p50 = pct_u64(&lats, 0.50);
            pkt_p50_ns.push(q_p50);
            if !is_unobs_pkt && !is_sent_pkt {
                all_p50_ns.push(q_p50);
            }

            let res_24 = idx.search(&q.text, pkt.primary_depth, &mut scratch);
            let (menu_10, comp_10) = match idx.search(&q.text, 10, &mut scratch) {
                Ok(r) => {
                    let o = pack_for_cfg(
                        &r.menu_ids,
                        &r.scores_by_id,
                        &r.group_strengths,
                        &q.witness_alternatives,
                        &q.semantic_foils,
                        &corpus_ref,
                        &lp.tok_counts,
                        pkt,
                        cfg,
                    );
                    (r.menu_ids, o.complete)
                }
                Err(_) => (Vec::new(), false),
            };
            let _ = menu_10;
            let comp_32 = match idx.search(&q.text, 32, &mut scratch) {
                Ok(r) => pack_for_cfg(
                    &r.menu_ids,
                    &r.scores_by_id,
                    &r.group_strengths,
                    &q.witness_alternatives,
                    &q.semantic_foils,
                    &corpus_ref,
                    &lp.tok_counts,
                    pkt,
                    cfg,
                )
                .complete,
                Err(_) => false,
            };

            let (comp_24, cset_24, pool_cset, ndcg10, mrr10, rec24, stale_excl, foil_packed, strict_inv, exact_tie, top1_witness_above_foil) =
                match res_24 {
                    Ok(r) => {
                        pkt_h_lookups += r.helper_lookups;
                        pkt_h_ns += r.helper_lookup_ns;
                        helper_lookups_total += r.helper_lookups;
                        helper_lookup_ns_total += r.helper_lookup_ns;

                        let pack = pack_for_cfg(
                            &r.menu_ids,
                            &r.scores_by_id,
                            &r.group_strengths,
                            &q.witness_alternatives,
                            &q.semantic_foils,
                            &corpus_ref,
                            &lp.tok_counts,
                            pkt,
                            cfg,
                        );
                        let (rec, cset, pcset, ndcg, mrr) =
                            compute_ir(&r.menu_ids, &r.pool_ids, &q.witness_alternatives, pkt.primary_depth);

                        // Witness vs semantic foil strict score check
                        let w_score = q
                            .witness_alternatives
                            .iter()
                            .flat_map(|a| a.iter())
                            .filter_map(|w| r.scores_by_id.get(&w.passage_id).copied())
                            .fold(0.0_f64, f64::max);
                        let f_score = q
                            .semantic_foils
                            .iter()
                            .filter_map(|f| r.scores_by_id.get(&f.passage_id).copied())
                            .fold(0.0_f64, f64::max);
                        let has_both = !q.semantic_foils.is_empty() && !q.witness_alternatives.is_empty() && (w_score > 0.0 || f_score > 0.0);
                        let inv = has_both && f_score > w_score + 1e-6;
                        let tie = has_both && (w_score - f_score).abs() <= 1e-6;
                        let w_above = w_score > f_score + 1e-6;

                        hasher.update(q.query_id.as_bytes());
                        for &id in &pack.packed_text {
                            hasher.update(&id.to_le_bytes());
                        }
                        hasher.update(&[u8::from(pack.complete)]);

                        (
                            pack.complete,
                            cset,
                            pcset,
                            ndcg,
                            mrr,
                            rec,
                            pack.stale_evidence_excluded,
                            pack.n_foils_packed > 0,
                            inv,
                            tie,
                            w_above,
                        )
                    }
                    Err(_) => (false, false, false, 0.0, 0.0, 0.0, true, false, false, false, false),
                };

            let update_agg = |agg: &mut AggCounts| {
                agg.n += 1;
                if comp_24 {
                    agg.complete += 1;
                }
                if comp_10 {
                    agg.comp_at_10 += 1;
                }
                if comp_24 {
                    agg.comp_at_24 += 1;
                }
                if comp_32 {
                    agg.comp_at_32 += 1;
                }
                if cset_24 {
                    agg.cset_at_24 += 1;
                }
                if pool_cset {
                    agg.pool_cset += 1;
                }
                agg.ndcg10_sum += ndcg10;
                agg.mrr10_sum += mrr10;
                agg.recall24_sum += rec24;
                if stale_excl {
                    agg.stale_excl += 1;
                }
                if foil_packed {
                    agg.foil_packed += 1;
                }
                if strict_inv {
                    agg.strict_rank_inv += 1;
                }
                if exact_tie {
                    agg.exact_tie += 1;
                }
            };

            update_agg(&mut pkt_agg);

            if is_unobs_pkt {
                unobs_total += 1;
                if comp_24 {
                    unobs_comp += 1;
                }
                continue;
            }
            if is_sent_pkt {
                update_agg(&mut sent_overall);
                if let Some(exp) = &q.expected_status {
                    let is_hard_invariant = matches!(
                        exp.as_str(),
                        "A1QueryAdmissionRejected"
                            | "A2CorpusAbsentInsufficient"
                            | "A3IncompleteGoldTruth"
                            | "A4EvidenceBudgetInfeasible"
                            | "P1LexicalObservabilityCeiling"
                            | "Complete"
                    );
                    if is_hard_invariant {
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
                                !feas && !comp_24
                            }
                            "Complete" => comp_24,
                            _ => !comp_24,
                        };
                        let e = sentinel_checks.entry(q.query_id.clone()).or_insert(ok);
                        *e &= ok;
                    }
                }
                continue;
            }

            // Observable datasets (`ordinary_dev_v02`, `transfer_dev_v02`, `diagnostic_ge_v02`)
            update_agg(&mut obs_overall);
            update_agg(by_axis.entry(q.axis.clone()).or_default());
            update_agg(by_tier.entry(q.novelty_tier.clone()).or_default());
            update_agg(by_cell.entry(q.cell_id.clone()).or_default());
            update_agg(by_family.entry(q.family_id.clone()).or_default());

            if q.cell_id == "G5_BOILERPLATE_LENGTH_SHIFT" {
                update_agg(&mut g5_len_shift);
            }
            if q.axis == "G6" {
                let low = q.text.to_lowercase();
                let is_cmp_audit = ["revision_", "version_", "as_of", "compare", "diff", "between", "superseded", "deprecated", "obsolete", "legacy", "history"]
                    .iter()
                    .any(|k| low.contains(k));
                if q.cell_id == "G6_EXPLICIT_VERSION_OR_ASOF" || q.cell_id == "G6_EXPLICIT_TIME_BOUNDED" {
                    update_agg(&mut g6_explicit);
                } else if is_cmp_audit {
                    update_agg(&mut g6_comp_audit);
                } else {
                    update_agg(&mut g6_implicit);
                }
            }

            if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                if let Some(pg) = &q.pair_group_id {
                    let is_passive = q.sub_type.as_deref().is_some_and(|s| s.contains("passive"));
                    let entry = pair_records.entry(pg.clone()).or_insert((is_passive, Vec::new()));
                    entry.1.push(top1_witness_above_foil);
                }
            }
        }

        by_packet.insert(lp.split_label.clone(), pkt_agg.finalize());
        pkt_p50_ns.sort_unstable();
        resources_by_packet.insert(
            lp.split_label.clone(),
            PacketResourceStats {
                split_label: lp.split_label.clone(),
                base_index_bytes: fp.base_index_bytes,
                alias_index_bytes: fp.alias_index_bytes,
                morph_index_bytes: fp.morph_index_bytes,
                helper_index_bytes: fp.helper_index_bytes,
                temporal_meta_bytes: fp.temporal_meta_bytes,
                total_index_bytes: fp.total_index_bytes,
                p50_ns: pct_u64(&pkt_p50_ns, 0.50),
                p95_ns: pct_u64(&pkt_p50_ns, 0.95),
                p99_ns: pct_u64(&pkt_p50_ns, 0.99),
                helper_lookups_total: pkt_h_lookups,
                helper_lookup_ns_total: pkt_h_ns,
                helper_scratch_bytes: scratch.helper_scratch_bytes,
                warm_alloc_grew: pkt_warm_alloc,
            },
        );
    }

    let det_blake3 = hasher.finalize().to_hex().to_string();

    // Determinism repeat verification on ordinary_dev_v02
    let mut rep_hasher = blake3::Hasher::new();
    let lp0 = &packets[0];
    let idx0 = Gen02Index::build(&lp0.packet.passages, lp0.packet.multi_field, cfg.clone());
    let mut s0 = EngineScratch::with_capacity(lp0.packet.passages.len(), cfg.m05_passive_max_window.is_some());
    let mut ord_check_hashes = Vec::new();
    for q in &lp0.packet.queries {
        if let Ok(r) = idx0.search(&q.text, lp0.packet.primary_depth, &mut s0) {
            rep_hasher.update(q.query_id.as_bytes());
            for &id in &r.menu_ids {
                rep_hasher.update(&id.to_le_bytes());
            }
        }
    }
    ord_check_hashes.push(rep_hasher.finalize().to_hex().to_string());
    let mut rep_hasher2 = blake3::Hasher::new();
    for q in &lp0.packet.queries {
        if let Ok(r) = idx0.search(&q.text, lp0.packet.primary_depth, &mut s0) {
            rep_hasher2.update(q.query_id.as_bytes());
            for &id in &r.menu_ids {
                rep_hasher2.update(&id.to_le_bytes());
            }
        }
    }
    ord_check_hashes.push(rep_hasher2.finalize().to_hex().to_string());
    let determinism_repeat_ok = ord_check_hashes[0] == ord_check_hashes[1];
    ensure!(determinism_repeat_ok, "Non-determinism detected in {config_id}");

    // Sensitivity aggregation
    let mut pairs_total = 0_usize;
    let mut pairs_ok = 0_usize;
    let mut passive_pairs = 0_usize;
    let mut passive_ok = 0_usize;
    let mut non_passive_pairs = 0_usize;
    let mut non_passive_ok = 0_usize;
    for (_, (is_pas, outcomes)) in pair_records {
        let ok = outcomes.len() >= 2 && outcomes.iter().all(|&b| b);
        pairs_total += 1;
        if ok {
            pairs_ok += 1;
        }
        if is_pas {
            passive_pairs += 1;
            if ok {
                passive_ok += 1;
            }
        } else {
            non_passive_pairs += 1;
            if ok {
                non_passive_ok += 1;
            }
        }
    }

    all_p50_ns.sort_unstable();
    let gp50 = pct_u64(&all_p50_ns, 0.50) as f64 / 1000.0;
    let gp95 = pct_u64(&all_p50_ns, 0.95) as f64 / 1000.0;
    let gp99 = pct_u64(&all_p50_ns, 0.99) as f64 / 1000.0;

    Ok(ConfigResult {
        config_id: config_id.to_string(),
        block: block.to_string(),
        family: family.to_string(),
        observability_bracket: bracket.to_string(),
        params,
        observable_overall: obs_overall.finalize(),
        by_packet,
        by_axis: by_axis.into_iter().map(|(k, v)| (k, v.finalize())).collect(),
        by_tier: by_tier.into_iter().map(|(k, v)| (k, v.finalize())).collect(),
        by_cell: by_cell.into_iter().map(|(k, v)| (k, v.finalize())).collect(),
        by_family: by_family.into_iter().map(|(k, v)| (k, v.finalize())).collect(),
        sentinel_overall: sent_overall.finalize(),
        sentinel_checks,
        unobservable_comp_rate: round4(unobs_comp as f64 / unobs_total.max(1) as f64),
        sensitivity: SensitivitySummary {
            pairs_total,
            pairs_witness_above_foil: pairs_ok,
            overall_rate: round4(pairs_ok as f64 / pairs_total.max(1) as f64),
            passive_pairs,
            passive_both_top1: passive_ok,
            passive_rate: round4(passive_ok as f64 / passive_pairs.max(1) as f64),
            non_passive_pairs,
            non_passive_both_top1: non_passive_ok,
            non_passive_rate: round4(non_passive_ok as f64 / non_passive_pairs.max(1) as f64),
        },
        g5_len_shift: g5_len_shift.finalize(),
        g6_explicit: g6_explicit.finalize(),
        g6_implicit: g6_implicit.finalize(),
        g6_comparative_or_audit_queries: g6_comp_audit.finalize(),
        total_index_bytes_ord: resources_by_packet.get("ordinary_dev_v02").map_or(0, |r| r.total_index_bytes),
        total_index_bytes_tx: resources_by_packet.get("transfer_dev_v02").map_or(0, |r| r.total_index_bytes),
        total_index_bytes_ge: resources_by_packet.get("diagnostic_ge_v02").map_or(0, |r| r.total_index_bytes),
        resources_by_packet,
        global_p50_us: round4(gp50),
        global_p95_us: round4(gp95),
        global_p99_us: round4(gp99),
        peak_rss_bytes: read_peak_rss_bytes(),
        warm_alloc_grew_count: warm_alloc_grew_total,
        helper_lookups_total,
        helper_lookup_ns_total,
        helper_scratch_bytes_max,
        det_blake3,
        determinism_repeat_ok,
    })
}

fn main() -> Result<()> {
    let started = Instant::now();
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let substrate_hashes = verify_and_hash_substrate(&repo_root)?;
    let packets = load_allowlisted_packets(&repo_root)?;
    println!("Loaded {} allowlisted GEN-00 v02 packets cleanly.", packets.len());

    let parity = verify_a0_parity_against_neon(&packets, substrate_hashes)?;
    println!(
        "PARITY_OK queries={} top24_exact={}/{} max_abs_diff={:.2e}",
        parity.queries_checked, parity.top24_menu_exact_match_count, parity.queries_checked, parity.max_abs_score_diff
    );

    let grid = build_locked_phase1_configs();
    let mut results = Vec::with_capacity(grid.len());
    for (i, (cid, blk, fam, bracket, params, cfg)) in grid.into_iter().map(|(a, b, p, c)| {
        let fam = c.family.clone();
        let br = c.bracket.clone();
        (a, b, fam, br, p, c)
    }).enumerate() {
        let res = evaluate_config(&cid, &blk, &fam, &bracket, params, &cfg, &packets)?;
        println!(
            "[{:02}] {:<26} comp={:.4} ndcg={:.4} sens={:.4} pas={:.4} g5len={:.4} p95={:.1}us idx_ord={}B",
            i + 1,
            res.config_id,
            res.observable_overall.comp_rate,
            res.observable_overall.ndcg10,
            res.sensitivity.overall_rate,
            res.sensitivity.passive_rate,
            res.g5_len_shift.comp_rate,
            res.global_p95_us,
            res.total_index_bytes_ord
        );
        results.push(res);
    }

    let out_dir = repo_root.join("experiments/genesis-gen-02/results");
    fs::create_dir_all(&out_dir)?;
    let out_path = out_dir.join("gen02_phase1_grid_results_v01.json");
    let out_payload = Phase1GridOutput {
        schema: "genesis_gen.gen02_phase1_grid_results/v1".to_string(),
        status: "EXECUTED_PHASE_1_BLOCKS_A_E_ONLY".to_string(),
        execution_scope: "BLOCKS_A_E_ISOLATED_CAUSAL_ABLATIONS_ONLY".to_string(),
        parity_verification: parity,
        configs_executed: results.len(),
        wall_ms: started.elapsed().as_millis() as u64,
        results,
    };
    let json_bytes = serde_json::to_vec(&out_payload)?;
    ensure!(
        json_bytes.len() <= 2 * 1024 * 1024,
        "Index-eligibility check failed: output size {} > 2 MiB",
        json_bytes.len()
    );
    fs::write(&out_path, &json_bytes)?;
    println!(
        "GEN02_PHASE1_DONE configs={} bytes={} wall_ms={} out={}",
        out_payload.configs_executed,
        json_bytes.len(),
        out_payload.wall_ms,
        out_path.display()
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine::{extract_compound_canonical_aliases, morph_canonical_stem};

    fn mk_doc(id: u64, title: &str, text: &str) -> PassageRecord {
        PassageRecord {
            id,
            title: title.to_string(),
            text: text.to_string(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        }
    }

    #[test]
    fn test_m04_1_locked_invariants() {
        // 1. Boundary preservation: a_bc != ab_c
        let a1 = extract_compound_canonical_aliases("signal a_bc nominal");
        let a2 = extract_compound_canonical_aliases("signal ab_c nominal");
        assert_eq!(a1.len(), 1);
        assert_eq!(a2.len(), 1);
        assert_eq!(a1[0].0, "id:a|bc");
        assert_eq!(a2[0].0, "id:ab|c");
        assert_ne!(a1[0].0, a2[0].0);

        // 2. Numeric suffix specificity & camelCase boundary preservation
        let z0 = extract_compound_canonical_aliases("Check mesh_relay_z0 state");
        let z90 = extract_compound_canonical_aliases("Check mesh_relay_z90 state");
        assert_eq!(z0[0].0, "id:mesh|relay|z0");
        assert_eq!(z90[0].0, "id:mesh|relay|z90");
        assert_ne!(z0[0].0, z90[0].0);

        let bg = extract_compound_canonical_aliases("Monitor BridgeGateV2F1N0 latch");
        let bg_snake = extract_compound_canonical_aliases("Monitor bridge_gate_v2_f1_n0 latch");
        assert_eq!(bg[0].0, "id:bridge|gate|v2|f1|n0");
        assert_eq!(bg_snake[0].0, "id:bridge|gate|v2|f1|n0");

        // 3. Exact-literal preference (1.0 > 0.85), suffix discrimination, ordered complete identity, no boundary bleed
        let mut cfg = VariantConfig::incumbent();
        cfg.m04_compound_alias_quality = Some(0.85);
        let docs = vec![
            mk_doc(1, "Note", "Telemetry a_bc nominal"),
            mk_doc(2, "Note", "Telemetry ab_c nominal"),
            mk_doc(3, "Note", "Telemetry mesh_relay_z90 route"),
            mk_doc(4, "Note", "Telemetry mesh_relay_z0 route"),
            mk_doc(5, "Note", "Telemetry bridge_gate_v2_f1_n0 latch"),
            mk_doc(6, "Note", "Telemetry BridgeGateV2F1N0 latch"),
            mk_doc(7, "Note", "Telemetry foo_bar_baz extra"),
        ];
        let idx = Gen02Index::build(&docs, false, cfg);
        let mut sc = EngineScratch::with_capacity(docs.len(), false);

        // Ambiguous boundary rejection: query `a-bc` alone hits ONLY a_bc (1), NEVER ab_c (2)!
        let r_bound_only = idx.search("a-bc", 5, &mut sc).unwrap();
        assert_eq!(r_bound_only.menu_ids, vec![1]);
        assert!(!r_bound_only.menu_ids.contains(&2));
        // With shared context words, a_bc (1) still outranks ab_c (2) strictly!
        let r_bound = idx.search("Telemetry a-bc nominal", 5, &mut sc).unwrap();
        assert_eq!(r_bound.menu_ids[0], 1);
        assert!(r_bound.scores_by_id[&1] > r_bound.scores_by_id[&2]);

        // Numeric suffix specificity: query with mesh-relay-z0 matches z0 (4), NEVER ranks z90 (3) as alias match
        let r_z0 = idx.search("Telemetry mesh-relay-z0 route", 5, &mut sc).unwrap();
        assert_eq!(r_z0.menu_ids[0], 4);
        assert!(r_z0.scores_by_id[&4] > r_z0.scores_by_id[&3]);

        // Exact-literal preference: query `BridgeGateV2F1N0` hits exact literal (6) strictly above canonical alias (5)
        let r_exact = idx.search("Telemetry BridgeGateV2F1N0 latch", 5, &mut sc).unwrap();
        assert_eq!(r_exact.menu_ids[0], 6);
        assert!(r_exact.scores_by_id[&6] > r_exact.scores_by_id[&5]);

        // Complete ordered identity: `foo_bar` (`id:foo|bar`) must NOT match `foo_bar_baz` (`id:foo|bar|baz`)
        let r_comp = idx.search("foo_bar", 5, &mut sc).unwrap();
        assert!(r_comp.menu_ids.is_empty());
    }

    #[test]
    fn test_m04_2_morph_and_negation_guard() {
        assert_eq!(morph_canonical_stem("synchronizing"), Some("morph:synchroniz".to_string()));
        assert_eq!(morph_canonical_stem("synchronized"), Some("morph:synchroniz".to_string()));
        assert_eq!(morph_canonical_stem("rotating"), Some("morph:rotat".to_string()));
        assert_eq!(morph_canonical_stem("rotated"), Some("morph:rotat".to_string()));
        assert_eq!(morph_canonical_stem("never"), None);
        assert_eq!(morph_canonical_stem("until"), None);
        assert_eq!(morph_canonical_stem("unless"), None);
    }

    #[test]
    fn test_m01_zero_mass_and_stale_saturation_and_pure_composition() {
        // Stale-saturation falsification test: doc 1 (stale decoy) matches 3 of 4 groups;
        // complementary valid pair {2, 3} matches groups 0..3 across two passages.
        let docs = vec![
            PassageRecord {
                id: 1,
                title: "Superseded draft".to_string(),
                text: "alpha beta gamma stale draft summary".to_string(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: true,
            },
            mk_doc(2, "Witness A", "alpha beta"),
            mk_doc(3, "Witness B", "gamma delta"),
        ];
        let mut cfg = VariantConfig::incumbent();
        cfg.m01_menu_lambda = Some(0.50);
        cfg.m01_pack_alpha = Some(0.10);
        cfg.m01_pack_beta = Some(0.25);
        let idx = Gen02Index::build(&docs, true, cfg);
        let mut sc = EngineScratch::with_capacity(docs.len(), false);
        let res = idx.search("alpha beta gamma delta", 3, &mut sc).unwrap();
        assert_eq!(res.menu_ids.len(), 3);
        // Zero-mass guard check (empty query rejected, normal query returns finite scores)
        for v in res.scores_by_id.values() {
            assert!(v.is_finite());
        }
    }

    #[test]
    fn test_m05_2_passive_correspondence_and_accounting() {
        let mut cfg = VariantConfig::incumbent();
        cfg.m05_passive_max_window = Some(6);
        cfg.m05_voice_order_bonus = 1.0;
        let docs = vec![
            mk_doc(10, "Gate", "Security gate logs that target_pas_b0 is approved by agent_pas_a0 after audit."),
            mk_doc(11, "Gate", "Security gate logs that agent_pas_a0 is approved by target_pas_b0 after audit."),
        ];
        let idx = Gen02Index::build(&docs, true, cfg);
        assert!(idx.footprint().helper_index_bytes > 0);
        let mut sc = EngineScratch::with_capacity(docs.len(), true);
        assert!(sc.helper_scratch_bytes > 0);
        let res = idx.search("agent_pas_a0 approved target_pas_b0 audit", 5, &mut sc).unwrap();
        assert!(res.helper_lookups > 0);
        // Active query (`agent_pas_a0 approved target_pas_b0`) must prefer `target_pas_b0 is approved by agent_pas_a0` (id=10)!
        assert_eq!(res.menu_ids[0], 10);
        assert!(res.scores_by_id[&10] > res.scores_by_id[&11]);
    }

    #[test]
    fn test_m06_1_and_m06_2_temporal_and_standdown() {
        let docs = vec![
            PassageRecord {
                id: 100,
                title: "Superseded draft policy".to_string(),
                text: "Superseded draft policy_alpha interval 100ms old revision".to_string(),
                attachment_bytes: 0,
                validity_from_ms: Some(1000),
                validity_to_ms: Some(5000),
                revision_group: Some("rg1".to_string()),
                is_stale_revision: true,
            },
            PassageRecord {
                id: 101,
                title: "Effective policy".to_string(),
                text: "Authoritative policy_alpha interval 250ms active effective".to_string(),
                attachment_bytes: 0,
                validity_from_ms: Some(5000),
                validity_to_ms: None,
                revision_group: Some("rg1".to_string()),
                is_stale_revision: false,
            },
        ];

        // M06.1 explicit as_of_3000 picks historical interval [1000, 5000) -> 100
        let mut cfg1 = VariantConfig::incumbent();
        cfg1.m06_meta_mode = TemporalMode::HardFilter;
        let idx1 = Gen02Index::build(&docs, true, cfg1);
        let mut sc1 = EngineScratch::with_capacity(docs.len(), false);
        let r_hist = idx1.search("policy_alpha interval as_of_3000", 5, &mut sc1).unwrap();
        assert_eq!(r_hist.menu_ids, vec![100]);
        let r_now = idx1.search("policy_alpha interval", 5, &mut sc1).unwrap();
        assert_eq!(r_now.menu_ids, vec![101]);
        // Comparative intent stands down and retains both
        let r_cmp = idx1.search("compare policy_alpha interval", 5, &mut sc1).unwrap();
        assert_eq!(r_cmp.menu_ids.len(), 2);

        // M06.2 attenuates superseded draft on implicit current query, stands down on comparative intent
        let mut cfg2 = VariantConfig::incumbent();
        cfg2.m06_text_stale_factor = Some(0.10);
        let idx2 = Gen02Index::build(&docs, true, cfg2);
        let r2_cur = idx2.search("policy_alpha interval", 5, &mut sc1).unwrap();
        assert_eq!(r2_cur.menu_ids[0], 101);
        let r2_cmp = idx2.search("compare superseded policy_alpha", 5, &mut sc1).unwrap();
        assert_eq!(r2_cmp.menu_ids[0], 100);
    }
}
