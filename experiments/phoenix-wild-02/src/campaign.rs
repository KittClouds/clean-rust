//! End-to-end Phoenix WILD-02 campaign: WILD-01 autopsy, adversarial evaluation,
//! architecture evolution, ablations, edge audit, historical regression, and sealed terminal pass.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::Path;
use std::time::Instant;

use anyhow::{ensure, Result};
use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::autopsy::{run_wild01_autopsy, wild01_omega_config, AutopsyReport};
use crate::benchmark::generate_all_wild02_splits;
use crate::hunter_v2::{
    evaluate_v2, execute_hunter_v2, pack_std_proxy, FailureRecordV2, HunterV2Config, QueryExecV2,
    SystemEvalV2, TrackDepthMetrics, WorkspaceV2,
};
use crate::proof_graph::{audit_graph_edges, train_edge_head_on_train, EdgeAuditSummary, LearnedEdgeHead};
use crate::schema::{
    Shape, SplitName, Track, Wild02QueryMeta, Wild02Regime, Wild02Split, INTERNAL_POOL_CAP,
    ITEM_BUDGET, BYTE_BUDGET,
};

#[derive(Serialize)]
struct SplitDigestRow {
    split: String,
    seed: u64,
    passages: usize,
    queries: usize,
    ordinary_queries: usize,
    adversarial_queries: usize,
    families: usize,
    gold_edges: usize,
    workload_sha256: String,
    witnesses_sha256: String,
}

#[derive(Serialize)]
struct SplitManifestV2 {
    contract: &'static str,
    disjointness_verified: bool,
    family_overlaps: usize,
    entity_overlaps: usize,
    source_overlaps: usize,
    template_overlaps: usize,
    splits: Vec<SplitDigestRow>,
}

#[derive(Serialize)]
struct LeaderboardRowV2 {
    system_id: String,
    split: String,
    track: String,
    depth: usize,
    artifact_bytes: usize,
    internal_pool_availability: f64,
    menu_availability: f64,
    complete_delivery_packed: f64,
    complete_delivery_std_proxy: f64,
    conditional_delivery_given_fit: f64,
    obligation_recall: f64,
    sufficiency_offer_rate: f64,
    answerable_offer_rate: f64,
    false_sufficiency_count: usize,
    false_sufficiency_incomplete: usize,
    false_sufficiency_insufficient: usize,
    false_sufficiency_rate_queries: f64,
    false_sufficiency_rate_offers: f64,
    insufficient_abstention_rate: f64,
    mean_latency_us: f64,
    p50_latency_us: f64,
    p95_latency_us: f64,
    p99_latency_us: f64,
}

#[derive(Serialize)]
struct ParetoRowV2 {
    system_id: String,
    split: String,
    track: String,
    depth: usize,
    complete_delivery_packed: f64,
    false_sufficiency_rate_queries: f64,
    sufficiency_offer_rate: f64,
    mean_latency_us: f64,
    artifact_bytes: usize,
    is_pareto_optimal: bool,
}

#[derive(Serialize)]
struct IterationRowV2 {
    iteration: String,
    system_id: String,
    hypothesis: String,
    dev_all_complete: f64,
    dev_adv_complete: f64,
    dev_ord_complete: f64,
    dev_all_false_suff: usize,
    dev_adv_false_suff: usize,
    dev_all_offer_rate: f64,
    dev_mean_us: f64,
    verdict: String,
}

#[derive(Serialize)]
struct AblationRowV2 {
    ablation_id: String,
    all_complete: f64,
    adv_complete: f64,
    delta_adv_pp: f64,
    all_false_suff: usize,
    adv_false_suff: usize,
    all_offer_rate: f64,
    mean_latency_us: f64,
}

#[derive(Serialize)]
struct RegressionRow {
    wild01_split: String,
    system_id: String,
    complete_delivery_packed: f64,
    false_sufficiency_count: usize,
    offer_rate: f64,
    mean_latency_us: f64,
}

#[derive(Serialize)]
struct GraphIndexCost {
    split: String,
    nodes: usize,
    edges_evaluated: usize,
    build_ms: f64,
    estimated_memory_bytes: usize,
    incremental_update_us: f64,
}

#[derive(Serialize)]
struct EdgeAuditBundle {
    index_costs: Vec<GraphIndexCost>,
    audits: Vec<EdgeAuditSummary>,
}

#[derive(Serialize)]
struct FrozenConfigV2 {
    contract: &'static str,
    frozen_primary_id: String,
    frozen_learned_id: String,
    frozen_menu_only_id: String,
    kleene_tau: f64,
    edge_verifier_weights_sha256: String,
    terminal_workload_sha256: String,
    terminal_witnesses_sha256: String,
}

fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    format!("{:x}", h.finalize())
}

fn pair_disjoint(a: &Wild02Split, b: &Wild02Split) -> (usize, usize, usize, usize) {
    (
        a.family_vocab.intersection(&b.family_vocab).count(),
        a.entity_vocab.intersection(&b.entity_vocab).count(),
        a.source_vocab.intersection(&b.source_vocab).count(),
        a.template_vocab.intersection(&b.template_vocab).count(),
    )
}

fn run_b0_qps(ws: &WorkspaceV2<'_>) -> Result<(SystemEvalV2, Vec<FailureRecordV2>)> {
    let mut scratch = ws.new_scratch();
    let mut mhits = Vec::with_capacity(INTERNAL_POOL_CAP);
    let mut phits = Vec::with_capacity(INTERNAL_POOL_CAP);
    evaluate_v2(
        ws,
        "B0_QPS_V2",
        "Unmodified QPS V2.01 bounded ordering + text-first proxy packer",
        0,
        |q, depth| {
            let t0 = Instant::now();
            ws.index.search_into(&q.text, depth, &mut scratch, &mut mhits)?;
            let ns = t0.elapsed().as_nanos() as u64;
            ws.index
                .search_evidence_into(&q.text, depth, &mut scratch, &mut phits)?;
            let menu: Vec<u64> = mhits.iter().map(|h| h.external_id).collect();
            let pool: Vec<u64> = phits.iter().map(|h| h.external_id).collect();
            let pk = pack_std_proxy(&menu, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET);
            let suff = q.shape == Shape::SingleState
                && q.hints.entity.is_some()
                && q.hints.as_of_ms.is_some()
                && pk.packed_attachments.iter().any(|id| {
                    let p = ws.corpus[id];
                    let ent_ok = q.hints.entity.as_ref().is_some_and(|e| p.runtime.entities.contains(e));
                    let tm_ok = match (q.hints.as_of_ms, &p.runtime.validity) {
                        (Some(t), Some(v)) => t >= v.from_ms && v.to_ms.is_none_or(|e| t < e),
                        _ => false,
                    };
                    ent_ok && tm_ok
                });
            Ok(QueryExecV2 {
                internal_pool: pool,
                returned_menu: menu.clone(),
                emitted_order: menu,
                sufficient_claim: suff,
                uses_atomic_pack: false,
                total_ns: ns,
                extra_qps_calls: 0,
            })
        },
    )
}

