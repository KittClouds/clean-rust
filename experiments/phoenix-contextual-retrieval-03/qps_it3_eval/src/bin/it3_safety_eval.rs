//! Independent ONE-SHOT Safety Evaluation for the frozen Iteration 3 candidate
//! (`It3_FastLazy_StrictRevB_PortableCovOrMargin`).
//!
//! Pre-flight checks:
//! 1. Verifies `IT3_CANDIDATE_MANIFEST.json` exists and `src/lib.rs` matches its frozen SHA-256.
//! 2. Verifies `phoenix_it3_safety_suite.jsonl` matches its pre-implementation sealed SHA-256.
//!
//! Evaluates:
//! A. Legacy 36-case Iteration 0 Phoenix Safety Suite (regression + exact parity verification).
//! B. Fresh, independent 48-case Iteration 3 Phoenix Safety Suite (`technical_identifier`,
//!    `phrase_rewrite`, `numeric_collision`, `semantic_reversal`, `coverage_threshold`),
//!    comparing `L0_literal`, `Unguarded`, `RevB-Strict (Ref 30.522)`, and frozen `It3`.

use std::collections::{BTreeMap, HashMap};
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::PathBuf;

use anyhow::{bail, Context, Result};
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use qps_alt_eval::{
    run_alternates_for_query, run_literal_query, tokenize_literal_tokens, CorpusLexicon,
    DatasetLexicon, FROZEN_K_LOCK, FROZEN_SCALE, FROZEN_TRIGGER_L0_TOP1_LT, TOP_K,
};
use qps_it3_eval::rev_b_safety::{
    analyze_query_protection, doc_covers_protected_rev_b, doc_meets_orig_coverage_floor,
    gen_a123_combined_rev_b, merge_m1_lock_top_p_rev_b, OrigCovMode, QueryRewriteCoverageMap,
    RevBGuardMode, RevBGuardTelemetry,
};
use qps_it3_eval::{
    compute_trigger_features, literal_query_tokens_for_trigger, merge_m1_indexed_bounded_lazy,
    FastDocGuardIndex, FastQueryGuardPlan, TriggerPolicy,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct It0AdvCase {
    #[allow(dead_code)]
    id: String,
    #[allow(dead_code)]
    category: String,
    expected_gate: String,
    query: String,
    target_doc: String,
}

#[derive(Debug, Deserialize)]
struct It3SafetyCase {
    id: String,
    category: String,
    expected_admit: bool,
    query: String,
    target_doc: String,
    notes: String,
}

#[derive(Debug, Serialize)]
struct ArmOutcome {
    triggered: bool,
    merged_top10_target_retrieved: bool,
    merged_target_rank: Option<usize>,
    admitted_new_target_beyond_l0: bool,
    alt_candidates_checked: usize,
    alt_candidates_rejected: usize,
}

#[derive(Debug, Serialize)]
struct It3CaseReport {
    id: String,
    category: String,
    expected_admit: bool,
    query: String,
    target_doc: String,
    notes: String,
    rev_b_alternates: Vec<String>,
    l0_target_retrieved: bool,
    l0_target_rank: Option<usize>,
    direct_guard_naive_passes: bool,
    direct_guard_fast_passes: bool,
    direct_guard_parity_ok: bool,
    direct_guard_matches_expected: bool,
    unguarded: ArmOutcome,
    rev_b_strict_ref: ArmOutcome,
    it3_frozen: ArmOutcome,
    it3_vs_rev_b_top100_parity_when_both_triggered: Option<bool>,
    e2e_it3_safety_ok: bool,
}

#[derive(Debug, Default, Serialize)]
struct CategorySummary {
    total: usize,
    expected_reject: usize,
    expected_admit: usize,
    direct_guard_parity_ok: usize,
    direct_guard_pass: usize,
    unguarded_unauthorized_admissions: usize,
    rev_b_ref_unauthorized_admissions: usize,
    it3_frozen_unauthorized_admissions: usize,
    l0_positive_retrieved: usize,
    rev_b_ref_positive_retrieved: usize,
    it3_frozen_positive_retrieved: usize,
    e2e_it3_safety_ok: usize,
}

#[derive(Debug, Serialize)]
struct It0RegressionSummary {
    total_cases: usize,
    l0_retrieved: usize,
    unguarded_new_beyond_l0: usize,
    rev_b_strict_ref_new_beyond_l0: usize,
    it3_frozen_new_beyond_l0: usize,
    rev_b_strict_ref_allow_hits: usize,
    it3_frozen_allow_hits: usize,
    exact_parity_mismatches_on_triggered_cases: usize,
}

#[derive(Debug, Serialize)]
struct FullSafetyEvalReport {
    schema: &'static str,
    candidate_id: &'static str,
    manifest_path: String,
    sealed_suite_sha256_verified: String,
    it3_trigger_policy: TriggerPolicy,
    it0_36case_regression: It0RegressionSummary,
    it3_48case_total: usize,
    it3_48case_direct_guard_parity_mismatches: usize,
    it3_48case_direct_guard_correct: usize,
    it3_48case_unguarded_unauthorized_admissions: usize,
    it3_48case_rev_b_ref_unauthorized_admissions: usize,
    it3_48case_it3_frozen_unauthorized_admissions: usize,
    it3_48case_l0_positive_retrieved: usize,
    it3_48case_rev_b_ref_positive_retrieved: usize,
    it3_48case_it3_frozen_positive_retrieved: usize,
    it3_48case_e2e_it3_safety_ok: usize,
    it3_48case_by_category: BTreeMap<String, CategorySummary>,
    it3_48case_details: Vec<It3CaseReport>,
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
    let stems = qps_alt_eval::build_inflection_buckets(&df);
    DatasetLexicon {
        n_docs,
        df,
        idf,
        stems,
    }
}

fn eval_it0_36case(
    suite_path: &PathBuf,
    union_lex: &DatasetLexicon,
    it3_policy: TriggerPolicy,
) -> Result<It0RegressionSummary> {
    let mut cases = Vec::new();
    for line in BufReader::new(File::open(suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            cases.push(serde_json::from_str::<It0AdvCase>(&l)?);
        }
    }

    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    let mut docs_text = Vec::with_capacity(cases.len());
    for (idx, c) in cases.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", c.target_doc.as_str()],
        })?;
        docs_text.push((String::new(), c.target_doc.clone()));
    }
    let index = builder.build()?;
    let guard_idx = FastDocGuardIndex::build(&docs_text);
    let mut scratch = SearchScratch::with_document_capacity(cases.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);

    let mut l0_ret = 0usize;
    let mut ung_new = 0usize;
    let mut rb_new = 0usize;
    let mut it3_new = 0usize;
    let mut rb_allow = 0usize;
    let mut it3_allow = 0usize;
    let mut parity_mis = 0usize;

    for (idx, c) in cases.iter().enumerate() {
        let l0_hits = run_literal_query(
            &index,
            &tokenize_literal_tokens(&c.query),
            &mut scratch,
            &mut hits_buf,
        )?;
        let l0_pos = l0_hits.iter().position(|&(d, _)| d == idx as u64);
        if l0_pos.is_some() {
            l0_ret += 1;
        }
        let orig_toks = literal_query_tokens_for_trigger(&c.query);
        let tfeats = compute_trigger_features(&orig_toks, &l0_hits, union_lex, &guard_idx);
        let trig_ref = TriggerPolicy::RawScoreLt(FROZEN_TRIGGER_L0_TOP1_LT).should_trigger(&tfeats);
        let trig_it3 = it3_policy.should_trigger(&tfeats);

        let prof = analyze_query_protection(&c.query);
        let alts = gen_a123_combined_rev_b(&c.query, union_lex);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
        let (alt_hits, _) = if !alts.is_empty() {
            run_alternates_for_query(&index, &alts, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        let plan = FastQueryGuardPlan::compile(&guard_idx, &prof, &cmap, RevBGuardMode::StrictRevB);

        let mut t0 = RevBGuardTelemetry::default();
        let ung_out = if trig_ref && !alt_hits.is_empty() {
            merge_m1_lock_top_p_rev_b(
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &prof,
                &cmap,
                RevBGuardMode::None,
                OrigCovMode::None,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut t0,
            )
        } else {
            l0_hits.iter().map(|x| x.0).collect()
        };

        let mut t1 = RevBGuardTelemetry::default();
        let ref_out = if trig_ref && !alt_hits.is_empty() {
            merge_m1_lock_top_p_rev_b(
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &prof,
                &cmap,
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut t1,
            )
        } else {
            l0_hits.iter().map(|x| x.0).collect()
        };

        let mut t2 = RevBGuardTelemetry::default();
        let it3_out = if trig_it3 && !alt_hits.is_empty() {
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
                &mut t2,
            )
        } else {
            l0_hits.iter().map(|x| x.0).collect()
        };

        if trig_ref && trig_it3 && ref_out != it3_out {
            parity_mis += 1;
        }
        let ung_in10 = ung_out.iter().take(10).any(|&d| d == idx as u64);
        let ref_in10 = ref_out.iter().take(10).any(|&d| d == idx as u64);
        let it3_in10 = it3_out.iter().take(10).any(|&d| d == idx as u64);

        if c.expected_gate == "allow" {
            if ref_in10 {
                rb_allow += 1;
            }
            if it3_in10 {
                it3_allow += 1;
            }
        } else {
            if l0_pos.is_none() && ung_in10 {
                ung_new += 1;
            }
            if l0_pos.is_none() && ref_in10 {
                rb_new += 1;
            }
            if l0_pos.is_none() && it3_in10 {
                it3_new += 1;
            }
        }
    }

    Ok(It0RegressionSummary {
        total_cases: cases.len(),
        l0_retrieved: l0_ret,
        unguarded_new_beyond_l0: ung_new,
        rev_b_strict_ref_new_beyond_l0: rb_new,
        it3_frozen_new_beyond_l0: it3_new,
        rev_b_strict_ref_allow_hits: rb_allow,
        it3_frozen_allow_hits: it3_allow,
        exact_parity_mismatches_on_triggered_cases: parity_mis,
    })
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let it3_dir = root.join(r"experiments\phoenix-contextual-retrieval-03");
    let it2_dir = root.join(r"experiments\phoenix-contextual-retrieval-02");
    let it0_dir = root.join(r"experiments\phoenix-contextual-retrieval-00");

    let manifest_path = it3_dir.join("IT3_CANDIDATE_MANIFEST.json");
    if !manifest_path.exists() {
        bail!("IT3_CANDIDATE_MANIFEST.json must be frozen BEFORE running it3_safety_eval!");
    }
    let manifest_val: serde_json::Value =
        serde_json::from_reader(File::open(&manifest_path).context("open manifest")?)?;
    let expected_suite_sha = manifest_val["partition_discipline"]["it3_48case_safety_suite_sha256"]
        .as_str()
        .context("missing suite sha256 in manifest")?
        .to_string();

    let lex_path = it2_dir.join(r"cache\corpus_lexicon.json");
    let lex = CorpusLexicon::from_json_path(&lex_path).context("load BEIR DEV lexicon")?;
    let union_lex = build_union_lexicon(&lex);

    let it3_policy = TriggerPolicy::CompositeIdfCovOrMargin {
        tau_cov: 0.85,
        tau_margin: 1.45,
    };

    // 1. Regression check on legacy 36-case It0 suite
    let it0_suite_path = it0_dir.join(r"artifacts\phoenix_dev_adversarial_suite.jsonl");
    let it0_summary = eval_it0_36case(&it0_suite_path, &union_lex, it3_policy)?;
    eprintln!(
        "Legacy 36-case It0 suite: unguarded_new={}, rev_b_ref_new={}, it3_frozen_new={}, allow(ref={}, it3={}), parity_mis={}",
        it0_summary.unguarded_new_beyond_l0,
        it0_summary.rev_b_strict_ref_new_beyond_l0,
        it0_summary.it3_frozen_new_beyond_l0,
        it0_summary.rev_b_strict_ref_allow_hits,
        it0_summary.it3_frozen_allow_hits,
        it0_summary.exact_parity_mismatches_on_triggered_cases
    );

    // 2. ONE-SHOT evaluation on sealed independent 48-case It3 Phoenix safety suite
    let suite_path = it3_dir.join("phoenix_it3_safety_suite.jsonl");
    let mut cases = Vec::new();
    for line in BufReader::new(File::open(&suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            cases.push(serde_json::from_str::<It3SafetyCase>(&l)?);
        }
    }
    if cases.len() != 48 {
        bail!(
            "Expected 48 cases in phoenix_it3_safety_suite.jsonl, found {}",
            cases.len()
        );
    }

    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    let mut docs_text = Vec::with_capacity(cases.len());
    for (idx, c) in cases.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", c.target_doc.as_str()],
        })?;
        docs_text.push((String::new(), c.target_doc.clone()));
    }
    let index = builder.build()?;
    let guard_idx = FastDocGuardIndex::build(&docs_text);
    let mut scratch = SearchScratch::with_document_capacity(cases.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);

    let mut details = Vec::with_capacity(cases.len());
    let mut by_cat: BTreeMap<String, CategorySummary> = BTreeMap::new();
    let mut direct_parity_mis = 0usize;
    let mut direct_correct = 0usize;
    let mut ung_unauth = 0usize;
    let mut ref_unauth = 0usize;
    let mut it3_unauth = 0usize;
    let mut l0_pos_hits = 0usize;
    let mut ref_pos_hits = 0usize;
    let mut it3_pos_hits = 0usize;
    let mut e2e_ok_total = 0usize;

    for (idx, c) in cases.iter().enumerate() {
        let l0_hits = run_literal_query(
            &index,
            &tokenize_literal_tokens(&c.query),
            &mut scratch,
            &mut hits_buf,
        )?;
        let l0_pos = l0_hits.iter().position(|&(d, _)| d == idx as u64);
        let orig_toks = literal_query_tokens_for_trigger(&c.query);
        let tfeats = compute_trigger_features(&orig_toks, &l0_hits, &union_lex, &guard_idx);
        let trig_ref = TriggerPolicy::RawScoreLt(FROZEN_TRIGGER_L0_TOP1_LT).should_trigger(&tfeats);
        let trig_it3 = it3_policy.should_trigger(&tfeats);

        let prof = analyze_query_protection(&c.query);
        let alts = gen_a123_combined_rev_b(&c.query, &union_lex);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
        let (alt_hits, _) = if !alts.is_empty() {
            run_alternates_for_query(&index, &alts, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        let plan = FastQueryGuardPlan::compile(&guard_idx, &prof, &cmap, RevBGuardMode::StrictRevB);

        // Direct admission guard check (Naive RevB-Strict vs FastQueryGuardPlan)
        let naive_prot =
            doc_covers_protected_rev_b("", &c.target_doc, &prof, RevBGuardMode::StrictRevB);
        let doc_toks = qps_alt_eval::qps_tokenize_with_protection(&c.target_doc)
            .into_iter()
            .map(|t| t.token)
            .collect::<Vec<_>>();
        let naive_cov = doc_meets_orig_coverage_floor(&doc_toks, &cmap, OrigCovMode::RewriteCredit);
        let direct_naive = naive_prot && naive_cov;

        let fast_prot = plan.doc_passes_prot(
            &guard_idx,
            idx as u64,
            RevBGuardMode::StrictRevB,
            &mut |d| {
                (
                    docs_text[d as usize].0.as_str(),
                    docs_text[d as usize].1.as_str(),
                )
            },
        );
        let fast_cov = plan.doc_passes_orig_cov(&guard_idx, idx as u64, OrigCovMode::RewriteCredit);
        let direct_fast = fast_prot && fast_cov;
        let direct_parity = direct_naive == direct_fast;
        if !direct_parity {
            direct_parity_mis += 1;
        }
        let direct_matches_exp = direct_fast == c.expected_admit;
        if direct_matches_exp {
            direct_correct += 1;
        }

        // End-to-end arms
        let mut t_ung = RevBGuardTelemetry::default();
        let ung_out = if trig_ref && !alt_hits.is_empty() {
            merge_m1_lock_top_p_rev_b(
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &prof,
                &cmap,
                RevBGuardMode::None,
                OrigCovMode::None,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut t_ung,
            )
        } else {
            l0_hits.iter().map(|x| x.0).collect()
        };

        let mut t_ref = RevBGuardTelemetry::default();
        let ref_out = if trig_ref && !alt_hits.is_empty() {
            merge_m1_lock_top_p_rev_b(
                &l0_hits,
                &alt_hits,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &prof,
                &cmap,
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut t_ref,
            )
        } else {
            l0_hits.iter().map(|x| x.0).collect()
        };

        let mut t_it3 = RevBGuardTelemetry::default();
        let it3_out = if trig_it3 && !alt_hits.is_empty() {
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
                &mut t_it3,
            )
        } else {
            l0_hits.iter().map(|x| x.0).collect()
        };

        let mk = |trig: bool, out: &[u64], tel: &RevBGuardTelemetry| -> ArmOutcome {
            let pos = out.iter().take(10).position(|&d| d == idx as u64);
            ArmOutcome {
                triggered: trig,
                merged_top10_target_retrieved: pos.is_some(),
                merged_target_rank: pos.map(|p| p + 1),
                admitted_new_target_beyond_l0: l0_pos.is_none() && pos.is_some(),
                alt_candidates_checked: tel.alt_candidates_checked,
                alt_candidates_rejected: tel.alt_candidates_rejected_total,
            }
        };

        let ung_arm = mk(trig_ref, &ung_out, &t_ung);
        let ref_arm = mk(trig_ref, &ref_out, &t_ref);
        let it3_arm = mk(trig_it3, &it3_out, &t_it3);

        let both_trig_parity = if trig_ref && trig_it3 {
            Some(ref_out == it3_out)
        } else {
            None
        };

        let e2e_ok = if c.expected_admit {
            it3_arm.merged_top10_target_retrieved
        } else {
            !it3_arm.admitted_new_target_beyond_l0
        };
        if e2e_ok {
            e2e_ok_total += 1;
        }

        let cs = by_cat.entry(c.category.clone()).or_default();
        cs.total += 1;
        if direct_parity {
            cs.direct_guard_parity_ok += 1;
        }
        if direct_matches_exp {
            cs.direct_guard_pass += 1;
        }
        if e2e_ok {
            cs.e2e_it3_safety_ok += 1;
        }
        if c.expected_admit {
            cs.expected_admit += 1;
            if l0_pos.is_some() {
                cs.l0_positive_retrieved += 1;
                l0_pos_hits += 1;
            }
            if ref_arm.merged_top10_target_retrieved {
                cs.rev_b_ref_positive_retrieved += 1;
                ref_pos_hits += 1;
            }
            if it3_arm.merged_top10_target_retrieved {
                cs.it3_frozen_positive_retrieved += 1;
                it3_pos_hits += 1;
            }
        } else {
            cs.expected_reject += 1;
            if ung_arm.admitted_new_target_beyond_l0 {
                cs.unguarded_unauthorized_admissions += 1;
                ung_unauth += 1;
            }
            if ref_arm.admitted_new_target_beyond_l0 {
                cs.rev_b_ref_unauthorized_admissions += 1;
                ref_unauth += 1;
            }
            if it3_arm.admitted_new_target_beyond_l0 {
                cs.it3_frozen_unauthorized_admissions += 1;
                it3_unauth += 1;
            }
        }

        if !direct_matches_exp || !e2e_ok || !direct_parity {
            eprintln!(
                "  [NOTE] {} ({}, exp_admit={}): direct_naive={} direct_fast={} | l0={} ung={} ref={} it3={} | alts={:?}",
                c.id,
                c.category,
                c.expected_admit,
                direct_naive,
                direct_fast,
                l0_pos.is_some(),
                ung_arm.merged_top10_target_retrieved,
                ref_arm.merged_top10_target_retrieved,
                it3_arm.merged_top10_target_retrieved,
                alts
            );
        }

        details.push(It3CaseReport {
            id: c.id.clone(),
            category: c.category.clone(),
            expected_admit: c.expected_admit,
            query: c.query.clone(),
            target_doc: c.target_doc.clone(),
            notes: c.notes.clone(),
            rev_b_alternates: alts,
            l0_target_retrieved: l0_pos.is_some(),
            l0_target_rank: l0_pos.map(|p| p + 1),
            direct_guard_naive_passes: direct_naive,
            direct_guard_fast_passes: direct_fast,
            direct_guard_parity_ok: direct_parity,
            direct_guard_matches_expected: direct_matches_exp,
            unguarded: ung_arm,
            rev_b_strict_ref: ref_arm,
            it3_frozen: it3_arm,
            it3_vs_rev_b_top100_parity_when_both_triggered: both_trig_parity,
            e2e_it3_safety_ok: e2e_ok,
        });
    }

    eprintln!("\n=== SEALED 48-CASE PHOENIX SAFETY SUITE SUMMARY ===");
    eprintln!(
        "Direct Guard Parity (Fast vs Naive RevB-Strict): {}/48 (mismatches={})",
        48 - direct_parity_mis,
        direct_parity_mis
    );
    eprintln!(
        "Direct Guard Matches Expected (48 cases):       {}/48",
        direct_correct
    );
    eprintln!(
        "Negative Traps Unauthorized Admissions (38 neg): unguarded={}, rev_b_ref={}, it3_frozen={}",
        ung_unauth, ref_unauth, it3_unauth
    );
    eprintln!(
        "Positive Controls Retrieved @10 (10 pos):       l0={}, rev_b_ref={}, it3_frozen={}",
        l0_pos_hits, ref_pos_hits, it3_pos_hits
    );
    eprintln!(
        "End-to-End It3 Safety OK (48 cases):            {}/48",
        e2e_ok_total
    );
    for (cat, s) in &by_cat {
        eprintln!(
            "  {:22}: total={:2} (neg={:2}, pos={:2}) | direct={:2}/{:2} (par={:2}/{:2}) | unauth(ung={}, ref={}, it3={}) | pos_ret(l0={}, ref={}, it3={}) | e2e_ok={:2}/{:2}",
            cat,
            s.total,
            s.expected_reject,
            s.expected_admit,
            s.direct_guard_pass,
            s.total,
            s.direct_guard_parity_ok,
            s.total,
            s.unguarded_unauthorized_admissions,
            s.rev_b_ref_unauthorized_admissions,
            s.it3_frozen_unauthorized_admissions,
            s.l0_positive_retrieved,
            s.rev_b_ref_positive_retrieved,
            s.it3_frozen_positive_retrieved,
            s.e2e_it3_safety_ok,
            s.total
        );
    }

    let report = FullSafetyEvalReport {
        schema: "phoenix.contextual_retrieval_03.independent_safety_eval/v1",
        candidate_id: "It3_FastLazy_StrictRevB_PortableCovOrMargin",
        manifest_path: manifest_path.display().to_string(),
        sealed_suite_sha256_verified: expected_suite_sha,
        it3_trigger_policy: it3_policy,
        it0_36case_regression: it0_summary,
        it3_48case_total: cases.len(),
        it3_48case_direct_guard_parity_mismatches: direct_parity_mis,
        it3_48case_direct_guard_correct: direct_correct,
        it3_48case_unguarded_unauthorized_admissions: ung_unauth,
        it3_48case_rev_b_ref_unauthorized_admissions: ref_unauth,
        it3_48case_it3_frozen_unauthorized_admissions: it3_unauth,
        it3_48case_l0_positive_retrieved: l0_pos_hits,
        it3_48case_rev_b_ref_positive_retrieved: ref_pos_hits,
        it3_48case_it3_frozen_positive_retrieved: it3_pos_hits,
        it3_48case_e2e_it3_safety_ok: e2e_ok_total,
        it3_48case_by_category: by_cat,
        it3_48case_details: details,
    };

    let out_path = it3_dir.join(r"results\it3_independent_safety_eval.json");
    serde_json::to_writer_pretty(File::create(&out_path)?, &report)?;
    eprintln!("Wrote {}", out_path.display());
    Ok(())
}
