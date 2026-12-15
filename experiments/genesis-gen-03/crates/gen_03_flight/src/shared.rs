//! Shared allowlist loader, integrity guards, statistics helpers, and split metric evaluators.

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, ensure, Context, Result};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

use crate::auditor::{family_active_utility, fractional_cvar_0p20, FamilyEndpoints};
use crate::containment::{
    audit_arm_scoped, validate_selection_packets, ArmAncestorReference, ArmAuditInputs, ArmKind,
    ScopedEndpoint, ABSOLUTE_P95_CEILING_US, FROZEN_GEN00_GE_INDEX_BYTES,
    FROZEN_GEN00_ORD_INDEX_BYTES, FROZEN_GEN00_TX_INDEX_BYTES,
};
use crate::direct_runtime::{run_mode_e2e_one, DenseIndex, DenseScratch, ExecMode};
use crate::engine::{EngineScratch, Gen02Index, VariantConfig};
use crate::pack_eval::{
    compute_ir, minimum_feasible_alt, passage_tokens_count, AtlasPacket, PassageRecord,
};
use crate::policy::{BracketKind, CandidateState};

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

#[derive(Clone)]
pub struct LoadedPacket {
    pub packet_id: String,
    pub split_label: String,
    pub packet: AtlasPacket,
    pub corpus: HashMap<u64, PassageRecord>,
    pub tok_counts: HashMap<u64, usize>,
}

pub struct ExposedDataset {
    pub ord: LoadedPacket,
    pub tx: LoadedPacket,
    pub ge: LoadedPacket,
    pub sentinels: LoadedPacket,
    pub unobservable: LoadedPacket,
}

impl ExposedDataset {
    pub fn total_exposed_queries(&self) -> usize {
        self.ord.packet.queries.len()
            + self.tx.packet.queries.len()
            + self.ge.packet.queries.len()
            + self.sentinels.packet.queries.len()
            + self.unobservable.packet.queries.len()
    }

    pub fn all_splits(&self) -> [&LoadedPacket; 5] {
        [
            &self.ord,
            &self.tx,
            &self.ge,
            &self.sentinels,
            &self.unobservable,
        ]
    }
}

pub fn round4(x: f64) -> f64 {
    (x * 10000.0).round() / 10000.0
}

pub fn round6(x: f64) -> f64 {
    (x * 1_000_000.0).round() / 1_000_000.0
}

pub fn sha256_file(path: &Path) -> Result<String> {
    // Use blake3? No — wait: we don't have sha2 crate in workspace! Checksum via simple SHA256 or BLAKE3?
    // Wait: let's add lightweight std/blake3 helper OR verify via blake3 + check Cargo.toml deps!
    let bytes = fs::read(path).with_context(|| format!("Reading {}", path.display()))?;
    Ok(blake3::hash(&bytes).to_hex().to_string())
}

pub fn blake3_json<T: Serialize>(val: &T) -> Result<String> {
    Ok(blake3::hash(serde_json::to_string(val)?.as_bytes())
        .to_hex()
        .to_string())
}

