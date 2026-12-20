//! Stage L1 · Natural-Language Accessibility Census & Precomputed Document Cache.
//!
//! Evaluates frozen `P6_UNION_B02`, frozen `P0`, and bounded `1..=6` representability across
//! the admitted evaluator-only natural developmental panel (`1,540` docs across all 5 strict
//! primary sources), classifying every gold entity into the 12-category `AccessibilityResidual`
//! taxonomy and constructing reusable `PrecomputedNaturalDoc` caches for Stages L2–L9.

use std::collections::{BTreeMap, BTreeSet};

use crate::candidates::CandidateSpan;
use crate::consumer_l0::{NaturalDoc, NaturalObs};
use crate::corpus_synth::EntityClass;
use crate::features::DocContext;
use crate::features_m4::LocalCandidateIndex;
use crate::frontier_and_eval::RidgeSystem;
use crate::json::Json;
use crate::rendezvous_l_prep::AccessibilityResidual;
use crate::stage_a::token_bounds_for_mention;
use crate::token::{tokenize_with_policy, SentencePolicy, TokenSpan};

pub struct PrecomputedNaturalDoc {
    pub doc: NaturalDoc,
    pub toks: Vec<TokenSpan>,
    pub sents: Vec<(u32, u32)>,
    pub p0_spans: Vec<CandidateSpan>,
    pub p6_spans: Vec<CandidateSpan>,
    pub lidx: LocalCandidateIndex,
    /// Map `(start_byte, end_byte)` -> index in `doc.observations` for supported typed entities
    pub gold_typed_map: BTreeMap<(u32, u32), EntityClass>,
    /// All entity-target=true spans (typed + OOO + misc)
    pub gold_any_entity_set: BTreeSet<(u32, u32)>,
    /// Out-of-ontology spans (`ontology_supported == Some(false)` & `entity_target == Some(true)`)
    pub gold_ooo_set: BTreeSet<(u32, u32)>,
    /// Known out-of-task native nominals/pronominals & misc spans (for L3.3 scope-mismatch audit)
    pub out_of_task_spans: BTreeSet<(u32, u32)>,
    /// Verified `named-in-named` inner span byte coordinates
    pub nested_named_inner_set: BTreeSet<(u32, u32)>,
}

impl PrecomputedNaturalDoc {
    pub fn build(doc: NaturalDoc, sys: &RidgeSystem) -> Self {
        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;
        let mut v = sys.proposer.vocab.fork();
        let (toks, sents) = tokenize_with_policy(&doc.text, &mut v, policy);
        let raw_p6 = sys.propose_p6_raw(&doc.text, &toks, policy, -4.0, true, true, true);
        let (kept_p6, _) = sys.apply_p0_preserving_cutoff(raw_p6, p6_b02);
        let p6_spans: Vec<CandidateSpan> = kept_p6.into_iter().map(|c| c.span).collect();
        let (_, _, p0_spans) =
            crate::candidates::extract_native_candidates(&sys.proposer, &doc.text, policy);
        let lidx = LocalCandidateIndex::build(&p6_spans);

        let mut gold_typed_map = BTreeMap::new();
        let mut gold_any_entity_set = BTreeSet::new();
        let mut gold_ooo_set = BTreeSet::new();
        let mut out_of_task_spans = BTreeSet::new();
        let mut oid_to_span = BTreeMap::new();

        for o in &doc.observations {
            let key = (o.start_byte, o.end_byte);
            oid_to_span.insert(o.observation_id.as_str(), key);
            if o.entity_supervision_available && o.entity_target == Some(true) {
                gold_any_entity_set.insert(key);
                if o.type_supervision_available {
                    if let Some(cls) = o.mapped_type {
                        gold_typed_map.insert(key, cls);
                    }
                } else if o.native_scope_status == "SUPPORTED_ENTITY_OUT_OF_ONTOLOGY" {
                    gold_ooo_set.insert(key);
                } else {
                    out_of_task_spans.insert(key);
                }
            } else if o.native_scope_status == "KNOWN_OUT_OF_TASK_NATIVE_NOMINAL"
                || o.native_scope_status == "KNOWN_OUT_OF_TASK_NATIVE_PRONOMINAL"
            {
                out_of_task_spans.insert(key);
            }
        }

        let mut nested_named_inner_set = BTreeSet::new();
        for (_, inner_oid) in &doc.boundary_relations {
            if let Some(&span) = oid_to_span.get(inner_oid.as_str()) {
                nested_named_inner_set.insert(span);
            }
        }

        Self {
            doc,
            toks,
            sents,
            p0_spans,
            p6_spans,
            lidx,
            gold_typed_map,
            gold_any_entity_set,
            gold_ooo_set,
            out_of_task_spans,
            nested_named_inner_set,
        }
    }

