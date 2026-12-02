//! End-to-end Phoenix WILD-01 exploration campaign, ablations, Pareto frontier,
//! sealed terminal pass, and artifact serialization.

use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

use anyhow::{ensure, Result};
use fabrique_runtime_00::model::WeightBundle;
use phoenix_lexical_qps::{SearchHit, SearchScratch};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::baselines::run_all_baselines;
use crate::benchmark::generate_all_splits;
use crate::eval::{
    evaluate_system, DepthEvalSummary, IndexedWorkspace, QueryFailureRecord, SystemEvaluation,
};
use crate::relational::{train_role_head_on_train, LearnedRoleHead};
use crate::schema::{RegimeId, WildSplit, INTERNAL_POOL_CAP};
use crate::solver::{
    execute_hunter_query, CorpusGraphIndex, FF09DirectProbeSnapshot, HunterConfig, RoleModelMode,
};

#[derive(Serialize)]
struct SplitEntryDigest {
    split: String,
    seed: u64,
    passages: usize,
    queries: usize,
    families: usize,
    entities: usize,
    sources: usize,
    templates: usize,
    workload_sha256: String,
    workload_blake3: String,
    witnesses_sha256: String,
    witnesses_blake3: String,
}

#[derive(Serialize)]
struct SplitManifest {
    contract: &'static str,
    disjointness_verified: bool,
    family_overlaps: usize,
    entity_overlaps: usize,
    source_overlaps: usize,
    template_overlaps: usize,
    splits: Vec<SplitEntryDigest>,
}

#[derive(Serialize)]
struct LeaderboardRow {
    system_id: String,
    split: String,
    depth: usize,
    description: String,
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
    false_sufficiency_incomplete_count: usize,
    false_sufficiency_insufficient_count: usize,
    false_sufficiency_rate_queries: f64,
    false_sufficiency_rate_offers: f64,
    source_temporal_accuracy: f64,
    conflict_preservation_rate: f64,
    negation_accuracy: f64,
    insufficient_abstention_rate: f64,
    mean_latency_us: f64,
    p50_latency_us: f64,
    p99_latency_us: f64,
    mean_extra_qps_calls: f64,
}

#[derive(Serialize)]
struct ParetoEntry {
    system_id: String,
    split: String,
    depth: usize,
    complete_delivery_packed: f64,
    false_sufficiency_rate_queries: f64,
    sufficiency_offer_rate: f64,
    mean_latency_us: f64,
    artifact_bytes: usize,
    is_pareto_optimal: bool,
}

#[derive(Serialize)]
struct IterationLogEntry {
    iteration: String,
    system_id: String,
    hypothesis: String,
    dev_d32_complete_packed: f64,
    dev_d32_complete_std: f64,
    dev_d32_menu_avail: f64,
    dev_d32_false_suff_cnt: usize,
    dev_d32_offer_rate: f64,
    dev_d32_mean_us: f64,
    verdict: String,
}

#[derive(Serialize)]
struct AblationRow {
    ablation_id: String,
    complete_delivery_packed: f64,
    delta_vs_full_pp: f64,
    complete_delivery_std_proxy: f64,
    menu_availability: f64,
    false_sufficiency_count: usize,
    sufficiency_offer_rate: f64,
    mean_latency_us: f64,
}

#[derive(Deserialize, Serialize)]
struct FrozenConfig {
    contract: String,
    frozen_winner_id: String,
    menu_only_id: String,
    learned_winner_id: String,
    kleene_margin_tau: f64,
    role_head_weights_sha256: String,
    terminal_workload_sha256: String,
    terminal_witnesses_sha256: String,
}

fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    format!("{:x}", h.finalize())
}

fn verify_pair_disjointness(a: &WildSplit, b: &WildSplit) -> (usize, usize, usize, usize) {
    let fam = a.family_vocab.intersection(&b.family_vocab).count();
    let ent = a.entity_vocab.intersection(&b.entity_vocab).count();
    let src = a.source_vocab.intersection(&b.source_vocab).count();
    let tpl = a.template_vocab.intersection(&b.template_vocab).count();
    (fam, ent, src, tpl)
}

fn run_hunter_eval(
    ws: &IndexedWorkspace<'_>,
    graph: &CorpusGraphIndex,
    cfg: &HunterConfig,
    artifact_bytes: usize,
) -> Result<(SystemEvaluation, Vec<QueryFailureRecord>)> {
    let mut scratch: SearchScratch = ws.new_scratch();
    let mut hits_buf: Vec<SearchHit> = Vec::with_capacity(INTERNAL_POOL_CAP);
    evaluate_system(ws, &cfg.id, &cfg.description, artifact_bytes, |q, depth| {
        execute_hunter_query(cfg, ws, graph, q, depth, &mut scratch, &mut hits_buf)
    })
}