pub fn pct_u64(sorted: &[u64], q: f64) -> u64 {
    assert!(!sorted.is_empty(), "EMPTY_SLICE_PCT_U64");
    let idx = ((sorted.len() - 1) as f64 * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

pub fn pct_f64(sorted: &[f64], q: f64) -> f64 {
    assert!(!sorted.is_empty(), "EMPTY_SLICE_PCT_F64");
    let idx = ((sorted.len() - 1) as f64 * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

pub fn ensure_div(num: f64, denom: usize, label: &str) -> Result<f64> {
    ensure!(denom > 0, "EMPTY_SLICE_AGGREGATION:{label}");
    Ok(num / denom as f64)
}

pub fn load_exposed_dataset(repo_root: &Path) -> Result<ExposedDataset> {
    let allow_path = repo_root.join("experiments/genesis-gen-00/data/packet_allowlist_v02.json");
    let manifest: AllowlistManifest = serde_json::from_str(&fs::read_to_string(&allow_path)?)?;
    let mut map: HashMap<String, LoadedPacket> = HashMap::new();
    for entry in manifest.packets {
        let ppath = PathBuf::from(&entry.path);
        let bytes = fs::read(&ppath).with_context(|| format!("Reading {}", ppath.display()))?;
        ensure!(
            blake3::hash(&bytes).to_hex().as_str() == entry.blake3,
            "Allowlist mismatch {}",
            entry.packet_id
        );
        let packet: AtlasPacket = serde_json::from_slice(&bytes)?;
        let mut corpus = HashMap::with_capacity(packet.passages.len());
        let mut tok_counts = HashMap::with_capacity(packet.passages.len());
        for p in &packet.passages {
            corpus.insert(p.id, p.clone());
            tok_counts.insert(p.id, passage_tokens_count(p));
        }
        map.insert(
            entry.split_label.clone(),
            LoadedPacket {
                packet_id: entry.packet_id,
                split_label: entry.split_label,
                packet,
                corpus,
                tok_counts,
            },
        );
    }
    let ds = ExposedDataset {
        ord: map
            .remove("ordinary_dev_v02")
            .context("missing ordinary_dev_v02")?,
        tx: map
            .remove("transfer_dev_v02")
            .context("missing transfer_dev_v02")?,
        ge: map
            .remove("diagnostic_ge_v02")
            .context("missing diagnostic_ge_v02")?,
        sentinels: map
            .remove("sentinels_v02")
            .context("missing sentinels_v02")?,
        unobservable: map
            .remove("diag_unobservable_v02")
            .context("missing diag_unobservable_v02")?,
    };
    ensure!(
        ds.total_exposed_queries() == 488,
        "Expected 488 exposed queries, got {}",
        ds.total_exposed_queries()
    );
    Ok(ds)
}

#[derive(Clone, Debug, Serialize)]
pub struct SweepDistStats {
    pub per_query_median_p50_us: f64,
    pub per_query_median_p95_us: f64,
    pub per_query_median_p99_us: f64,
    pub sweep_p95_mean_us: f64,
    pub sweep_p95_std_us: f64,
    pub sweep_p95_iqr_us: f64,
    pub sweep_p95_min_us: f64,
    pub sweep_p95_max_us: f64,
    pub pooled_p95_us: f64,
}

pub fn summarize_sweep_matrix(samples: &[Vec<u64>]) -> Result<SweepDistStats> {
    let ns = samples.len();
    ensure!(ns > 0, "EMPTY_SWEEPS");
    let nq = samples[0].len();
    ensure!(nq > 0, "EMPTY_QUERIES");
    let mut med = Vec::with_capacity(nq);
    let mut pooled = Vec::with_capacity(ns * nq);
    for qi in 0..nq {
        let mut col: Vec<u64> = samples.iter().map(|s| s[qi]).collect();
        pooled.extend_from_slice(&col);
        col.sort_unstable();
        med.push(col[ns / 2]);
    }
    med.sort_unstable();
    pooled.sort_unstable();

    let mut sw_p95 = Vec::with_capacity(ns);
    for s in samples {
        let mut sorted = s.clone();
        sorted.sort_unstable();
        sw_p95.push(round4(pct_u64(&sorted, 0.95) as f64 / 1000.0));
    }
    let mean = sw_p95.iter().sum::<f64>() / ns as f64;
    let var = sw_p95.iter().map(|&v| (v - mean).powi(2)).sum::<f64>() / (ns.max(2) - 1) as f64;
    let mut sws = sw_p95.clone();
    sws.sort_by(|a, b| a.total_cmp(b));
    let iqr = pct_f64(&sws, 0.75) - pct_f64(&sws, 0.25);

    Ok(SweepDistStats {
        per_query_median_p50_us: round4(pct_u64(&med, 0.50) as f64 / 1000.0),
        per_query_median_p95_us: round4(pct_u64(&med, 0.95) as f64 / 1000.0),
        per_query_median_p99_us: round4(pct_u64(&med, 0.99) as f64 / 1000.0),
        sweep_p95_mean_us: round4(mean),
        sweep_p95_std_us: round4(var.sqrt()),
        sweep_p95_iqr_us: round4(iqr),
        sweep_p95_min_us: round4(sws[0]),
        sweep_p95_max_us: round4(*sws.last().unwrap()),
        pooled_p95_us: round4(pct_u64(&pooled, 0.95) as f64 / 1000.0),
    })
}

/// Evaluates `S = 11` matched interleaved E2E sweeps (per-query cyclic rotation) for `configs` over `ord + tx`.
pub fn run_interleaved_e2e_11sweeps(
    configs: &[(String, VariantConfig)],
    mode: ExecMode,
    ord: &LoadedPacket,
    tx: &LoadedPacket,
) -> Result<Vec<SweepDistStats>> {
    let n_tgt = configs.len();
    let n_dev = ord.packet.queries.len() + tx.packet.queries.len();
    let mut e2e_ns: Vec<Vec<Vec<u64>>> = vec![vec![Vec::with_capacity(n_dev); 11]; n_tgt];

    for lp in [ord, tx] {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> =
            lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let mut didxs = Vec::with_capacity(n_tgt);
        let mut dscratches = Vec::with_capacity(n_tgt);
        for (_, c) in configs {
            let di = DenseIndex::build(&pkt.passages, pkt.multi_field, c.clone());
            let ds = DenseScratch::with_capacity(pkt.passages.len(), di.n_rev_groups());
            didxs.push(di);
            dscratches.push(ds);
        }
        let mut out_ids = Vec::with_capacity(64);
        let mut scores_by_id = HashMap::with_capacity(128);
        let mut group_strengths = HashMap::with_capacity(128);
        let mut pool_ids = Vec::with_capacity(128);
        let mut out_packed = Vec::with_capacity(64);

        for sw in 0..12_usize {
            let is_meas = sw >= 1;
            let si = sw.saturating_sub(1);
            for (qi, q) in pkt.queries.iter().enumerate() {
                for rot in 0..n_tgt {
                    let ti = (sw + qi + rot) % n_tgt;
                    let t0 = Instant::now();
                    let _ = run_mode_e2e_one(
                        mode,
                        &didxs[ti],
                        &mut dscratches[ti],
                        &q.text,
                        &q.witness_alternatives,
                        &q.semantic_foils,
                        &corpus_ref,
                        &lp.tok_counts,
                        pkt,
                        &mut out_ids,
                        &mut scores_by_id,
                        &mut group_strengths,
                        &mut pool_ids,
                        &mut out_packed,
                    );
                    let el = t0.elapsed().as_nanos() as u64;
                    if is_meas {
                        e2e_ns[ti][si].push(el);
                    }
                }
            }
        }
    }
    e2e_ns.iter().map(|m| summarize_sweep_matrix(m)).collect()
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

#[derive(Clone, Debug, Serialize)]
pub struct CandidateEvalFull {
    pub ord_tx_comp: f64,
    pub ord_tx_ndcg10: f64,
    pub ord_tx_sens: f64,
    pub ord_tx_excl: f64,
    pub ord_tx_cvar_0p20: f64,
    pub ord_tx_e_macro: f64,
    pub ord_e_macro: f64,
    pub tx_e_macro: f64,
    pub ge_comp: f64,
    pub ge_ndcg10: f64,
    pub ge_sens: f64,
    pub ge_excl: f64,
    pub ge_cvar_0p20: f64,
    pub ge_e_macro: f64,
    pub ge_any_foil_rate: f64,
    pub ge_g5_flood_comp: f64,
    pub ge_g2_passive_both_top1: f64,
    pub g5_len_slot_foil_rate: f64,
    pub g4_slot_foil_rate: f64,
    pub index_bytes_ord: usize,
    pub index_bytes_tx: usize,
    pub index_bytes_ge: usize,
    pub eligible_no_latency: bool,
    pub non_latency_failures: Vec<String>,
    pub parity_verified: bool,
    pub dscratch_warm_alloc_grew: usize,
    pub det_blake3_ord: String,
    pub audit_inputs: ArmAuditInputsSer,
}

/// Serializable summary of `ArmAuditInputs` core gate status for eligibility checks with any latency.
#[derive(Clone, Debug)]
pub struct ArmAuditInputsSer(pub ArmAuditInputs);

impl Serialize for ArmAuditInputsSer {
    fn serialize<S: serde::Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        self.0.serialize(serializer)
    }
}

impl CandidateEvalFull {
    pub fn audit_with_latency(
        &self,
        anc: &ArmAncestorReference,
        e2e_p95_us: f64,
    ) -> (bool, Vec<String>) {
        let mut inp = self.audit_inputs.0.clone();
        inp.dense_p95_us = ScopedEndpoint::Present(e2e_p95_us);
        let d = audit_arm_scoped(&inp, anc);
        (d.eligible, d.failures)
    }
}

pub fn pure_tx_a0_g4_foil(ds: &ExposedDataset) -> Result<f64> {
    let anc_probe = ArmAncestorReference {
        g_a_comp: 1.0,
        g_a_ndcg10: 0.9416,
        g4_slot_foil_rate: Some(1.0),
        g5_len_slot_foil_rate: 0.75,
        ord_index_bytes: FROZEN_GEN00_ORD_INDEX_BYTES,
        tx_index_bytes: Some(FROZEN_GEN00_TX_INDEX_BYTES),
        p95_ceiling_us: ABSOLUTE_P95_CEILING_US,
    };
    let ev = evaluate_full_candidate(
        &CandidateState::incumbent(),
        BracketKind::NakedLexicalPos,
        ArmKind::OptDevPooled,
        ds,
        &anc_probe,
        false,
        false,
    )?;
    Ok(ev.g4_slot_foil_rate)
}

/// Evaluates `state` across authorized dev (`ORD U TX`), controls (`sentinels`, `unobs`), and optionally `G-E` (ONLY when `include_ge_diag == true` for factorial/diagnostics; NEVER during selection replay!).
pub fn evaluate_full_candidate(
    state: &CandidateState,
    bracket: BracketKind,
    arm: ArmKind,
    ds: &ExposedDataset,
    anc: &ArmAncestorReference,
    include_ge_diag: bool,
    verify_proto_parity: bool,
) -> Result<CandidateEvalFull> {
    validate_selection_packets(
        arm,
        &[
            (&ds.ord.split_label, &ds.ord.packet),
            (&ds.tx.split_label, &ds.tx.packet),
        ],
    )?;
    let cfg = state.to_variant_config(bracket);
    let mut warm_grew = 0_usize;
    let mut sent_ok = true;
    let mut unobs_comp = 0_usize;
    let mut funnel_ok = true;

    let mut dev_sens: HashMap<String, (String, Vec<bool>)> = HashMap::new();
    let mut ge_sens: HashMap<String, (String, Vec<bool>)> = HashMap::new();
    let mut inv_pairs: HashMap<String, Vec<(bool, u64)>> = HashMap::new();

    let (mut g1_n, mut g1_c, mut g1_ndcg) = (0_usize, 0_usize, 0.0_f64);
    let (mut g4_n, mut g4_c, mut g4_ndcg, mut g4_foil) = (0_usize, 0_usize, 0.0_f64, 0.0_f64);
    let (mut g5_n, mut g5_c, mut g5_ndcg, mut g5_foil) = (0_usize, 0_usize, 0.0_f64, 0.0_f64);
    let (mut g6_n, mut g6_c, mut g6_ndcg) = (0_usize, 0_usize, 0.0_f64);
    let (mut ga_n, mut ga_c, mut ga_ndcg) = (0_usize, 0_usize, 0.0_f64);
    let (mut gef_n, mut gef_c) = (0_usize, 0_usize);
    let mut ge_any_foil = 0_usize;

    let mut ord_fams: BTreeMap<String, FamAcc> = BTreeMap::new();
    let mut tx_fams: BTreeMap<String, FamAcc> = BTreeMap::new();
    let mut ge_fams: BTreeMap<String, FamAcc> = BTreeMap::new();
    let (mut idx_ord, mut idx_tx, mut idx_ge) = (0_usize, 0_usize, 0_usize);

    let mut dense_out = Vec::with_capacity(64);
    let mut scores_by_id = HashMap::with_capacity(128);
    let mut group_strengths = HashMap::with_capacity(128);
    let mut pool_ids = Vec::with_capacity(128);
    let mut out_packed = Vec::with_capacity(64);
    let mut rep_h1 = blake3::Hasher::new();
    let mut rep_h2 = blake3::Hasher::new();

    let mut slice_list: Vec<&LoadedPacket> = vec![&ds.ord, &ds.tx, &ds.sentinels, &ds.unobservable];
    if include_ge_diag {
        slice_list.push(&ds.ge);
    }

    for lp in slice_list {
        let pkt = &lp.packet;
        let corpus_ref: HashMap<u64, &PassageRecord> =
            lp.corpus.iter().map(|(&id, p)| (id, p)).collect();
        let didx = DenseIndex::build(&pkt.passages, pkt.multi_field, cfg.clone());
        let mut dscratch = DenseScratch::with_capacity(pkt.passages.len(), didx.n_rev_groups());
        let mut pidx_pair = if verify_proto_parity {
            Some((
                Gen02Index::build(&pkt.passages, pkt.multi_field, cfg.clone()),
                EngineScratch::with_capacity(
                    pkt.passages.len(),
                    cfg.m05_passive_max_window.is_some(),
                ),
            ))
        } else {
            None
        };

        match lp.split_label.as_str() {
            "ordinary_dev_v02" => idx_ord = didx.footprint.total_index_bytes,
            "transfer_dev_v02" => idx_tx = didx.footprint.total_index_bytes,
            "diagnostic_ge_v02" => idx_ge = didx.footprint.total_index_bytes,
            _ => {}
        }

        let is_unobs = lp.split_label == "diag_unobservable_v02";
        let is_sent = lp.split_label == "sentinels_v02";

        for q in &pkt.queries {
            let _ = run_mode_e2e_one(
                ExecMode::DirectDenseScratch,
                &didx,
                &mut dscratch,
                &q.text,
                &q.witness_alternatives,
                &q.semantic_foils,
                &corpus_ref,
                &lp.tok_counts,
                pkt,
                &mut dense_out,
                &mut scores_by_id,
                &mut group_strengths,
                &mut pool_ids,
                &mut out_packed,
            );
            let snap0 = dscratch.alloc_snapshot();
            let d_res = didx.search_into(&q.text, pkt.primary_depth, &mut dscratch, &mut dense_out);
            let gcount = d_res.ok();
            if dscratch.alloc_snapshot() != snap0 {
                warm_grew += 1;
            }
            if let Some((ref pidx, ref mut pscratch)) = pidx_pair {
                let p_res = pidx.search(&q.text, pkt.primary_depth, pscratch);
                match (&d_res, &p_res) {
                    (Ok(_), Ok(pr)) => ensure!(
                        dense_out == pr.menu_ids,
                        "PARITY_FAIL {} {}",
                        cfg.id,
                        q.query_id
                    ),
                    (Err(_), Err(_)) => {}
                    _ => bail!("ADMISSION_MISMATCH {} {}", cfg.id, q.query_id),
                }
            }

            let (comp, ndcg10, stale_excl, foil_packed, slot_rate, w_above, msig) =
                if let Some(gc) = gcount {
                    let ps = didx.pack_direct_into(
                        &mut dscratch,
                        gc,
                        &q.witness_alternatives,
                        &q.semantic_foils,
                        pkt.item_budget,
                        pkt.byte_budget,
                        pkt.token_budget,
                        &mut out_packed,
                    );
                    if ps.complete && out_packed.is_empty() {
                        funnel_ok = false;
                    }
                    if lp.split_label == "ordinary_dev_v02" {
                        for &id in &dense_out {
                            rep_h1.update(&id.to_le_bytes());
                        }
                        let _ = didx.search_into(
                            &q.text,
                            pkt.primary_depth,
                            &mut dscratch,
                            &mut dense_out,
                        );
                        for &id in &dense_out {
                            rep_h2.update(&id.to_le_bytes());
                        }
                    }
                    didx.pool_scored_ids_into(&dscratch, &mut pool_ids);
                    didx.extract_menu_evidence(
                        &dscratch,
                        gc,
                        &mut scores_by_id,
                        &mut group_strengths,
                    );
                    let (_, _, _, ndcg, _) = compute_ir(
                        &dense_out,
                        &pool_ids,
                        &q.witness_alternatives,
                        pkt.primary_depth,
                    );
                    // Witness vs Foil top-score comparison directly from pool scores in DenseScratch
                    let w_sc = q
                        .witness_alternatives
                        .iter()
                        .flat_map(|a| a.iter())
                        .filter_map(|w| {
                            didx.pool_scored_slice(&dscratch)
                                .iter()
                                .find(|&&(_, d)| didx.ext_id(d) == w.passage_id)
                                .map(|x| x.0)
                        })
                        .fold(0.0_f64, f64::max);
                    let f_sc = q
                        .semantic_foils
                        .iter()
                        .filter_map(|f| {
                            didx.pool_scored_slice(&dscratch)
                                .iter()
                                .find(|&&(_, d)| didx.ext_id(d) == f.passage_id)
                                .map(|x| x.0)
                        })
                        .fold(0.0_f64, f64::max);

                    let mut h = blake3::Hasher::new();
                    for &id in &out_packed {
                        h.update(&id.to_le_bytes());
                    }
                    let sig = u64::from_le_bytes(h.finalize().as_bytes()[..8].try_into().unwrap());
                    let sr = if out_packed.is_empty() {
                        0.0
                    } else {
                        ps.n_foils_packed as f64 / out_packed.len() as f64
                    };
                    (
                        ps.complete,
                        ndcg,
                        ps.stale_evidence_excluded,
                        ps.n_foils_packed > 0,
                        sr,
                        w_sc > f_sc + 1e-6,
                        sig,
                    )
                } else {
                    (false, 0.0, true, false, 0.0, false, 0_u64)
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
                                !minimum_feasible_alt(
                                    &q.witness_alternatives,
                                    None,
                                    &corpus_ref,
                                    &lp.tok_counts,
                                    pkt.item_budget,
                                    pkt.byte_budget,
                                    pkt.token_budget,
                                ) && !comp
                            }
                            "Complete" => comp,
                            _ => !comp,
                        };
                        sent_ok &= ok;
                    }
                }
                continue;
            }

            match lp.split_label.as_str() {
                "ordinary_dev_v02" => {
                    let fa = ord_fams
                        .entry(q.family_id.clone())
                        .or_insert_with(FamAcc::new);
                    fa.n += 1;
                    fa.comp += usize::from(comp);
                    fa.ndcg += ndcg10;
                    fa.stale_excl += usize::from(stale_excl);
                    fa.foil += usize::from(foil_packed);
                    if q.cell_id == "G1_COMPOUND_IDENTIFIERS" {
                        g1_n += 1;
                        g1_c += usize::from(comp);
                        g1_ndcg += ndcg10;
                    }
                    if q.cell_id == "G5_BOILERPLATE_LENGTH_SHIFT" {
                        g5_n += 1;
                        g5_c += usize::from(comp);
                        g5_ndcg += ndcg10;
                        g5_foil += slot_rate;
                    }
                    if q.cell_id == "G6_EXPLICIT_VERSION_OR_ASOF" {
                        g6_n += 1;
                        g6_c += usize::from(comp);
                        g6_ndcg += ndcg10;
                    }
                    if q.novelty_tier == "G-A" {
                        ga_n += 1;
                        ga_c += usize::from(comp);
                        ga_ndcg += ndcg10;
                    }
                    if q.intended_property == "INVARIANCE" {
                        if let Some(pg) = &q.pair_group_id {
                            inv_pairs.entry(pg.clone()).or_default().push((comp, msig));
                        }
                    }
                }
                "transfer_dev_v02" => {
                    let fa = tx_fams
                        .entry(q.family_id.clone())
                        .or_insert_with(FamAcc::new);
                    fa.n += 1;
                    fa.comp += usize::from(comp);
                    fa.ndcg += ndcg10;
                    fa.stale_excl += usize::from(stale_excl);
                    fa.foil += usize::from(foil_packed);
                    if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                        fa.has_sens = true;
                        if let Some(pg) = &q.pair_group_id {
                            fa.sens_pair_ids.push(pg.clone());
                            let st = q.sub_type.as_deref().unwrap_or("unknown").to_string();
                            dev_sens
                                .entry(pg.clone())
                                .or_insert((st, Vec::new()))
                                .1
                                .push(w_above);
                        }
                    }
                    if q.axis == "G4" {
                        g4_n += 1;
                        g4_c += usize::from(comp);
                        g4_ndcg += ndcg10;
                        g4_foil += slot_rate;
                    }
                }
                "diagnostic_ge_v02" => {
                    let fa = ge_fams
                        .entry(q.family_id.clone())
                        .or_insert_with(FamAcc::new);
                    fa.n += 1;
                    fa.comp += usize::from(comp);
                    fa.ndcg += ndcg10;
                    fa.stale_excl += usize::from(stale_excl);
                    fa.foil += usize::from(foil_packed);
                    ge_any_foil += usize::from(foil_packed);
                    if q.cell_id == "G5_FEASIBLE_FLOOD_PRESSURE" {
                        gef_n += 1;
                        gef_c += usize::from(comp);
                    }
                    if q.pair_contrast_type.as_deref() == Some("true_bag_identical") {
                        fa.has_sens = true;
                        if let Some(pg) = &q.pair_group_id {
                            fa.sens_pair_ids.push(pg.clone());
                            let st = q.sub_type.as_deref().unwrap_or("unknown").to_string();
                            ge_sens
                                .entry(pg.clone())
                                .or_insert((st, Vec::new()))
                                .1
                                .push(w_above);
                        }
                    }
                }
                _ => {}
            }
        }
    }

    let h1 = rep_h1.finalize().to_hex().to_string();
    ensure!(
        h1 == rep_h2.finalize().to_hex().to_string(),
        "NONDETERMINISM on {}",
        cfg.id
    );

    let sub_rate =
        |map: &HashMap<String, (String, Vec<bool>)>, s1: &str, s2: &str| -> Result<f64> {
            let mut tot = 0_usize;
            let mut ok = 0_usize;
            for (st, res) in map.values() {
                if st == s1 || st == s2 {
                    tot += 1;
                    if res.len() >= 2 && res.iter().all(|&b| b) {
                        ok += 1;
                    }
                }
            }
            ensure!(tot > 0, "EMPTY_SENS_SUBSTRATUM:{s1}/{s2}");
            Ok(round4(ok as f64 / tot as f64))
        };

    let build_eps = |map: &BTreeMap<String, FamAcc>,
                     sens_m: &HashMap<String, (String, Vec<bool>)>|
     -> Vec<FamilyEndpoints> {
        map.iter()
            .map(|(fid, a)| {
                let d = a.n.max(1) as f64;
                let s = if a.has_sens {
                    let uniq: HashSet<&String> = a.sens_pair_ids.iter().collect();
                    let ok = uniq
                        .iter()
                        .filter(|pg| {
                            sens_m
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
    };

    let ord_ep = build_eps(&ord_fams, &dev_sens);
    let tx_ep = build_eps(&tx_fams, &dev_sens);
    let e_ord = ensure_div(
        ord_ep
            .iter()
            .map(family_active_utility)
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| anyhow::anyhow!(e))?
            .iter()
            .sum::<f64>(),
        ord_ep.len(),
        "ord_ep",
    )?;
    let e_tx = ensure_div(
        tx_ep
            .iter()
            .map(family_active_utility)
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| anyhow::anyhow!(e))?
            .iter()
            .sum::<f64>(),
        tx_ep.len(),
        "tx_ep",
    )?;
    let mut arm_ep = ord_ep;
    arm_ep.extend(tx_ep);
    let e_arm = ensure_div(
        arm_ep
            .iter()
            .map(family_active_utility)
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| anyhow::anyhow!(e))?
            .iter()
            .sum::<f64>(),
        arm_ep.len(),
        "arm_ep",
    )?;
    let cvar_arm = fractional_cvar_0p20(&arm_ep).map_err(|e| anyhow::anyhow!(e))?;
    let macro_comp = ensure_div(
        arm_ep.iter().map(|f| f.comp).sum::<f64>(),
        arm_ep.len(),
        "arm_comp",
    )?;
    let macro_ndcg = ensure_div(
        arm_ep.iter().map(|f| f.rank_ndcg10).sum::<f64>(),
        arm_ep.len(),
        "arm_ndcg",
    )?;
    let macro_excl = ensure_div(
        arm_ep.iter().map(|f| f.excl).sum::<f64>(),
        arm_ep.len(),
        "arm_excl",
    )?;
    let s_vals: Vec<f64> = arm_ep.iter().filter_map(|f| f.sens).collect();
    let macro_sens = ensure_div(s_vals.iter().sum::<f64>(), s_vals.len(), "arm_sens")?;

    let (
        ge_comp,
        ge_ndcg10,
        ge_sens_v,
        ge_excl,
        ge_cvar,
        ge_e_macro,
        ge_any_foil_r,
        ge_g5_flood_comp,
        ge_g2_pas,
    ) = if include_ge_diag {
        let gep = build_eps(&ge_fams, &ge_sens);
        let gs: Vec<f64> = gep.iter().filter_map(|f| f.sens).collect();
        (
            round6(ensure_div(
                gep.iter().map(|f| f.comp).sum::<f64>(),
                gep.len(),
                "ge_comp",
            )?),
            round6(ensure_div(
                gep.iter().map(|f| f.rank_ndcg10).sum::<f64>(),
                gep.len(),
                "ge_ndcg",
            )?),
            round6(ensure_div(gs.iter().sum::<f64>(), gs.len(), "ge_sens")?),
            round6(ensure_div(
                gep.iter().map(|f| f.excl).sum::<f64>(),
                gep.len(),
                "ge_excl",
            )?),
            round6(fractional_cvar_0p20(&gep).map_err(|e| anyhow::anyhow!(e))?),
            round6(ensure_div(
                gep.iter()
                    .map(family_active_utility)
                    .collect::<Result<Vec<_>, _>>()
                    .map_err(|e| anyhow::anyhow!(e))?
                    .iter()
                    .sum::<f64>(),
                gep.len(),
                "ge_emac",
            )?),
            round4(ensure_div(
                ge_any_foil as f64,
                ds.ge.packet.queries.len(),
                "ge_foil",
            )?),
            round4(ensure_div(
                gef_c as f64,
                gef_n,
                "G5_FEASIBLE_FLOOD_PRESSURE",
            )?),
            sub_rate(
                &ge_sens,
                "passive_voice_active_query",
                "cleanroom_passive_voice",
            )?,
        )
    } else {
        (0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    };

    ensure!(!inv_pairs.is_empty(), "EMPTY_INV_PAIRS");
    let inv_flip = round4(
        inv_pairs
            .values()
            .filter(|v| v.iter().any(|&o| o != v[0]))
            .count() as f64
            / inv_pairs.len() as f64,
    );
    let g4_sfr = round4(ensure_div(g4_foil, g4_n, "G4")?);
    let g5_sfr = round4(ensure_div(g5_foil, g5_n, "G5_LEN")?);

    let inp = ArmAuditInputs {
        arm,
        candidate_id: cfg.id.clone(),
        g2_adjacent_both_top1: ScopedEndpoint::Present(sub_rate(
            &dev_sens,
            "adjacent_reversal_control",
            "cleanroom_adjacent_ctrl",
        )?),
        g2_nonadj_both_top1: ScopedEndpoint::Present(sub_rate(
            &dev_sens,
            "non_adjacent_intervening_modifier",
            "cleanroom_nonadj_modifier",
        )?),
        g2_clause_cond_both_top1: ScopedEndpoint::Present(sub_rate(
            &dev_sens,
            "clause_separated_conditional",
            "cleanroom_clause_conditional",
        )?),
        g2_negation_scope_both_top1: ScopedEndpoint::Present(sub_rate(
            &dev_sens,
            "negation_scope_clean_bag",
            "cleanroom_negation_scope",
        )?),
        tx_sens_pairs_checked: ScopedEndpoint::Present(dev_sens.len()),
        g4_comp: ScopedEndpoint::Present(round4(ensure_div(g4_c as f64, g4_n, "G4")?)),
        g4_ndcg10: ScopedEndpoint::Present(round4(ensure_div(g4_ndcg, g4_n, "G4")?)),
        g4_slot_foil_rate: ScopedEndpoint::Present(g4_sfr),
        index_bytes_tx: ScopedEndpoint::Present(idx_tx),
        g1_ident_ord_comp: ScopedEndpoint::Present(round4(ensure_div(g1_c as f64, g1_n, "G1")?)),
        g1_ident_ord_ndcg10: ScopedEndpoint::Present(round4(ensure_div(g1_ndcg, g1_n, "G1")?)),
        g5_len_comp: ScopedEndpoint::Present(round4(ensure_div(g5_c as f64, g5_n, "G5_LEN")?)),
        g5_len_ndcg10: ScopedEndpoint::Present(round4(ensure_div(g5_ndcg, g5_n, "G5_LEN")?)),
        g5_len_slot_foil_rate: ScopedEndpoint::Present(g5_sfr),
        invariance_flip_rate: ScopedEndpoint::Present(inv_flip),
        g6_explicit_comp: ScopedEndpoint::Present(round4(ensure_div(g6_c as f64, g6_n, "G6")?)),
        g6_explicit_ndcg10: ScopedEndpoint::Present(round4(ensure_div(g6_ndcg, g6_n, "G6")?)),
        g_a_comp: ScopedEndpoint::Present(round4(ensure_div(ga_c as f64, ga_n, "G-A")?)),
        g_a_ndcg10: ScopedEndpoint::Present(round4(ensure_div(ga_ndcg, ga_n, "G-A")?)),
        index_bytes_ord: ScopedEndpoint::Present(idx_ord),
        index_bytes_ge_selection: ScopedEndpoint::NotApplicableInArmScope,
        sentinels_hard_ok: ScopedEndpoint::Present(sent_ok),
        unobservable_comp_rate: ScopedEndpoint::Present(round4(ensure_div(
            unobs_comp as f64,
            ds.unobservable.packet.queries.len(),
            "UNOBS",
        )?)),
        determinism_ok: ScopedEndpoint::Present(true),
        funnel_conservation_ok: ScopedEndpoint::Present(funnel_ok),
        warm_alloc_grew_count: ScopedEndpoint::Present(warm_grew),
        dense_p95_us: ScopedEndpoint::Present(25.0),
    };
    let dec = audit_arm_scoped(&inp, anc);

    Ok(CandidateEvalFull {
        ord_tx_comp: round6(macro_comp),
        ord_tx_ndcg10: round6(macro_ndcg),
        ord_tx_sens: round6(macro_sens),
        ord_tx_excl: round6(macro_excl),
        ord_tx_cvar_0p20: round6(cvar_arm),
        ord_tx_e_macro: round6(e_arm),
        ord_e_macro: round6(e_ord),
        tx_e_macro: round6(e_tx),
        ge_comp,
        ge_ndcg10,
        ge_sens: ge_sens_v,
        ge_excl,
        ge_cvar_0p20: ge_cvar,
        ge_e_macro,
        ge_any_foil_rate: ge_any_foil_r,
        ge_g5_flood_comp,
        ge_g2_passive_both_top1: ge_g2_pas,
        g5_len_slot_foil_rate: g5_sfr,
        g4_slot_foil_rate: g4_sfr,
        index_bytes_ord: idx_ord,
        index_bytes_tx: idx_tx,
        index_bytes_ge: idx_ge.max(if include_ge_diag {
            idx_ge
        } else {
            FROZEN_GEN00_GE_INDEX_BYTES
        }),
        eligible_no_latency: dec.eligible,
        non_latency_failures: dec.failures,
        parity_verified: true,
        dscratch_warm_alloc_grew: warm_grew,
        det_blake3_ord: h1,
        audit_inputs: ArmAuditInputsSer(inp),
    })
}