    pub fn doc_ctx<'a>(&'a self, sys: &'a RidgeSystem) -> DocContext<'a> {
        DocContext::build(
            &self.doc.text,
            &self.toks,
            &self.sents,
            sys.proposer.vocab.base_len(),
            &sys.idf,
            &sys.proposer.vocab,
        )
    }
}

pub fn precompute_natural_docs(
    docs: Vec<NaturalDoc>,
    sys: &RidgeSystem,
) -> Vec<PrecomputedNaturalDoc> {
    docs.into_iter()
        .map(|d| PrecomputedNaturalDoc::build(d, sys))
        .collect()
}

fn classify_accessibility_residual(
    pre: &PrecomputedNaturalDoc,
    obs: &NaturalObs,
    p6_set: &BTreeSet<(u32, u32)>,
    raw_p6_set: &BTreeSet<(u32, u32)>,
    p6_starts: &BTreeSet<u32>,
    p6_ends: &BTreeSet<u32>,
) -> (AccessibilityResidual, usize) {
    let key = (obs.start_byte, obs.end_byte);
    if p6_set.contains(&key) {
        let n_toks = token_bounds_for_mention(&pre.toks, obs.start_byte, obs.end_byte)
            .map_or(0, |(s, e)| e - s);
        return (AccessibilityResidual::AccessibleExact, n_toks);
    }
    let Some((ts, te)) = token_bounds_for_mention(&pre.toks, obs.start_byte, obs.end_byte) else {
        return (AccessibilityResidual::NativeTokenBoundaryMismatch, 0);
    };
    let n_toks = te - ts;
    if n_toks == 0 {
        return (AccessibilityResidual::SourceCoordinateUnresolved, 0);
    }
    if pre.toks[ts].sentence_id != pre.toks[te - 1].sentence_id {
        return (AccessibilityResidual::SentenceGeometryBlocked, n_toks);
    }
    if n_toks > 6 {
        return (AccessibilityResidual::NativeLengthUnsupported, n_toks);
    }
    if raw_p6_set.contains(&key) {
        return (AccessibilityResidual::ProposalBudgetExcluded, n_toks);
    }
    let has_s = p6_starts.contains(&obs.start_byte);
    let has_e = p6_ends.contains(&obs.end_byte);
    if !has_s && has_e {
        return (AccessibilityResidual::BoundaryStartMissing, n_toks);
    }
    if has_s && !has_e {
        return (AccessibilityResidual::BoundaryEndMissing, n_toks);
    }
    if has_s && has_e {
        return (AccessibilityResidual::EndpointCompatibilityRejected, n_toks);
    }
    (AccessibilityResidual::RepresentableNotProposed, n_toks)
}

#[derive(Default)]
struct AccCounter {
    total: usize,
    representable_1_6: usize,
    p0_acc: usize,
    p6_acc: usize,
}

impl AccCounter {
    fn to_json(&self) -> Json {
        let p6_rate = if self.total == 0 {
            0.0
        } else {
            self.p6_acc as f64 / self.total as f64
        };
        let p0_rate = if self.total == 0 {
            0.0
        } else {
            self.p0_acc as f64 / self.total as f64
        };
        let rep_rate = if self.total == 0 {
            0.0
        } else {
            self.representable_1_6 as f64 / self.total as f64
        };
        let p6_of_rep = if self.representable_1_6 == 0 {
            0.0
        } else {
            self.p6_acc as f64 / self.representable_1_6 as f64
        };
        Json::obj()
            .put("total", self.total)
            .put("representable_1_6", self.representable_1_6)
            .put("representable_rate", rep_rate)
            .put("p0_accessible", self.p0_acc)
            .put("p0_rate", p0_rate)
            .put("p6_accessible", self.p6_acc)
            .put("p6_rate", p6_rate)
            .put("p6_given_representable", p6_of_rep)
    }
}

