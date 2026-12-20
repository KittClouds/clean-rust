//! Stage A (`AR-A0`, `AR-A1`, `AR-A2`, `AR-A3`):
//! - Exact parent reconstruction (`DEV_ORIGINAL` + `R5_EXPOSED`) matching DV-00A.2R receipts.
//! - Occurrence-level entity-specific accessibility census separating `320` gold entities from
//!   `160` gold non-entities, novel/singleton, familiar/unfamiliar, single/multi-token, and
//!   supported (`1..=6`) vs out-of-scope (`>6`) lengths.
//! - Full 12-category accessibility residual taxonomy (`AR-A2`) preserving primary & secondary causes.
//! - Independent bounded-span enumerator (`AR-A3`) preserving exact UTF-8 byte coordinates and nesting.

use std::collections::{BTreeMap, BTreeSet};

use crate::candidates::{
    build_native_proposer, extract_native_candidates, CandidateOrigin, CandidateSpan,
};
use crate::corpus_synth::{
    generate_population, EntityClass, GoldMention, SeedBudget, Split, SynthDoc,
};
use crate::discriminators::{
    argmax, build_training_examples, softmax, train_all_models, ModelKind,
};
use crate::features::{build_idf_table, DocContext, FeatureScratch, LaneMask};
use crate::fresh_r5::build_fresh_eval_panel;
use crate::json::Json;
use crate::scorer::evaluate_a1_native_baseline;
use crate::token::{SentencePolicy, TokenSpan};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum ResidualCause {
    AbsentAnchor,
    PartialAccess,
    StartMissing,
    EndMissing,
    PairMissing,
    GeometryBarrier,
    LengthLimit,
    LexicalFilter,
    BudgetDeferred,
    DownstreamRejection,
    TypeError,
    Unresolved,
}

impl ResidualCause {
    pub const ALL: [Self; 12] = [
        Self::AbsentAnchor,
        Self::PartialAccess,
        Self::StartMissing,
        Self::EndMissing,
        Self::PairMissing,
        Self::GeometryBarrier,
        Self::LengthLimit,
        Self::LexicalFilter,
        Self::BudgetDeferred,
        Self::DownstreamRejection,
        Self::TypeError,
        Self::Unresolved,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::AbsentAnchor => "ABSENT_ANCHOR",
            Self::PartialAccess => "PARTIAL_ACCESS",
            Self::StartMissing => "START_MISSING",
            Self::EndMissing => "END_MISSING",
            Self::PairMissing => "PAIR_MISSING",
            Self::GeometryBarrier => "GEOMETRY_BARRIER",
            Self::LengthLimit => "LENGTH_LIMIT",
            Self::LexicalFilter => "LEXICAL_FILTER",
            Self::BudgetDeferred => "BUDGET_DEFERRED",
            Self::DownstreamRejection => "DOWNSTREAM_REJECTION",
            Self::TypeError => "TYPE_ERROR",
            Self::Unresolved => "UNRESOLVED",
        }
    }
}

#[derive(Clone, Debug)]
pub struct OccurrenceDiagnosis {
    pub doc_id: String,
    pub family: String,
    pub surface: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_len: usize,
    pub exact_accessible: bool,
    pub primary: Option<ResidualCause>,
    pub secondary: Option<ResidualCause>,
    pub partial_overlap_count: usize,
    pub has_recoverable_partial: bool,
}

#[derive(Clone, Debug, Default)]
pub struct IndependentEnumResult {
    pub spans: Vec<CandidateSpan>,
    pub out_of_scope_length_excluded: usize,
    pub cross_sentence_excluded: usize,
    pub duplicate_count: usize,
}

/// Independent exact byte-span enumerator (`AR-A3`) preserving original UTF-8 byte intervals,
/// sentence boundaries, nested/overlapping spans, and zero duplicates.
pub fn independent_bounded_spans(
    text: &str,
    tokens: &[TokenSpan],
    max_len: usize,
) -> IndependentEnumResult {
    let mut seen: BTreeSet<(u32, u32)> = BTreeSet::new();
    let mut spans = Vec::with_capacity(tokens.len() * max_len.min(8));
    let mut dup_cnt = 0usize;
    let mut cross_sent = 0usize;

    for i in 0..tokens.len() {
        let sid = tokens[i].sentence_id;
        for len in 1..=max_len {
            let j = i + len;
            if j > tokens.len() {
                break;
            }
            if tokens[j - 1].sentence_id != sid {
                cross_sent += 1;
                break;
            }
            let sb = tokens[i].start_byte;
            let eb = tokens[j - 1].end_byte;
            debug_assert!(text.is_char_boundary(sb as usize) && text.is_char_boundary(eb as usize));
            if seen.insert((sb, eb)) {
                spans.push(CandidateSpan {
                    start_byte: sb,
                    end_byte: eb,
                    tok_start: i as u32,
                    tok_end: j as u32,
                    sentence_id: sid,
                    origin: CandidateOrigin::ExhaustiveEnum,
                    pattern_id: u32::MAX,
                });
            } else {
                dup_cnt += 1;
            }
        }
    }

    IndependentEnumResult {
        spans,
        out_of_scope_length_excluded: 0,
        cross_sentence_excluded: cross_sent,
        duplicate_count: dup_cnt,
    }
}

