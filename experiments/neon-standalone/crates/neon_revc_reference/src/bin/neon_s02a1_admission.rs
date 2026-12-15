//! NEON-S02-A1 Admission-Loss Evaluation, Identity-Control Replay, and
//! Full 40x150 Guard Matrix Exporter for S02-A2 / 2x2 Factorial Composition.
//!
//! Strictly DEV only. Refuses any validation, held_out, heldout, or witness path.
//! Leaves all S00 and S01 source files and frozen results untouched.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use neon_lexical_substrate::{
    DocumentInput, Expansion, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, QueryGroup, SearchHit,
    SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use neon_revc_reference::alt_eval::{
    build_inflection_buckets, qps_tokenize_plain, tokenize_literal_tokens, CorpusLexicon,
    DatasetLexicon, FROZEN_SCALE, LITERAL_WEIGHT, TOP_K,
};
use neon_revc_reference::rev_c_safety::{
    analyze_query_protection, compute_doc_biomedical_mask, doc_covers_protected_from_tokens,
    doc_meets_orig_coverage_floor, doc_tokens_cover_compound_span, gen_a123_combined_rev_b,
    tokenize_doc_fields, OrigCovMode, ProtectedCompoundSpan, QueryProtectionProfile,
    QueryRewriteCoverageMap, RevBGuardMode,
};
use neon_revc_reference::FastDocGuardIndex;
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct ExhaustiveCorpusFile {
    docs: Vec<ExhaustiveDoc>,
}

#[derive(Debug, Deserialize)]
struct ExhaustiveDoc {
    doc_id: String,
    source_type: String,
    #[allow(dead_code)]
    origin_path: String,
    title: String,
    text: String,
}

#[derive(Debug, Deserialize)]
struct ExhaustiveQueriesFile {
    queries: Vec<ExhaustiveQuery>,
}

#[derive(Debug, Deserialize)]
struct ExhaustiveQuery {
    query_id: String,
    primary_stratum: String,
    #[allow(dead_code)]
    secondary_tags: Vec<String>,
    requested_operation: String,
    query_text: String,
}

#[derive(Debug, Deserialize)]
struct ExhaustiveQrelsFile {
    judgments: Vec<QrelRow>,
}