pub fn run_stage_l1_accessibility_census(
    eval_docs: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    acq_vocab_surfaces: &BTreeSet<String>,
) -> Json {
    let policy = SentencePolicy::UnicodeClosingQuotes;
    let mut residual_counts: BTreeMap<&'static str, usize> = BTreeMap::new();
    let mut by_source: BTreeMap<String, AccCounter> = BTreeMap::new();
    let mut by_genre: BTreeMap<String, AccCounter> = BTreeMap::new();
    let mut by_type: BTreeMap<String, AccCounter> = BTreeMap::new();
    let mut by_ortho: BTreeMap<String, AccCounter> = BTreeMap::new();
    let mut by_len: BTreeMap<String, AccCounter> = BTreeMap::new();
    let mut by_coord: BTreeMap<String, AccCounter> = BTreeMap::new();
    let mut by_novelty: BTreeMap<String, AccCounter> = BTreeMap::new();
    let mut by_nesting: BTreeMap<String, AccCounter> = BTreeMap::new();

    let mut overall_typed = AccCounter::default();
    let mut overall_all_ent = AccCounter::default();
    let mut source_density: BTreeMap<String, (usize, usize, usize, usize)> = BTreeMap::new(); // (docs, bytes, p6_cands, gold_typed)
    let mut len_mismatch_source_vs_dv = 0usize;

    for pre in eval_docs {
        let raw_all = sys.propose_p6_raw(&pre.doc.text, &pre.toks, policy, -4.0, true, true, true);
        let raw_set: BTreeSet<(u32, u32)> = raw_all
            .iter()
            .map(|c| (c.span.start_byte, c.span.end_byte))
            .collect();
        let p6_set: BTreeSet<(u32, u32)> = pre
            .p6_spans
            .iter()
            .map(|c| (c.start_byte, c.end_byte))
            .collect();
        let p0_set: BTreeSet<(u32, u32)> = pre
            .p0_spans
            .iter()
            .map(|c| (c.start_byte, c.end_byte))
            .collect();
        let p6_starts: BTreeSet<u32> = pre.p6_spans.iter().map(|c| c.start_byte).collect();
        let p6_ends: BTreeSet<u32> = pre.p6_spans.iter().map(|c| c.end_byte).collect();

        // Check whether the entire document is globally lowercase (no uppercase ASCII alpha chars)
        let doc_globally_lower = !pre.doc.text.chars().any(|c| c.is_uppercase());

        let dens = source_density
            .entry(pre.doc.source_id.clone())
            .or_insert((0, 0, 0, 0));
        dens.0 += 1;
        dens.1 += pre.doc.text.len();
        dens.2 += pre.p6_spans.len();

        for obs in &pre.doc.observations {
            if !(obs.entity_supervision_available && obs.entity_target == Some(true)) {
                continue;
            }
            let key = (obs.start_byte, obs.end_byte);
            let (res, dv_len) =
                classify_accessibility_residual(pre, obs, &p6_set, &raw_set, &p6_starts, &p6_ends);
            let is_p6 = res == AccessibilityResidual::AccessibleExact;
            let is_p0 = p0_set.contains(&key);
            let is_rep = !matches!(
                res,
                AccessibilityResidual::SourceCoordinateUnresolved
                    | AccessibilityResidual::NativeTokenBoundaryMismatch
                    | AccessibilityResidual::NativeLengthUnsupported
                    | AccessibilityResidual::SentenceGeometryBlocked
            );

            let slice = &pre.doc.text[obs.start_byte as usize..obs.end_byte as usize];
            let ws_len = slice.split_whitespace().count();
            if dv_len > 0 && ws_len != dv_len {
                len_mismatch_source_vs_dv += 1;
            }

            let upd = |c: &mut AccCounter| {
                c.total += 1;
                if is_rep {
                    c.representable_1_6 += 1;
                }
                if is_p0 {
                    c.p0_acc += 1;
                }
                if is_p6 {
                    c.p6_acc += 1;
                }
            };

            upd(&mut overall_all_ent);
            let is_typed = obs.type_supervision_available && obs.mapped_type.is_some();
            if is_typed {
                dens.3 += 1;
                upd(&mut overall_typed);
                *residual_counts.entry(res.as_str()).or_insert(0) += 1;
                upd(by_source.entry(pre.doc.source_id.clone()).or_default());
                upd(by_genre.entry(pre.doc.genre.clone()).or_default());
                let tname = obs
                    .mapped_type
                    .map_or("UNKNOWN", |c| c.as_str())
                    .to_string();
                upd(by_type.entry(tname).or_default());
                upd(by_coord
                    .entry(pre.doc.coordinate_origin.clone())
                    .or_default());

                let ortho_key = if !slice.chars().any(|c| c.is_uppercase()) {
                    if doc_globally_lower {
                        "LOWERCASE_GLOBAL_DOC"
                    } else {
                        "LOWERCASE_IN_MIXED_CASE_DOC"
                    }
                } else if slice
                    .chars()
                    .filter(|c| c.is_alphabetic())
                    .all(|c| c.is_uppercase())
                {
                    "ALL_UPPER"
                } else {
                    "TITLE_OR_MIXED_CASE"
                };
                upd(by_ortho.entry(ortho_key.to_string()).or_default());

                let len_key = if dv_len == 0 {
                    "UNALIGNED_0"
                } else if dv_len <= 6 {
                    "LEN_1_TO_6"
                } else {
                    "LEN_GT_6"
                };
                upd(by_len.entry(len_key.to_string()).or_default());

                let nov_key = if acq_vocab_surfaces.contains(&slice.to_ascii_lowercase()) {
                    "FAMILIAR_SURFACE"
                } else {
                    "NOVEL_SURFACE"
                };
                upd(by_novelty.entry(nov_key.to_string()).or_default());

                if pre.nested_named_inner_set.contains(&key) {
                    upd(by_nesting
                        .entry("NAMED_INSIDE_NAMED_INNER".to_string())
                        .or_default());
                } else if obs.nesting_depth > 0 {
                    upd(by_nesting
                        .entry("GENERAL_NESTED_INNER".to_string())
                        .or_default());
                } else {
                    upd(by_nesting.entry("FLAT_TOP_LEVEL".to_string()).or_default());
                }
            } else if obs.native_scope_status == "SUPPORTED_ENTITY_OUT_OF_ONTOLOGY" {
                upd(by_type.entry("OUT_OF_ONTOLOGY".to_string()).or_default());
            }
        }
    }

    let map_to_json = |m: BTreeMap<String, AccCounter>| -> Json {
        Json::Obj(m.into_iter().map(|(k, v)| (k, v.to_json())).collect())
    };
    let dens_json = Json::Obj(
        source_density
            .into_iter()
            .map(|(k, (docs, bytes, cands, gold))| {
                let pi = if cands == 0 {
                    0.0
                } else {
                    gold as f64 / cands as f64
                };
                let cands_per_doc = if docs == 0 {
                    0.0
                } else {
                    cands as f64 / docs as f64
                };
                (
                    k,
                    Json::obj()
                        .put("docs", docs)
                        .put("bytes", bytes)
                        .put("p6_candidates", cands)
                        .put("gold_typed_entities", gold)
                        .put("cands_per_doc", cands_per_doc)
                        .put("natural_prevalence_pi", pi),
                )
            })
            .collect(),
    );

    Json::obj()
        .put("contract", "dv00a3bl.stage-l1-accessibility-census/v1")
        .put("eval_docs_count", eval_docs.len())
        .put("overall_supported_typed", overall_typed.to_json())
        .put("overall_all_entity_targets", overall_all_ent.to_json())
        .put(
            "source_ws_vs_dv_token_len_mismatches",
            len_mismatch_source_vs_dv,
        )
        .put(
            "residuals_12cat_supported_typed",
            Json::Obj(
                residual_counts
                    .into_iter()
                    .map(|(k, v)| (k.to_string(), Json::Int(v as i64)))
                    .collect(),
            ),
        )
        .put("by_source", map_to_json(by_source))
        .put("by_genre", map_to_json(by_genre))
        .put("by_type", map_to_json(by_type))
        .put("by_orthography", map_to_json(by_ortho))
        .put("by_native_length", map_to_json(by_len))
        .put("by_coordinate_origin", map_to_json(by_coord))
        .put("by_surface_novelty", map_to_json(by_novelty))
        .put("by_nesting", map_to_json(by_nesting))
        .put("candidate_density_and_prevalence", dens_json)
}