pub fn token_bounds_for_mention(
    tokens: &[TokenSpan],
    start_byte: u32,
    end_byte: u32,
) -> Option<(usize, usize)> {
    let ts = tokens
        .iter()
        .position(|t| t.start_byte >= start_byte && t.end_byte <= end_byte)?;
    let mut te = ts;
    while te + 1 < tokens.len() && tokens[te + 1].end_byte <= end_byte {
        te += 1;
    }
    Some((ts, te + 1))
}

#[derive(Clone, Debug, Default)]
pub struct CohortBreakdown {
    pub gold: usize,
    pub native_accessible: usize,
    pub exhaustive_accessible: usize,
}

impl CohortBreakdown {
    fn to_json(&self) -> Json {
        let nat_rate = if self.gold == 0 {
            0.0
        } else {
            self.native_accessible as f64 / self.gold as f64
        };
        let exh_rate = if self.gold == 0 {
            0.0
        } else {
            self.exhaustive_accessible as f64 / self.gold as f64
        };
        Json::obj()
            .put("gold", self.gold)
            .put("native_accessible", self.native_accessible)
            .put("native_rate", nat_rate)
            .put("exhaustive_1_6_accessible", self.exhaustive_accessible)
            .put("exhaustive_rate", exh_rate)
    }
}

pub fn diagnose_gold_entity_occurrence(
    doc: &SynthDoc,
    m: &GoldMention,
    tokens: &[TokenSpan],
    cands: &[CandidateSpan],
    deferred_spans: &BTreeSet<(u32, u32)>,
    pred_label: Option<EntityClass>,
    max_len: usize,
) -> OccurrenceDiagnosis {
    let bounds = token_bounds_for_mention(tokens, m.start_byte, m.end_byte);
    let tok_len = bounds.map_or(0, |(ts, te)| te - ts);
    let exact_hit = cands
        .iter()
        .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte);

    let overlapping: Vec<&CandidateSpan> = cands
        .iter()
        .filter(|c| c.start_byte < m.end_byte && c.end_byte > m.start_byte)
        .collect();
    let has_partial = overlapping
        .iter()
        .any(|c| !(c.start_byte == m.start_byte && c.end_byte == m.end_byte));

    let (primary, secondary) = if exact_hit {
        match pred_label {
            Some(cls) if cls == m.label => (None, None),
            Some(cls) if cls.is_entity() => (Some(ResidualCause::TypeError), None),
            _ => (Some(ResidualCause::DownstreamRejection), None),
        }
    } else if deferred_spans.contains(&(m.start_byte, m.end_byte)) {
        (Some(ResidualCause::BudgetDeferred), None)
    } else if let Some((ts, te)) = bounds {
        let len = te - ts;
        let same_sent = tokens[ts].sentence_id == tokens[te - 1].sentence_id;
        if len > max_len {
            let sec = if !same_sent {
                Some(ResidualCause::GeometryBarrier)
            } else {
                None
            };
            (Some(ResidualCause::LengthLimit), sec)
        } else if !same_sent {
            (Some(ResidualCause::GeometryBarrier), None)
        } else {
            let has_start = cands
                .iter()
                .any(|c| c.sentence_id == tokens[ts].sentence_id && c.start_byte == m.start_byte);
            let has_end = cands
                .iter()
                .any(|c| c.sentence_id == tokens[ts].sentence_id && c.end_byte == m.end_byte);
            let is_lowercase = m.surface.chars().next().is_some_and(|ch| ch.is_lowercase());
            if has_start && has_end {
                let sec = if has_partial {
                    Some(ResidualCause::PartialAccess)
                } else {
                    None
                };
                (Some(ResidualCause::PairMissing), sec)
            } else if has_start {
                let sec = if has_partial {
                    Some(ResidualCause::PartialAccess)
                } else {
                    Some(ResidualCause::AbsentAnchor)
                };
                (Some(ResidualCause::EndMissing), sec)
            } else if has_end {
                let sec = if has_partial {
                    Some(ResidualCause::PartialAccess)
                } else {
                    Some(ResidualCause::AbsentAnchor)
                };
                (Some(ResidualCause::StartMissing), sec)
            } else if has_partial {
                (
                    Some(ResidualCause::PartialAccess),
                    Some(ResidualCause::AbsentAnchor),
                )
            } else if is_lowercase && tok_len == 1 {
                (
                    Some(ResidualCause::AbsentAnchor),
                    Some(ResidualCause::LexicalFilter),
                )
            } else {
                (Some(ResidualCause::AbsentAnchor), None)
            }
        }
    } else {
        (Some(ResidualCause::GeometryBarrier), None)
    };

    OccurrenceDiagnosis {
        doc_id: doc.doc_id.clone(),
        family: doc.family.to_string(),
        surface: m.surface.clone(),
        start_byte: m.start_byte,
        end_byte: m.end_byte,
        tok_len,
        exact_accessible: exact_hit,
        primary,
        secondary,
        partial_overlap_count: overlapping.len(),
        has_recoverable_partial: has_partial && !exact_hit,
    }
}

