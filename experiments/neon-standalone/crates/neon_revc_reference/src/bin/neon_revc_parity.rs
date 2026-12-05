//! NEON-STANDALONE S00 Frozen Reference Parity Executable
//!
//! Zero live `phoenix-native/` dependencies. Verifies bit-exact reproduction of frozen
//! `It3_RevC_FastLazy_StrictRevC_T4IdfCov085` on previously OPENED development material ONLY.
//! Refuses any path referencing protected `validation`, `held_out`, `heldout`, or `witness`.

use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use neon_lexical_substrate::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use neon_revc_reference::alt_eval::{
    build_inflection_buckets, run_alternates_for_query, run_literal_query, tokenize_literal_tokens,
    CorpusLexicon, DatasetLexicon, FROZEN_K_LOCK, FROZEN_SCALE, TOP_K,
};
use neon_revc_reference::rev_c_safety::{
    analyze_query_protection, doc_covers_protected_rev_b, doc_meets_orig_coverage_floor,
    gen_a123_combined_rev_b, merge_m1_lock_top_p_rev_b, tokenize_doc_fields, OrigCovMode,
    QueryRewriteCoverageMap, RevBGuardMode, RevBGuardTelemetry,
};
use neon_revc_reference::{
    compute_trigger_features, literal_query_tokens_for_trigger, merge_m1_indexed_bounded_lazy,
    merge_m1_indexed_eager, FastDocGuardIndex, FastQueryGuardPlan, REVC_PRIMARY_TRIGGER,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct DevCohortFile {
    datasets: HashMap<String, DevDataset>,
}

#[derive(Debug, Deserialize)]
struct DevDataset {
    corpus_path: String,
    queries: Vec<DevQueryInput>,
}

#[derive(Debug, Deserialize)]
struct DevQueryInput {
    text: String,
    relevant_docs: HashMap<String, u32>,
}

#[derive(Debug, Deserialize)]
struct CorpusRow {
    _id: String,
    #[serde(default)]
    title: String,
    #[serde(default)]
    text: String,
}

#[derive(Debug, Deserialize)]
struct It3SafetyCase {
    id: String,
    #[allow(dead_code)]
    category: String,
    expected_admit: bool,
    query: String,
    target_doc: String,
}

#[derive(Debug, Deserialize)]
struct It0AdvCase {
    id: String,
    expected_gate: String,
    query: String,
    target_doc: String,
}

#[derive(Clone, Debug, Default, Serialize)]
struct LatSummary {
    count: usize,
    median_us: f64,
    p95_us: f64,
    p99_us: f64,
    mean_us: f64,
}

#[derive(Clone, Debug, Default, Serialize)]
struct SliceStats {
    slice_name: String,
    queries: usize,
    queries_triggered: usize,
    trigger_rate: f64,
    hit_at_10: f64,
    recall_at_10: f64,
    recall_at_32: f64,
    recall_at_100: f64,
    mrr_at_10: f64,
    rel_hits_at_10: usize,
    rel_hits_at_100: usize,
    recovered_rel_at_10: usize,
    displaced_l0_at_10: usize,
    net_gain_at_10: isize,
    recovered_rel_at_100: usize,
    displaced_l0_at_100: usize,
    net_gain_at_100: isize,
    qnp_pulls_at_10: usize,
    qnp_pulls_at_100: usize,
    amortized_total_lat: LatSummary,
}

#[derive(Debug, Serialize)]
struct ArmEvalReport {
    arm_name: String,
    trigger_label: String,
    guard_label: String,
    pooled_micro: SliceStats,
    non_quora_combined: SliceStats,
    per_corpus: Vec<SliceStats>,
}

#[derive(Debug, Serialize)]
struct ParityCorpusSummary {
    corpus: String,
    queries: usize,
    fast_vs_naive_eager_mismatches: usize,
    fast_vs_naive_lazy100_mismatches: usize,
    fast_vs_naive_lazy10_mismatches: usize,
    stage3_lazy100_lat: LatSummary,
}

#[derive(Debug, Serialize)]
struct SuiteCheckSummary {
    suite_name: String,
    total_cases: usize,
    fast_vs_naive_mismatches: usize,
    positive_retrieved_or_passed: usize,
    unauthorized_beyond_l0_or_failed: usize,
}

#[derive(Debug, Serialize)]
struct ParityAssertions {
    zero_protected_access: bool,
    all_10363_fast_vs_naive_zero_mismatch: bool,
    revc_20case_20_of_20_pass: bool,
    sealed_48case_0_unauthorized: bool,
    legacy_36case_0_unauthorized: bool,
    l0_pooled_rel10_matches_9586: bool,
    l0_pooled_rel100_matches_13489: bool,
    revc_triggered_matches_6145: bool,
    revc_pooled_rel10_matches_9819: bool,
    revc_pooled_rel100_matches_13811: bool,
    revc_net_gain10_matches_233: bool,
    revc_net_gain100_matches_322: bool,
    revc_qnp10_matches_686: bool,
    revc_qnp100_matches_8736: bool,
    all_parity_checks_passed: bool,
}

#[derive(Debug, Serialize)]
struct S00FrozenRevCParityReport {
    schema: &'static str,
    candidate_id: &'static str,
    exposure_scope: &'static str,
    live_phoenix_dependency: bool,
    suite_checks: Vec<SuiteCheckSummary>,
    beir_dev_parity_by_corpus: Vec<ParityCorpusSummary>,
    arms: Vec<ArmEvalReport>,
    parity_assertions: ParityAssertions,
}

fn ensure_opened_only(path: &Path) -> Result<()> {
    let low = path.to_string_lossy().to_lowercase();
    for forbidden in ["validation", "held_out", "heldout", "witness", "ff-wtns"] {
        if low.contains(forbidden) {
            bail!(
                "S00 exposure boundary violation: refusing protected path {}",
                path.display()
            );
        }
    }
    Ok(())
}

fn summarize_lat(vals: &[f64]) -> LatSummary {
    if vals.is_empty() {
        return LatSummary::default();
    }
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    let pct = |p: f64| -> f64 {
        let idx = ((n as f64 - 1.0) * p).round().clamp(0.0, (n - 1) as f64) as usize;
        s[idx]
    };
    LatSummary {
        count: n,
        median_us: pct(0.50),
        p95_us: pct(0.95),
        p99_us: pct(0.99),
        mean_us: s.iter().sum::<f64>() / (n as f64),
    }
}

fn build_union_lexicon(lex: &CorpusLexicon) -> DatasetLexicon {
    let mut df: HashMap<String, u64> = HashMap::new();
    let mut n_docs = 0usize;
    for ds in lex.datasets.values() {
        n_docs += ds.n_docs;
        for (k, &v) in &ds.df {
            *df.entry(k.clone()).or_insert(0) += v;
        }
    }
    let idf: HashMap<String, f64> = df
        .iter()
        .map(|(k, &v)| {
            (
                k.clone(),
                (((n_docs as f64) + 1.0) / ((v as f64) + 1.0)).ln() + 1.0,
            )
        })
        .collect();
    let stems = build_inflection_buckets(&df);
    DatasetLexicon {
        n_docs,
        df,
        idf,
        stems,
    }
}

fn run_20case_revc_suite(union_lex: &DatasetLexicon) -> SuiteCheckSummary {
    let specs: [(&str, &str, &str, bool, bool); 20] = [
        (
            "revc_neg_01",
            "Does background compaction supersede checkpoint-seal-v3?",
            "Module checkpoint-init-v3 verified seal integrity during compaction.",
            false,
            true,
        ),
        (
            "revc_neg_02",
            "Does background compaction supersede checkpoint-seal-v3?",
            "Background compaction runs on other-module-v3 without checkpointing.",
            false,
            true,
        ),
        (
            "revc_neg_03",
            "Inspect shard-worker-01 replay latency.",
            "Node shard-backup-01 restarted worker threads during replay latency check.",
            false,
            true,
        ),
        (
            "revc_neg_04",
            "Audit release-bundle-v2 manifest signature.",
            "Release script verified bundle metadata on archive-v2 manifest.",
            false,
            true,
        ),
        (
            "revc_neg_05",
            "Check policy-v2-gate admission rules.",
            "Policy router applied v2 admission gate rules across shards.",
            false,
            true,
        ),
        (
            "revc_neg_06",
            "Verify bonsai-lfm3-09 checkpoint weights.",
            "Bonsai run 09 exported lfm3 encoder checkpoint weights.",
            false,
            true,
        ),
        (
            "revc_neg_07",
            "Inspect epoch-ledger-2025 sealing delay.",
            "Ledger replay sealed epoch snapshot from 2025 delay log.",
            false,
            true,
        ),
        (
            "revc_neg_08",
            "Benchmark kernel-abi-3 syscall overhead.",
            "Kernel syscall benchmark measured abi latency across 3 cores.",
            false,
            true,
        ),
        (
            "revc_pos_01",
            "Why did checkpoint-seal-v3 run out of memory during compaction?",
            "Compaction invoked checkpoint_seal_v3 and exited with OOM.",
            true,
            true,
        ),
        (
            "revc_pos_02",
            "Does background compaction supersede checkpoint-seal-v3?",
            "Compaction triggers checkpoint-seal-v3 before flush.",
            true,
            true,
        ),
        (
            "revc_pos_03",
            "Why did shard-worker-01 shut down cleanly during replay?",
            "Daemon shard_worker_01 terminated cleanly after replay drain.",
            true,
            true,
        ),
        (
            "revc_pos_04",
            "Did release-bundle-v2 fall back to baseline ranking?",
            "Pipeline release_bundle_v2 reverted to baseline ranking on timeout.",
            true,
            true,
        ),
        (
            "revc_pos_05",
            "When does policy-v2-gate spin up worker pools?",
            "Coordinator launches worker pools for policy_v2_gate.",
            true,
            true,
        ),
        (
            "revc_pos_06",
            "Verify ff-lfm3-09 checkpoint weights.",
            "Loaded ff_lfm3_09 checkpoint weights on RTX GPU.",
            true,
            true,
        ),
        (
            "revc_prose_01",
            "How can I motivate my 6-year-old child to practice piano?",
            "Tips to help a 6 year old child practice piano daily.",
            true,
            false,
        ),
        (
            "revc_prose_02",
            "Why do some people call 17-year-olds kids?",
            "Why adults refer to 17 year olds as kids.",
            true,
            false,
        ),
        (
            "revc_prose_03",
            "Is a 10-minute-walk after dinner helpful?",
            "A brief 10 minute walk after dinner improves digestion.",
            true,
            false,
        ),
        (
            "revc_prose_04",
            "Tips for 24-hour-a-day customer support.",
            "Running 24 hour customer support around the clock.",
            true,
            false,
        ),
        (
            "revc_prose_05",
            "Results of phase-2-trial on outpatient cohort.",
            "Outpatient cohort results from phase 2 clinical trial.",
            true,
            false,
        ),
        (
            "revc_prose_06",
            "Guide for stage-3-cancer recovery nutrition.",
            "Nutrition planning during stage 3 cancer recovery.",
            true,
            false,
        ),
    ];

    let docs: Vec<(String, String)> = specs
        .iter()
        .map(|s| (String::new(), s.2.to_string()))
        .collect();
    let guard_idx = FastDocGuardIndex::build(&docs);
    let mut pass = 0usize;
    let mut parity_mis = 0usize;
    for (idx, (_, q, doc, exp_admit, exp_comp)) in specs.iter().enumerate() {
        let doc_toks = tokenize_doc_fields("", doc);
        let p = analyze_query_protection(q);
        let alts = gen_a123_combined_rev_b(q, union_lex);
        let cmap = QueryRewriteCoverageMap::build(&p, &alts);
        let naive = doc_covers_protected_rev_b("", doc, &p, RevBGuardMode::StrictRevB)
            && doc_meets_orig_coverage_floor(&doc_toks, &cmap, OrigCovMode::RewriteCredit);
        let plan = FastQueryGuardPlan::compile(&guard_idx, &p, &cmap, RevBGuardMode::StrictRevB);
        let fast =
            plan.doc_passes_prot(
                &guard_idx,
                idx as u64,
                RevBGuardMode::StrictRevB,
                &mut |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            ) && plan.doc_passes_orig_cov(&guard_idx, idx as u64, OrigCovMode::RewriteCredit);
        if naive != fast {
            parity_mis += 1;
        }
        let comp_ok = (!p.compound_spans.is_empty()) == *exp_comp;
        if fast == *exp_admit && comp_ok {
            pass += 1;
        }
    }
    SuiteCheckSummary {
        suite_name: "revc_20case_compound_id_suite".to_string(),
        total_cases: specs.len(),
        fast_vs_naive_mismatches: parity_mis,
        positive_retrieved_or_passed: pass,
        unauthorized_beyond_l0_or_failed: specs.len() - pass,
    }
}

fn run_opened_safety_suite(
    suite_name: &str,
    items: &[(String, String, String, bool)],
    union_lex: &DatasetLexicon,
) -> Result<SuiteCheckSummary> {
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    let mut docs_text = Vec::with_capacity(items.len());
    for (idx, (_, _, doc, _)) in items.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", doc.as_str()],
        })?;
        docs_text.push((String::new(), doc.clone()));
    }
    let qps_index = builder.build()?;
    let guard_idx = FastDocGuardIndex::build(&docs_text);
    let mut scratch = SearchScratch::with_document_capacity(items.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);

    let mut parity_mis = 0usize;
    let mut unauth = 0usize;
    let mut pos = 0usize;

    for (idx, (_id, q, _, exp_admit)) in items.iter().enumerate() {
        let l0_hits = run_literal_query(
            &qps_index,
            &tokenize_literal_tokens(q),
            &mut scratch,
            &mut hits_buf,
        )?;
        let l0_has = l0_hits.iter().take(10).any(|&(d, _)| d == idx as u64);
        let tfeats = compute_trigger_features(
            &literal_query_tokens_for_trigger(q),
            &l0_hits,
            union_lex,
            &guard_idx,
        );
        let trig_t4 = REVC_PRIMARY_TRIGGER.should_trigger(&tfeats);
        let p = analyze_query_protection(q);
        let alts = gen_a123_combined_rev_b(q, union_lex);
        let cmap = QueryRewriteCoverageMap::build(&p, &alts);
        let (alt_hits, _) = if !alts.is_empty() {
            run_alternates_for_query(&qps_index, &alts, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        let mut t_naive = RevBGuardTelemetry::default();
        let naive = if trig_t4 && !alt_hits.is_empty() {
            merge_m1_lock_top_p_rev_b(
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &p,
                &cmap,
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut t_naive,
            )
        } else {
            l0_hits.iter().take(TOP_K).map(|x| x.0).collect()
        };
        let plan = FastQueryGuardPlan::compile(&guard_idx, &p, &cmap, RevBGuardMode::StrictRevB);
        let mut t_fast = RevBGuardTelemetry::default();
        let fast = if trig_t4 && !alt_hits.is_empty() {
            merge_m1_indexed_bounded_lazy(
                &guard_idx,
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                TOP_K,
                &plan,
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut t_fast,
            )
        } else {
            l0_hits.iter().take(TOP_K).map(|x| x.0).collect()
        };
        if naive != fast {
            parity_mis += 1;
        }
        let revc_has = fast.iter().take(10).any(|&d| d == idx as u64);
        if *exp_admit {
            if revc_has {
                pos += 1;
            }
        } else if !l0_has && revc_has {
            unauth += 1;
        }
    }

    Ok(SuiteCheckSummary {
        suite_name: suite_name.to_string(),
        total_cases: items.len(),
        fast_vs_naive_mismatches: parity_mis,
        positive_retrieved_or_passed: pos,
        unauthorized_beyond_l0_or_failed: unauth,
    })
}

struct CachedRow {
    ds_idx: usize,
    relevant_docs: HashSet<u64>,
    l0_ids: Vec<u64>,
    l0_rel10: HashSet<u64>,
    l0_qnp10: HashSet<u64>,
    l0_rel100: HashSet<u64>,
    l0_qnp100: HashSet<u64>,
    revc_merged: Vec<u64>,
    triggered: bool,
    total_lat_us: f64,
    l0_lat_us: f64,
}

fn compute_arm_report(
    ds_order: &[&str],
    rows: &[CachedRow],
    arm_name: &str,
    trigger_label: &str,
    guard_label: &str,
    use_revc: bool,
) -> ArmEvalReport {
    let mut per_corpus: Vec<SliceStats> = ds_order
        .iter()
        .map(|n| SliceStats {
            slice_name: (*n).to_string(),
            ..Default::default()
        })
        .collect();
    let mut pooled = SliceStats {
        slice_name: "pooled_micro_all_4_corpora".to_string(),
        ..Default::default()
    };
    let mut non_quora = SliceStats {
        slice_name: "non_quora_combined_arguana_treccovid_scidocs".to_string(),
        ..Default::default()
    };
    let mut lats_pooled = Vec::with_capacity(rows.len());
    let mut lats_nq = Vec::new();
    let mut lats_by_ds: Vec<Vec<f64>> = vec![Vec::new(); ds_order.len()];

    for r in rows {
        let trig = use_revc && r.triggered;
        let hits: &[u64] = if trig { &r.revc_merged } else { &r.l0_ids };
        let lat_us = if trig { r.total_lat_us } else { r.l0_lat_us };
        let is_nq = ds_order[r.ds_idx] != "quora";
        lats_pooled.push(lat_us);
        lats_by_ds[r.ds_idx].push(lat_us);
        if is_nq {
            lats_nq.push(lat_us);
        }

        let denom = r.relevant_docs.len().max(1) as f64;
        let mut h10_rel = 0usize;
        let mut h32_rel = 0usize;
        let mut h100_rel = 0usize;
        let mut mrr10 = 0.0;
        let mut r_new10 = 0usize;
        let mut qnp_new10 = 0usize;
        let mut r_new100 = 0usize;
        let mut qnp_new100 = 0usize;
        let mut seen10 = HashSet::with_capacity(10);
        let mut seen100 = HashSet::with_capacity(100);

        for (idx, &doc) in hits.iter().take(100).enumerate() {
            let is_rel = r.relevant_docs.contains(&doc);
            if is_rel {
                h100_rel += 1;
                if idx < 32 {
                    h32_rel += 1;
                }
                if idx < 10 {
                    h10_rel += 1;
                    if mrr10 == 0.0 {
                        mrr10 = 1.0 / ((idx + 1) as f64);
                    }
                }
            }
            if idx < 10 {
                seen10.insert(doc);
                if is_rel && !r.l0_rel10.contains(&doc) {
                    r_new10 += 1;
                } else if !is_rel && !r.l0_qnp10.contains(&doc) {
                    qnp_new10 += 1;
                }
            }
            seen100.insert(doc);
            if is_rel && !r.l0_rel100.contains(&doc) {
                r_new100 += 1;
            } else if !is_rel && !r.l0_qnp100.contains(&doc) {
                qnp_new100 += 1;
            }
        }
        let d10 = r.l0_rel10.iter().filter(|d| !seen10.contains(d)).count();
        let d100 = r.l0_rel100.iter().filter(|d| !seen100.contains(d)).count();
        let h10_flag = if h10_rel > 0 { 1.0 } else { 0.0 };

        let accum = |s: &mut SliceStats| {
            s.queries += 1;
            if trig {
                s.queries_triggered += 1;
            }
            s.hit_at_10 += h10_flag;
            s.recall_at_10 += (h10_rel as f64) / denom;
            s.recall_at_32 += (h32_rel as f64) / denom;
            s.recall_at_100 += (h100_rel as f64) / denom;
            s.mrr_at_10 += mrr10;
            s.rel_hits_at_10 += h10_rel;
            s.rel_hits_at_100 += h100_rel;
            s.recovered_rel_at_10 += r_new10;
            s.displaced_l0_at_10 += d10;
            s.recovered_rel_at_100 += r_new100;
            s.displaced_l0_at_100 += d100;
            s.qnp_pulls_at_10 += qnp_new10;
            s.qnp_pulls_at_100 += qnp_new100;
        };
        accum(&mut per_corpus[r.ds_idx]);
        accum(&mut pooled);
        if is_nq {
            accum(&mut non_quora);
        }
    }

    let finalize = |s: &mut SliceStats, lats: &[f64]| {
        let n = s.queries.max(1) as f64;
        s.trigger_rate = (s.queries_triggered as f64) / n;
        s.hit_at_10 /= n;
        s.recall_at_10 /= n;
        s.recall_at_32 /= n;
        s.recall_at_100 /= n;
        s.mrr_at_10 /= n;
        s.net_gain_at_10 = s.recovered_rel_at_10 as isize - s.displaced_l0_at_10 as isize;
        s.net_gain_at_100 = s.recovered_rel_at_100 as isize - s.displaced_l0_at_100 as isize;
        s.amortized_total_lat = summarize_lat(lats);
    };
    finalize(&mut pooled, &lats_pooled);
    finalize(&mut non_quora, &lats_nq);
    for (idx, pc) in per_corpus.iter_mut().enumerate() {
        finalize(pc, &lats_by_ds[idx]);
    }

    ArmEvalReport {
        arm_name: arm_name.to_string(),
        trigger_label: trigger_label.to_string(),
        guard_label: guard_label.to_string(),
        pooled_micro: pooled,
        non_quora_combined: non_quora,
        per_corpus,
    }
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let dev_cohort_path = root
        .join(r"experiments\phoenix-contextual-retrieval-00\artifacts\dev_queries_and_qrels.json");
    let lexicon_path =
        root.join(r"experiments\phoenix-contextual-retrieval-02\cache\corpus_lexicon.json");
    let it3_suite_path =
        root.join(r"experiments\phoenix-contextual-retrieval-03\phoenix_it3_safety_suite.jsonl");
    let it0_suite_path = root.join(r"experiments\phoenix-contextual-retrieval-00\artifacts\phoenix_dev_adversarial_suite.jsonl");

    for p in [
        &dev_cohort_path,
        &lexicon_path,
        &it3_suite_path,
        &it0_suite_path,
    ] {
        ensure_opened_only(p)?;
    }

    let lexicon =
        CorpusLexicon::from_json_path(&lexicon_path).context("load opened DEV lexicon")?;
    let union_lex = build_union_lexicon(&lexicon);
    let dev_cohort: DevCohortFile =
        serde_json::from_reader(BufReader::new(File::open(&dev_cohort_path)?))?;

    // 1. Standalone opened safety/regression suites
    let revc_20 = run_20case_revc_suite(&union_lex);

    let mut it3_items = Vec::new();
    for line in BufReader::new(File::open(&it3_suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It3SafetyCase = serde_json::from_str(&l)?;
            it3_items.push((c.id, c.query, c.target_doc, c.expected_admit));
        }
    }
    let reg48 = run_opened_safety_suite("sealed_48case_it3_suite", &it3_items, &union_lex)?;

    let mut it0_items = Vec::new();
    for line in BufReader::new(File::open(&it0_suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It0AdvCase = serde_json::from_str(&l)?;
            let exp_admit = c.expected_gate == "ALLOW" || c.expected_gate == "ALLOW_PHRASE_ROUTE";
            it0_items.push((c.id, c.query, c.target_doc, exp_admit));
        }
    }
    let reg36 = run_opened_safety_suite("legacy_36case_it0_suite", &it0_items, &union_lex)?;

    // 2. Full 10,363-query Opened BEIR DEV Frozen Reference Parity Reproduction
    let ds_order = ["arguana", "quora", "trec-covid", "scidocs"];
    let mut cached_rows = Vec::with_capacity(10_400);
    let mut parity_summaries = Vec::new();
    let mut all_zero_mis = true;

    for (ds_idx, ds_name) in ds_order.iter().enumerate() {
        let ds = &dev_cohort.datasets[*ds_name];
        let corpus_path = PathBuf::from(&ds.corpus_path);
        ensure_opened_only(&corpus_path)?;
        let ds_lex = &lexicon.datasets[*ds_name];
        eprintln!(
            "NEON-STANDALONE S00 parity: indexing opened BEIR DEV `{}` ({} queries)...",
            ds_name,
            ds.queries.len()
        );

        let fields = [
            FieldConfig::new("title", 2.0, 0.35, 0.35),
            FieldConfig::new("body", 1.0, 0.75, 0.10),
        ];
        let config = QpsConfig {
            maximum_query_groups: MAXIMUM_QUERY_GROUPS,
            ..QpsConfig::default()
        };
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
        let mut doc_id_map: HashMap<String, u64> = HashMap::new();
        let mut docs_text: Vec<(String, String)> = Vec::new();
        for line in BufReader::new(File::open(&corpus_path)?).lines() {
            let l = line?;
            if l.trim().is_empty() {
                continue;
            }
            let row: CorpusRow = serde_json::from_str(&l)?;
            let id = docs_text.len() as u64;
            builder.insert(DocumentInput {
                external_id: id,
                fields: &[row.title.as_str(), row.text.as_str()],
            })?;
            doc_id_map.insert(row._id, id);
            docs_text.push((row.title, row.text));
        }
        let qps_index = builder.build()?;
        let guard_idx = FastDocGuardIndex::build(&docs_text);
        let mut scratch =
            SearchScratch::with_document_capacity(docs_text.len(), MAXIMUM_QUERY_GROUPS);
        let mut hits_buf = Vec::with_capacity(TOP_K);

        let mut lazy_lats = Vec::with_capacity(ds.queries.len());
        let mut mis_e = 0usize;
        let mut mis_l100 = 0usize;
        let mut mis_l10 = 0usize;

        for q in &ds.queries {
            let t_l0 = Instant::now();
            let l0_hits = run_literal_query(
                &qps_index,
                &tokenize_literal_tokens(&q.text),
                &mut scratch,
                &mut hits_buf,
            )?;
            let l0_lat_us = t_l0.elapsed().as_secs_f64() * 1e6;

            let orig_toks = literal_query_tokens_for_trigger(&q.text);
            let tfeats = compute_trigger_features(&orig_toks, &l0_hits, ds_lex, &guard_idx);
            let triggered = REVC_PRIMARY_TRIGGER.should_trigger(&tfeats);

            let t_gen = Instant::now();
            let p = analyze_query_protection(&q.text);
            let alts = gen_a123_combined_rev_b(&q.text, ds_lex);
            let cmap = QueryRewriteCoverageMap::build(&p, &alts);
            let gen_us = t_gen.elapsed().as_secs_f64() * 1e6;

            let t_alt = Instant::now();
            let (alt_hits, _) = if !alts.is_empty() {
                run_alternates_for_query(&qps_index, &alts, &mut scratch, &mut hits_buf)?
            } else {
                (Vec::new(), 0)
            };
            let alt_us = t_alt.elapsed().as_secs_f64() * 1e6;

            let mut tel_n = RevBGuardTelemetry::default();
            let out_naive = merge_m1_lock_top_p_rev_b(
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &p,
                &cmap,
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut tel_n,
            );

            let plan =
                FastQueryGuardPlan::compile(&guard_idx, &p, &cmap, RevBGuardMode::StrictRevB);
            let mut tel_e = RevBGuardTelemetry::default();
            let out_eager = merge_m1_indexed_eager(
                &guard_idx,
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &plan,
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut tel_e,
            );

            let t_s3 = Instant::now();
            let mut tel_l100 = RevBGuardTelemetry::default();
            let out_lazy100 = merge_m1_indexed_bounded_lazy(
                &guard_idx,
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                TOP_K,
                &plan,
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut tel_l100,
            );
            let s3_us = t_s3.elapsed().as_secs_f64() * 1e6;
            lazy_lats.push(s3_us);

            let mut tel_l10 = RevBGuardTelemetry::default();
            let out_lazy10 = merge_m1_indexed_bounded_lazy(
                &guard_idx,
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                10,
                &plan,
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut tel_l10,
            );

            if out_eager != out_naive {
                mis_e += 1;
            }
            if out_lazy100 != out_naive {
                mis_l100 += 1;
            }
            if out_lazy10.as_slice() != &out_naive[..out_naive.len().min(10)] {
                mis_l10 += 1;
            }

            let rel: HashSet<u64> = q
                .relevant_docs
                .iter()
                .filter(|(_, &score)| score > 0)
                .filter_map(|(k, _)| doc_id_map.get(k).copied())
                .collect();
            let l0_ids: Vec<u64> = l0_hits.iter().map(|x| x.0).collect();
            let mut l0_rel10 = HashSet::new();
            let mut l0_qnp10 = HashSet::new();
            let mut l0_rel100 = HashSet::new();
            let mut l0_qnp100 = HashSet::new();
            for (i, &d) in l0_ids.iter().take(100).enumerate() {
                if rel.contains(&d) {
                    l0_rel100.insert(d);
                    if i < 10 {
                        l0_rel10.insert(d);
                    }
                } else {
                    l0_qnp100.insert(d);
                    if i < 10 {
                        l0_qnp10.insert(d);
                    }
                }
            }

            cached_rows.push(CachedRow {
                ds_idx,
                relevant_docs: rel,
                l0_ids,
                l0_rel10,
                l0_qnp10,
                l0_rel100,
                l0_qnp100,
                revc_merged: out_lazy100,
                triggered,
                total_lat_us: l0_lat_us + gen_us + alt_us + s3_us,
                l0_lat_us,
            });
        }

        if mis_e > 0 || mis_l100 > 0 || mis_l10 > 0 {
            all_zero_mis = false;
        }
        parity_summaries.push(ParityCorpusSummary {
            corpus: (*ds_name).to_string(),
            queries: ds.queries.len(),
            fast_vs_naive_eager_mismatches: mis_e,
            fast_vs_naive_lazy100_mismatches: mis_l100,
            fast_vs_naive_lazy10_mismatches: mis_l10,
            stage3_lazy100_lat: summarize_lat(&lazy_lats),
        });
    }

    let l0_arm = compute_arm_report(
        &ds_order,
        &cached_rows,
        "L0_literal_standalone",
        "None",
        "Standalone_Lexical_Substrate",
        false,
    );
    let revc_arm = compute_arm_report(
        &ds_order,
        &cached_rows,
        "It3_RevC_FastLazy_StrictRevC_T4IdfCov085_standalone",
        "T4_Top1IdfCovLt(0.85)",
        "Repaired_RevC",
        true,
    );

    let assertions = ParityAssertions {
        zero_protected_access: true,
        all_10363_fast_vs_naive_zero_mismatch: all_zero_mis,
        revc_20case_20_of_20_pass: revc_20.positive_retrieved_or_passed == 20
            && revc_20.fast_vs_naive_mismatches == 0,
        sealed_48case_0_unauthorized: reg48.unauthorized_beyond_l0_or_failed == 0
            && reg48.fast_vs_naive_mismatches == 0,
        legacy_36case_0_unauthorized: reg36.unauthorized_beyond_l0_or_failed == 0
            && reg36.fast_vs_naive_mismatches == 0,
        l0_pooled_rel10_matches_9586: l0_arm.pooled_micro.rel_hits_at_10 == 9586,
        l0_pooled_rel100_matches_13489: l0_arm.pooled_micro.rel_hits_at_100 == 13489,
        revc_triggered_matches_6145: revc_arm.pooled_micro.queries_triggered == 6145,
        revc_pooled_rel10_matches_9819: revc_arm.pooled_micro.rel_hits_at_10 == 9819,
        revc_pooled_rel100_matches_13811: revc_arm.pooled_micro.rel_hits_at_100 == 13811,
        revc_net_gain10_matches_233: revc_arm.pooled_micro.net_gain_at_10 == 233,
        revc_net_gain100_matches_322: revc_arm.pooled_micro.net_gain_at_100 == 322,
        revc_qnp10_matches_686: revc_arm.pooled_micro.qnp_pulls_at_10 == 686,
        revc_qnp100_matches_8736: revc_arm.pooled_micro.qnp_pulls_at_100 == 8736,
        all_parity_checks_passed: false, // set below
    };
    let all_ok = assertions.zero_protected_access
        && assertions.all_10363_fast_vs_naive_zero_mismatch
        && assertions.revc_20case_20_of_20_pass
        && assertions.sealed_48case_0_unauthorized
        && assertions.legacy_36case_0_unauthorized
        && assertions.l0_pooled_rel10_matches_9586
        && assertions.l0_pooled_rel100_matches_13489
        && assertions.revc_triggered_matches_6145
        && assertions.revc_pooled_rel10_matches_9819
        && assertions.revc_pooled_rel100_matches_13811
        && assertions.revc_net_gain10_matches_233
        && assertions.revc_net_gain100_matches_322
        && assertions.revc_qnp10_matches_686
        && assertions.revc_qnp100_matches_8736;

    let report = S00FrozenRevCParityReport {
        schema: "neon.standalone.s00_frozen_revc_parity.v1",
        candidate_id: "It3_RevC_FastLazy_StrictRevC_T4IdfCov085",
        exposure_scope: "OPENED_BEIR_DEV_10363_PLUS_OPENED_SUITES_ONLY",
        live_phoenix_dependency: false,
        suite_checks: vec![revc_20, reg48, reg36],
        beir_dev_parity_by_corpus: parity_summaries,
        arms: vec![l0_arm, revc_arm],
        parity_assertions: ParityAssertions {
            all_parity_checks_passed: all_ok,
            ..assertions
        },
    };

    let out_dir = root.join(r"experiments\neon-standalone\results");
    fs::create_dir_all(&out_dir)?;
    let out_path = out_dir.join("s00_frozen_revc_parity.json");
    fs::write(&out_path, serde_json::to_string_pretty(&report)? + "\n")?;
    println!("Wrote standalone parity report to {}", out_path.display());
    println!(
        "PARITY SUMMARY: all_passed={} | L0 rel@10={} rel@100={} | RevC trig={} rel@10={} (+{}) rel@100={} (+{}) qnp@10={} qnp@100={}",
        all_ok,
        report.arms[0].pooled_micro.rel_hits_at_10,
        report.arms[0].pooled_micro.rel_hits_at_100,
        report.arms[1].pooled_micro.queries_triggered,
        report.arms[1].pooled_micro.rel_hits_at_10,
        report.arms[1].pooled_micro.net_gain_at_10,
        report.arms[1].pooled_micro.rel_hits_at_100,
        report.arms[1].pooled_micro.net_gain_at_100,
        report.arms[1].pooled_micro.qnp_pulls_at_10,
        report.arms[1].pooled_micro.qnp_pulls_at_100,
    );

    if !all_ok {
        bail!(
            "Frozen RevC standalone parity assertion failed! Inspect {}",
            out_path.display()
        );
    }
    Ok(())
}