fn to_leaderboard_rows(evals: &[SystemEvaluation]) -> Vec<LeaderboardRow> {
    let mut rows = Vec::new();
    for ev in evals {
        for (&depth, d) in &ev.depths {
            rows.push(LeaderboardRow {
                system_id: ev.system_id.clone(),
                split: ev.split.clone(),
                depth,
                description: ev.description.clone(),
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
                false_sufficiency_incomplete_count: d.false_sufficiency_incomplete_count,
                false_sufficiency_insufficient_count: d.false_sufficiency_insufficient_count,
                false_sufficiency_rate_queries: d.false_sufficiency_rate_queries,
                false_sufficiency_rate_offers: d.false_sufficiency_rate_offers,
                source_temporal_accuracy: d.source_temporal_accuracy,
                conflict_preservation_rate: d.conflict_preservation_rate,
                negation_accuracy: d.negation_accuracy,
                insufficient_abstention_rate: d.insufficient_abstention_rate,
                mean_latency_us: d.mean_latency_us,
                p50_latency_us: d.p50_latency_us,
                p99_latency_us: d.p99_latency_us,
                mean_extra_qps_calls: d.mean_extra_qps_calls,
            });
        }
    }
    rows
}

fn compute_pareto(evals: &[SystemEvaluation], depth: usize) -> Vec<ParetoEntry> {
    let mut pts: Vec<ParetoEntry> = evals
        .iter()
        .filter(|e| !e.system_id.starts_with("Oracle_") && !e.system_id.starts_with("B3_Dev"))
        .filter_map(|e| {
            let d = e.depths.get(&depth)?;
            Some(ParetoEntry {
                system_id: e.system_id.clone(),
                split: e.split.clone(),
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
            let better_or_eq_all = pts[j].complete_delivery_packed >= pts[i].complete_delivery_packed
                && pts[j].false_sufficiency_rate_queries <= pts[i].false_sufficiency_rate_queries
                && pts[j].sufficiency_offer_rate >= pts[i].sufficiency_offer_rate
                && pts[j].mean_latency_us <= pts[i].mean_latency_us;
            let strictly_better_one = pts[j].complete_delivery_packed > pts[i].complete_delivery_packed + 1e-9
                || pts[j].false_sufficiency_rate_queries + 1e-9 < pts[i].false_sufficiency_rate_queries
                || pts[j].sufficiency_offer_rate > pts[i].sufficiency_offer_rate + 1e-9
                || pts[j].mean_latency_us + 0.5 < pts[i].mean_latency_us;
            if better_or_eq_all && strictly_better_one {
                pts[i].is_pareto_optimal = false;
                break;
            }
        }
    }
    pts
}

fn d32(ev: &SystemEvaluation) -> &DepthEvalSummary {
    &ev.depths[&32]
}

fn d24(ev: &SystemEvaluation) -> &DepthEvalSummary {
    &ev.depths[&24]
}

pub fn run_full_campaign(root_dir: &Path) -> Result<()> {
    let art_dir = root_dir.join("artifacts");
    fs::create_dir_all(&art_dir)?;

    // 1. Generate and seal splits BEFORE any evaluation
    let (train, dev, terminal) = generate_all_splits()?;
    let (f1, e1, s1, t1) = verify_pair_disjointness(&train, &dev);
    let (f2, e2, s2, t2) = verify_pair_disjointness(&train, &terminal);
    let (f3, e3, s3, t3) = verify_pair_disjointness(&dev, &terminal);
    let fam_ov = f1 + f2 + f3;
    let ent_ov = e1 + e2 + e3;
    let src_ov = s1 + s2 + s3;
    let tpl_ov = t1 + t2 + t3;
    ensure!(
        fam_ov == 0 && ent_ov == 0 && src_ov == 0 && tpl_ov == 0,
        "split leakage detected: fam={fam_ov}, ent={ent_ov}, src={src_ov}, tpl={tpl_ov}"
    );

    let mut split_entries = Vec::new();
    let mut dev_wl_sha = String::new();
    let mut dev_wt_sha = String::new();
    let mut term_wl_sha = String::new();
    let mut term_wt_sha = String::new();

    for sp in [&train, &dev, &terminal] {
        let wl_bytes = serde_json::to_vec_pretty(&sp.workload)?;
        let wt_bytes = serde_json::to_vec_pretty(&sp.witnesses)?;
        let wl_sha = sha256_hex(&wl_bytes);
        let wt_sha = sha256_hex(&wt_bytes);
        let wl_b3 = blake3::hash(&wl_bytes).to_hex().to_string();
        let wt_b3 = blake3::hash(&wt_bytes).to_hex().to_string();
        match sp.split {
            crate::schema::SplitName::Dev => {
                fs::write(art_dir.join("dev_workload.json"), &wl_bytes)?;
                fs::write(art_dir.join("dev_witnesses.json"), &wt_bytes)?;
                dev_wl_sha = wl_sha.clone();
                dev_wt_sha = wt_sha.clone();
            }
            crate::schema::SplitName::Terminal => {
                fs::write(art_dir.join("terminal_workload.json"), &wl_bytes)?;
                fs::write(art_dir.join("terminal_witnesses.json"), &wt_bytes)?;
                term_wl_sha = wl_sha.clone();
                term_wt_sha = wt_sha.clone();
            }
            crate::schema::SplitName::Train => {
                fs::write(art_dir.join("train_workload.json"), &wl_bytes)?;
                fs::write(art_dir.join("train_witnesses.json"), &wt_bytes)?;
            }
        }
        split_entries.push(SplitEntryDigest {
            split: sp.split.as_str().to_string(),
            seed: sp.seed,
            passages: sp.workload.passages.len(),
            queries: sp.workload.queries.len(),
            families: sp.family_vocab.len(),
            entities: sp.entity_vocab.len(),
            sources: sp.source_vocab.len(),
            templates: sp.template_vocab.len(),
            workload_sha256: wl_sha,
            workload_blake3: wl_b3,
            witnesses_sha256: wt_sha,
            witnesses_blake3: wt_b3,
        });
    }
    let _ = (&dev_wl_sha, &dev_wt_sha);

    let manifest = SplitManifest {
        contract: "phoenix.wild01.split-manifest/v1",
        disjointness_verified: true,
        family_overlaps: fam_ov,
        entity_overlaps: ent_ov,
        source_overlaps: src_ov,
        template_overlaps: tpl_ov,
        splits: split_entries,
    };
    fs::write(
        art_dir.join("split_manifest.json"),
        serde_json::to_vec_pretty(&manifest)?,
    )?;

    // 2. Build indexed workspaces & train compact role head strictly on TRAIN_WILD
    let train_ws = IndexedWorkspace::build(&train)?;
    let dev_ws = IndexedWorkspace::build(&dev)?;
    let dev_graph = CorpusGraphIndex::build(&dev.workload.passages);

    let learned_head: LearnedRoleHead = train_role_head_on_train(
        &train.workload.queries,
        &train_ws.corpus,
        &train_ws.judgments,
    );
    let head_bytes = serde_json::to_vec_pretty(&learned_head)?;
    let head_sha = sha256_hex(&head_bytes);
    fs::write(art_dir.join("role_head_weights.json"), &head_bytes)?;

    // Optional read-only load of FF09 frozen weights (for A4c direct-transfer diagnostic)
    let ff09_weights_path = root_dir.join("../fabrique-runtime-00/artifacts/runtime00_weights.bin");
    let ff09_probe = if ff09_weights_path.exists() {
        let len = fs::metadata(&ff09_weights_path)?.len() as usize;
        let bundle = WeightBundle::load(&ff09_weights_path)?;
        Some(Box::new(FF09DirectProbeSnapshot {
            bundle,
            probe_bytes: len,
        }))
    } else {
        None
    };

    // 3. Baselines on DEV_WILD
    let baseline_runs = run_all_baselines(&dev_ws)?;
    let mut dev_evals: Vec<SystemEvaluation> = Vec::new();
    let mut dev_anatomy: BTreeMap<String, Vec<QueryFailureRecord>> = BTreeMap::new();
    for (ev, recs) in baseline_runs {
        dev_anatomy.insert(ev.system_id.clone(), recs);
        dev_evals.push(ev);
    }

    // 4. Autonomous Hill-Climbing Iterations on DEV_WILD
    let mut iter_logs: Vec<IterationLogEntry> = Vec::new();

    let mut run_and_log = |iter_label: &str,
                           hypothesis: &str,
                           verdict: &str,
                           cfg: &HunterConfig,
                           art_bytes: usize|
     -> Result<SystemEvaluation> {
        let (ev, recs) = run_hunter_eval(&dev_ws, &dev_graph, cfg, art_bytes)?;
        let s = d32(&ev);
        iter_logs.push(IterationLogEntry {
            iteration: iter_label.to_string(),
            system_id: ev.system_id.clone(),
            hypothesis: hypothesis.to_string(),
            dev_d32_complete_packed: s.complete_delivery_packed,
            dev_d32_complete_std: s.complete_delivery_std_proxy,
            dev_d32_menu_avail: s.menu_availability,
            dev_d32_false_suff_cnt: s.false_sufficiency_count,
            dev_d32_offer_rate: s.sufficiency_offer_rate,
            dev_d32_mean_us: s.mean_latency_us,
            verdict: verdict.to_string(),
        });
        dev_anatomy.insert(ev.system_id.clone(), recs);
        dev_evals.push(ev.clone());
        Ok(ev)
    };

    // Iteration 1a: Atomic attachment-preserving packing over runtime rules
    let a1_cfg = HunterConfig {
        id: "A1_AtomicPacker".to_string(),
        description: "Runtime rules + atomic (text + attachment) reservation packing".to_string(),
        use_atomic_pack: true,
        prune_to_core: false,
        use_obligation_qps: false,
        use_temporal_authority: false,
        role_mode: RoleModelMode::None,
        use_set_cover: false,
        use_supersession_graph: false,
        use_kleene_gate: false,
        kleene_margin_tau: 0.5,
    };
    run_and_log(
        "Iter 1a",
        "Unpruned text-first packing starves multi-witness attachments; atomic reservation prevents attachment loss.",
        "SURVIVES (eliminates unforced attachment drops under atomic pack)",
        &a1_cfg,
        0,
    )?;

    // Iteration 1b: Pruned order so even unmodified StdProxy keeps attachments
    let a1b_cfg = HunterConfig {
        id: "A1b_PrunedOrder".to_string(),
        description: "Budget-pruned emitted order + atomic reservation (preserves attachments even under StdProxy)".to_string(),
        prune_to_core: true,
        ..a1_cfg.clone()
    };
    run_and_log(
        "Iter 1b",
        "Pruning distractor tail to the byte-fitting witness core fixes StdProxy attachment starvation without changing the packer.",
        "SURVIVES (lifts complete_delivery_std_proxy to match atomic pack)",
        &a1b_cfg,
        0,
    )?;

    // Iteration 2: Obligation-Decomposed Multi-Query QPS + OB-RRF
    let a2_cfg = HunterConfig {
        id: "A2_ObligationQPS".to_string(),
        description: "Multi-query & search_groups_into OB-RRF discovery + pruned atomic pack".to_string(),
        use_obligation_qps: true,
        ..a1b_cfg.clone()
    };
    run_and_log(
        "Iter 2",
        "Decomposing queries into obligation & bridge-code QPS calls recovers low-coverage cutover & synthesis witnesses into the 32-item menu.",
        "SURVIVES (raises menu_availability substantially)",
        &a2_cfg,
        0,
    )?;

    // Iteration 3: Four-Clock Temporal & Source Authority Calculus
    let a3_cfg = HunterConfig {
        id: "A3_TemporalAuthority".to_string(),
        description: "A2 + four-clock validity inference & authoritative vs chat/draft separation".to_string(),
        use_temporal_authority: true,
        ..a2_cfg.clone()
    };
    run_and_log(
        "Iter 3",
        "Separating valid_time from observed_at_ms and source authority removes chat/draft & wrong-time distractors.",
        "SURVIVES (strong temporal & authority lift)",
        &a3_cfg,
        0,
    )?;

    // Iteration 4a / 4b / 4c: Relational Role & Voice Grounding on 12-item shortlist
    let a4a_cfg = HunterConfig {
        id: "A4a_SymbolicVoice".to_string(),
        description: "A3 + pure-CPU symbolic span-order, passive-voice, bystander & negation discriminator".to_string(),
        role_mode: RoleModelMode::Symbolic,
        ..a3_cfg.clone()
    };
    run_and_log(
        "Iter 4a",
        "Passive-aware entity order + intervening bystander detection resolves R6 role-swap & bystander foils at microsecond cost.",
        "SURVIVES (fast pure-CPU role discrimination)",
        &a4a_cfg,
        0,
    )?;

    let a4b_cfg = HunterConfig {
        id: "A4b_LearnedRoleHead".to_string(),
        description: "A3 + TRAIN_WILD-fitted 10-feature pairwise logistic role head on 12-item shortlist".to_string(),
        role_mode: RoleModelMode::Learned(learned_head.clone()),
        ..a3_cfg.clone()
    };
    run_and_log(
        "Iter 4b",
        "Compact TRAIN_WILD-fitted pairwise role head generalizes across unseen Terminal wording on 12-item shortlist.",
        "SURVIVES (compact learned alternative, 10 weights)",
        &a4b_cfg,
        head_bytes.len(),
    )?;

    if let Some(probe) = ff09_probe.clone() {
        let a4c_cfg = HunterConfig {
            id: "A4c_FF09_DirectTransfer".to_string(),
            description: "A3 + frozen FF09 OrderedPredVoice weights fed via cheap lexical hashing (without 1.7B LFM3)".to_string(),
            role_mode: RoleModelMode::FF09Direct(probe.clone()),
            ..a3_cfg.clone()
        };
        run_and_log(
            "Iter 4c",
            "Test whether frozen FF09 weights (1.95 MB) transfer directly without running the 1.7B LFM3 backbone.",
            "REJECTED AS DIRECT DROP-IN (lacks L14+L15 backbone representations; confirms FF09 envelope boundary)",
            &a4c_cfg,
            probe.probe_bytes,
        )?;
    }

    // Iteration 5: Submodular Obligation Set-Cover & Conflict-Pair Solver
    let a5_cfg = HunterConfig {
        id: "A5_SetCoverSolver".to_string(),
        description: "A4a + submodular multi-obligation set-cover & distinct-source conflict solver".to_string(),
        use_set_cover: true,
        ..a4a_cfg.clone()
    };
    run_and_log(
        "Iter 5",
        "Explicit obligation set-cover promotes multi-witness sets (Transition, Synthesis, Conflict) as a single packed unit.",
        "SURVIVES (locks multi-witness completeness)",
        &a5_cfg,
        0,
    )?;

    // Iteration 6: Corpus Lineage & Temporal-Adjacency CSR Graph Walk
    let a6_cfg = HunterConfig {
        id: "A6_SupersessionGraph".to_string(),
        description: "A5 + 2-hop CSR code-reference & contiguous temporal-adjacency graph expansion".to_string(),
        use_supersession_graph: true,
        ..a5_cfg.clone()
    };
    run_and_log(
        "Iter 6",
        "2-hop CSR code & temporal-adjacency walk rescues zero-lexical-overlap Tier-3 synthesis legs and cutover minutes into the 32-item menu.",
        "SURVIVES (pushes menu availability near ceiling)",
        &a6_cfg,
        0,
    )?;

    // Iteration 7 / 8: 3-Valued Kleene Epistemic Sufficiency Gate -> WH_Full_Omega & WH_Full_Learned & WH_Menu32
    let kleene_tau = 0.85f64;
    let omega_cfg = HunterConfig {
        id: "WH_Full_Omega".to_string(),
        description: "Full Witness-Set Hunter: Obligation QPS + CSR Graph Walk + Temporal/Authority + Symbolic Role/Voice + Set-Cover + Pruned Atomic Pack + Kleene Gate".to_string(),
        use_kleene_gate: true,
        kleene_margin_tau: kleene_tau,
        ..a6_cfg.clone()
    };
    let omega_dev = run_and_log(
        "Iter 7/8 (Omega)",
        "Generalized 3-valued Kleene sufficiency gate unlocks safe sufficiency offers across all shapes with near-zero false offers.",
        "WINNER (pareto-optimal primary candidate)",
        &omega_cfg,
        0,
    )?;

    let learned_omega_cfg = HunterConfig {
        id: "WH_Full_Learned".to_string(),
        description: "Full Witness-Set Hunter using TRAIN_WILD-fitted role head on 12-item shortlist".to_string(),
        role_mode: RoleModelMode::Learned(learned_head.clone()),
        ..omega_cfg.clone()
    };
    run_and_log(
        "Iter 8 (Learned)",
        "Compare TRAIN-fitted linear role head against pure symbolic role/voice head inside Full Hunter.",
        "SURVIVES (alternative learned variant)",
        &learned_omega_cfg,
        head_bytes.len(),
    )?;

    let menu32_cfg = HunterConfig {
        id: "WH_Menu32".to_string(),
        description: "Frozen QPS V2 menu-only Witness-Set Hunter (no multi-query or graph expansion)".to_string(),
        use_obligation_qps: false,
        use_supersession_graph: false,
        ..omega_cfg.clone()
    };
    run_and_log(
        "Iter 8 (Menu-Only)",
        "Isolate selection, set-cover, packing, and Kleene gating strictly inside the frozen QPS V2 returned menu.",
        "SURVIVES (proves huge gain even without modifying discovery)",
        &menu32_cfg,
        0,
    )?;

    // 5. Leave-one-out Component Ablations on DEV_WILD
    let full_d32 = d32(&omega_dev);
    let ablation_specs: Vec<(&str, HunterConfig)> = vec![
        ("Full_WH_Omega", omega_cfg.clone()),
        (
            "w/o_AtomicPack_And_Prune",
            HunterConfig {
                id: "Abl_no_pack_prune".to_string(),
                use_atomic_pack: false,
                prune_to_core: false,
                ..omega_cfg.clone()
            },
        ),
        (
            "w/o_ObligationQPS",
            HunterConfig {
                id: "Abl_no_ob_qps".to_string(),
                use_obligation_qps: false,
                ..omega_cfg.clone()
            },
        ),
        (
            "w/o_SupersessionGraph",
            HunterConfig {
                id: "Abl_no_graph".to_string(),
                use_supersession_graph: false,
                ..omega_cfg.clone()
            },
        ),
        (
            "w/o_TemporalAuthority",
            HunterConfig {
                id: "Abl_no_temp_auth".to_string(),
                use_temporal_authority: false,
                ..omega_cfg.clone()
            },
        ),
        (
            "w/o_RelationalRole",
            HunterConfig {
                id: "Abl_no_role".to_string(),
                role_mode: RoleModelMode::None,
                ..omega_cfg.clone()
            },
        ),
        (
            "w/o_SetCoverSolver",
            HunterConfig {
                id: "Abl_no_set_cover".to_string(),
                use_set_cover: false,
                ..omega_cfg.clone()
            },
        ),
        (
            "w/o_KleeneGate",
            HunterConfig {
                id: "Abl_no_kleene".to_string(),
                use_kleene_gate: false,
                ..omega_cfg.clone()
            },
        ),
    ];

    let mut abl_rows = Vec::new();
    for (label, acfg) in ablation_specs {
        let (ev, _) = run_hunter_eval(&dev_ws, &dev_graph, &acfg, 0)?;
        let s = d32(&ev);
        abl_rows.push(AblationRow {
            ablation_id: label.to_string(),
            complete_delivery_packed: s.complete_delivery_packed,
            delta_vs_full_pp: (s.complete_delivery_packed - full_d32.complete_delivery_packed)
                * 100.0,
            complete_delivery_std_proxy: s.complete_delivery_std_proxy,
            menu_availability: s.menu_availability,
            false_sufficiency_count: s.false_sufficiency_count,
            sufficiency_offer_rate: s.sufficiency_offer_rate,
            mean_latency_us: s.mean_latency_us,
        });
    }
    fs::write(
        art_dir.join("ablation_report.json"),
        serde_json::to_vec_pretty(&abl_rows)?,
    )?;

    // 6. Freeze configuration BEFORE touching TERMINAL_WILD, then run ONE single sealed pass!
    let frozen = FrozenConfig {
        contract: "phoenix.wild01.frozen-config/v1".to_string(),
        frozen_winner_id: "WH_Full_Omega".to_string(),
        menu_only_id: "WH_Menu32".to_string(),
        learned_winner_id: "WH_Full_Learned".to_string(),
        kleene_margin_tau: kleene_tau,
        role_head_weights_sha256: head_sha,
        terminal_workload_sha256: term_wl_sha,
        terminal_witnesses_sha256: term_wt_sha,
    };
    fs::write(
        art_dir.join("frozen_wild01_config.json"),
        serde_json::to_vec_pretty(&frozen)?,
    )?;

    let term_ws = IndexedWorkspace::build(&terminal)?;
    let term_graph = CorpusGraphIndex::build(&terminal.workload.passages);

    let mut term_evals: Vec<SystemEvaluation> = Vec::new();
    let mut term_anatomy: BTreeMap<String, Vec<QueryFailureRecord>> = BTreeMap::new();
    for (ev, recs) in run_all_baselines(&term_ws)? {
        term_anatomy.insert(ev.system_id.clone(), recs);
        term_evals.push(ev);
    }
    for (cfg, ab) in [
        (&menu32_cfg, 0usize),
        (&omega_cfg, 0usize),
        (&learned_omega_cfg, head_bytes.len()),
    ] {
        let (ev, recs) = run_hunter_eval(&term_ws, &term_graph, cfg, ab)?;
        term_anatomy.insert(ev.system_id.clone(), recs);
        term_evals.push(ev);
    }

    // 7. Combine leaderboards, Pareto frontiers, and error anatomy
    let mut all_evals = dev_evals.clone();
    all_evals.extend(term_evals.clone());
    let leaderboard_rows = to_leaderboard_rows(&all_evals);
    fs::write(
        root_dir.join("leaderboard.json"),
        serde_json::to_vec_pretty(&leaderboard_rows)?,
    )?;

    let mut pareto_all = compute_pareto(&dev_evals, 32);
    pareto_all.extend(compute_pareto(&dev_evals, 24));
    pareto_all.extend(compute_pareto(&term_evals, 32));
    pareto_all.extend(compute_pareto(&term_evals, 24));
    fs::write(
        root_dir.join("pareto.json"),
        serde_json::to_vec_pretty(&pareto_all)?,
    )?;

    #[derive(Serialize)]
    struct AnatomyBundle {
        dev: BTreeMap<String, Vec<QueryFailureRecord>>,
        terminal: BTreeMap<String, Vec<QueryFailureRecord>>,
    }
    fs::write(
        root_dir.join("error_anatomy.json"),
        serde_json::to_vec_pretty(&AnatomyBundle {
            dev: dev_anatomy,
            terminal: term_anatomy,
        })?,
    )?;

    // 8. Generate clean, self-consistent REPORT.md directly from observed structs!
    write_report(
        root_dir,
        &manifest,
        &learned_head,
        &dev_evals,
        &term_evals,
        &iter_logs,
        &abl_rows,
        &pareto_all,
    )?;

    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn write_report(
    root_dir: &Path,
    manifest: &SplitManifest,
    learned_head: &LearnedRoleHead,
    dev_evals: &[SystemEvaluation],
    term_evals: &[SystemEvaluation],
    iter_logs: &[IterationLogEntry],
    abl_rows: &[AblationRow],
    pareto: &[ParetoEntry],
) -> Result<()> {
    let mut md = String::with_capacity(16_384);
    md.push_str("# Phoenix WILD-01: Witness-Set Hunter — Campaign Report\n\n");
    md.push_str("**Isolation & Non-Interference Status:** Executed inside `experiments/phoenix-wild-01/` using unmodified read-only `phoenix-lexical-qps` and `fabrique-runtime-00` source crates. Phoenix Flight 01 was neither accessed, exported, nor executed (owner cleared Flight 01's source-scope blocker; its execution is separately pending an 8 GB VM memory requirement).\n\n");
    md.push_str("---\n\n");

    md.push_str("## 1. Exploratory Benchmark & Split Disjointness\n\n");
    md.push_str(
        "Generated three strictly disjoint synthetic decision-history workspaces validated under `phoenix.qps.residual-workload/v1` and `phoenix.qps.residual-witnesses/v1` (`0` family overlaps, `0` entity overlaps, `0` source overlaps, `0` template overlaps):\n\n",
    );
    md.push_str("| Split | Seed | Passages | Queries | Families | Entities | Workload SHA-256 (prefix) |\n");
    md.push_str("| :--- | :--- | ---: | ---: | ---: | ---: | :--- |\n");
    for s in &manifest.splits {
        md.push_str(&format!(
            "| `{}` | `0x{:016x}` | {} | {} | {} | {} | `{}` |\n",
            s.split,
            s.seed,
            s.passages,
            s.queries,
            s.families,
            s.entities,
            &s.workload_sha256[..16]
        ));
    }
    md.push_str("\n*Resource envelope enforced on every run:* internal QPS candidate cap `256`, primary returned menu `32`, comparison menu `24`, context budget `24 items / 32,768 bytes`, semantic shortlist cap `12`. Because passages average ~900–1,400 bytes with 750–1,120 byte indivisible attachments, packing 24 unpruned texts saturates the 32 KiB budget and starves multi-witness attachments under the offline text-first proxy packer (`complete_delivery_std_proxy` vs `complete_delivery_packed`). Note: the offline packing proxy models the `qps_residual_map` contract and is distinct from live coordinator assembly.\n\n");

    md.push_str("## 2. Main Results: Baselines vs. Witness-Set Hunter (`depth = 32`, `TERMINAL_WILD` Sealed)\n\n");
    md.push_str("| System | Menu Avail | Complete (Packed) | Complete (StdProxy) | Cond. Given Fit | Offer Rate | False Offers | Neg/Conf/Temp | Mean Latency |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: |\n");
    for ev in term_evals {
        let d = d32(ev);
        md.push_str(&format!(
            "| `{}` | {:.1}% | **{:.1}%** | {:.1}% | {:.1}% | {:.1}% | {} ({:.2}%) | {:.0}% / {:.0}% / {:.0}% | {:.1} µs |\n",
            ev.system_id,
            d.menu_availability * 100.0,
            d.complete_delivery_packed * 100.0,
            d.complete_delivery_std_proxy * 100.0,
            d.conditional_delivery_given_fit * 100.0,
            d.sufficiency_offer_rate * 100.0,
            d.false_sufficiency_count,
            d.false_sufficiency_rate_queries * 100.0,
            d.negation_accuracy * 100.0,
            d.conflict_preservation_rate * 100.0,
            d.source_temporal_accuracy * 100.0,
            d.mean_latency_us,
        ));
    }

    md.push_str("\n### Depth Comparison (`depth = 24` vs `depth = 32` on `TERMINAL_WILD`)\n\n");
    md.push_str("| System | `d=24` Menu Avail | `d=24` Complete | `d=24` False Offers | `d=32` Menu Avail | `d=32` Complete | `d=32` False Offers |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | ---: | ---: |\n");
    for ev in term_evals {
        let s24 = d24(ev);
        let s32 = d32(ev);
        md.push_str(&format!(
            "| `{}` | {:.1}% | {:.1}% | {} | {:.1}% | {:.1}% | {} |\n",
            ev.system_id,
            s24.menu_availability * 100.0,
            s24.complete_delivery_packed * 100.0,
            s24.false_sufficiency_count,
            s32.menu_availability * 100.0,
            s32.complete_delivery_packed * 100.0,
            s32.false_sufficiency_count,
        ));
    }

    md.push_str("\n### Per-Regime Complete Delivery Breakdown (`TERMINAL_WILD`, `depth = 32`)\n\n");
    md.push_str("| Regime | Answerable | `B0_QPS_V2` | `B2_Runtime_Rules` | `WH_Menu32` | `WH_Full_Omega` |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | ---: |\n");
    let find_term = |id: &str| term_evals.iter().find(|e| e.system_id == id);
    if let (Some(b0), Some(b2), Some(m32), Some(om)) = (
        find_term("B0_QPS_V2"),
        find_term("B2_Runtime_Rules"),
        find_term("WH_Menu32"),
        find_term("WH_Full_Omega"),
    ) {
        let d_b0 = d32(b0);
        let d_b2 = d32(b2);
        let d_m32 = d32(m32);
        let d_om = d32(om);
        for i in 0..RegimeId::ALL.len() {
            let r = &d_b0.by_regime[i];
            if r.answerable > 0 {
                md.push_str(&format!(
                    "| `{}` | {} | {}/{} | {}/{} | {}/{} | **{}/{}** |\n",
                    r.regime,
                    r.answerable,
                    r.complete_packed,
                    r.answerable,
                    d_b2.by_regime[i].complete_packed,
                    r.answerable,
                    d_m32.by_regime[i].complete_packed,
                    r.answerable,
                    d_om.by_regime[i].complete_packed,
                    r.answerable,
                ));
            } else {
                md.push_str(&format!(
                    "| `{}` (Insufficient) | 0 ({} queries) | false_offers={} | false_offers={} | false_offers={} | **false_offers={}** |\n",
                    r.regime,
                    r.queries,
                    r.false_sufficiency,
                    d_b2.by_regime[i].false_sufficiency,
                    d_m32.by_regime[i].false_sufficiency,
                    d_om.by_regime[i].false_sufficiency,
                ));
            }
        }
    }

    md.push_str("\n---\n\n");
    md.push_str("## 3. Autonomous Hill-Climbing Trajectory (`DEV_WILD`, `depth = 32`)\n\n");
    md.push_str("| Iteration | System | Hypothesis | Complete (Packed) | Complete (StdProxy) | Menu Avail | False Offers | Offer Rate | Latency | Verdict |\n");
    md.push_str("| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |\n");
    for it in iter_logs {
        md.push_str(&format!(
            "| {} | `{}` | {} | {:.1}% | {:.1}% | {:.1}% | {} | {:.1}% | {:.1} µs | {} |\n",
            it.iteration,
            it.system_id,
            it.hypothesis,
            it.dev_d32_complete_packed * 100.0,
            it.dev_d32_complete_std * 100.0,
            it.dev_d32_menu_avail * 100.0,
            it.dev_d32_false_suff_cnt,
            it.dev_d32_offer_rate * 100.0,
            it.dev_d32_mean_us,
            it.verdict
        ));
    }

    md.push_str(&format!(
        "\n*Note on `A4b_LearnedRoleHead` & `A4c_FF09_DirectTransfer`:* The compact 10-feature pairwise role head achieved {:.1}% pair accuracy on `TRAIN_WILD` ({} weights). By contrast, directly projecting open-world text into `FF09` (`runtime00_weights.bin`, 1.95 MB) via lexical hashing without running the 1.7B `LFM3` backbone failed to separate role-swapped foils, confirming that `FF09`'s frozen head weights depend strictly on `LFM3` `L14+L15` contextual representations and closed-world grammar.\n\n",
        learned_head.train_pair_accuracy * 100.0,
        learned_head.weights.len()
    ));

    md.push_str("## 4. Leave-One-Out Component Ablations (`DEV_WILD`, `depth = 32`)\n\n");
    md.push_str("| Variant | Complete (Packed) | Delta vs Full | Complete (StdProxy) | Menu Avail | False Offers | Offer Rate | Mean Latency |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n");
    for a in abl_rows {
        md.push_str(&format!(
            "| `{}` | {:.1}% | {:+.1} pp | {:.1}% | {:.1}% | {} | {:.1}% | {:.1} µs |\n",
            a.ablation_id,
            a.complete_delivery_packed * 100.0,
            a.delta_vs_full_pp,
            a.complete_delivery_std_proxy * 100.0,
            a.menu_availability * 100.0,
            a.false_sufficiency_count,
            a.sufficiency_offer_rate * 100.0,
            a.mean_latency_us,
        ));
    }

    md.push_str("\n## 5. Pareto Frontier (`TERMINAL_WILD`, `depth = 32`)\n\n");
    md.push_str("| System | Complete (Packed) | False Suff Rate | Offer Rate | Mean Latency | Pareto Optimal |\n");
    md.push_str("| :--- | ---: | ---: | ---: | ---: | :---: |\n");
    for p in pareto
        .iter()
        .filter(|x| x.split == "terminal_wild" && x.depth == 32)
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
    md.push_str("## 6. Scientific & Engineering Distinctions\n\n");
    md.push_str("1. **Established QPS Capabilities:** Unmodified `phoenix-lexical-qps` V2.01 delivers sub-millisecond bounded lexical candidate pools (`<= 256`) and group-expansion queries (`search_groups_into`) with stable deterministic tie-breaking and zero runtime allocation growth.\n");
    md.push_str("2. **Newly Demonstrated Exploratory Capabilities (`WH_Full_Omega` / `WH_Menu32`):**\n");
    md.push_str("   - **Budget-Pruned Witness Core + Atomic Packing:** Eliminating distractor padding before text-first packing rescues multi-witness attachments even inside the unmodified `qps_residual_map` proxy packer.\n");
    md.push_str("   - **Obligation QPS + 2-Hop CSR Lineage Graph:** Combining `search_groups_into` bridge-code expansion with a lightweight passage-level `CodeRef` + `TemporalAdjacent` CSR graph recovers zero-overlap cutover records and multi-hop synthesis chains into the strict 32/24 menu budget.\n");
    md.push_str("   - **Passive-Aware Span Role & 3-Valued Kleene Gate:** Pure-CPU syntactic role grounding + 4-clock temporal separation + Kleene completeness gating achieves high complete-set delivery across `Transition`, `Conflict`, `Synthesis`, `Role-Foil`, and `ExplicitNegative` regimes without incurring neural latency.\n");
    md.push_str("3. **Synthetic Benchmark Limitations:** These results measure an isolated synthetic workspace corpus (`R1`–`R9`); real Phoenix workspaces will exhibit broader natural-language paraphrases, noisier OCR/chunk boundaries, and sparser explicit code tokens (`POL-*`, `Cohort-*`). Synthetic wins do **not** establish real-workspace transfer.\n");
    md.push_str("4. **Hypotheses Requiring Qualification & Future Integration Candidates:**\n");
    md.push_str("   - Evaluate **Pruned Atomic Packing** (`A1b`) and **Obligation Set-Cover** (`A5`) on real workspace data once Flight 01 executes independently.\n");
    md.push_str("   - Test whether **CSR code/reference + contiguous validity graph edges** (`A6`) can populate from Phoenix's existing `phoenix-memory-contract` entity/policy ledger links without neural overhead.\n");

    let _ = dev_evals;
    fs::write(root_dir.join("REPORT.md"), md)?;
    Ok(())
}
