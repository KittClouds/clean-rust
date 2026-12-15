//! NEON-S02-A1 Read-Only Guard-Exclusion Mechanism Tracer
//!
//! Traces all 24 guard-excluded relevant (query, doc) hits from frozen NEON-S01 on the
//! sealed 150-doc x 40-query exhaustive instrument without modifying any S00/S01 artifacts.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::BufReader;
use std::path::{Path, PathBuf};

use anyhow::{bail, Result};
use neon_lexical_substrate::{
    DocumentInput, Expansion, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, QueryGroup, SearchHit,
    SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use neon_revc_reference::alt_eval::{
    build_inflection_buckets, conservative_stem, qps_tokenize_plain, tokenize_literal_tokens,
    DatasetLexicon, LITERAL_WEIGHT,
};
use neon_revc_reference::rev_c_safety::{
    analyze_query_protection, compute_doc_biomedical_mask, doc_covers_protected_from_tokens,
    doc_meets_orig_coverage_floor, doc_tokens_cover_compound_span, gen_a123_combined_rev_b,
    tokenize_doc_fields, OrigCovMode, QueryProtectionProfile, QueryRewriteCoverageMap,
    RevBGuardMode,
};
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

fn ensure_opened_only(path: &Path) -> Result<()> {
    let low = path.to_string_lossy().to_lowercase();
    for bad in ["validation", "held_out", "heldout", "witness", "ff-wtns"] {
        if low.contains(bad) {
            bail!(
                "S02-A custody error: refused protected path {}",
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

#[derive(Debug, Serialize)]
struct MissingTokenDetail {
    token: String,
    token_kind: String,
    in_compound_span: bool,
    matched_by_morph_stem_in_doc: bool,
    matched_by_substring_in_doc: bool,
}

#[derive(Debug, Serialize)]
struct ExcludedRelevantHitRecord {
    query_id: String,
    primary_stratum: String,
    requested_operation: String,
    query_text: String,
    alt_queries: Vec<String>,
    doc_id: String,
    source_type: String,
    grade: u32,
    relation_tag: String,
    doc_title: String,
    doc_text_snippet: String,
    in_l0: bool,
    a123_rank_1based: usize,
    a123_score: f32,
    passes_prot_id_strict: bool,
    passes_prot_id_bio_scoped: bool,
    passes_orig_cov_rewrite_credit: bool,
    passes_orig_cov_blanket: bool,
    exclusion_gate: String,
    orig_tokens_count: usize,
    min_required_orig_groups: usize,
    verbatim_orig_matched: usize,
    verbatim_orig_tokens_matched: Vec<String>,
    alt_new_tokens_matched: Vec<String>,
    missing_non_bio_protected_tokens: Vec<MissingTokenDetail>,
    missing_compound_spans: Vec<String>,
    mechanism_category: String,
    mechanism_notes: String,
}

#[derive(Debug, Serialize)]
struct GuardRejectionSummary {
    total_a123_not_in_l0_candidates: usize,
    rejected_total: usize,
    rejected_by_prot_id: usize,
    rejected_by_orig_cov_only: usize,
    rejected_relevant_total: usize,
    rejected_relevant_by_prot_id_only: usize,
    rejected_relevant_by_orig_cov_only: usize,
    rejected_relevant_by_both: usize,
    rejected_irrelevant_total: usize,
    rejected_irrelevant_by_prot_id_only: usize,
    rejected_irrelevant_by_orig_cov_only: usize,
    rejected_irrelevant_by_both: usize,
    rejected_distractors_by_tag: BTreeMap<String, usize>,
    rejected_relevant_by_mechanism: BTreeMap<String, usize>,
    rejected_relevant_by_stratum: BTreeMap<String, usize>,
    rejected_relevant_by_source_type: BTreeMap<String, usize>,
    rejected_relevant_by_grade: BTreeMap<u32, usize>,
}

#[derive(Debug, Serialize)]
struct GuardExclusionLedger {
    schema: &'static str,
    instrument: &'static str,
    frozen_s01_guard: &'static str,
    summary: GuardRejectionSummary,
    affected_queries: Vec<String>,
    excluded_relevant_hits: Vec<ExcludedRelevantHitRecord>,
}

fn classify_token_kind(tok: &str, profile: &QueryProtectionProfile) -> (String, bool) {
    let in_comp = profile
        .compound_spans
        .iter()
        .any(|s| s.tokens.iter().any(|t| t == tok));
    let all_digits = !tok.is_empty() && tok.chars().all(|c| c.is_ascii_digit());
    let has_digit = tok.chars().any(|c| c.is_ascii_digit());
    let has_alpha = tok.chars().any(|c| c.is_alphabetic());
    let has_us = tok.contains('_');
    let kind = if all_digits {
        "bare_numeric"
    } else if has_us {
        "underscore_identifier"
    } else if has_digit && has_alpha {
        "alphanumeric_code_or_version"
    } else if in_comp {
        "compound_alpha_segment"
    } else {
        "uppercase_or_prefix_token"
    };
    (kind.to_string(), in_comp)
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let inst_dir = root.join(r"experiments\neon-standalone\instrument");
    let corpus_p = inst_dir.join("s01_exhaustive_corpus.json");
    let queries_p = inst_dir.join("s01_exhaustive_queries.json");
    let qrels_p = inst_dir.join("s01_exhaustive_qrels_frozen.json");
    for p in [&corpus_p, &queries_p, &qrels_p] {
        ensure_opened_only(p)?;
    }

    let exh_corpus: ExhaustiveCorpusFile =
        serde_json::from_reader(BufReader::new(File::open(&corpus_p)?))?;
    let exh_queries: ExhaustiveQueriesFile =
        serde_json::from_reader(BufReader::new(File::open(&queries_p)?))?;
    let exh_qrels: ExhaustiveQrelsFile =
        serde_json::from_reader(BufReader::new(File::open(&qrels_p)?))?;

    let mut doc_id_to_idx: HashMap<String, u64> = HashMap::new();
    let mut docs_text: Vec<(String, String)> = Vec::with_capacity(150);
    for (i, d) in exh_corpus.docs.iter().enumerate() {
        doc_id_to_idx.insert(d.doc_id.clone(), i as u64);
        docs_text.push((d.title.clone(), d.text.clone()));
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

    let mut total_a123_not_in_l0 = 0usize;
    let mut rej_total = 0usize;
    let mut rej_prot = 0usize;
    let mut rej_cov_only = 0usize;
    let mut rej_rel_prot_only = 0usize;
    let mut rej_rel_cov_only = 0usize;
    let mut rej_rel_both = 0usize;
    let mut rej_irr_prot_only = 0usize;
    let mut rej_irr_cov_only = 0usize;
    let mut rej_irr_both = 0usize;
    let mut rej_dist_tags: BTreeMap<String, usize> = BTreeMap::new();
    let mut rej_rel_mech: BTreeMap<String, usize> = BTreeMap::new();
    let mut rej_rel_stratum: BTreeMap<String, usize> = BTreeMap::new();
    let mut rej_rel_src: BTreeMap<String, usize> = BTreeMap::new();
    let mut rej_rel_grade: BTreeMap<u32, usize> = BTreeMap::new();
    let mut affected_queries: Vec<String> = Vec::new();
    let mut excluded_records: Vec<ExcludedRelevantHitRecord> = Vec::new();

    for q in &exh_queries.queries {
        let grades = &qrel_grades[&q.query_id];
        let tags = &qrel_tags[&q.query_id];
        let l0_150 = run_literal_query_k(
            &exh_index,
            &tokenize_literal_tokens(&q.query_text),
            150,
            &mut scratch,
            &mut hits_buf,
        )?;
        let l0_set: HashSet<u64> = l0_150.iter().map(|x| x.0).collect();

        let p = analyze_query_protection(&q.query_text);
        let alts = gen_a123_combined_rev_b(&q.query_text, &exh_lex);
        let cmap = QueryRewriteCoverageMap::build(&p, &alts);
        let a123_150 = if !alts.is_empty() {
            run_alternates_for_query_k(&exh_index, &alts, 150, &mut scratch, &mut hits_buf)?
        } else {
            Vec::new()
        };

        let check_cov = cmap.min_required_orig_groups > 1;
        let mut q_had_excl_rel = false;

        for (rank0, &(doc_idx, score)) in a123_150.iter().enumerate() {
            if l0_set.contains(&doc_idx) {
                continue;
            }
            total_a123_not_in_l0 += 1;
            let doc = &exh_corpus.docs[doc_idx as usize];
            let doc_tokens = tokenize_doc_fields(&doc.title, &doc.text);
            let doc_set: HashSet<&str> = doc_tokens
                .iter()
                .filter(|s| !s.is_empty())
                .map(|s| s.as_str())
                .collect();

            let pass_prot_strict =
                doc_covers_protected_from_tokens(&doc_tokens, &p, RevBGuardMode::StrictRevB);
            let pass_prot_bio = doc_covers_protected_from_tokens(
                &doc_tokens,
                &p,
                RevBGuardMode::BioConsistentScoped,
            );
            let pass_cov_rw = !check_cov
                || doc_meets_orig_coverage_floor(&doc_tokens, &cmap, OrigCovMode::RewriteCredit);
            let pass_cov_bl = !check_cov
                || doc_meets_orig_coverage_floor(&doc_tokens, &cmap, OrigCovMode::BlanketVerbatim);

            let rejected = !pass_prot_strict || !pass_cov_rw;
            if !rejected {
                continue;
            }
            rej_total += 1;
            if !pass_prot_strict {
                rej_prot += 1;
            } else {
                rej_cov_only += 1;
            }

            let grade = grades.get(&doc_idx).copied().unwrap_or(0);
            let rel_tag = tags
                .get(&doc_idx)
                .cloned()
                .unwrap_or_else(|| "irrelevant".to_string());

            if grade == 0 {
                match (!pass_prot_strict, !pass_cov_rw) {
                    (true, false) => rej_irr_prot_only += 1,
                    (false, true) => rej_irr_cov_only += 1,
                    (true, true) => rej_irr_both += 1,
                    _ => {}
                }
                *rej_dist_tags.entry(rel_tag).or_insert(0) += 1;
                continue;
            }

            q_had_excl_rel = true;
            let exclusion_gate = match (!pass_prot_strict, !pass_cov_rw) {
                (true, false) => {
                    rej_rel_prot_only += 1;
                    "prot_id_only"
                }
                (false, true) => {
                    rej_rel_cov_only += 1;
                    "orig_cov_only"
                }
                (true, true) => {
                    rej_rel_both += 1;
                    "both_prot_id_and_orig_cov"
                }
                _ => "none",
            };

            let (doc_bio_mask, _) = compute_doc_biomedical_mask(&doc_tokens);
            let doc_stems: HashSet<String> = doc_tokens
                .iter()
                .filter(|s| !s.is_empty())
                .map(|s| conservative_stem(s))
                .collect();

            let mut missing_toks = Vec::new();
            for req in &p.non_bio_protected_tokens {
                let found = doc_tokens.iter().enumerate().any(|(idx, dt)| {
                    !doc_bio_mask[idx]
                        && (dt == req || (dt.contains('_') && dt.split('_').any(|sub| sub == req)))
                });
                if !found {
                    let (kind, in_comp) = classify_token_kind(req, &p);
                    let req_stem = conservative_stem(req);
                    let morph = req_stem.len() >= 3 && doc_stems.contains(&req_stem);
                    let substr = doc_tokens
                        .iter()
                        .any(|dt| dt.len() > req.len() && dt.contains(req.as_str()));
                    missing_toks.push(MissingTokenDetail {
                        token: req.clone(),
                        token_kind: kind,
                        in_compound_span: in_comp,
                        matched_by_morph_stem_in_doc: morph,
                        matched_by_substring_in_doc: substr,
                    });
                }
            }

            let mut missing_spans = Vec::new();
            for sp in &p.compound_spans {
                if !doc_tokens_cover_compound_span(&doc_tokens, &sp.tokens) {
                    missing_spans.push(sp.raw_surface.clone());
                }
            }

            let verbatim_matched_toks: Vec<String> = cmap
                .orig_tokens
                .iter()
                .filter(|t| doc_set.contains(t.as_str()))
                .cloned()
                .collect();
            let alt_new_matched: Vec<String> = cmap
                .alt_new_tokens
                .iter()
                .filter(|t| doc_set.contains(t.as_str()))
                .cloned()
                .collect();

            let (mech_cat, mech_notes) = if !pass_cov_rw && pass_prot_strict {
                (
                    "OrigCov threshold".to_string(),
                    format!(
                        "Passed ProtId strict; failed OrigCov RewriteCredit ({}/{} verbatim orig matched, min_req={}, alt_new_matched={:?})",
                        verbatim_matched_toks.len(),
                        cmap.orig_tokens.len(),
                        cmap.min_required_orig_groups,
                        alt_new_matched
                    ),
                )
            } else if !missing_spans.is_empty() {
                (
                    "Exact compound mismatch".to_string(),
                    format!(
                        "Missing protected compound span(s) {:?}; missing tokens {:?}; OrigCov pass={}",
                        missing_spans,
                        missing_toks.iter().map(|m| &m.token).collect::<Vec<_>>(),
                        pass_cov_rw
                    ),
                )
            } else if missing_toks.iter().all(|m| m.token_kind == "bare_numeric")
                && !missing_toks.is_empty()
            {
                (
                    "Numeric mismatch".to_string(),
                    format!(
                        "Missing bare numeric token(s) {:?}; OrigCov pass={}",
                        missing_toks.iter().map(|m| &m.token).collect::<Vec<_>>(),
                        pass_cov_rw
                    ),
                )
            } else {
                (
                    "Identifier mismatch".to_string(),
                    format!(
                        "Missing protected identifier token(s) {:?}; OrigCov pass={}",
                        missing_toks
                            .iter()
                            .map(|m| (&m.token, &m.token_kind))
                            .collect::<Vec<_>>(),
                        pass_cov_rw
                    ),
                )
            };

            *rej_rel_mech.entry(mech_cat.clone()).or_insert(0) += 1;
            *rej_rel_stratum
                .entry(q.primary_stratum.clone())
                .or_insert(0) += 1;
            *rej_rel_src.entry(doc.source_type.clone()).or_insert(0) += 1;
            *rej_rel_grade.entry(grade).or_insert(0) += 1;

            let snippet: String = doc.text.chars().take(180).collect();
            excluded_records.push(ExcludedRelevantHitRecord {
                query_id: q.query_id.clone(),
                primary_stratum: q.primary_stratum.clone(),
                requested_operation: q.requested_operation.clone(),
                query_text: q.query_text.clone(),
                alt_queries: alts.clone(),
                doc_id: doc.doc_id.clone(),
                source_type: doc.source_type.clone(),
                grade,
                relation_tag: rel_tag,
                doc_title: doc.title.clone(),
                doc_text_snippet: snippet,
                in_l0: false,
                a123_rank_1based: rank0 + 1,
                a123_score: score,
                passes_prot_id_strict: pass_prot_strict,
                passes_prot_id_bio_scoped: pass_prot_bio,
                passes_orig_cov_rewrite_credit: pass_cov_rw,
                passes_orig_cov_blanket: pass_cov_bl,
                exclusion_gate: exclusion_gate.to_string(),
                orig_tokens_count: cmap.orig_tokens.len(),
                min_required_orig_groups: cmap.min_required_orig_groups,
                verbatim_orig_matched: verbatim_matched_toks.len(),
                verbatim_orig_tokens_matched: verbatim_matched_toks,
                alt_new_tokens_matched: alt_new_matched,
                missing_non_bio_protected_tokens: missing_toks,
                missing_compound_spans: missing_spans,
                mechanism_category: mech_cat,
                mechanism_notes: mech_notes,
            });
        }

        if q_had_excl_rel {
            affected_queries.push(q.query_id.clone());
        }
    }

    let ledger = GuardExclusionLedger {
        schema: "neon.standalone.s02a1_guard_exclusion_ledger.v1",
        instrument: "s01_exhaustive_150x40",
        frozen_s01_guard: "StrictRevB + OrigCovMode::RewriteCredit",
        summary: GuardRejectionSummary {
            total_a123_not_in_l0_candidates: total_a123_not_in_l0,
            rejected_total: rej_total,
            rejected_by_prot_id: rej_prot,
            rejected_by_orig_cov_only: rej_cov_only,
            rejected_relevant_total: excluded_records.len(),
            rejected_relevant_by_prot_id_only: rej_rel_prot_only,
            rejected_relevant_by_orig_cov_only: rej_rel_cov_only,
            rejected_relevant_by_both: rej_rel_both,
            rejected_irrelevant_total: rej_irr_prot_only + rej_irr_cov_only + rej_irr_both,
            rejected_irrelevant_by_prot_id_only: rej_irr_prot_only,
            rejected_irrelevant_by_orig_cov_only: rej_irr_cov_only,
            rejected_irrelevant_by_both: rej_irr_both,
            rejected_distractors_by_tag: rej_dist_tags,
            rejected_relevant_by_mechanism: rej_rel_mech,
            rejected_relevant_by_stratum: rej_rel_stratum,
            rejected_relevant_by_source_type: rej_rel_src,
            rejected_relevant_by_grade: rej_rel_grade,
        },
        affected_queries,
        excluded_relevant_hits: excluded_records,
    };

    let out_path =
        root.join(r"experiments\neon-standalone\results\s02a1_guard_exclusion_ledger.json");
    fs::write(&out_path, serde_json::to_string_pretty(&ledger)? + "\n")?;
    println!("Wrote {}", out_path.display());
    println!(
        "SUMMARY: excluded_relevant={} across {} queries | prot_only={} orig_cov_only={} both={} | rejected_irrelevant={} (prot_only={} orig_cov_only={} both={})",
        ledger.summary.rejected_relevant_total,
        ledger.affected_queries.len(),
        ledger.summary.rejected_relevant_by_prot_id_only,
        ledger.summary.rejected_relevant_by_orig_cov_only,
        ledger.summary.rejected_relevant_by_both,
        ledger.summary.rejected_irrelevant_total,
        ledger.summary.rejected_irrelevant_by_prot_id_only,
        ledger.summary.rejected_irrelevant_by_orig_cov_only,
        ledger.summary.rejected_irrelevant_by_both,
    );
    Ok(())
}