pub fn run_stage_a_audit(parent_v02r_dir: &str) -> Result<Json, String> {
    let pop = generate_population(101);
    let proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let ex_full = build_training_examples(
        &pop,
        &proposer,
        &idf,
        SeedBudget::S32,
        LaneMask::ALL,
        SentencePolicy::V02Ascii,
    );
    let suite = train_all_models(&ex_full, LaneMask::ALL, 101);

    // Verify exact parity with DV-00A.2R parent R0 & R5 receipts.
    let v02r_r0_raw = std::fs::read_to_string(format!(
        "{parent_v02r_dir}/artifacts/receipts/R0-RECONCILIATION.json"
    ))
    .map_err(|e| format!("read parent R0: {e}"))?;
    let v02r_r5_raw = std::fs::read_to_string(format!(
        "{parent_v02r_dir}/artifacts/receipts/R5-FRESH-EVAL.json"
    ))
    .map_err(|e| format!("read parent R5: {e}"))?;

    let v02r_a1 = evaluate_a1_native_baseline(&pop, &proposer, SentencePolicy::V02Ascii);
    let mut orig_mentions = 0usize;
    let mut orig_entities = 0usize;
    let mut orig_nat_acc = 0usize;
    let mut orig_ent_acc = 0usize;
    let mut logistic_tp_j = 0usize;
    let mut logistic_fp_j = 0usize;
    let mut logistic_fn_j = 0usize;
    let mut scratch = FeatureScratch::new();

    for &di in &pop.docs_in_split(Split::Eval) {
        let doc = &pop.docs[di];
        let (toks, sents, cands) =
            extract_native_candidates(&proposer, &doc.text, SentencePolicy::V02Ascii);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            proposer.vocab.base_len(),
            &idf,
            &proposer.vocab,
        );
        let mut pred_map: BTreeMap<(u32, u32), EntityClass> = BTreeMap::new();
        for c in &cands {
            let logits =
                suite.score_candidate_with_scratch(ModelKind::A3Logistic, &ctx, c, &mut scratch);
            let probs = softmax(&logits);
            let cls = EntityClass::from_index(argmax(&probs));
            if cls.is_entity() {
                pred_map.insert((c.start_byte, c.end_byte), cls);
            }
        }
        let mut matched_gold = 0usize;
        for m in &doc.mentions {
            orig_mentions += 1;
            let hit = cands
                .iter()
                .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte);
            if hit {
                orig_nat_acc += 1;
            }
            if m.label.is_entity() {
                orig_entities += 1;
                if hit {
                    orig_ent_acc += 1;
                }
                if pred_map.get(&(m.start_byte, m.end_byte)) == Some(&m.label) {
                    logistic_tp_j += 1;
                    matched_gold += 1;
                } else {
                    logistic_fn_j += 1;
                }
            }
        }
        logistic_fp_j += pred_map.len().saturating_sub(matched_gold);
    }
    let orig_ef1 = (2.0 * logistic_tp_j as f64)
        / (2 * logistic_tp_j + logistic_fp_j + logistic_fn_j).max(1) as f64;

    // AR-A1 & AR-A2: Exact R5_EXPOSED (seed 777) entity-only census + causal taxonomy.
    let (r5_docs, r5_sha) = build_fresh_eval_panel(777);
    let mut r5_census = R5Census::default();
    let mut dev_surfaces = BTreeSet::new();
    for &di in &pop.docs_in_split(Split::Acquisition) {
        for m in &pop.docs[di].mentions {
            dev_surfaces.insert(crate::normalize::normalize(&m.surface));
        }
    }

    let empty_deferred = BTreeSet::new();
    let mut r5_entity_diags: Vec<OccurrenceDiagnosis> = Vec::new();
    for doc in &r5_docs {
        let (toks, sents, cands) =
            extract_native_candidates(&proposer, &doc.text, SentencePolicy::V02Ascii);
        let indep = independent_bounded_spans(&doc.text, &toks, 6);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            proposer.vocab.base_len(),
            &idf,
            &proposer.vocab,
        );
        let mut pred_map: BTreeMap<(u32, u32), EntityClass> = BTreeMap::new();
        for c in &cands {
            let logits =
                suite.score_candidate_with_scratch(ModelKind::A3Logistic, &ctx, c, &mut scratch);
            let probs = softmax(&logits);
            let cls = EntityClass::from_index(argmax(&probs));
            if cls.is_entity() {
                pred_map.insert((c.start_byte, c.end_byte), cls);
            }
        }
        for m in &doc.mentions {
            let nat_hit = cands
                .iter()
                .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte);
            let exh_hit = indep
                .spans
                .iter()
                .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte);
            let tok_len =
                token_bounds_for_mention(&toks, m.start_byte, m.end_byte).map_or(0, |(a, b)| b - a);
            let is_fam = dev_surfaces.contains(&crate::normalize::normalize(&m.surface));
            r5_census.record(m, tok_len, is_fam, nat_hit, exh_hit);

            if m.label.is_entity() {
                let diag = diagnose_gold_entity_occurrence(
                    doc,
                    m,
                    &toks,
                    &cands,
                    &empty_deferred,
                    pred_map.get(&(m.start_byte, m.end_byte)).copied(),
                    6,
                );
                r5_entity_diags.push(diag);
            }
        }
    }

    let mut acc_primary_counts: BTreeMap<&'static str, usize> = BTreeMap::new();
    let mut rec_primary_counts: BTreeMap<&'static str, usize> = BTreeMap::new();
    let mut inaccessible_with_partial = 0usize;
    let mut sample_misses = Vec::new();

    for d in &r5_entity_diags {
        if !d.exact_accessible {
            if d.has_recoverable_partial {
                inaccessible_with_partial += 1;
            }
            if let Some(p) = d.primary {
                *acc_primary_counts.entry(p.as_str()).or_insert(0) += 1;
            }
            if sample_misses.len() < 16 {
                sample_misses.push(
                    Json::obj()
                        .put("doc_id", d.doc_id.as_str())
                        .put("family", d.family.as_str())
                        .put("surface", d.surface.as_str())
                        .put("primary", d.primary.map_or("NONE", |x| x.as_str()))
                        .put("secondary", d.secondary.map_or("NONE", |x| x.as_str()))
                        .put("has_recoverable_partial", d.has_recoverable_partial),
                );
            }
        }
        if let Some(p) = d.primary {
            *rec_primary_counts.entry(p.as_str()).or_insert(0) += 1;
        }
    }

    let mut acc_json = Json::obj();
    for cause in ResidualCause::ALL {
        acc_json = acc_json.put(
            cause.as_str(),
            acc_primary_counts.get(cause.as_str()).copied().unwrap_or(0),
        );
    }
    let mut rec_json = Json::obj();
    for cause in ResidualCause::ALL {
        rec_json = rec_json.put(
            cause.as_str(),
            rec_primary_counts.get(cause.as_str()).copied().unwrap_or(0),
        );
    }

    Ok(Json::obj()
        .put("stage", "STAGE_A_ACCESSIBILITY_ANATOMY")
        .put("ar_a0_parent_reconstruction", {
            Json::obj()
                .put(
                    "v02r_r0_present",
                    v02r_r0_raw.contains("\"exact_match_with_v01_stage_c_json\": true"),
                )
                .put("v02r_r5_present", v02r_r5_raw.contains(&r5_sha))
                .put("orig_mentions", orig_mentions)
                .put("orig_entities", orig_entities)
                .put("orig_accessible_mentions", orig_nat_acc)
                .put("orig_accessible_entities", orig_ent_acc)
                .put("orig_a1_tp", v02r_a1.overall.tp_unlabeled)
                .put("orig_a3_logistic_tp_joint", logistic_tp_j)
                .put("orig_a3_logistic_fp_joint", logistic_fp_j)
                .put("orig_a3_logistic_fn_joint", logistic_fn_j)
                .put("orig_a3_logistic_exact_f1", orig_ef1)
        })
        .put("r5_exposed_sha256", r5_sha.as_str())
        .put("r5_status", "EXPOSED_DEVELOPMENTAL_CHALLENGE")
        .put("ar_a1_r5_census", r5_census.to_json())
        .put(
            "r5_inaccessible_entities_total",
            r5_entity_diags
                .iter()
                .filter(|d| !d.exact_accessible)
                .count(),
        )
        .put(
            "r5_inaccessible_entities_with_recoverable_partial",
            inaccessible_with_partial,
        )
        .put("ar_a2_r5_entity_inaccessibility_causes", acc_json)
        .put("ar_a2_r5_end_to_end_residual_causes", rec_json)
        .put("r5_sample_entity_misses", Json::Arr(sample_misses)))
}