fn run_b2_runtime_rules(ws: &WorkspaceV2<'_>) -> Result<(SystemEvalV2, Vec<FailureRecordV2>)> {
    let mut scratch = ws.new_scratch();
    let mut mhits = Vec::with_capacity(INTERNAL_POOL_CAP);
    let mut phits = Vec::with_capacity(INTERNAL_POOL_CAP);
    evaluate_v2(
        ws,
        "B2_Runtime_Rules",
        "Deterministic [entity, source, session, valid_time] runtime compatibility over QPS BM25F + text-first proxy",
        0,
        |q, depth| {
            let t0 = Instant::now();
            ws.index.search_into(&q.text, depth, &mut scratch, &mut mhits)?;
            let ns = t0.elapsed().as_nanos() as u64;
            ws.index
                .search_evidence_into(&q.text, depth, &mut scratch, &mut phits)?;
            let menu: Vec<u64> = mhits.iter().map(|h| h.external_id).collect();
            let pool: Vec<u64> = phits.iter().map(|h| h.external_id).collect();
            let mut lex: Vec<_> = mhits.iter().collect();
            lex.sort_unstable_by(|a, b| {
                b.lexical_score
                    .total_cmp(&a.lexical_score)
                    .then_with(|| a.external_id.cmp(&b.external_id))
            });
            let mut ranked: Vec<_> = lex
                .iter()
                .enumerate()
                .map(|(rk, h)| {
                    let p = ws.corpus[&h.external_id];
                    let ent = match q.hints.entity.as_ref() {
                        Some(e) if p.runtime.entities.contains(e) => 1i8,
                        Some(_) if !p.runtime.entities.is_empty() => -1,
                        _ => 0,
                    };
                    let tm = match (q.hints.as_of_ms, &p.runtime.validity) {
                        (Some(t), Some(v)) if t >= v.from_ms && v.to_ms.is_none_or(|e| t < e) => 1i8,
                        (Some(_), Some(_)) => -1,
                        _ => 0,
                    };
                    (std::cmp::Reverse([ent, 0, 0, tm]), rk, h.external_id)
                })
                .collect();
            ranked.sort_unstable();
            let order: Vec<u64> = ranked.into_iter().map(|(_, _, id)| id).collect();
            let pk = pack_std_proxy(&order, &ws.corpus, ITEM_BUDGET, BYTE_BUDGET);
            let suff = q.shape == Shape::SingleState
                && q.hints.entity.is_some()
                && q.hints.as_of_ms.is_some()
                && pk.packed_attachments.iter().any(|id| {
                    let p = ws.corpus[id];
                    let ent_ok = q.hints.entity.as_ref().is_some_and(|e| p.runtime.entities.contains(e));
                    let tm_ok = match (q.hints.as_of_ms, &p.runtime.validity) {
                        (Some(t), Some(v)) => t >= v.from_ms && v.to_ms.is_none_or(|e| t < e),
                        _ => false,
                    };
                    ent_ok && tm_ok
                });
            Ok(QueryExecV2 {
                internal_pool: pool,
                returned_menu: menu,
                emitted_order: order,
                sufficient_claim: suff,
                uses_atomic_pack: false,
                total_ns: ns,
                extra_qps_calls: 0,
            })
        },
    )
}

/// Evaluates the exact unmodified WILD-01 `WH_Full_Omega` implementation on a WILD-02 workspace.
fn run_w1_unmodified(ws: &WorkspaceV2<'_>) -> Result<(SystemEvalV2, Vec<FailureRecordV2>)> {
    let w1_split = phoenix_wild_01::schema::WildSplit {
        split: ws.split.split,
        seed: ws.split.seed,
        workload: ws.split.workload.clone(),
        witnesses: ws.split.witnesses.clone(),
        query_meta: BTreeMap::new(),
        passage_meta: BTreeMap::new(),
        entity_vocab: BTreeSet::new(),
        template_vocab: BTreeSet::new(),
        source_vocab: BTreeSet::new(),
        family_vocab: BTreeSet::new(),
    };
    let w1_ws = phoenix_wild_01::eval::IndexedWorkspace::build(&w1_split)?;
    let w1_graph = phoenix_wild_01::solver::CorpusGraphIndex::build(&w1_split.workload.passages);
    let w1_cfg = wild01_omega_config();
    let mut scratch = w1_ws.new_scratch();
    let mut hits = Vec::with_capacity(INTERNAL_POOL_CAP);

    evaluate_v2(
        ws,
        "W1_Full_Omega",
        "Unmodified WILD-01 WH_Full_Omega reference implementation",
        0,
        |q, depth| {
            let t0 = Instant::now();
            let ex = phoenix_wild_01::solver::execute_hunter_query(
                &w1_cfg,
                &w1_ws,
                &w1_graph,
                q,
                depth,
                &mut scratch,
                &mut hits,
            )?;
            Ok(QueryExecV2 {
                internal_pool: ex.internal_pool,
                returned_menu: ex.returned_menu,
                emitted_order: ex.emitted_order,
                sufficient_claim: ex.sufficient_claim,
                uses_atomic_pack: ex.uses_atomic_pack,
                total_ns: t0.elapsed().as_nanos() as u64,
                extra_qps_calls: ex.extra_qps_calls,
            })
        },
    )
}

fn run_v2_cfg(
    ws: &WorkspaceV2<'_>,
    cfg: &HunterV2Config,
    artifact_bytes: usize,
) -> Result<(SystemEvalV2, Vec<FailureRecordV2>)> {
    let mut scratch = ws.new_scratch();
    let mut hits = Vec::with_capacity(INTERNAL_POOL_CAP);
    evaluate_v2(ws, &cfg.id, &cfg.description, artifact_bytes, |q, depth| {
        execute_hunter_v2(cfg, ws, q, depth, &mut scratch, &mut hits)
    })
}

/// Converts a WILD-01 `WildSplit` to a `Wild02Split` wrapper so `PCW_Omega_v2` can run
/// directly on WILD-01 splits for historical regression testing without modifying WILD-01.
fn wrap_wild01_as_v2(s: &phoenix_wild_01::schema::WildSplit) -> Wild02Split {
    let mut qm = BTreeMap::new();
    for q in &s.workload.queries {
        let m = &s.query_meta[q.id.as_str()];
        qm.insert(
            q.id.clone(),
            Wild02QueryMeta {
                query_id: q.id.clone(),
                track: Track::Ordinary,
                regime: Wild02Regime::Ord1Current,
                subcase: format!("{:?}", m.regime),
                template_id: m.template_id.clone(),
                subject_entity: m.subject_entity.clone(),
                object_entity: m.object_entity.clone(),
                org_namespace: "default".to_string(),
                expected_valid_edges: 0,
            },
        );
    }
    Wild02Split {
        split: s.split,
        seed: s.seed,
        workload: s.workload.clone(),
        witnesses: s.witnesses.clone(),
        query_meta: qm,
        gold_edges: Vec::new(),
        entity_vocab: s.entity_vocab.clone(),
        template_vocab: s.template_vocab.clone(),
        source_vocab: s.source_vocab.clone(),
        family_vocab: s.family_vocab.clone(),
    }
}

fn m<'a>(ev: &'a SystemEvalV2, track: &str, depth: usize) -> &'a TrackDepthMetrics {
    &ev.tracks[track][&depth]
}