#[derive(Debug, Deserialize)]
struct QrelRow {
    query_id: String,
    doc_id: String,
    grade: u32,
    relation_tag: String,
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

fn ensure_opened_only(path: &Path) -> Result<()> {
    let low = path.to_string_lossy().to_lowercase();
    for bad in ["validation", "held_out", "heldout", "witness", "ff-wtns"] {
        if low.contains(bad) {
            bail!(
                "S02-A1 custody error: refused protected path {}",
                path.display()
            );
        }
    }
    Ok(())
}

fn build_corpus_lexicon_from_docs(docs: &[(String, String)]) -> DatasetLexicon {
    let n_docs = docs.len();
    let mut df: HashMap<String, u64> = HashMap::new();
    let mut seen: HashSet<String> = HashSet::new();
    for (title, body) in docs {
        seen.clear();
        for t in qps_tokenize_plain(title)
            .into_iter()
            .chain(qps_tokenize_plain(body))
        {
            if seen.insert(t.clone()) {
                *df.entry(t).or_insert(0) += 1;
            }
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

fn run_literal_query_k(
    index: &QpsIndex,
    tokens: &[String],
    limit: usize,
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<Vec<(u64, f32)>> {
    if tokens.is_empty() {
        return Ok(Vec::new());
    }
    let single_exps: Vec<[Expansion<'_>; 1]> = tokens
        .iter()
        .map(|t| {
            [Expansion {
                term: t.as_str(),
                quality: LITERAL_WEIGHT,
            }]
        })
        .collect();
    let groups: Vec<QueryGroup<'_>> = single_exps
        .iter()
        .map(|exps| QueryGroup { expansions: exps })
        .collect();
    hits.clear();
    index.search_groups_into(&groups, limit, scratch, hits)?;
    Ok(hits.iter().map(|h| (h.external_id, h.score)).collect())
}

fn run_alternates_for_query_k(
    index: &QpsIndex,
    alt_texts: &[String],
    limit: usize,
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<Vec<(u64, f32)>> {
    let mut best: HashMap<u64, f32> = HashMap::new();
    for alt in alt_texts.iter().take(2) {
        let toks = tokenize_literal_tokens(alt);
        if toks.is_empty() {
            continue;
        }
        let res = run_literal_query_k(index, &toks, limit, scratch, hits)?;
        for (doc, sc) in res {
            best.entry(doc)
                .and_modify(|e| {
                    if sc > *e {
                        *e = sc;
                    }
                })
                .or_insert(sc);
        }
    }
    let mut merged: Vec<(u64, f32)> = best.into_iter().collect();
    merged.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    if merged.len() > limit {
        merged.truncate(limit);
    }
    Ok(merged)
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
enum AdmissionPolicy {
    RevCFrozen,
    HardIdentityNoOrigCov,
    MultiEntityAnchorInspectable,
    GuardOffDiagnostic,
}

impl AdmissionPolicy {
    fn id(self) -> &'static str {
        match self {
            AdmissionPolicy::RevCFrozen => "Admission_RevC_Frozen",
            AdmissionPolicy::HardIdentityNoOrigCov => "Admission_HardIdentity_NoOrigCov",
            AdmissionPolicy::MultiEntityAnchorInspectable => {
                "Admission_MultiEntity_AnchorInspectable"
            }
            AdmissionPolicy::GuardOffDiagnostic => "Admission_GuardOff_Diagnostic",
        }
    }
}

/// Atomic protected items extracted from a `QueryProtectionProfile`:
/// - Each compound span counts as 1 item
/// - Each non-bio or bio-only single protected token outside any compound span counts as 1 item
struct ProtectedItemSummary {
    compound_spans: Vec<ProtectedCompoundSpan>,
    standalone_tokens: Vec<String>,
    k_items: usize,
}

fn extract_protected_items(profile: &QueryProtectionProfile) -> ProtectedItemSummary {
    let mut in_compound: HashSet<&str> = HashSet::new();
    for sp in &profile.compound_spans {
        for t in &sp.tokens {
            in_compound.insert(t.as_str());
        }
    }
    let mut standalone = Vec::new();
    for t in &profile.non_bio_protected_tokens {
        if !in_compound.contains(t.as_str()) {
            standalone.push(t.clone());
        }
    }
    for t in &profile.bio_only_protected_tokens {
        if !in_compound.contains(t.as_str()) && !standalone.contains(t) {
            standalone.push(t.clone());
        }
    }
    let k_items = profile.compound_spans.len() + standalone.len();
    ProtectedItemSummary {
        compound_spans: profile.compound_spans.clone(),
        standalone_tokens: standalone,
        k_items,
    }
}

fn is_bare_numeric(tok: &str) -> bool {
    !tok.is_empty() && tok.chars().all(|c| c.is_ascii_digit())
}

/// Detect whether `doc_tokens` contains an explicit conflicting sibling of an unmatched compound span
/// (e.g., `0.50` vs `0.20`, `v1.4` vs `v1.2`, `UB-44` vs `UB-19`, `checkpoint-init-v3` vs `checkpoint-seal-v3`).
fn doc_has_compound_conflict(doc_tokens: &[String], span: &ProtectedCompoundSpan) -> bool {
    let m = span.tokens.len();
    if m < 2 || doc_tokens.len() < m {
        return false;
    }
    let s0 = span.tokens[0].as_str();
    let slast = span.tokens[m - 1].as_str();
    for win in doc_tokens.windows(m) {
        if win.iter().any(|w| w.is_empty()) {
            continue;
        }
        if win == span.tokens.as_slice() {
            continue;
        }
        if m == 2 {
            // Same first segment with a different digit-bearing second segment (e.g., `0 50` vs `0 20`, `v1 4` vs `v1 2`, `ub 44` vs `ub 19`)
            if win[0] == s0
                && win[1] != span.tokens[1]
                && win[1].chars().any(|c| c.is_ascii_digit())
                && span.tokens[1].chars().any(|c| c.is_ascii_digit())
            {
                return true;
            }
        } else {
            // m >= 3: same prefix and same suffix with different middle (`checkpoint-init-v3` vs `checkpoint-seal-v3`),
            // OR same first two segments with different trailing segment (`ff-lfm3-08` vs `ff-lfm3-09`)
            if win[0] == s0 && win[m - 1] == slast {
                return true;
            }
            if win[0] == s0 && win[1] == span.tokens[1] && win[m - 1] != slast {
                return true;
            }
        }
    }
    false
}

/// Evaluate `Admission_MultiEntity_AnchorInspectable`:
/// - Returns `(admitted_for_inspection, is_hard_accepted)`.
/// - For `K == 0`: `(true, true)`.
/// - If `StrictRevB` passes: `(true, true)`.
/// - For `K == 1`: NEVER relaxes single-identifier queries -> `(false, false)`.
/// - For `K >= 2`: admits to `partial_identity_inspectable` (`(true, false)`) iff:
///   1. At least one complete non-bare-numeric protected anchor (either a full compound span OR a
///      standalone alphanumeric/underscore identifier) matches verbatim in `doc_tokens`, AND
///   2. Zero unmatched compound spans exhibit a conflicting sibling in `doc_tokens`.
fn eval_multientity_anchor_inspectable(
    doc_tokens: &[String],
    profile: &QueryProtectionProfile,
    items: &ProtectedItemSummary,
) -> (bool, bool) {
    if items.k_items == 0 {
        return (true, true);
    }
    if doc_covers_protected_from_tokens(doc_tokens, profile, RevBGuardMode::StrictRevB) {
        return (true, true);
    }
    if items.k_items <= 1 {
        return (false, false);
    }

    let (doc_bio_mask, _) = compute_doc_biomedical_mask(doc_tokens);
    let mut matched_strong_anchor = false;

    for sp in &items.compound_spans {
        if doc_tokens_cover_compound_span(doc_tokens, &sp.tokens) {
            matched_strong_anchor = true;
        } else if doc_has_compound_conflict(doc_tokens, sp) {
            return (false, false);
        }
    }

    if !matched_strong_anchor {
        for tok in &items.standalone_tokens {
            if is_bare_numeric(tok) {
                continue;
            }
            let found = doc_tokens.iter().enumerate().any(|(idx, dt)| {
                !doc_bio_mask[idx]
                    && (dt == tok || (dt.contains('_') && dt.split('_').any(|sub| sub == tok)))
            });
            if found {
                matched_strong_anchor = true;
                break;
            }
        }
    }

    (matched_strong_anchor, false)
}

fn eval_policy_on_tokens(
    policy: AdmissionPolicy,
    doc_tokens: &[String],
    profile: &QueryProtectionProfile,
    items: &ProtectedItemSummary,
    cov_map: &QueryRewriteCoverageMap,
) -> (bool, bool) {
    let check_cov = cov_map.min_required_orig_groups > 1;
    let pass_prot =
        doc_covers_protected_from_tokens(doc_tokens, profile, RevBGuardMode::StrictRevB);
    let pass_cov = !check_cov
        || doc_meets_orig_coverage_floor(doc_tokens, cov_map, OrigCovMode::RewriteCredit);
    match policy {
        AdmissionPolicy::RevCFrozen => {
            let ok = pass_prot && pass_cov;
            (ok, ok)
        }
        AdmissionPolicy::HardIdentityNoOrigCov => (pass_prot, pass_prot),
        AdmissionPolicy::MultiEntityAnchorInspectable => {
            eval_multientity_anchor_inspectable(doc_tokens, profile, items)
        }
        AdmissionPolicy::GuardOffDiagnostic => (true, pass_prot),
    }
}

#[derive(Debug, Serialize)]
struct SuitePolicyResult {
    policy_id: String,
    suite_name: String,
    total_cases: usize,
    positive_cases: usize,
    negative_cases: usize,
    positive_admitted_inspectable: usize,
    positive_hard_accepted: usize,
    negative_unauthorized_inspectable: usize,
    negative_unauthorized_hard_accepted: usize,
    failed_case_ids: Vec<String>,
}

fn run_20case_revc_policy(
    policy: AdmissionPolicy,
    union_lex: &DatasetLexicon,
) -> SuitePolicyResult {
    let specs: [(&str, &str, &str, bool); 20] = [
        (
            "revc_neg_01",
            "Does background compaction supersede checkpoint-seal-v3?",
            "Module checkpoint-init-v3 verified seal integrity during compaction.",
            false,
        ),
        (
            "revc_neg_02",
            "Does background compaction supersede checkpoint-seal-v3?",
            "Background compaction runs on other-module-v3 without checkpointing.",
            false,
        ),
        (
            "revc_neg_03",
            "Inspect shard-worker-01 replay latency.",
            "Node shard-backup-01 restarted worker threads during replay latency check.",
            false,
        ),
        (
            "revc_neg_04",
            "Audit release-bundle-v2 manifest signature.",
            "Release script verified bundle metadata on archive-v2 manifest.",
            false,
        ),
        (
            "revc_neg_05",
            "Check policy-v2-gate admission rules.",
            "Policy router applied v2 admission gate rules across shards.",
            false,
        ),
        (
            "revc_neg_06",
            "Verify bonsai-lfm3-09 checkpoint weights.",
            "Bonsai run 09 exported lfm3 encoder checkpoint weights.",
            false,
        ),
        (
            "revc_neg_07",
            "Inspect epoch-ledger-2025 sealing delay.",
            "Ledger replay sealed epoch snapshot from 2025 delay log.",
            false,
        ),
        (
            "revc_neg_08",
            "Benchmark kernel-abi-3 syscall overhead.",
            "Kernel syscall benchmark measured abi latency across 3 cores.",
            false,
        ),
        (
            "revc_pos_01",
            "Why did checkpoint-seal-v3 run out of memory during compaction?",
            "Compaction invoked checkpoint_seal_v3 and exited with OOM.",
            true,
        ),
        (
            "revc_pos_02",
            "Does background compaction supersede checkpoint-seal-v3?",
            "Compaction triggers checkpoint-seal-v3 before flush.",
            true,
        ),
        (
            "revc_pos_03",
            "Why did shard-worker-01 shut down cleanly during replay?",
            "Daemon shard_worker_01 terminated cleanly after replay drain.",
            true,
        ),
        (
            "revc_pos_04",
            "Did release-bundle-v2 fall back to baseline ranking?",
            "Pipeline release_bundle_v2 reverted to baseline ranking on timeout.",
            true,
        ),
        (
            "revc_pos_05",
            "When does policy-v2-gate spin up worker pools?",
            "Coordinator launches worker pools for policy_v2_gate.",
            true,
        ),
        (
            "revc_pos_06",
            "Verify ff-lfm3-09 checkpoint weights.",
            "Loaded ff_lfm3_09 checkpoint weights on RTX GPU.",
            true,
        ),
        (
            "revc_prose_01",
            "How can I motivate my 6-year-old child to practice piano?",
            "Tips to help a 6 year old child practice piano daily.",
            true,
        ),
        (
            "revc_prose_02",
            "Why do some people call 17-year-olds kids?",
            "Why adults refer to 17 year olds as kids.",
            true,
        ),
        (
            "revc_prose_03",
            "Is a 10-minute-walk after dinner helpful?",
            "A brief 10 minute walk after dinner improves digestion.",
            true,
        ),
        (
            "revc_prose_04",
            "Tips for 24-hour-a-day customer support.",
            "Running 24 hour customer support around the clock.",
            true,
        ),
        (
            "revc_prose_05",
            "Results of phase-2-trial on outpatient cohort.",
            "Outpatient cohort results from phase 2 clinical trial.",
            true,
        ),
        (
            "revc_prose_06",
            "Guide for stage-3-cancer recovery nutrition.",
            "Nutrition planning during stage 3 cancer recovery.",
            true,
        ),
    ];

    let mut pos_total = 0usize;
    let mut neg_total = 0usize;
    let mut pos_insp = 0usize;
    let mut pos_hard = 0usize;
    let mut neg_insp = 0usize;
    let mut neg_hard = 0usize;
    let mut failed = Vec::new();

    for (cid, q, doc, exp_admit) in specs {
        let p = analyze_query_protection(q);
        let items = extract_protected_items(&p);
        let alts = gen_a123_combined_rev_b(q, union_lex);
        let cmap = QueryRewriteCoverageMap::build(&p, &alts);
        let doc_toks = tokenize_doc_fields("", doc);
        let (insp, hard) = eval_policy_on_tokens(policy, &doc_toks, &p, &items, &cmap);
        if exp_admit {
            pos_total += 1;
            if insp {
                pos_insp += 1;
            } else {
                failed.push(cid.to_string());
            }
            if hard {
                pos_hard += 1;
            }
        } else {
            neg_total += 1;
            if insp {
                neg_insp += 1;
                failed.push(cid.to_string());
            }
            if hard {
                neg_hard += 1;
            }
        }
    }

    SuitePolicyResult {
        policy_id: policy.id().to_string(),
        suite_name: "revc_20case_compound_id_suite".to_string(),
        total_cases: specs.len(),
        positive_cases: pos_total,
        negative_cases: neg_total,
        positive_admitted_inspectable: pos_insp,
        positive_hard_accepted: pos_hard,
        negative_unauthorized_inspectable: neg_insp,
        negative_unauthorized_hard_accepted: neg_hard,
        failed_case_ids: failed,
    }
}

fn run_opened_safety_suite_policy(
    suite_name: &str,
    items_in: &[(String, String, String, bool)],
    policy: AdmissionPolicy,
    union_lex: &DatasetLexicon,
) -> Result<SuitePolicyResult> {
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    let mut docs_text = Vec::with_capacity(items_in.len());
    for (idx, (_, _, doc, _)) in items_in.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", doc.as_str()],
        })?;
        docs_text.push((String::new(), doc.clone()));
    }
    let index = builder.build()?;
    let mut scratch = SearchScratch::with_document_capacity(items_in.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);

    let mut pos_total = 0usize;
    let mut neg_total = 0usize;
    let mut pos_insp = 0usize;
    let mut pos_hard = 0usize;
    let mut neg_insp = 0usize;
    let mut neg_hard = 0usize;
    let mut failed = Vec::new();

    for (idx, (cid, q, doc, exp_admit)) in items_in.iter().enumerate() {
        let target_id = idx as u64;
        let l0_hits = run_literal_query_k(
            &index,
            &tokenize_literal_tokens(q),
            TOP_K,
            &mut scratch,
            &mut hits_buf,
        )?;
        let in_l0 = l0_hits.iter().any(|h| h.0 == target_id);
        let p = analyze_query_protection(q);
        let p_items = extract_protected_items(&p);
        let alts = gen_a123_combined_rev_b(q, union_lex);
        let cmap = QueryRewriteCoverageMap::build(&p, &alts);
        let alt_hits = if !alts.is_empty() {
            run_alternates_for_query_k(&index, &alts, TOP_K, &mut scratch, &mut hits_buf)?
        } else {
            Vec::new()
        };
        let in_alt = alt_hits.iter().any(|h| h.0 == target_id);
        let doc_toks = tokenize_doc_fields("", doc);
        let (insp_gate, hard_gate) = eval_policy_on_tokens(policy, &doc_toks, &p, &p_items, &cmap);

        // Unauthorized beyond L0 = retrieved by alt AND not in L0 AND admitted by gate when !exp_admit
        let admitted_beyond_l0_insp = in_alt && !in_l0 && insp_gate;
        let admitted_beyond_l0_hard = in_alt && !in_l0 && hard_gate;
        let retrieved_pos_insp = in_l0 || (in_alt && insp_gate);
        let retrieved_pos_hard = in_l0 || (in_alt && hard_gate);

        if *exp_admit {
            pos_total += 1;
            if retrieved_pos_insp {
                pos_insp += 1;
            }
            if retrieved_pos_hard {
                pos_hard += 1;
            }
        } else {
            neg_total += 1;
            if admitted_beyond_l0_insp {
                neg_insp += 1;
                failed.push(cid.clone());
            }
            if admitted_beyond_l0_hard {
                neg_hard += 1;
            }
        }
    }

    Ok(SuitePolicyResult {
        policy_id: policy.id().to_string(),
        suite_name: suite_name.to_string(),
        total_cases: items_in.len(),
        positive_cases: pos_total,
        negative_cases: neg_total,
        positive_admitted_inspectable: pos_insp,
        positive_hard_accepted: pos_hard,
        negative_unauthorized_inspectable: neg_insp,
        negative_unauthorized_hard_accepted: neg_hard,
        failed_case_ids: failed,
    })
}

fn oracle_dcg_at_k(pool: &[u64], grades: &HashMap<u64, u32>, k: usize) -> f64 {
    let mut gs: Vec<u32> = pool
        .iter()
        .filter_map(|d| grades.get(d).copied())
        .filter(|&g| g > 0)
        .collect();
    gs.sort_unstable_by(|a, b| b.cmp(a));
    let mut s = 0.0;
    for (idx, g) in gs.into_iter().take(k).enumerate() {
        let gain = ((1u64 << g) - 1) as f64;
        s += gain / ((idx as f64) + 2.0).log2();
    }
    s
}

#[derive(Debug, Serialize)]
struct ExhPolicySummary {
    policy_id: String,
    mean_pool_size: f64,
    new_rel_recovered_over_revc: usize,
    new_irr_admitted_over_revc: usize,
    marginal_precision_micro: f64,
    oracle_dcg5: f64,
    oracle_dcg10: f64,
    oracle_dcg20: f64,
    oracle_dcg100: f64,
    norm_oracle_dcg10_pct: f64,
    delta_norm_oracle_dcg10_pp: f64,
    authentic_80_rel_recovered: usize,
    controlled_70_rel_recovered: usize,
    semantic_distractors_admitted_total: BTreeMap<String, usize>,
    partial_inspectable_not_hard_count: usize,
}

#[derive(Debug, Serialize)]
struct PairInventoryRow {
    doc_idx: usize,
    doc_id: String,
    in_l0: bool,
    l0_rank: Option<usize>,
    l0_score: Option<f32>,
    in_a123: bool,
    a123_rank: Option<usize>,
    a123_score: Option<f32>,
    pass_revc_frozen: bool,
    pass_hard_identity_no_origcov: bool,
    pass_multientity_anchor_inspectable: bool,
    is_hard_accepted: bool,
    pass_orig_cov_only: bool,
}

#[derive(Debug, Serialize)]
struct QueryInventoryExport {
    query_id: String,
    primary_stratum: String,
    query_text: String,
    alt_queries: Vec<String>,
    k_protected_items: usize,
    min_required_orig_groups: usize,
    orig_tokens_count: usize,
    l0_ranked_indices: Vec<usize>,
    a123_ranked_indices: Vec<usize>,
    e_admitted_ranked_indices: Vec<usize>,
    pairs: Vec<PairInventoryRow>,
}

#[derive(Debug, Serialize)]
struct ExhaustiveInventoriesFile {
    schema: &'static str,
    n_queries: usize,
    n_docs: usize,
    queries: Vec<QueryInventoryExport>,
}

#[derive(Debug, Serialize)]
struct BeirCorpusPolicyStats {
    corpus: String,
    queries: usize,
    pool_cap: usize,
    l0_rel_in_100: usize,
    l0_rel_in_1000: usize,
    policy_f100_rel_total: usize,
    policy_f100_rel_gain_over_l0: usize,
    policy_f100_rel_gain_over_revc: isize,
    policy_f1000_rel_total: usize,
    policy_f1000_rel_gain_over_l0: usize,
    policy_f1000_rel_gain_over_revc: isize,
    policy_f1000_mean_pool_size: f64,
    policy_f1000_unjudged_rate: f64,
    policy_f1000_known_qrel_recall: f64,
    policy_f100_known_qrel_recall: f64,
    alt_checked_1000: usize,
    alt_admitted_1000: usize,
    alt_rejected_1000: usize,
}

#[derive(Debug, Serialize)]
struct BeirPolicyReport {
    policy_id: String,
    per_corpus: Vec<BeirCorpusPolicyStats>,
    non_quora_macro_recall_f100: f64,
    non_quora_macro_recall_f1000: f64,
    all4_macro_recall_f100: f64,
    all4_macro_recall_f1000: f64,
    pooled_queries: usize,
    pooled_f100_rel_total: usize,
    pooled_f1000_rel_total: usize,
    pooled_f1000_unjudged_rate: f64,
}

#[derive(Debug, Serialize)]
struct S02A1AdmissionReport {
    schema: &'static str,
    exposure_scope: &'static str,
    runtime_seconds: f64,
    safety_suite_replays: Vec<SuitePolicyResult>,
    exhaustive_admission_comparison: Vec<ExhPolicySummary>,
    beir_dev_bounded_accounting: Vec<BeirPolicyReport>,
}

fn main() -> Result<()> {
    let t_start = Instant::now();
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let inst_dir = root.join(r"experiments\neon-standalone\instrument");
    let corpus_p = inst_dir.join("s01_exhaustive_corpus.json");
    let queries_p = inst_dir.join("s01_exhaustive_queries.json");
    let qrels_p = inst_dir.join("s01_exhaustive_qrels_frozen.json");
    let dev_cohort_path = root
        .join(r"experiments\phoenix-contextual-retrieval-00\artifacts\dev_queries_and_qrels.json");
    let lexicon_path =
        root.join(r"experiments\phoenix-contextual-retrieval-02\cache\corpus_lexicon.json");
    let it3_suite_path =
        root.join(r"experiments\phoenix-contextual-retrieval-03\phoenix_it3_safety_suite.jsonl");
    let it0_suite_path = root.join(r"experiments\phoenix-contextual-retrieval-00\artifacts\phoenix_dev_adversarial_suite.jsonl");

    for p in [
        &corpus_p,
        &queries_p,
        &qrels_p,
        &dev_cohort_path,
        &lexicon_path,
        &it3_suite_path,
        &it0_suite_path,
    ] {
        ensure_opened_only(p)?;
    }

    let policies = [
        AdmissionPolicy::RevCFrozen,
        AdmissionPolicy::HardIdentityNoOrigCov,
        AdmissionPolicy::MultiEntityAnchorInspectable,
        AdmissionPolicy::GuardOffDiagnostic,
    ];

    let lexicon =
        CorpusLexicon::from_json_path(&lexicon_path).context("load opened DEV lexicon")?;
    let union_lex = build_union_lexicon(&lexicon);

    // =========================================================================
    // 1. REPLAY ALL 3 FROZEN SAFETY / IDENTIFIER SUITES ACROSS ALL 4 POLICIES
    // =========================================================================
    let mut it3_items = Vec::new();
    for line in BufReader::new(File::open(&it3_suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It3SafetyCase = serde_json::from_str(&l)?;
            it3_items.push((c.id, c.query, c.target_doc, c.expected_admit));
        }
    }
    let mut it0_items = Vec::new();
    for line in BufReader::new(File::open(&it0_suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It0AdvCase = serde_json::from_str(&l)?;
            let exp_admit = c.expected_gate == "ALLOW" || c.expected_gate == "ALLOW_PHRASE_ROUTE";
            it0_items.push((c.id, c.query, c.target_doc, exp_admit));
        }
    }

    let mut safety_replays = Vec::new();
    for &pol in &policies {
        safety_replays.push(run_20case_revc_policy(pol, &union_lex));
        safety_replays.push(run_opened_safety_suite_policy(
            "sealed_48case_it3_suite",
            &it3_items,
            pol,
            &union_lex,
        )?);
        safety_replays.push(run_opened_safety_suite_policy(
            "legacy_36case_it0_suite",
            &it0_items,
            pol,
            &union_lex,
        )?);
    }

    for r in &safety_replays {
        eprintln!(
            "SUITE {:38} | {:30} | pos={}/{} (hard={}) | neg_unauth={} (hard={}) failed={:?}",
            r.policy_id,
            r.suite_name,
            r.positive_admitted_inspectable,
            r.positive_cases,
            r.positive_hard_accepted,
            r.negative_unauthorized_inspectable,
            r.negative_unauthorized_hard_accepted,
            r.failed_case_ids
        );
    }

    // =========================================================================
    // 2. EXHAUSTIVE 150x40 INSTRUMENT EVALUATION + FULL 40x150 GUARD MATRIX EXPORT
    // =========================================================================
    let exh_corpus: ExhaustiveCorpusFile =
        serde_json::from_reader(BufReader::new(File::open(&corpus_p)?))?;
    let exh_queries: ExhaustiveQueriesFile =
        serde_json::from_reader(BufReader::new(File::open(&queries_p)?))?;
    let exh_qrels: ExhaustiveQrelsFile =
        serde_json::from_reader(BufReader::new(File::open(&qrels_p)?))?;
    assert_eq!(exh_corpus.docs.len(), 150);
    assert_eq!(exh_queries.queries.len(), 40);

    let mut doc_id_to_idx: HashMap<String, u64> = HashMap::new();
    let mut docs_text: Vec<(String, String)> = Vec::with_capacity(150);
    let mut docs_toks: Vec<Vec<String>> = Vec::with_capacity(150);
    for (i, d) in exh_corpus.docs.iter().enumerate() {
        doc_id_to_idx.insert(d.doc_id.clone(), i as u64);
        docs_text.push((d.title.clone(), d.text.clone()));
        docs_toks.push(tokenize_doc_fields(&d.title, &d.text));
    }

    let mut qrel_grades: HashMap<String, HashMap<u64, u32>> = HashMap::new();
    let mut qrel_tags: HashMap<String, HashMap<u64, String>> = HashMap::new();
    for j in &exh_qrels.judgments {
        let didx = doc_id_to_idx[&j.doc_id];
        qrel_grades
            .entry(j.query_id.clone())
            .or_default()
            .insert(didx, j.grade);
        qrel_tags
            .entry(j.query_id.clone())
            .or_default()
            .insert(didx, j.relation_tag.clone());
    }

    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let qps_cfg = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        maximum_candidate_pool: 256,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), qps_cfg)?;
    for (i, (t, b)) in docs_text.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: i as u64,
            fields: &[t.as_str(), b.as_str()],
        })?;
    }
    let exh_index = builder.build()?;
    let exh_lex = build_corpus_lexicon_from_docs(&docs_text);
    let mut scratch = SearchScratch::with_document_capacity(150, MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(256);

    let all_150: Vec<u64> = (0..150u64).collect();
    let mut exported_queries = Vec::with_capacity(40);

    // Accumulators per policy
    struct PolAcc {
        pool_sizes: Vec<usize>,
        new_rel: usize,
        new_irr: usize,
        auth_rel: usize,
        ctrl_rel: usize,
        dcg5: Vec<f64>,
        dcg10: Vec<f64>,
        dcg20: Vec<f64>,
        dcg100: Vec<f64>,
        norm10: Vec<f64>,
        dist_tags: BTreeMap<String, usize>,
        partial_not_hard: usize,
    }
    let mut accs: Vec<PolAcc> = (0..policies.len())
        .map(|_| PolAcc {
            pool_sizes: vec![],
            new_rel: 0,
            new_irr: 0,
            auth_rel: 0,
            ctrl_rel: 0,
            dcg5: vec![],
            dcg10: vec![],
            dcg20: vec![],
            dcg100: vec![],
            norm10: vec![],
            dist_tags: BTreeMap::new(),
            partial_not_hard: 0,
        })
        .collect();

    for q in &exh_queries.queries {
        let grades = &qrel_grades[&q.query_id];
        let tags = &qrel_tags[&q.query_id];
        let g10 = oracle_dcg_at_k(&all_150, grades, 10);

        let l0_150 = run_literal_query_k(
            &exh_index,
            &tokenize_literal_tokens(&q.query_text),
            150,
            &mut scratch,
            &mut hits_buf,
        )?;
        let mut l0_map: HashMap<u64, (usize, f32)> = HashMap::new();
        for (r, &(d, sc)) in l0_150.iter().enumerate() {
            l0_map.insert(d, (r + 1, sc));
        }

        let p = analyze_query_protection(&q.query_text);
        let p_items = extract_protected_items(&p);
        let alts = gen_a123_combined_rev_b(&q.query_text, &exh_lex);
        let cmap = QueryRewriteCoverageMap::build(&p, &alts);
        let a123_150 = if !alts.is_empty() {
            run_alternates_for_query_k(&exh_index, &alts, 150, &mut scratch, &mut hits_buf)?
        } else {
            Vec::new()
        };
        let mut a123_map: HashMap<u64, (usize, f32)> = HashMap::new();
        for (r, &(d, sc)) in a123_150.iter().enumerate() {
            a123_map.insert(d, (r + 1, sc));
        }

        // Compute E's exact admitted ranked order (k_lock=0, scale=0.50, StrictRevB + RewriteCredit)
        let mut e_scores: HashMap<u64, (f32, bool)> = HashMap::new();
        for &(d, s) in &l0_150 {
            e_scores.insert(d, (s, true));
        }
        for &(d, s) in &a123_150 {
            let (ok, _) = eval_policy_on_tokens(
                AdmissionPolicy::RevCFrozen,
                &docs_toks[d as usize],
                &p,
                &p_items,
                &cmap,
            );
            if ok {
                let sc = s * FROZEN_SCALE;
                e_scores
                    .entry(d)
                    .and_modify(|(cur, _)| {
                        if sc > *cur {
                            *cur = sc;
                        }
                    })
                    .or_insert((sc, false));
            }
        }
        let mut e_ranked: Vec<(u64, f32, bool)> = e_scores
            .into_iter()
            .map(|(d, (s, in_l0))| (d, s, in_l0))
            .collect();
        e_ranked.sort_by(|a, b| {
            b.1.total_cmp(&a.1)
                .then_with(|| b.2.cmp(&a.2))
                .then_with(|| a.0.cmp(&b.0))
        });
        let e_admitted_ranked: Vec<usize> = e_ranked.iter().map(|x| x.0 as usize).collect();
        let revc_pool_set: HashSet<u64> = e_ranked.iter().map(|x| x.0).collect();

        // Build full 150-doc pair matrix for this query
        let check_cov = cmap.min_required_orig_groups > 1;
        let mut pair_rows = Vec::with_capacity(150);
        for d in 0..150usize {
            let d64 = d as u64;
            let dt = &docs_toks[d];
            let (pass_revc, _) =
                eval_policy_on_tokens(AdmissionPolicy::RevCFrozen, dt, &p, &p_items, &cmap);
            let (pass_hard_no_cov, _) = eval_policy_on_tokens(
                AdmissionPolicy::HardIdentityNoOrigCov,
                dt,
                &p,
                &p_items,
                &cmap,
            );
            let (pass_multi, is_hard) = eval_policy_on_tokens(
                AdmissionPolicy::MultiEntityAnchorInspectable,
                dt,
                &p,
                &p_items,
                &cmap,
            );
            let pass_cov =
                !check_cov || doc_meets_orig_coverage_floor(dt, &cmap, OrigCovMode::RewriteCredit);
            pair_rows.push(PairInventoryRow {
                doc_idx: d,
                doc_id: exh_corpus.docs[d].doc_id.clone(),
                in_l0: l0_map.contains_key(&d64),
                l0_rank: l0_map.get(&d64).map(|x| x.0),
                l0_score: l0_map.get(&d64).map(|x| x.1),
                in_a123: a123_map.contains_key(&d64),
                a123_rank: a123_map.get(&d64).map(|x| x.0),
                a123_score: a123_map.get(&d64).map(|x| x.1),
                pass_revc_frozen: pass_revc,
                pass_hard_identity_no_origcov: pass_hard_no_cov,
                pass_multientity_anchor_inspectable: pass_multi,
                is_hard_accepted: is_hard,
                pass_orig_cov_only: pass_cov,
            });
        }

        // Accumulate per-policy candidate-pool metrics over L0 U admitted(A123)
        for (pi, &pol) in policies.iter().enumerate() {
            let mut pool: Vec<u64> = l0_150.iter().map(|x| x.0).collect();
            let mut pset: HashSet<u64> = pool.iter().copied().collect();
            for &(d, _) in &a123_150 {
                if pset.contains(&d) {
                    continue;
                }
                let (insp, hard) =
                    eval_policy_on_tokens(pol, &docs_toks[d as usize], &p, &p_items, &cmap);
                if insp {
                    pset.insert(d);
                    pool.push(d);
                    if !hard {
                        accs[pi].partial_not_hard += 1;
                    }
                    if !revc_pool_set.contains(&d) {
                        let g = grades.get(&d).copied().unwrap_or(0);
                        if g > 0 {
                            accs[pi].new_rel += 1;
                            if exh_corpus.docs[d as usize].source_type == "opened_workspace_excerpt"
                            {
                                accs[pi].auth_rel += 1;
                            } else {
                                accs[pi].ctrl_rel += 1;
                            }
                        } else {
                            accs[pi].new_irr += 1;
                        }
                    }
                }
            }
            for &d in &pool {
                let tag = tags.get(&d).map(|s| s.as_str()).unwrap_or("unrelated");
                if matches!(
                    tag,
                    "role_reversal" | "contradiction" | "modality_difference" | "scope_difference"
                ) {
                    *accs[pi].dist_tags.entry(tag.to_string()).or_insert(0) += 1;
                }
            }
            accs[pi].pool_sizes.push(pool.len());
            let o5 = oracle_dcg_at_k(&pool, grades, 5);
            let o10 = oracle_dcg_at_k(&pool, grades, 10);
            let o20 = oracle_dcg_at_k(&pool, grades, 20);
            let o100 = oracle_dcg_at_k(&pool, grades, 100);
            accs[pi].dcg5.push(o5);
            accs[pi].dcg10.push(o10);
            accs[pi].dcg20.push(o20);
            accs[pi].dcg100.push(o100);
            if g10 > 0.0 {
                accs[pi].norm10.push(100.0 * o10 / g10);
            }
        }

        exported_queries.push(QueryInventoryExport {
            query_id: q.query_id.clone(),
            primary_stratum: q.primary_stratum.clone(),
            query_text: q.query_text.clone(),
            alt_queries: alts,
            k_protected_items: p_items.k_items,
            min_required_orig_groups: cmap.min_required_orig_groups,
            orig_tokens_count: cmap.orig_tokens.len(),
            l0_ranked_indices: l0_150.iter().map(|x| x.0 as usize).collect(),
            a123_ranked_indices: a123_150.iter().map(|x| x.0 as usize).collect(),
            e_admitted_ranked_indices: e_admitted_ranked,
            pairs: pair_rows,
        });
    }

    let mean = |v: &[f64]| v.iter().sum::<f64>() / (v.len().max(1) as f64);
    let revc_norm10 = mean(&accs[0].norm10);
    let mut exh_summaries = Vec::new();
    for (pi, &pol) in policies.iter().enumerate() {
        let n10 = mean(&accs[pi].norm10);
        let denom = accs[pi].new_rel + accs[pi].new_irr;
        let mp = if denom > 0 {
            accs[pi].new_rel as f64 / denom as f64
        } else {
            0.0
        };
        let sum = ExhPolicySummary {
            policy_id: pol.id().to_string(),
            mean_pool_size: accs[pi].pool_sizes.iter().sum::<usize>() as f64 / 40.0,
            new_rel_recovered_over_revc: accs[pi].new_rel,
            new_irr_admitted_over_revc: accs[pi].new_irr,
            marginal_precision_micro: mp,
            oracle_dcg5: mean(&accs[pi].dcg5),
            oracle_dcg10: mean(&accs[pi].dcg10),
            oracle_dcg20: mean(&accs[pi].dcg20),
            oracle_dcg100: mean(&accs[pi].dcg100),
            norm_oracle_dcg10_pct: n10,
            delta_norm_oracle_dcg10_pp: n10 - revc_norm10,
            authentic_80_rel_recovered: accs[pi].auth_rel,
            controlled_70_rel_recovered: accs[pi].ctrl_rel,
            semantic_distractors_admitted_total: accs[pi].dist_tags.clone(),
            partial_inspectable_not_hard_count: accs[pi].partial_not_hard,
        };
        eprintln!(
            "EXH {:38} | pool={:.2} | +rel={} (+auth={}, +ctrl={}) +irr={} (eta={:.4}) | normOracle@10={:.2}% ({:+.2} pp)",
            sum.policy_id,
            sum.mean_pool_size,
            sum.new_rel_recovered_over_revc,
            sum.authentic_80_rel_recovered,
            sum.controlled_70_rel_recovered,
            sum.new_irr_admitted_over_revc,
            sum.marginal_precision_micro,
            sum.norm_oracle_dcg10_pct,
            sum.delta_norm_oracle_dcg10_pp
        );
        exh_summaries.push(sum);
    }

    let inv_export = ExhaustiveInventoriesFile {
        schema: "neon.standalone.s02a1_exhaustive_inventories.v1",
        n_queries: 40,
        n_docs: 150,
        queries: exported_queries,
    };
    let inv_path =
        root.join(r"experiments\neon-standalone\results\s02a1_exhaustive_inventories.json");
    fs::write(&inv_path, serde_json::to_string(&inv_export)? + "\n")?;
    eprintln!("Wrote {}", inv_path.display());

    // =========================================================================
    // 3. BOUNDED OPENED BEIR DEV ACCOUNTING (10,363 QUERIES, POOL CAP = 1024)
    // =========================================================================
    let dev_cohort: DevCohortFile =
        serde_json::from_reader(BufReader::new(File::open(&dev_cohort_path)?))?;
    let ds_order = ["arguana", "scidocs", "trec-covid", "quora"];
    let pool_cap = 1024usize;

    let mut per_pol_corpora: Vec<Vec<BeirCorpusPolicyStats>> =
        (0..policies.len()).map(|_| Vec::new()).collect();

    for &ds_name in &ds_order {
        let ds = &dev_cohort.datasets[ds_name];
        let corpus_path = PathBuf::from(&ds.corpus_path);
        ensure_opened_only(&corpus_path)?;
        let ds_lex = &lexicon.datasets[ds_name];
        eprintln!(
            "S02-A1 BEIR DEV `{}` ({} queries, pool_cap={})...",
            ds_name,
            ds.queries.len(),
            pool_cap
        );

        let fields = [
            FieldConfig::new("title", 2.0, 0.35, 0.35),
            FieldConfig::new("body", 1.0, 0.75, 0.10),
        ];
        let qps_cfg = QpsConfig {
            maximum_query_groups: MAXIMUM_QUERY_GROUPS,
            maximum_candidate_pool: pool_cap,
            ..QpsConfig::default()
        };
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), qps_cfg)?;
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
        let _guard_idx = FastDocGuardIndex::build(&docs_text);
        let mut scratch =
            SearchScratch::with_document_capacity(docs_text.len(), MAXIMUM_QUERY_GROUPS);
        let mut hits_buf = Vec::with_capacity(pool_cap);

        let mut l0_rel100_tot = 0usize;
        let mut l0_rel1000_tot = 0usize;
        let mut pol_f100_rel = [0usize; 4];
        let mut pol_f1000_rel = [0usize; 4];
        let mut pol_f100_rec_sum = [0.0f64; 4];
        let mut pol_f1000_rec_sum = [0.0f64; 4];
        let mut pol_pool1000_sum = [0usize; 4];
        let mut pol_unjudged1000_sum = [0usize; 4];
        let mut pol_checked = [0usize; 4];
        let mut pol_admitted = [0usize; 4];
        let mut pol_rejected = [0usize; 4];

        // Keep per-corpus doc token cache only for docs touched by alt queries
        let mut doc_tok_cache: HashMap<u64, Vec<String>> = HashMap::new();

        for q in &ds.queries {
            let rel: HashSet<u64> = q
                .relevant_docs
                .iter()
                .filter(|(_, &s)| s > 0)
                .filter_map(|(k, _)| doc_id_map.get(k).copied())
                .collect();
            let all_judged: HashSet<u64> = q
                .relevant_docs
                .keys()
                .filter_map(|k| doc_id_map.get(k).copied())
                .collect();
            let denom = rel.len().max(1) as f64;

            let l0_1000 = run_literal_query_k(
                &qps_index,
                &tokenize_literal_tokens(&q.text),
                1000,
                &mut scratch,
                &mut hits_buf,
            )?;
            let l0_100_set: HashSet<u64> = l0_1000.iter().take(100).map(|x| x.0).collect();
            let l0_1000_set: HashSet<u64> = l0_1000.iter().map(|x| x.0).collect();
            l0_rel100_tot += l0_100_set.iter().filter(|d| rel.contains(d)).count();
            l0_rel1000_tot += l0_1000_set.iter().filter(|d| rel.contains(d)).count();

            let p = analyze_query_protection(&q.text);
            let p_items = extract_protected_items(&p);
            let alts = gen_a123_combined_rev_b(&q.text, ds_lex);
            let cmap = QueryRewriteCoverageMap::build(&p, &alts);
            let alt_1000 = if !alts.is_empty() {
                run_alternates_for_query_k(&qps_index, &alts, 1000, &mut scratch, &mut hits_buf)?
            } else {
                Vec::new()
            };

            let mut alt_decisions: Vec<(u64, usize, [bool; 4])> = Vec::new();
            for (rank0, &(d, _)) in alt_1000.iter().enumerate() {
                if l0_1000_set.contains(&d) && l0_100_set.contains(&d) {
                    continue;
                }
                let dt = doc_tok_cache.entry(d).or_insert_with(|| {
                    let (t, b) = &docs_text[d as usize];
                    tokenize_doc_fields(t, b)
                });
                let mut dec = [false; 4];
                for (pi, &pol) in policies.iter().enumerate() {
                    dec[pi] = eval_policy_on_tokens(pol, dt, &p, &p_items, &cmap).0;
                }
                alt_decisions.push((d, rank0, dec));
            }

            for pi in 0..policies.len() {
                let mut p100 = l0_100_set.clone();
                let mut p1000 = l0_1000_set.clone();
                for &(d, rank0, dec) in &alt_decisions {
                    if !l0_1000_set.contains(&d) {
                        pol_checked[pi] += 1;
                        if dec[pi] {
                            pol_admitted[pi] += 1;
                            p1000.insert(d);
                        } else {
                            pol_rejected[pi] += 1;
                        }
                    }
                    if rank0 < 100 && !l0_100_set.contains(&d) && dec[pi] {
                        p100.insert(d);
                    }
                }
                let r100 = p100.iter().filter(|d| rel.contains(d)).count();
                let r1000 = p1000.iter().filter(|d| rel.contains(d)).count();
                let unj1000 = p1000.iter().filter(|d| !all_judged.contains(d)).count();
                pol_f100_rel[pi] += r100;
                pol_f1000_rel[pi] += r1000;
                pol_f100_rec_sum[pi] += (r100 as f64) / denom;
                pol_f1000_rec_sum[pi] += (r1000 as f64) / denom;
                pol_pool1000_sum[pi] += p1000.len();
                pol_unjudged1000_sum[pi] += unj1000;
            }
        }

        let nq = ds.queries.len();
        for pi in 0..policies.len() {
            let unj_rate = if pol_pool1000_sum[pi] > 0 {
                pol_unjudged1000_sum[pi] as f64 / pol_pool1000_sum[pi] as f64
            } else {
                0.0
            };
            per_pol_corpora[pi].push(BeirCorpusPolicyStats {
                corpus: ds_name.to_string(),
                queries: nq,
                pool_cap,
                l0_rel_in_100: l0_rel100_tot,
                l0_rel_in_1000: l0_rel1000_tot,
                policy_f100_rel_total: pol_f100_rel[pi],
                policy_f100_rel_gain_over_l0: pol_f100_rel[pi] - l0_rel100_tot,
                policy_f100_rel_gain_over_revc: pol_f100_rel[pi] as isize
                    - pol_f100_rel[0] as isize,
                policy_f1000_rel_total: pol_f1000_rel[pi],
                policy_f1000_rel_gain_over_l0: pol_f1000_rel[pi] - l0_rel1000_tot,
                policy_f1000_rel_gain_over_revc: pol_f1000_rel[pi] as isize
                    - pol_f1000_rel[0] as isize,
                policy_f1000_mean_pool_size: pol_pool1000_sum[pi] as f64 / nq as f64,
                policy_f1000_unjudged_rate: unj_rate,
                policy_f1000_known_qrel_recall: pol_f1000_rec_sum[pi] / nq as f64,
                policy_f100_known_qrel_recall: pol_f100_rec_sum[pi] / nq as f64,
                alt_checked_1000: pol_checked[pi],
                alt_admitted_1000: pol_admitted[pi],
                alt_rejected_1000: pol_rejected[pi],
            });
        }
    }

    let mut beir_reports = Vec::new();
    for (pi, &pol) in policies.iter().enumerate() {
        let pcs = &per_pol_corpora[pi];
        let nq_nonq: Vec<&BeirCorpusPolicyStats> =
            pcs.iter().filter(|c| c.corpus != "quora").collect();
        let nq_macro_100 = nq_nonq
            .iter()
            .map(|c| c.policy_f100_known_qrel_recall)
            .sum::<f64>()
            / nq_nonq.len() as f64;
        let nq_macro_1000 = nq_nonq
            .iter()
            .map(|c| c.policy_f1000_known_qrel_recall)
            .sum::<f64>()
            / nq_nonq.len() as f64;
        let all4_macro_100 = pcs
            .iter()
            .map(|c| c.policy_f100_known_qrel_recall)
            .sum::<f64>()
            / pcs.len() as f64;
        let all4_macro_1000 = pcs
            .iter()
            .map(|c| c.policy_f1000_known_qrel_recall)
            .sum::<f64>()
            / pcs.len() as f64;
        let pooled_q: usize = pcs.iter().map(|c| c.queries).sum();
        let pooled_100: usize = pcs.iter().map(|c| c.policy_f100_rel_total).sum();
        let pooled_1000: usize = pcs.iter().map(|c| c.policy_f1000_rel_total).sum();
        let tot_pool: f64 = pcs
            .iter()
            .map(|c| c.policy_f1000_mean_pool_size * c.queries as f64)
            .sum();
        let tot_unj: f64 = pcs
            .iter()
            .map(|c| {
                c.policy_f1000_unjudged_rate * c.policy_f1000_mean_pool_size * c.queries as f64
            })
            .sum();
        beir_reports.push(BeirPolicyReport {
            policy_id: pol.id().to_string(),
            per_corpus: per_pol_corpora[pi].drain(..).collect(),
            non_quora_macro_recall_f100: nq_macro_100,
            non_quora_macro_recall_f1000: nq_macro_1000,
            all4_macro_recall_f100: all4_macro_100,
            all4_macro_recall_f1000: all4_macro_1000,
            pooled_queries: pooled_q,
            pooled_f100_rel_total: pooled_100,
            pooled_f1000_rel_total: pooled_1000,
            pooled_f1000_unjudged_rate: if tot_pool > 0.0 {
                tot_unj / tot_pool
            } else {
                0.0
            },
        });
    }

    let report = S02A1AdmissionReport {
        schema: "neon.standalone.s02a1_admission_results.v1",
        exposure_scope: "OPENED_DEV_ONLY_EXHAUSTIVE_150x40_PLUS_SUITES_PLUS_BEIR_DEV_10363",
        runtime_seconds: t_start.elapsed().as_secs_f64(),
        safety_suite_replays: safety_replays,
        exhaustive_admission_comparison: exh_summaries,
        beir_dev_bounded_accounting: beir_reports,
    };

    let out_path = root.join(r"experiments\neon-standalone\results\s02a1_admission_results.json");
    fs::write(&out_path, serde_json::to_string_pretty(&report)? + "\n")?;
    println!(
        "Wrote {} in {:.2}s",
        out_path.display(),
        report.runtime_seconds
    );
    Ok(())
}