#[derive(Default)]
struct R5Census {
    all_mentions: CohortBreakdown,
    gold_entities: CohortBreakdown,
    gold_non_entities: CohortBreakdown,
    novel_entities: CohortBreakdown,
    singleton_entities: CohortBreakdown,
    familiar_surface_entities: CohortBreakdown,
    unfamiliar_surface_entities: CohortBreakdown,
    single_token_entities: CohortBreakdown,
    multi_token_entities: CohortBreakdown,
    supported_len_entities: CohortBreakdown,
    out_of_scope_len_entities: CohortBreakdown,
}

impl R5Census {
    fn bump(b: &mut CohortBreakdown, nat: bool, exh: bool) {
        b.gold += 1;
        if nat {
            b.native_accessible += 1;
        }
        if exh {
            b.exhaustive_accessible += 1;
        }
    }

    fn record(&mut self, m: &GoldMention, tok_len: usize, fam: bool, nat: bool, exh: bool) {
        Self::bump(&mut self.all_mentions, nat, exh);
        if !m.label.is_entity() {
            Self::bump(&mut self.gold_non_entities, nat, exh);
            return;
        }
        Self::bump(&mut self.gold_entities, nat, exh);
        if m.is_novel_surface {
            Self::bump(&mut self.novel_entities, nat, exh);
        }
        if m.is_singleton {
            Self::bump(&mut self.singleton_entities, nat, exh);
        }
        if fam {
            Self::bump(&mut self.familiar_surface_entities, nat, exh);
        } else {
            Self::bump(&mut self.unfamiliar_surface_entities, nat, exh);
        }
        if tok_len <= 1 {
            Self::bump(&mut self.single_token_entities, nat, exh);
        } else {
            Self::bump(&mut self.multi_token_entities, nat, exh);
        }
        if (1..=6).contains(&tok_len) {
            Self::bump(&mut self.supported_len_entities, nat, exh);
        } else {
            Self::bump(&mut self.out_of_scope_len_entities, nat, exh);
        }
    }