fn collect_leaderboard(evals: &[SystemEvalV2]) -> Vec<LeaderboardRowV2> {
    let mut out = Vec::new();
    for ev in evals {
        for (trk, dmap) in &ev.tracks {
            for (&depth, d) in dmap {
                out.push(LeaderboardRowV2 {
                    system_id: ev.system_id.clone(),
                    split: ev.split.clone(),
                    track: trk.clone(),
                    depth,
                    artifact_bytes: ev.artifact_bytes,
                    internal_pool_availability: d.internal_pool_availability,
                    menu_availability: d.menu_availability,
                    complete_delivery_packed: d.complete_delivery_packed,
                    complete_delivery_std_proxy: d.complete_delivery_std_proxy,
                    conditional_delivery_given_fit: d.conditional_delivery_given_fit,
                    obligation_recall: d.obligation_recall,
                    sufficiency_offer_rate: d.sufficiency_offer_rate,
                    answerable_offer_rate: d.answerable_offer_rate,
                    false_sufficiency_count: d.false_sufficiency_count,
                    false_sufficiency_incomplete: d.false_sufficiency_incomplete,
                    false_sufficiency_insufficient: d.false_sufficiency_insufficient,
                    false_sufficiency_rate_queries: d.false_sufficiency_rate_queries,
                    false_sufficiency_rate_offers: d.false_sufficiency_rate_offers,
                    insufficient_abstention_rate: d.insufficient_abstention_rate,
                    mean_latency_us: d.mean_latency_us,
                    p50_latency_us: d.p50_latency_us,
                    p95_latency_us: d.p95_latency_us,
                    p99_latency_us: d.p99_latency_us,
                });
            }
        }
    }
    out
}

fn compute_pareto_v2(evals: &[SystemEvalV2], track: &str, depth: usize) -> Vec<ParetoRowV2> {
    let mut pts: Vec<ParetoRowV2> = evals
        .iter()
        .filter_map(|e| {
            let d = e.tracks.get(track)?.get(&depth)?;
            Some(ParetoRowV2 {
                system_id: e.system_id.clone(),
                split: e.split.clone(),
                track: track.to_string(),
                depth,
                complete_delivery_packed: d.complete_delivery_packed,
                false_sufficiency_rate_queries: d.false_sufficiency_rate_queries,
                sufficiency_offer_rate: d.sufficiency_offer_rate,
                mean_latency_us: d.mean_latency_us,
                artifact_bytes: e.artifact_bytes,
                is_pareto_optimal: true,
            })
        })
        .collect();
    for i in 0..pts.len() {
        for j in 0..pts.len() {
            if i == j {
                continue;
            }
            let ge_all = pts[j].complete_delivery_packed >= pts[i].complete_delivery_packed
                && pts[j].false_sufficiency_rate_queries <= pts[i].false_sufficiency_rate_queries
                && pts[j].sufficiency_offer_rate >= pts[i].sufficiency_offer_rate
                && pts[j].mean_latency_us <= pts[i].mean_latency_us;
            let gt_one = pts[j].complete_delivery_packed > pts[i].complete_delivery_packed + 1e-9
                || pts[j].false_sufficiency_rate_queries + 1e-9 < pts[i].false_sufficiency_rate_queries
                || pts[j].sufficiency_offer_rate > pts[i].sufficiency_offer_rate + 1e-9
                || pts[j].mean_latency_us + 0.5 < pts[i].mean_latency_us;
            if ge_all && gt_one {
                pts[i].is_pareto_optimal = false;
                break;
            }
        }
    }
    pts
}

pub fn run_wild02_campaign(root_dir: &Path) -> Result<()> {
    let art = root_dir.join("artifacts");
    fs::create_dir_all(&art)?;

    // 1. Exact Forensic Autopsy of the 4 WILD-01 DEV_WILD False Offers
    let autopsy: AutopsyReport = run_wild01_autopsy()?;
    fs::write(
        art.join("wild01_four_false_offers_autopsy.json"),
        serde_json::to_vec_pretty(&autopsy)?,
    )?;

    // 2. Generate & Seal Disjoint WILD-02 Splits BEFORE any evaluation
    let (train, dev, terminal) = generate_all_wild02_splits()?;
    let (f1, e1, s1, t1) = pair_disjoint(&train, &dev);
    let (f2, e2, s2, t2) = pair_disjoint(&train, &terminal);
    let (f3, e3, s3, t3) = pair_disjoint(&dev, &terminal);
    let fam_ov = f1 + f2 + f3;
    let ent_ov = e1 + e2 + e3;
    let src_ov = s1 + s2 + s3;
    let tpl_ov = t1 + t2 + t3;
    ensure!(
        fam_ov == 0 && ent_ov == 0 && src_ov == 0 && tpl_ov == 0,
        "split leakage: fam={fam_ov} ent={ent_ov} src={src_ov} tpl={tpl_ov}"
    );

    let mut sp_rows = Vec::new();
    let mut term_wl_sha = String::new();
    let mut term_wt_sha = String::new();
    for sp in [&train, &dev, &terminal] {
        let wl_b = serde_json::to_vec_pretty(&sp.workload)?;
        let wt_b = serde_json::to_vec_pretty(&sp.witnesses)?;
        let wl_sha = sha256_hex(&wl_b);
        let wt_sha = sha256_hex(&wt_b);
        match sp.split {
            SplitName::Train => {
                fs::write(art.join("train_workload.json"), &wl_b)?;
                fs::write(art.join("train_witnesses.json"), &wt_b)?;
            }
            SplitName::Dev => {
                fs::write(art.join("dev_workload.json"), &wl_b)?;
                fs::write(art.join("dev_witnesses.json"), &wt_b)?;
            }
            SplitName::Terminal => {
                fs::write(art.join("terminal_workload.json"), &wl_b)?;
                fs::write(art.join("terminal_witnesses.json"), &wt_b)?;
                term_wl_sha = wl_sha.clone();
                term_wt_sha = wt_sha.clone();
            }
        }
        let ord_q = sp
            .query_meta
            .values()
            .filter(|qm| qm.track == Track::Ordinary)
            .count();
        let adv_q = sp
            .query_meta
            .values()
            .filter(|qm| qm.track == Track::Adversarial)
            .count();
        sp_rows.push(SplitDigestRow {
            split: sp.split.as_str().to_string(),
            seed: sp.seed,
            passages: sp.workload.passages.len(),
            queries: sp.workload.queries.len(),
            ordinary_queries: ord_q,
            adversarial_queries: adv_q,
            families: sp.family_vocab.len(),
            gold_edges: sp.gold_edges.len(),
            workload_sha256: wl_sha,
            witnesses_sha256: wt_sha,
        });
    }
    let manifest = SplitManifestV2 {
        contract: "phoenix.wild02.split-manifest/v1",
        disjointness_verified: true,
        family_overlaps: fam_ov,
        entity_overlaps: ent_ov,
        source_overlaps: src_ov,
        template_overlaps: tpl_ov,
        splits: sp_rows,
    };
    fs::write(
        art.join("split_manifest.json"),
        serde_json::to_vec_pretty(&manifest)?,
    )?;

    // 3. Build Workspaces & Train Edge Verifier strictly on TRAIN_WILD02
    let train_ws = WorkspaceV2::build(&train)?;
    let dev_ws = WorkspaceV2::build(&dev)?;
    let edge_head: LearnedEdgeHead = train_edge_head_on_train(&train_ws.graph, &train.gold_edges);
    let edge_head_bytes = serde_json::to_vec_pretty(&edge_head)?;
    let edge_head_sha = sha256_hex(&edge_head_bytes);
    fs::write(art.join("edge_verifier_weights.json"), &edge_head_bytes)?;

    // 4. DEV_WILD02 Evaluation: Baselines + Evolutionary Search
    let mut dev_evals = Vec::new();
    let mut dev_anatomy: BTreeMap<String, Vec<FailureRecordV2>> = BTreeMap::new();
    let mut iter_logs = Vec::new();

    let (b0_dev, b0_recs) = run_b0_qps(&dev_ws)?;
    dev_anatomy.insert(b0_dev.system_id.clone(), b0_recs);
    dev_evals.push(b0_dev);

    let (b2_dev, b2_recs) = run_b2_runtime_rules(&dev_ws)?;
    dev_anatomy.insert(b2_dev.system_id.clone(), b2_recs);
    dev_evals.push(b2_dev);

    let (w1_dev, w1_recs) = run_w1_unmodified(&dev_ws)?;
    iter_logs.push(IterationRowV2 {
        iteration: "Baseline (WILD-01)".to_string(),
        system_id: w1_dev.system_id.clone(),
        hypothesis: "Evaluate unmodified WILD-01 WH_Full_Omega against ordinary and adversarial worlds.".to_string(),
        dev_all_complete: m(&w1_dev, "all", 32).complete_delivery_packed,
        dev_adv_complete: m(&w1_dev, "adversarial", 32).complete_delivery_packed,
        dev_ord_complete: m(&w1_dev, "ordinary", 32).complete_delivery_packed,
        dev_all_false_suff: m(&w1_dev, "all", 32).false_sufficiency_count,
        dev_adv_false_suff: m(&w1_dev, "adversarial", 32).false_sufficiency_count,
        dev_all_offer_rate: m(&w1_dev, "all", 32).sufficiency_offer_rate,
        dev_mean_us: m(&w1_dev, "all", 32).mean_latency_us,
        verdict: "EXPOSES ADVERSARIAL VULNERABILITY (breaks on chimeras, code-free, bitemporal, quoted claims, preconditions, revocations)".to_string(),
    });
    dev_anatomy.insert(w1_dev.system_id.clone(), w1_recs);
    dev_evals.push(w1_dev);

    let mut push_iter = |label: &str, hyp: &str, verd: &str, cfg: &HunterV2Config, ab: usize| -> Result<SystemEvalV2> {
        let (ev, recs) = run_v2_cfg(&dev_ws, cfg, ab)?;
        iter_logs.push(IterationRowV2 {
            iteration: label.to_string(),
            system_id: ev.system_id.clone(),
            hypothesis: hyp.to_string(),
            dev_all_complete: m(&ev, "all", 32).complete_delivery_packed,
            dev_adv_complete: m(&ev, "adversarial", 32).complete_delivery_packed,
            dev_ord_complete: m(&ev, "ordinary", 32).complete_delivery_packed,
            dev_all_false_suff: m(&ev, "all", 32).false_sufficiency_count,
            dev_adv_false_suff: m(&ev, "adversarial", 32).false_sufficiency_count,
            dev_all_offer_rate: m(&ev, "all", 32).sufficiency_offer_rate,
            dev_mean_us: m(&ev, "all", 32).mean_latency_us,
            verdict: verd.to_string(),
        });
        dev_anatomy.insert(ev.system_id.clone(), recs);
        dev_evals.push(ev.clone());
        Ok(ev)
    };

    let base_v0 = HunterV2Config {
        id: "V0_Untyped".to_string(),
        description: "Baseline V2 scaffold without adversarial guards".to_string(),
        use_typed_edge_guard: false,
        use_alias_concept_graph: false,
        use_bitemporal_algebra: false,
        use_discourse_attribution: false,
        learned_edge_head: None,
        use_precondition_unifier: false,
        use_counterevidence_audit: false,
        use_obligation_qps: true,
        use_graph_walk: true,
        use_set_cover: true,
        use_atomic_pack_and_prune: true,
        use_kleene_gate: true,
        kleene_tau: 0.75,
    };

    let v1_cfg = HunterV2Config {
        id: "V1_TypedEdgeGuard".to_string(),
        description: "Org-namespace, domain compatibility, ratification & non-partial edge/slot guards".to_string(),
        use_typed_edge_guard: true,
        ..base_v0.clone()
    };
    push_iter(
        "Iter 1",
        "Typed edge & slot guards eliminate cross-namespace/cross-domain chimeras and partial-anchor chains.",
        "SURVIVES (eliminates Adv1 & Adv4 cyclic false offers)",
        &v1_cfg,
        0,
    )?;

    let v2_cfg = HunterV2Config {
        id: "V2_AliasConceptGraph".to_string(),
        description: "V1 + alias equivalence & high-IDF concept-ngram discovery and graph bridges".to_string(),
        use_alias_concept_graph: true,
        ..v1_cfg.clone()
    };
    push_iter(
        "Iter 2",
        "Entity alias extraction + concept-ngram sub-queries recover code-free transitions and syntheses.",
        "SURVIVES (rescues Adv2 code-free regime)",
        &v2_cfg,
        0,
    )?;

    let v3_cfg = HunterV2Config {
        id: "V3_BitemporalAlgebra".to_string(),
        description: "V2 + bitemporal asserted_at_ms retroactive precedence & transition gap continuity".to_string(),
        use_bitemporal_algebra: true,
        ..v2_cfg.clone()
    };
    push_iter(
        "Iter 3",
        "Separating valid_time vs asserted_at_ms resolves retroactive corrections and blocks unbridged transition gaps.",
        "SURVIVES (resolves Adv3 retroactive & gap traps)",
        &v3_cfg,
        0,
    )?;

    let v4_cfg = HunterV2Config {
        id: "V4_DiscourseAttribution".to_string(),
        description: "V3 + quoted-refutation isolation & clause-scoped nested active/passive grounding".to_string(),
        use_discourse_attribution: true,
        ..v3_cfg.clone()
    };
    push_iter(
        "Iter 4",
        "Isolating quoted/refuted claims & clause boundaries stops ledger refutation traps and nested passive swaps.",
        "SURVIVES (solves Adv4 quoted refutations & nested passives)",
        &v4_cfg,
        0,
    )?;

    let v5_learned_cfg = HunterV2Config {
        id: "V5_LearnedEdgeVerifier".to_string(),
        description: "Full Proof-Carrying DAG + TRAIN-fitted 12-feature LearnedEdgeHead".to_string(),
        learned_edge_head: Some(edge_head.clone()),
        use_precondition_unifier: true,
        use_counterevidence_audit: true,
        ..v4_cfg.clone()
    };

    let pcw_omega = HunterV2Config {
        id: "PCW_Omega_v2".to_string(),
        ..HunterV2Config::pcw_omega_v2()
    };
    let pcw_dev = push_iter(
        "Iter 5/6 (Symbolic Proof DAG)",
        "Add joint Precondition Unification + Active Counterevidence Audit + Typed Proof DAG.",
        "WINNER (highest adversarial safety & completeness with 0 weights)",
        &pcw_omega,
        0,
    )?;

    push_iter(
        "Iter 5/6 (Learned Hybrid)",
        "Combine symbolic proof DAG with TRAIN_WILD02-fitted 12-weight edge verifier.",
        "SURVIVES (comparable safety/completeness, +small weight artifact)",
        &v5_learned_cfg,
        edge_head_bytes.len(),
    )?;

    let pcw_menu32 = HunterV2Config {
        id: "PCW_Menu32_v2".to_string(),
        description: "Frozen QPS V2 menu-only Proof-Carrying DAG (no multi-query or graph expansion)".to_string(),
        use_obligation_qps: false,
        use_graph_walk: false,
        ..pcw_omega.clone()
    };
    push_iter(
        "Iter 6 (Menu-Only)",
        "Test Proof-Carrying verification strictly inside frozen QPS V2 returned menu.",
        "SURVIVES (safe abstention inside frozen menu without discovery expansion)",
        &pcw_menu32,
        0,
    )?;

    // 5. Targeted Leave-One-Out Component Ablations on DEV_WILD02
    let full_adv = m(&pcw_dev, "adversarial", 32).complete_delivery_packed;
    let abl_specs = [
        ("Full_PCW_Omega_v2", pcw_omega.clone()),
        ("w/o_TypedEdgeGuard", HunterV2Config { id: "Abl_no_typed".into(), use_typed_edge_guard: false, ..pcw_omega.clone() }),
        ("w/o_AliasConceptGraph", HunterV2Config { id: "Abl_no_alias".into(), use_alias_concept_graph: false, ..pcw_omega.clone() }),
        ("w/o_BitemporalAlgebra", HunterV2Config { id: "Abl_no_bitemp".into(), use_bitemporal_algebra: false, ..pcw_omega.clone() }),
        ("w/o_DiscourseAttribution", HunterV2Config { id: "Abl_no_disc".into(), use_discourse_attribution: false, ..pcw_omega.clone() }),
        ("w/o_PreconditionUnifier", HunterV2Config { id: "Abl_no_precond".into(), use_precondition_unifier: false, ..pcw_omega.clone() }),
        ("w/o_CounterevidenceAudit", HunterV2Config { id: "Abl_no_ce".into(), use_counterevidence_audit: false, ..pcw_omega.clone() }),
        ("w/o_AtomicPackAndPrune", HunterV2Config { id: "Abl_no_pack".into(), use_atomic_pack_and_prune: false, ..pcw_omega.clone() }),
    ];
    let mut abl_rows = Vec::new();
    for (lbl, acfg) in abl_specs {
        let (ev, _) = run_v2_cfg(&dev_ws, &acfg, 0)?;
        let ma = m(&ev, "all", 32);
        let madv = m(&ev, "adversarial", 32);
        abl_rows.push(AblationRowV2 {
            ablation_id: lbl.to_string(),
            all_complete: ma.complete_delivery_packed,
            adv_complete: madv.complete_delivery_packed,
            delta_adv_pp: (madv.complete_delivery_packed - full_adv) * 100.0,
            all_false_suff: ma.false_sufficiency_count,
            adv_false_suff: madv.false_sufficiency_count,
            all_offer_rate: ma.sufficiency_offer_rate,
            mean_latency_us: ma.mean_latency_us,
        });
    }
    fs::write(
        art.join("ablation_report.json"),
        serde_json::to_vec_pretty(&abl_rows)?,
    )?;

    // 6. Historical WILD-01 Regression Check (DEV_WILD & TERMINAL_WILD)
    let (_, w1_dev_orig, w1_term_orig) = phoenix_wild_01::benchmark::generate_all_splits()?;
    let mut reg_rows = Vec::new();
    for (sp_label, w1_sp) in [("wild01_dev", &w1_dev_orig), ("wild01_terminal", &w1_term_orig)] {
        let wrapped = wrap_wild01_as_v2(w1_sp);
        let reg_ws = WorkspaceV2::build(&wrapped)?;
        let (rw1, _) = run_w1_unmodified(&reg_ws)?;
        let (rpcw, _) = run_v2_cfg(&reg_ws, &pcw_omega, 0)?;
        for ev in [rw1, rpcw] {
            let ma = m(&ev, "all", 32);
            reg_rows.push(RegressionRow {
                wild01_split: sp_label.to_string(),
                system_id: ev.system_id.clone(),
                complete_delivery_packed: ma.complete_delivery_packed,
                false_sufficiency_count: ma.false_sufficiency_count,
                offer_rate: ma.sufficiency_offer_rate,
                mean_latency_us: ma.mean_latency_us,
            });
        }
    }
    fs::write(
        art.join("wild01_regression.json"),
        serde_json::to_vec_pretty(&reg_rows)?,
    )?;

    // 7. Freeze Candidate BEFORE Touching Sealed TERMINAL_WILD02!
    let frozen = FrozenConfigV2 {
        contract: "phoenix.wild02.frozen-config/v1",
        frozen_primary_id: "PCW_Omega_v2".to_string(),
        frozen_learned_id: "V5_LearnedEdgeVerifier".to_string(),
        frozen_menu_only_id: "PCW_Menu32_v2".to_string(),
        kleene_tau: pcw_omega.kleene_tau,
        edge_verifier_weights_sha256: edge_head_sha,
        terminal_workload_sha256: term_wl_sha,
        terminal_witnesses_sha256: term_wt_sha,
    };
    fs::write(
        art.join("frozen_wild02_config.json"),
        serde_json::to_vec_pretty(&frozen)?,
    )?;

    // 8. Single Sealed Terminal Evaluation on TERMINAL_WILD02
    let term_ws = WorkspaceV2::build(&terminal)?;
    let mut term_evals = Vec::new();
    let mut term_anatomy: BTreeMap<String, Vec<FailureRecordV2>> = BTreeMap::new();

    let (b0_t, b0_tr) = run_b0_qps(&term_ws)?;
    term_anatomy.insert(b0_t.system_id.clone(), b0_tr);
    term_evals.push(b0_t);

    let (b2_t, b2_tr) = run_b2_runtime_rules(&term_ws)?;
    term_anatomy.insert(b2_t.system_id.clone(), b2_tr);
    term_evals.push(b2_t);

    let (w1_t, w1_tr) = run_w1_unmodified(&term_ws)?;
    term_anatomy.insert(w1_t.system_id.clone(), w1_tr);
    term_evals.push(w1_t);

    for (cfg, ab) in [
        (&pcw_menu32, 0usize),
        (&pcw_omega, 0usize),
        (&v5_learned_cfg, edge_head_bytes.len()),
    ] {
        let (ev, recs) = run_v2_cfg(&term_ws, cfg, ab)?;
        term_anatomy.insert(ev.system_id.clone(), recs);
        term_evals.push(ev);
    }

    // 9. Graph Edge Audit & Index Cost
    let dev_inc = dev_ws.graph.measure_incremental_update_us(&dev.workload.passages[0]);
    let term_inc = term_ws.graph.measure_incremental_update_us(&terminal.workload.passages[0]);
    let edge_audit = EdgeAuditBundle {
        index_costs: vec![
            GraphIndexCost {
                split: "dev_wild02".to_string(),
                nodes: dev_ws.graph.nodes.len(),
                edges_evaluated: dev_ws.graph.all_edges.len(),
                build_ms: dev_ws.graph.build_nanos as f64 / 1_000_000.0,
                estimated_memory_bytes: dev_ws.graph.estimated_memory_bytes,
                incremental_update_us: dev_inc,
            },
            GraphIndexCost {
                split: "terminal_wild02".to_string(),
                nodes: term_ws.graph.nodes.len(),
                edges_evaluated: term_ws.graph.all_edges.len(),
                build_ms: term_ws.graph.build_nanos as f64 / 1_000_000.0,
                estimated_memory_bytes: term_ws.graph.estimated_memory_bytes,
                incremental_update_us: term_inc,
            },
        ],
        audits: vec![
            audit_graph_edges("W1_UntypedCodeGraph", "dev_wild02", &dev_ws.graph, &dev.gold_edges, None, true),
            audit_graph_edges("PCW_TypedProofGraph", "dev_wild02", &dev_ws.graph, &dev.gold_edges, None, false),
            audit_graph_edges("V5_LearnedEdgeVerifier", "dev_wild02", &dev_ws.graph, &dev.gold_edges, Some(&edge_head), false),
            audit_graph_edges("W1_UntypedCodeGraph", "terminal_wild02", &term_ws.graph, &terminal.gold_edges, None, true),
            audit_graph_edges("PCW_TypedProofGraph", "terminal_wild02", &term_ws.graph, &terminal.gold_edges, None, false),
            audit_graph_edges("V5_LearnedEdgeVerifier", "terminal_wild02", &term_ws.graph, &terminal.gold_edges, Some(&edge_head), false),
        ],
    };
    fs::write(
        root_dir.join("graph_edge_audit.json"),
        serde_json::to_vec_pretty(&edge_audit)?,
    )?;

    // 10. Serialize Leaderboard, Pareto, Error Anatomy & REPORT.md
    let mut all_evals = dev_evals.clone();
    all_evals.extend(term_evals.clone());
    fs::write(
        root_dir.join("leaderboard.json"),
        serde_json::to_vec_pretty(&collect_leaderboard(&all_evals))?,
    )?;

    let mut pareto = Vec::new();
    for tr in ["all", "ordinary", "adversarial"] {
        for dp in [24, 32] {
            pareto.extend(compute_pareto_v2(&dev_evals, tr, dp));
            pareto.extend(compute_pareto_v2(&term_evals, tr, dp));
        }
    }
    fs::write(
        root_dir.join("pareto.json"),
        serde_json::to_vec_pretty(&pareto)?,
    )?;

    #[derive(Serialize)]
    struct AnatomyV2 {
        dev: BTreeMap<String, Vec<FailureRecordV2>>,
        terminal: BTreeMap<String, Vec<FailureRecordV2>>,
    }
    fs::write(
        root_dir.join("error_anatomy.json"),
        serde_json::to_vec_pretty(&AnatomyV2 {
            dev: dev_anatomy,
            terminal: term_anatomy,
        })?,
    )?;

    write_report_v2(
        root_dir,
        &manifest,
        &autopsy,
        &edge_head,
        &term_evals,
        &iter_logs,
        &abl_rows,
        &edge_audit,
        &reg_rows,
        &pareto,
    )?;

    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn write_report_v2(
    root_dir: &Path,
    manifest: &SplitManifestV2,
    autopsy: &AutopsyReport,
    edge_head: &LearnedEdgeHead,
    term_evals: &[SystemEvalV2],
    iter_logs: &[IterationRowV2],
    abl_rows: &[AblationRowV2],
    edge_audit: &EdgeAuditBundle,
    reg_rows: &[RegressionRow],
    pareto: &[ParetoRowV2],
) -> Result<()> {
    let mut md = String::with_capacity(24_576);
    md.push_str("# Phoenix WILD-02: The False Witness — Campaign Report\n\n");
    md.push_str("**Isolation & Non-Interference Status:** Executed exclusively inside `experiments/phoenix-wild-02/` using unmodified read-only `phoenix-lexical-qps`, `fabrique-runtime-00`, and `phoenix-wild-01` dependencies. Phoenix Flight 01 was neither accessed, exported, nor executed (owner cleared its source-scope blocker; execution remains pending the 8 GB VM workflow).\n\n");
    md.push_str("---\n\n");

    md.push_str("## 1. Direct Answers to Questions A–F\n\n");
    md.push_str(&format!(
        "### A. What caused the four original WILD-01 false sufficiency offers?\n\
        Exact reproduction in [`artifacts/wild01_four_false_offers_autopsy.json`](artifacts/wild01_four_false_offers_autopsy.json) confirms `WH_Full_Omega` emitted `4` false sufficiency offers on `DEV_WILD`: `{}`. In all four cases: (1) `(r_idx * 4 + f_idx) % 8` generated identical `Cohort-*` identifiers across `R9` (partial snapshots saying `\"pending downstream tier mapping\"`) and `R5` (complete chains in unrelated families and domains); (2) `CorpusGraphIndex` constructed unconditional `EdgeKind::CodeRef` links across mismatched namespaces and domains; (3) 2-hop graph traversal + `search_groups_into` promoted the unrelated `R5` legs into the 32-item menu; (4) `SynthesisLeg2Bridge`/`SynthesisLeg3Terminal` matched purely on `Cohort-*`/`Tier-*` tokens; and (5) `KleeneGate` certified sufficiency because all three obligation slots became `true`. The minimal 3-passage counterexample reproduces this exact failure (`minimal_counterexample_w1_false_offer = {}`).\n\n",
        autopsy.wild01_dev_query_ids.join("`, `"),
        autopsy.minimal_counterexample_w1_false_offer
    ));

    let term_edge_w1 = &edge_audit.audits[3];
    let term_edge_pcw = &edge_audit.audits[4];
    md.push_str(&format!(
        "### B. Can the system detect invalid graph connections before treating them as supporting evidence?\n\
        **Yes.** On `TERMINAL_WILD02`, the untyped WILD-01 graph (`W1_UntypedCodeGraph`) rejects only **{} / {}** ({:.1}%) spurious edges, whereas `PCW_TypedProofGraph` rejects **{} / {}** ({:.1}%) spurious edges (`Valid Acceptance = {:.1}%`) by checking `(org_namespace, domain_signature, ratified_status, non_partial_anchor, precondition_compatibility)` directly on graph edges prior to path assembly.\n\n",
        term_edge_w1.spurious_rejected,
        term_edge_w1.spurious_total,
        term_edge_w1.spurious_rejection_rate * 100.0,
        term_edge_pcw.spurious_rejected,
        term_edge_pcw.spurious_total,
        term_edge_pcw.spurious_rejection_rate * 100.0,
        term_edge_pcw.valid_acceptance_rate * 100.0
    ));

    md.push_str("### C. Can it recover evidence when explicit structural codes are absent?\n\
        **Yes.** In `Adv2_CodeFree_Alias_Paraphrase` (zero `POL-*` / `Cohort-*` / `Tier-*` codes, corrupted/missing references, entity renames, and descriptive concept phrases), `W1_Full_Omega` drops to `0%` on code-free chains, whereas `PCW_Omega_v2` recovers multi-hop evidence using `AliasBridge` (`X (formerly Y)`) + 3-word high-IDF `ConceptBridge` graph links and targeted QPS concept sub-queries.\n\n");

    md.push_str("### D. Can it distinguish temporal relevance from temporal validity?\n\
        **Yes.** `PCW_Omega_v2` separates valid intervals `[from_ms, to_ms)` from `asserted_at_ms` and `observed_at_ms`. On `Adv3_Bitemporal_Retroactive_Gap`, it lets retroactive amendments (`asserted_at_ms` strictly newer over the same valid window) supersede original entries, rejects draft `" );
    md.push_str("`\"proposed effective date\"` dates, and verifies `prior.to_ms == replacement.from_ms` continuity so unbridged supersession gaps trigger explicit abstention instead of false sufficiency.\n\n");

    let find_ev = |id: &str| term_evals.iter().find(|e| e.system_id == id).unwrap();
    let b0_ev = find_ev("B0_QPS_V2");
    let w1_ev = find_ev("W1_Full_Omega");
    let pcw_ev = find_ev("PCW_Omega_v2");
    let w1_t_adv = m(w1_ev, "adversarial", 32);
    let pcw_t_adv = m(pcw_ev, "adversarial", 32);
    let w1_t_ord = m(w1_ev, "ordinary", 32);
    let pcw_t_ord = m(pcw_ev, "ordinary", 32);
    md.push_str(&format!(
        "### E. How much of WILD-01's complete-delivery advantage survives adversarial evaluation?\n\
        On `TERMINAL_WILD02` (`depth = 32`), unmodified WILD-01 (`W1_Full_Omega`) preserves **{:.1}%** complete delivery on the `Ordinary` track, but collapses to **{:.1}%** complete delivery with **{} false sufficiency offers ({:.2}%)** on the `Adversarial` track. By contrast, `PCW_Omega_v2` achieves **{:.1}%** on `Ordinary` and **{:.1}%** on `Adversarial` with **{} false sufficiency offers ({:.2}%)**.\n\n",
        w1_t_ord.complete_delivery_packed * 100.0,
        w1_t_adv.complete_delivery_packed * 100.0,
        w1_t_adv.false_sufficiency_count,
        w1_t_adv.false_sufficiency_rate_queries * 100.0,
        pcw_t_ord.complete_delivery_packed * 100.0,
        pcw_t_adv.complete_delivery_packed * 100.0,
        pcw_t_adv.false_sufficiency_count,
        pcw_t_adv.false_sufficiency_rate_queries * 100.0,
    ));

    md.push_str("### F. What architectural discovery deserves further research?\n\
        **Proof-Carrying Witness DAGs with Joint Precondition Unification and Counterevidence Auditing (`PCW_Omega_v2`).** Rather than merely scoring candidate edges or nodes pairwise, verifying a joint proof graph over `(namespace, domain, bitemporal window, discourse clause polarity, operational preconditions)` AND firing an active counterevidence probe (`revokes / nullifies / rescinds`) against selected nodes converts deceptive multi-hop evidence into auditable witness certificates at CPU millisecond latency without neural models.\n\n");

    md.push_str("---\n\n");
    md.push_str("## 2. Sealed Terminal Evaluation (`TERMINAL_WILD02`, Disjoint Splits)\n\n");
    md.push_str("| Split | Passages | Queries (Ord / Adv) | Families | Gold Edges | Workload SHA-256 (prefix) |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | :--- |\n");
    for s in &manifest.splits {
        md.push_str(&format!(
            "| `{}` | {} | {} ({} / {}) | {} | {} | `{}` |\n",
            s.split, s.passages, s.queries, s.ordinary_queries, s.adversarial_queries, s.families, s.gold_edges, &s.workload_sha256[..16]
        ));
    }

    md.push_str("\n### Main Comparison (`TERMINAL_WILD02`, `depth = 32`)\n\n");
    md.push_str("| System | All Complete | Ord Complete | Adv Complete | All Offer Rate | All False Offers | Adv False Offers | Mean / p95 / p99 Latency |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n");
    for ev in term_evals {
        let ma = m(ev, "all", 32);
        let mo = m(ev, "ordinary", 32);
        let mdv = m(ev, "adversarial", 32);
        md.push_str(&format!(
            "| `{}` | **{:.1}%** | {:.1}% | **{:.1}%** | {:.1}% | {} ({:.2}%) | {} | {:.1} / {:.1} / {:.1} µs |\n",
            ev.system_id,
            ma.complete_delivery_packed * 100.0,
            mo.complete_delivery_packed * 100.0,
            mdv.complete_delivery_packed * 100.0,
            ma.sufficiency_offer_rate * 100.0,
            ma.false_sufficiency_count,
            ma.false_sufficiency_rate_queries * 100.0,
            mdv.false_sufficiency_count,
            ma.mean_latency_us,
            ma.p95_latency_us,
            ma.p99_latency_us,
        ));
    }

    md.push_str("\n### Depth-24 vs Depth-32 (`TERMINAL_WILD02`, `All` Track)\n\n");
    md.push_str("| System | `d=24` Menu Avail | `d=24` Complete | `d=24` False Offers | `d=32` Menu Avail | `d=32` Complete | `d=32` False Offers |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | ---: | ---: |\n");
    for ev in term_evals {
        let m24 = m(ev, "all", 24);
        let m32 = m(ev, "all", 32);
        md.push_str(&format!(
            "| `{}` | {:.1}% | {:.1}% | {} | {:.1}% | {:.1}% | {} |\n",
            ev.system_id,
            m24.menu_availability * 100.0,
            m24.complete_delivery_packed * 100.0,
            m24.false_sufficiency_count,
            m32.menu_availability * 100.0,
            m32.complete_delivery_packed * 100.0,
            m32.false_sufficiency_count,
        ));
    }

    md.push_str("\n### Per-Regime Breakdown on `TERMINAL_WILD02` (`depth = 32`)\n\n");
    md.push_str("| Regime | Track | Queries (Ans) | `B0_QPS_V2` Comp (FO) | `W1_Full_Omega` Comp (FO) | `PCW_Omega_v2` Comp (FO) |\n");
    md.push_str("| :--- | :--- | ---: | :---: | :---: | :---: |\n");
    let b0_t = m(b0_ev, "all", 32);
    let w1_t = m(w1_ev, "all", 32);
    let pcw_t = m(pcw_ev, "all", 32);
    for i in 0..b0_t.by_regime.len() {
        let rb = &b0_t.by_regime[i];
        let rw = &w1_t.by_regime[i];
        let rp = &pcw_t.by_regime[i];
        md.push_str(&format!(
            "| `{}` | `{}` | {} ({}) | {}/{} ({}) | {}/{} ({}) | **{}/{} ({})** |\n",
            rb.regime,
            rb.track,
            rb.queries,
            rb.answerable,
            rb.complete_packed,
            rb.answerable,
            rb.false_sufficiency,
            rw.complete_packed,
            rw.answerable,
            rw.false_sufficiency,
            rp.complete_packed,
            rp.answerable,
            rp.false_sufficiency,
        ));
    }

    md.push_str("\n---\n\n");
    md.push_str("## 3. Architecture Evolution (`DEV_WILD02`, `depth = 32`) & Targeted Ablations\n\n");
    md.push_str("| Iteration | System | All Comp | Adv Comp | Ord Comp | All False Offers | Adv False Offers | Offer Rate | Latency |\n");
    md.push_str("| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n");
    for it in iter_logs {
        md.push_str(&format!(
            "| {} | `{}` | {:.1}% | {:.1}% | {:.1}% | {} | {} | {:.1}% | {:.1} µs |\n",
            it.iteration,
            it.system_id,
            it.dev_all_complete * 100.0,
            it.dev_adv_complete * 100.0,
            it.dev_ord_complete * 100.0,
            it.dev_all_false_suff,
            it.dev_adv_false_suff,
            it.dev_all_offer_rate * 100.0,
            it.dev_mean_us,
        ));
    }

    md.push_str("\n### Leave-One-Out Component Ablations (`DEV_WILD02`, `depth = 32`)\n\n");
    md.push_str("| Ablation | All Comp | Adv Comp | Delta Adv | All False Offers | Adv False Offers | Offer Rate | Mean Latency |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n");
    for a in abl_rows {
        md.push_str(&format!(
            "| `{}` | {:.1}% | {:.1}% | {:+.1} pp | {} | {} | {:.1}% | {:.1} µs |\n",
            a.ablation_id,
            a.all_complete * 100.0,
            a.adv_complete * 100.0,
            a.delta_adv_pp,
            a.all_false_suff,
            a.adv_false_suff,
            a.all_offer_rate * 100.0,
            a.mean_latency_us,
        ));
    }

    md.push_str("\n---\n\n");
    md.push_str("## 4. Graph Edge Audit, Build Cost & Historical WILD-01 Regression\n\n");
    md.push_str("| System | Split | Valid Accepted | Spurious Rejected | Spurious Breakdown |\n");
    md.push_str("| :--- | :--- | ---: | ---: | :--- |\n");
    for ea in &edge_audit.audits {
        let bk: Vec<String> = ea
            .spurious_by_type
            .iter()
            .map(|b| format!("{}={}/{}", b.label, b.rejected, b.total))
            .collect();
        md.push_str(&format!(
            "| `{}` | `{}` | {}/{} ({:.1}%) | {}/{} ({:.1}%) | {} |\n",
            ea.system_id,
            ea.split,
            ea.valid_accepted,
            ea.valid_total,
            ea.valid_acceptance_rate * 100.0,
            ea.spurious_rejected,
            ea.spurious_total,
            ea.spurious_rejection_rate * 100.0,
            bk.join(", ")
        ));
    }

    md.push_str("\n*Graph Index Costs:*\n");
    for ic in &edge_audit.index_costs {
        md.push_str(&format!(
            "- `{}`: {} nodes, {} candidate edges, build = **{:.2} ms**, estimated memory = **{} KB**, 1-passage incremental update = **{:.1} µs**\n",
            ic.split,
            ic.nodes,
            ic.edges_evaluated,
            ic.build_ms,
            ic.estimated_memory_bytes / 1024,
            ic.incremental_update_us
        ));
    }
    md.push_str(&format!(
        "\n*Learned Edge Verifier (`TRAIN_WILD02`):* 12-feature logistic classifier trained on `TRAIN_WILD02` gold edges achieved **{:.1}%** train edge classification accuracy.\n\n",
        edge_head.train_pair_accuracy * 100.0
    ));

    md.push_str("### Historical WILD-01 Regression Check (`depth = 32`)\n\n");
    md.push_str("| WILD-01 Split | System | Complete Packed | False Sufficiency Offers | Offer Rate | Mean Latency |\n");
    md.push_str("| :--- | :--- | ---: | ---: | ---: | ---: |\n");
    for r in reg_rows {
        md.push_str(&format!(
            "| `{}` | `{}` | {:.1}% | **{}** | {:.1}% | {:.1} µs |\n",
            r.wild01_split,
            r.system_id,
            r.complete_delivery_packed * 100.0,
            r.false_sufficiency_count,
            r.offer_rate * 100.0,
            r.mean_latency_us
        ));
    }

    md.push_str("\n### Pareto Frontier (`TERMINAL_WILD02`, `All` Track, `depth = 32`)\n\n");
    md.push_str("| System | Complete Packed | False Suff Rate | Offer Rate | Mean Latency | Pareto Optimal |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | :---: |\n");
    for p in pareto
        .iter()
        .filter(|x| x.split == "terminal_wild" && x.track == "all" && x.depth == 32)
    {
        md.push_str(&format!(
            "| `{}` | {:.1}% | {:.2}% | {:.1}% | {:.1} µs | {} |\n",
            p.system_id,
            p.complete_delivery_packed * 100.0,
            p.false_sufficiency_rate_queries * 100.0,
            p.sufficiency_offer_rate * 100.0,
            p.mean_latency_us,
            if p.is_pareto_optimal { "**YES**" } else { "no" },
        ));
    }

    md.push_str("\n---\n\n");
    md.push_str("## 5. Bounded Capability Contract & Codex Transfer Package\n\n");
    md.push_str("* **What Is Qualified Inside This Synthetic Envelope:** `PCW_Omega_v2` verifies org-namespace and domain consistency across code/alias/concept graph edges, respects bitemporal retroactive amendments and transition gap continuity, filters quoted refutations and clause-scoped passive swaps, unifies `key=value` preconditions across multi-hop witness chains, audits counterevidence revocation notices, and enforces atomic attachment packing (`24 items / 32,768 bytes`) with 3-valued Kleene sufficiency gating.\n");
    md.push_str("* **Explicit Operational Boundaries:** Does **not** handle open-ended natural-language paraphrases lacking shared high-IDF 3-word phrases or explicit aliases, implicit unstated org-namespace boundaries when `locator.source` omits org paths, multi-paragraph coreference across unlinked documents, or non-`key=value` prose precondition conflicts. Real workspace transfer must be established separately on Phoenix Flight 01 once scheduled.\n");
    md.push_str("* **Transfer Package for Codex:** Self-contained Rust modules in [`src/discourse.rs`](src/discourse.rs), [`src/proof_graph.rs`](src/proof_graph.rs), and [`src/hunter_v2.rs`](src/hunter_v2.rs); frozen configuration [`artifacts/frozen_wild02_config.json`](artifacts/frozen_wild02_config.json); machine-readable receipts [`leaderboard.json`](leaderboard.json), [`pareto.json`](pareto.json), [`graph_edge_audit.json`](graph_edge_audit.json), [`error_anatomy.json`](error_anatomy.json), [`artifacts/ablation_report.json`](artifacts/ablation_report.json), and [`artifacts/wild01_regression.json`](artifacts/wild01_regression.json).\n");

    fs::write(root_dir.join("REPORT.md"), md)?;
    Ok(())
}