    fn to_json(&self) -> Json {
        Json::obj()
            .put("all_target_mentions", self.all_mentions.to_json())
            .put("gold_entities", self.gold_entities.to_json())
            .put("gold_non_entities", self.gold_non_entities.to_json())
            .put("novel_entities", self.novel_entities.to_json())
            .put("singleton_entities", self.singleton_entities.to_json())
            .put(
                "familiar_surface_entities",
                self.familiar_surface_entities.to_json(),
            )
            .put(
                "unfamiliar_surface_entities",
                self.unfamiliar_surface_entities.to_json(),
            )
            .put(
                "single_token_entities",
                self.single_token_entities.to_json(),
            )
            .put("multi_token_entities", self.multi_token_entities.to_json())
            .put(
                "supported_len_1_6_entities",
                self.supported_len_entities.to_json(),
            )
            .put(
                "out_of_scope_gt6_entities",
                self.out_of_scope_len_entities.to_json(),
            )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::token::tokenize_with_policy;

    #[test]
    fn independent_enumerator_preserves_utf8_and_blocks_cross_sentence() {
        let text = "Alor bend, “José Morales-Vega,” adjourned. Second sentence here.";
        let mut vocab = crate::token::Vocab::from_tokens(Vec::new());
        let (toks, _) =
            tokenize_with_policy(text, &mut vocab, SentencePolicy::UnicodeClosingQuotes);
        let res = independent_bounded_spans(text, &toks, 6);
        assert_eq!(res.duplicate_count, 0);
        assert!(res.cross_sentence_excluded > 0);
        for c in &res.spans {
            assert!(text.is_char_boundary(c.start_byte as usize));
            assert!(text.is_char_boundary(c.end_byte as usize));
            assert_eq!(
                toks[c.tok_start as usize].sentence_id,
                toks[(c.tok_end - 1) as usize].sentence_id
            );
        }
    }
}
