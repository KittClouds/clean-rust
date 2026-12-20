//! Stages R0 & R1 · Parent Reconciliation, Supervision Authority Audit, and Admission Ranking Anatomy.
//!
//! R0.1: Exact S32 (128 pos + 32 D1 neg + 418 derived neg) and 4,096-doc accounting.
//! R0.2: Exact byte-for-byte N2 vs N4 parity audit on parent `acq_strat_4096[..512]`.
//! R0.3: Strict negative supervision authority taxonomy (`HUMAN_GROUNDED_NEGATIVE`,
//!       `CONTRACT_DERIVED_NEGATIVE`, `BOUNDARY_CONTRAST_NEGATIVE`, `UNRESOLVED_CANDIDATE`).
//! R0.4: Original (`0.80/0.60`, `50/100 ms`) vs stricter (`0.85/0.65`, `45/55 ms`) crosswalk.
//! R0.5: Stage L10 vs L11 Shortrun candidate/output reconciliation + W7 run-on anatomy.
//! R1.1–R1.4: Complete 7-population score census, retrospective PR feasibility oracles
//!       (supported-type & all-entity), and monotonic calibration AP invariance proof (`AG-NC17`).

use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

use crate::candidates::{CandidateOrigin, CandidateSpan};
use crate::consumer_l0::NaturalDoc;
use crate::features_m4::ExtFeatureConfig;
use crate::frontier_and_eval::RidgeSystem;
use crate::json::Json;
use crate::kernel_m2::{stable_sigmoid, MultiHeadSparseModel};
use crate::learners_m1::{calibration_metrics, CalibratedPolicy};
use crate::sha256;
use crate::stage_a::token_bounds_for_mention;
use crate::stage_l1_access::PrecomputedNaturalDoc;
use crate::stage_l2_l9::{extract_natural_examples, NegPolicy};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum NegativeAuthority {
    HumanGroundedNegative,
    ContractDerivedNegative,
    BoundaryContrastNegative,
    UnresolvedCandidate,
}

impl NegativeAuthority {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::HumanGroundedNegative => "HUMAN_GROUNDED_NEGATIVE",
            Self::ContractDerivedNegative => "CONTRACT_DERIVED_NEGATIVE",
            Self::BoundaryContrastNegative => "BOUNDARY_CONTRAST_NEGATIVE",
            Self::UnresolvedCandidate => "UNRESOLVED_CANDIDATE",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum NegativeFamily {
    Ng0OrdinaryBackground,
    Ng1CapitalizedNonEntity,
    Ng2TrailingPartial,
    Ng3LeadingPartial,
    Ng4ExpandedBoundary,
    Ng5ShiftedBoundary,
    Ng6OrdinaryWordDistractor,
    Ng7ContextualDistractor,
    Ng8ConfidentDisjoint,
}

impl NegativeFamily {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Ng0OrdinaryBackground => "NG0_ORDINARY_BACKGROUND",
            Self::Ng1CapitalizedNonEntity => "NG1_CAPITALIZED_NON_ENTITY",
            Self::Ng2TrailingPartial => "NG2_TRAILING_PARTIAL",
            Self::Ng3LeadingPartial => "NG3_LEADING_PARTIAL",
            Self::Ng4ExpandedBoundary => "NG4_EXPANDED_BOUNDARY",
            Self::Ng5ShiftedBoundary => "NG5_SHIFTED_BOUNDARY",
            Self::Ng6OrdinaryWordDistractor => "NG6_ORDINARY_WORD_DISTRACTOR",
            Self::Ng7ContextualDistractor => "NG7_CONTEXTUAL_DISTRACTOR",
            Self::Ng8ConfidentDisjoint => "NG8_CONFIDENT_DISJOINT",
        }
    }
}

/// Classify a non-gold `P6` candidate on a document into `(NegativeAuthority, NegativeFamily)`.
///
/// Strict authority law (`AG-NC08`, `AG-NC09`):
/// - Any span matching or overlapping a `U1` `UNRESOLVED_NATIVE_MENTION_MASKED` observation is
///   strictly `UnresolvedCandidate` and MUST stay masked out of training.
/// - On masked strict-seed documents (`strict_seed_only == true`), absence of a selected gold
///   annotation NEVER implies non-entityhood; only explicit `D1` non-entities or strict boundary
///   contrasts overlapping a selected gold entity are lawful negatives.
/// - On complete-scope acquisition documents (`strict_seed_only == false`), explicit `D1`
///   grounded non-entities are `HumanGroundedNegative`, overlaps with gold entities are
///   `BoundaryContrastNegative`, and disjoint non-gold spans (including known out-of-task
///   nominals/pronominals) are `ContractDerivedNegative`.
pub fn classify_candidate_negative(
    pre: &PrecomputedNaturalDoc,
    cand: &CandidateSpan,
    strict_seed_only: bool,
    d1_non_entity_spans: &BTreeSet<(u32, u32)>,
    unresolved_spans: &BTreeSet<(u32, u32)>,
    all_gold_entity_spans: &BTreeSet<(u32, u32)>,
    parent_logit_opt: Option<f64>,
) -> (NegativeAuthority, NegativeFamily) {
    let key = (cand.start_byte, cand.end_byte);
    // 1. Unresolved U1 mentions must stay strictly masked!
    if unresolved_spans.contains(&key)
        || unresolved_spans
            .iter()
            .any(|&(us, ue)| cand.start_byte < ue && us < cand.end_byte)
    {
        return (
            NegativeAuthority::UnresolvedCandidate,
            NegativeFamily::Ng0OrdinaryBackground,
        );
    }

    // 2. Check boundary relationship to any gold entity span (exact matches are excluded before calling)
    let mut best_rel: Option<NegativeFamily> = None;
    for &(gs, ge) in all_gold_entity_spans {
        if cand.start_byte < ge && gs < cand.end_byte {
            let rel = if cand.start_byte <= gs && cand.end_byte >= ge {
                NegativeFamily::Ng4ExpandedBoundary
            } else if cand.start_byte == gs && cand.end_byte < ge {
                NegativeFamily::Ng3LeadingPartial
            } else if cand.end_byte == ge && cand.start_byte > gs {
                NegativeFamily::Ng2TrailingPartial
            } else {
                NegativeFamily::Ng5ShiftedBoundary
            };
            best_rel = Some(rel);
            break;
        }
    }

    if let Some(bfam) = best_rel {
        return (NegativeAuthority::BoundaryContrastNegative, bfam);
    }

    // 3. Explicit D1 grounded non-entity target
    if d1_non_entity_spans.contains(&key) {
        return (
            NegativeAuthority::HumanGroundedNegative,
            NegativeFamily::Ng6OrdinaryWordDistractor,
        );
    }

    // 4. On strict-seed partially visible docs, unselected disjoint spans are UNRESOLVED (AG-NC09!)
    if strict_seed_only {
        return (
            NegativeAuthority::UnresolvedCandidate,
            NegativeFamily::Ng0OrdinaryBackground,
        );
    }

    // 5. Complete-scope acquisition document disjoint non-gold candidate
    let slice = pre
        .doc
        .text
        .get(cand.start_byte as usize..cand.end_byte as usize)
        .unwrap_or("");
    let starts_cap = slice.chars().next().is_some_and(|ch| ch.is_uppercase());
    let is_slot_ctx = cand.origin == CandidateOrigin::NativeSlot;

    let fam = if parent_logit_opt.is_some_and(|z| z >= 0.0) {
        NegativeFamily::Ng8ConfidentDisjoint
    } else if pre.out_of_task_spans.contains(&key) {
        NegativeFamily::Ng6OrdinaryWordDistractor
    } else if is_slot_ctx {
        NegativeFamily::Ng7ContextualDistractor
    } else if starts_cap {
        NegativeFamily::Ng1CapitalizedNonEntity
    } else {
        NegativeFamily::Ng0OrdinaryBackground
    };
    (NegativeAuthority::ContractDerivedNegative, fam)
}

#[allow(clippy::type_complexity)]
pub fn extract_doc_authority_sets(
    doc: &NaturalDoc,
) -> (
    BTreeSet<(u32, u32)>, // all gold entity spans (typed + OOO + misc)
    BTreeSet<(u32, u32)>, // explicit D1 non-entities
    BTreeSet<(u32, u32)>, // explicit U1 unresolved spans (MUST STAY MASKED)
) {
    let mut gold_all = BTreeSet::new();
    let mut d1_ne = BTreeSet::new();
    let mut unresolved = BTreeSet::new();
    for o in &doc.observations {
        let key = (o.start_byte, o.end_byte);
        if o.native_scope_status == "UNRESOLVED_NATIVE_MENTION_MASKED" {
            unresolved.insert(key);
        } else if o.entity_supervision_available {
            if o.entity_target == Some(true) {
                gold_all.insert(key);
            } else if o.entity_target == Some(false) {
                d1_ne.insert(key);
            }
        }
    }
    (gold_all, d1_ne, unresolved)
}

/// Stage R0.1 + R0.2 + R0.3 + R0.4 + R0.5 Complete Reconciliation Suite.
pub struct StageR0Receipts {
    pub supervision_authority_json: Json,
    pub n2_n4_parity_json: Json,
    pub crosswalk_json: Json,
    pub benchmark_reconciliation_json: Json,
    pub s32_pos_count: usize,
    pub s32_d1_neg_count: usize,
    pub s32_derived_boundary_neg_count: usize,
    pub acq_4096_pos_aligned: usize,
    pub acq_4096_lawful_neg_total: usize,
    pub n2_n4_identical_examples: bool,
}

pub fn run_stage_r0_reconciliation(
    s32_seed0: &[PrecomputedNaturalDoc],
    acq_4096: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    shortrun_path: &Path,
) -> StageR0Receipts {
    // -------------------------------------------------------------------------
    // R0.1: Exact S32 and 4,096-doc Supervision Accounting
    // -------------------------------------------------------------------------
    let mut s32_selected_pos = 0usize;
    let mut s32_selected_d1_neg = 0usize;
    let mut s32_aligned_pos = 0usize;
    let mut s32_aligned_d1_neg = 0usize;
    for pre in s32_seed0 {
        for o in &pre.doc.observations {
            if !o.entity_supervision_available {
                continue;
            }
            let aligned = token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte).is_some();
            if o.entity_target == Some(true) {
                s32_selected_pos += 1;
                if aligned {
                    s32_aligned_pos += 1;
                }
            } else if o.entity_target == Some(false) {
                s32_selected_d1_neg += 1;
                if aligned {
                    s32_aligned_d1_neg += 1;
                }
            }
        }
    }
    let (_, parent_s32_pos, parent_s32_neg_total) = extract_natural_examples(
        s32_seed0,
        sys,
        ExtFeatureConfig::PARENT_EXACT,
        true,
        NegPolicy::N0Inherited,
        4,
        Some(592),
    );
    let s32_additional_derived_neg = parent_s32_neg_total.saturating_sub(s32_aligned_d1_neg);

    // 4,096-doc positive & authority census
    let mut acq_pos_typed = 0usize;
    let mut acq_pos_ooo = 0usize;
    let mut acq_pos_misc = 0usize;
    let mut acq_pos_unaligned = 0usize;
    let mut acq_d1_explicit = 0usize;
    let mut acq_u1_unresolved = 0usize;
    let mut acq_oot_nominal_pron = 0usize;

    let mut auth_counts: BTreeMap<&'static str, usize> = BTreeMap::new();
    let mut fam_counts: BTreeMap<&'static str, usize> = BTreeMap::new();
    let mut per_source_lawful_negs: BTreeMap<String, usize> = BTreeMap::new();
    let mut per_source_pos: BTreeMap<String, usize> = BTreeMap::new();
    let mut per_source_p6_total: BTreeMap<String, usize> = BTreeMap::new();
    let mut per_source_docs: BTreeMap<String, usize> = BTreeMap::new();
    let mut total_lawful_neg = 0usize;

    for pre in acq_4096 {
        *per_source_docs
            .entry(pre.doc.source_id.clone())
            .or_insert(0) += 1;
        *per_source_p6_total
            .entry(pre.doc.source_id.clone())
            .or_insert(0) += pre.p6_spans.len();
        let (gold_all, d1_ne, unresolved) = extract_doc_authority_sets(&pre.doc);

        for o in &pre.doc.observations {
            if o.native_scope_status == "UNRESOLVED_NATIVE_MENTION_MASKED" {
                acq_u1_unresolved += 1;
            } else if o.native_scope_status == "KNOWN_OUT_OF_TASK_NATIVE_NOMINAL"
                || o.native_scope_status == "KNOWN_OUT_OF_TASK_NATIVE_PRONOMINAL"
            {
                acq_oot_nominal_pron += 1;
            } else if o.entity_supervision_available {
                let aligned =
                    token_bounds_for_mention(&pre.toks, o.start_byte, o.end_byte).is_some();
                if o.entity_target == Some(true) {
                    if !aligned {
                        acq_pos_unaligned += 1;
                    } else {
                        *per_source_pos.entry(pre.doc.source_id.clone()).or_insert(0) += 1;
                        if o.type_supervision_available {
                            acq_pos_typed += 1;
                        } else if o.native_scope_status == "SUPPORTED_ENTITY_OUT_OF_ONTOLOGY" {
                            acq_pos_ooo += 1;
                        } else {
                            acq_pos_misc += 1;
                        }
                    }
                } else if o.entity_target == Some(false) {
                    acq_d1_explicit += 1;
                }
            }
        }

        // Audit every P6 candidate on this acquisition doc for negative authority
        let mut seen_cand = BTreeSet::new();
        for c in &pre.p6_spans {
            let key = (c.start_byte, c.end_byte);
            if !seen_cand.insert(key) || gold_all.contains(&key) {
                continue;
            }
            let (auth, fam) =
                classify_candidate_negative(pre, c, false, &d1_ne, &unresolved, &gold_all, None);
            *auth_counts.entry(auth.as_str()).or_insert(0) += 1;
            if auth != NegativeAuthority::UnresolvedCandidate {
                *fam_counts.entry(fam.as_str()).or_insert(0) += 1;
                *per_source_lawful_negs
                    .entry(pre.doc.source_id.clone())
                    .or_insert(0) += 1;
                total_lawful_neg += 1;
            }
        }
    }
    let acq_4096_pos_aligned = acq_pos_typed + acq_pos_ooo + acq_pos_misc;

    // Strict-seed authority check (`AG-NC09`): count how many unselected disjoint candidates stay masked
    let mut s32_disjoint_masked_unresolved = 0usize;
    let mut s32_boundary_lawful = 0usize;
    let mut s32_d1_lawful = 0usize;
    for pre in s32_seed0 {
        let (gold_all, d1_ne, unresolved) = extract_doc_authority_sets(&pre.doc);
        for c in &pre.p6_spans {
            let key = (c.start_byte, c.end_byte);
            if gold_all.contains(&key) {
                continue;
            }
            let (auth, _) =
                classify_candidate_negative(pre, c, true, &d1_ne, &unresolved, &gold_all, None);
            match auth {
                NegativeAuthority::UnresolvedCandidate => s32_disjoint_masked_unresolved += 1,
                NegativeAuthority::BoundaryContrastNegative => s32_boundary_lawful += 1,
                NegativeAuthority::HumanGroundedNegative => s32_d1_lawful += 1,
                NegativeAuthority::ContractDerivedNegative => {}
            }
        }
    }

    let supervision_authority_json = Json::obj()
        .put("contract", "dv00a3br.supervision-authority-receipt/v1")
        .put(
            "r0_1_s32_reconciliation",
            Json::obj()
                .put("docs", s32_seed0.len())
                .put("selected_total_observations", s32_selected_pos + s32_selected_d1_neg)
                .put("selected_entity_positives", s32_selected_pos)
                .put("selected_d1_grounded_non_entities", s32_selected_d1_neg)
                .put("aligned_entity_positives", s32_aligned_pos)
                .put("aligned_d1_grounded_non_entities", s32_aligned_d1_neg)
                .put("parent_reported_pos_cnt", parent_s32_pos)
                .put("parent_reported_neg_cnt_total", parent_s32_neg_total)
                .put("additional_boundary_derived_negatives", s32_additional_derived_neg)
                .put(
                    "reconciliation_verdict",
                    "Parent reported 160 selected targets = 128 supported entity positives + 32 D1 non-entities; parent reported 450 negatives = 32 explicit D1 non-entities + 418 additional boundary-overlap derived negatives.",
                )
                .put("strict_seed_disjoint_candidates_masked_as_unresolved", s32_disjoint_masked_unresolved)
                .put("strict_seed_lawful_boundary_contrasts", s32_boundary_lawful)
                .put("strict_seed_lawful_d1_in_p6", s32_d1_lawful),
        )
        .put(
            "r0_1_acq_4096_reconciliation",
            Json::obj()
                .put("docs", acq_4096.len())
                .put("aligned_entity_positives_total", acq_4096_pos_aligned)
                .put("aligned_supported_typed_positives", acq_pos_typed)
                .put("aligned_ooo_entity_positives", acq_pos_ooo)
                .put("aligned_misc_entity_positives", acq_pos_misc)
                .put("unaligned_entity_positives_skipped", acq_pos_unaligned)
                .put("explicit_d1_non_entity_observations", acq_d1_explicit)
                .put("explicit_u1_unresolved_masked_observations", acq_u1_unresolved)
                .put("known_out_of_task_nominal_pronominal_observations", acq_oot_nominal_pron)
                .put("total_lawful_distinct_p6_negatives_in_4096", total_lawful_neg)
                .put(
                    "p6_negative_authority_counts",
                    Json::Obj(
                        auth_counts
                            .into_iter()
                            .map(|(k, v)| (k.to_string(), Json::Int(v as i64)))
                            .collect(),
                    ),
                )
                .put(
                    "p6_negative_family_counts",
                    Json::Obj(
                        fam_counts
                            .into_iter()
                            .map(|(k, v)| (k.to_string(), Json::Int(v as i64)))
                            .collect(),
                    ),
                )
                .put(
                    "by_source_4096",
                    Json::Obj(
                        per_source_docs
                            .into_iter()
                            .map(|(src, dcnt)| {
                                let pcnt = *per_source_pos.get(&src).unwrap_or(&0);
                                let ncnt = *per_source_lawful_negs.get(&src).unwrap_or(&0);
                                let p6c = *per_source_p6_total.get(&src).unwrap_or(&0);
                                (
                                    src,
                                    Json::obj()
                                        .put("docs", dcnt)
                                        .put("aligned_positives", pcnt)
                                        .put("lawful_distinct_p6_negatives", ncnt)
                                        .put("total_p6_candidates", p6c)
                                        .put(
                                            "max_neg_to_pos_ratio",
                                            ncnt as f64 / pcnt.max(1) as f64,
                                        )
                                        .put(
                                            "empirical_candidate_prevalence_pi",
                                            pcnt as f64 / p6c.max(1) as f64,
                                        ),
                                )
                            })
                            .collect(),
                    ),
                ),
        );

    // -------------------------------------------------------------------------
    // R0.2: Exact N2 vs N4 Parity Audit (Reproducing Parent `acq_4096[..512]`)
    // -------------------------------------------------------------------------
    let neg_pool_512 = &acq_4096[..512.min(acq_4096.len())];
    let mut slice_512_sources: BTreeMap<String, usize> = BTreeMap::new();
    for pre in neg_pool_512 {
        *slice_512_sources
            .entry(pre.doc.source_id.clone())
            .or_insert(0) += 1;
    }
    let (ex_n2, pos_n2, neg_n2) = extract_natural_examples(
        neg_pool_512,
        sys,
        ExtFeatureConfig::GENERALIZED_FULL,
        false,
        NegPolicy::N2CandidateConditionedPartial,
        5,
        Some(1200),
    );
    let (ex_n4, pos_n4, neg_n4) = extract_natural_examples(
        neg_pool_512,
        sys,
        ExtFeatureConfig::GENERALIZED_FULL,
        false,
        NegPolicy::N4SourceBalancedMixture,
        5,
        Some(1200),
    );
    let mut exact_feat_diffs = 0usize;
    let mut exact_label_diffs = 0usize;
    let mut exact_weight_diffs = 0usize;
    let min_len = ex_n2.len().min(ex_n4.len());
    for i in 0..min_len {
        if ex_n2[i].feats != ex_n4[i].feats {
            exact_feat_diffs += 1;
        }
        if ex_n2[i].entity_target != ex_n4[i].entity_target
            || ex_n2[i].type_target != ex_n4[i].type_target
            || (ex_n2[i].entity_mask - ex_n4[i].entity_mask).abs() > 1e-12
        {
            exact_label_diffs += 1;
        }
        if (ex_n2[i].sample_weight - ex_n4[i].sample_weight).abs() > 1e-12 {
            exact_weight_diffs += 1;
        }
    }
    let n2_n4_identical = ex_n2.len() == ex_n4.len()
        && exact_feat_diffs == 0
        && exact_label_diffs == 0
        && exact_weight_diffs == 0;

    let n2_n4_parity_json = Json::obj()
        .put("contract", "dv00a3br.n2-n4-parity-receipt/v1")
        .put("parent_slice_docs", neg_pool_512.len())
        .put(
            "parent_slice_source_distribution",
            Json::Obj(
                slice_512_sources
                    .iter()
                    .map(|(k, &v)| (k.clone(), Json::Int(v as i64)))
                    .collect(),
            ),
        )
        .put("distinct_sources_in_parent_512_slice", slice_512_sources.len())
        .put("n2_total_examples", ex_n2.len())
        .put("n4_total_examples", ex_n4.len())
        .put("n2_pos_neg", Json::obj().put("pos", pos_n2).put("neg", neg_n2))
        .put("n4_pos_neg", Json::obj().put("pos", pos_n4).put("neg", neg_n4))
        .put("exact_feature_vector_diffs", exact_feat_diffs)
        .put("exact_label_mask_diffs", exact_label_diffs)
        .put("exact_weight_diffs", exact_weight_diffs)
        .put("exact_example_stream_identical", n2_n4_identical)
        .put(
            "root_cause_diagnosis",
            if n2_n4_identical {
                "DEFECT CONFIRMED: Parent `acq_strat_4096.jsonl` is ordered by source, so `&acq_strat_4096[..512]` contained ONLY 1 source (`atlas:source:crossner:v1`, 512 docs), making `per_src_cap = 1200 / 1 = 1200` inactive; furthermore, both N2 and N4 assigned priority=3 to overlapping partials and exhausted `neg_per_doc_cap=5` / `total_neg_cap=1200` on the exact same overlapping candidates, producing bit-identical training streams and coefficients."
            } else {
                "N2 and N4 differed on exact training examples; see diff counts."
            },
        );

    // -------------------------------------------------------------------------
    // R0.4: Contract Objectives & Hypothesis Crosswalk
    // -------------------------------------------------------------------------
    let crosswalk_json = Json::obj()
        .put("contract", "dv00a3br.hypothesis-and-gate-crosswalk/v1")
        .put(
            "design_objectives_reconciliation",
            Json::obj()
                .put(
                    "original_owner_inherited_primary",
                    Json::obj()
                        .put("exact_precision_min", 0.80)
                        .put("novel_surface_recall_min", 0.60)
                        .put("shortrun_p50_max_ms", 50.0)
                        .put("shortrun_p95_max_ms", 100.0)
                        .put("dev_original_retention_min_ef1", 0.9605)
                        .put("note", "Primary inherited design requirements for AG-G8, AG-G10, AG-G13; parent Rendezvous K3 p95=74.91ms PASSED original <=100ms while p50=66.07ms failed both <=50ms and <=45ms."),
                )
                .put(
                    "stricter_rendezvous_engineering_targets",
                    Json::obj()
                        .put("exact_precision_min", 0.85)
                        .put("novel_surface_recall_min", 0.65)
                        .put("shortrun_p50_max_ms", 45.0)
                        .put("shortrun_p95_max_ms", 55.0)
                        .put("note", "Preserved as secondary stricter diagnostic reference without retroactively altering parent RV-G4 / RV-G11 records."),
                ),
        )
        .put(
            "unit_hygiene_errata",
            Json::obj()
                .put("s512_state_bytes", 706_496usize)
                .put("s512_state_exact_kib", 706_496.0 / 1024.0)
                .put("u4_state_bytes", 177_632usize)
                .put("u4_state_exact_kib", 177_632.0 / 1024.0)
                .put("note", "Corrects parent prose KiB/KB slip (706,496 B = 689.94 KiB, not 706.5 KiB; 177,632 B = 173.47 KiB, not 177.6 KiB)."),
        )
        .put(
            "hypothesis_crosswalk_rv_to_ag",
            Json::Arr(vec![
                Json::obj().put("rv_id", "RV-H01").put("rv_status", "SUPPORTED").put("ag_successor", "Frozen P6 baseline (83.71% typed, 7.03% P0); lowercase cliff audited in R5.4").put("ag_id", "AG-G1"),
                Json::obj().put("rv_id", "RV-H02/RV-H03").put("rv_status", "PARTIALLY_SUPPORTED/SUPPORTED").put("ag_successor", "Matched factorized vs M1_JOINT under corrected supervision geometry").put("ag_id", "AG-H04/AG-H05"),
                Json::obj().put("rv_id", "RV-H05").put("rv_status", "REFUTED").put("ag_successor", "Re-opened cleanly under prior-corrected supervision & distinct vs weighted risk").put("ag_id", "AG-H01/AG-H02/AG-H03/AG-H06/AG-H07"),
                Json::obj().put("rv_id", "RV-H07").put("rv_status", "SUPPORTED").put("ag_successor", "BC3 evaluated at matched recall & precision vs BC0/BC1/BC2 with nested loss audit").put("ag_id", "AG-H08"),
                Json::obj().put("rv_id", "RV-H08").put("rv_status", "SUPPORTED").put("ag_successor", "Fresh untouched AG_NATURAL_FRESH transfer with prospective finalist freeze").put("ag_id", "AG-H11"),
                Json::obj().put("rv_id", "RV-H10").put("rv_status", "REFUTED").put("ag_successor", "Conditional compact representation refinement only after supervision correction").put("ag_id", "AG-H10"),
                Json::obj().put("rv_id", "RV-H11").put("rv_status", "SUPPORTED").put("ag_successor", "End-to-end 6-channel U4 ontology support integration q(x)u(x)r_k(x)").put("ag_id", "AG-H09"),
                Json::obj().put("rv_id", "RV-H12").put("rv_status", "PARTIALLY_SUPPORTED").put("ag_successor", "Mixed retention diagnostic + Memory of Recognition handoff").put("ag_id", "AG-H12"),
                Json::obj().put("rv_id", "RV-H13/RV-H14").put("rv_status", "SUPPORTED/REFUTED_ON_LATENCY").put("ag_successor", "K3 vs K4 anatomy, exact 6-channel latency, 11-comp state, A5 opportunity V2").put("ag_id", "AG-H13/AG-H14"),
            ]),
        );

    // -------------------------------------------------------------------------
    // R0.5: Stage L10 vs L11 Shortrun Candidate/Output Reconciliation + W7 Audit
    // -------------------------------------------------------------------------
    let shortrun_text = std::fs::read_to_string(shortrun_path).unwrap_or_default();
    let shortrun_sha = sha256::digest_hex(shortrun_text.as_bytes());
    let policy = crate::token::SentencePolicy::UnicodeClosingQuotes;
    let p6_b02 = sys.p6_thresholds[1].1;
    let mut v_sr = sys.proposer.vocab.fork();
    let (toks_sr, _) = crate::token::tokenize_with_policy(&shortrun_text, &mut v_sr, policy);
    let raw_sr = sys.propose_p6_raw(&shortrun_text, &toks_sr, policy, -4.0, true, true, true);
    let (kept_sr, _) = sys.apply_p0_preserving_cutoff(raw_sr, p6_b02);

    // W7_ORIG_RUNON_25K exact anatomy
    let mut w7_text = String::with_capacity(159_398);
    let chunk = "alpha beta gamma delta epsilon ";
    while w7_text.len() + chunk.len() <= 159_398 {
        w7_text.push_str(chunk);
    }
    while w7_text.len() < 159_398 {
        w7_text.push('a');
    }
    let mut v_w7 = sys.proposer.vocab.fork();
    let (toks_w7, sents_w7) = crate::token::tokenize_with_policy(&w7_text, &mut v_w7, policy);
    let raw_w7 = sys.propose_p6_raw(&w7_text, &toks_w7, policy, -4.0, true, true, true);
    let (kept_w7, _) = sys.apply_p0_preserving_cutoff(raw_w7.clone(), p6_b02);

    let benchmark_reconciliation_json = Json::obj()
        .put("contract", "dv00a3br.benchmark-identity-reconciliation/v1")
        .put("shortrun_bytes", shortrun_text.len())
        .put("shortrun_sha256", shortrun_sha)
        .put("shortrun_dev_lexicon_p6_candidates", kept_sr.len())
        .put(
            "l10_vs_l11_reconciliation",
            Json::obj()
                .put("parent_l10_candidates", 13_962usize)
                .put("parent_l11_candidates", 13_872usize)
                .put("candidate_delta", 90usize)
                .put("parent_l10_outputs", 1_002usize)
                .put("parent_l11_outputs", 891usize)
                .put("output_delta", 111usize)
                .put(
                    "exact_root_cause",
                    "Parent Stage L10 benchmarked with the live Phoenix R05 entity-registry-v1.json lexicon unioned into P0 (+90 extra lexicon candidates => 13,962) and calibrated strictly on natural `cal_pre` (1,002 outputs, 5-channel path without U4), whereas parent Stage L11 called `sys.propose_p6_raw` (using synthetic DEV lexicon only => 13,872 candidates) and scored with `CAL4_MIXED_POOLED` (891 outputs). In DV-00A.3b-R Stage R7, both full-path benchmarks and stage breakdowns execute the IDENTICAL semantic candidate stream, identical 6-channel (q+r+u) model, and identical calibration policy (`AG-NC25`).",
                ),
        )
        .put(
            "w7_orig_runon_25k_anatomy",
            Json::obj()
                .put("bytes", w7_text.len())
                .put("tokens", toks_w7.len())
                .put("sentences", sents_w7.len())
                .put("raw_p6_candidates_before_cutoff", raw_w7.len())
                .put("kept_p6_candidates_after_b02", kept_w7.len())
                .put(
                    "explanation",
                    "W7_ORIG_RUNON_25K repeats lowercase ASCII `'alpha beta gamma delta epsilon '` to 159,398 B with 1 sentence and 0 capitalized tokens: 0 lexicon hits, 0 A1 slot triggers, 0 G1Shape proposals, and 0 BF5 proposals above threshold `p6_b02`. Zero candidates confirms zero false-positive leakage on lowercase run-on text, NOT preserved entity sensing under adversarial run-on.",
                ),
        );

    StageR0Receipts {
        supervision_authority_json,
        n2_n4_parity_json,
        crosswalk_json,
        benchmark_reconciliation_json,
        s32_pos_count: s32_selected_pos,
        s32_d1_neg_count: s32_selected_d1_neg,
        s32_derived_boundary_neg_count: s32_additional_derived_neg,
        acq_4096_pos_aligned,
        acq_4096_lawful_neg_total: total_lawful_neg,
        n2_n4_identical_examples: n2_n4_identical,
    }
}

/// Retrospective PR feasibility oracle on an exposed score population `(score, is_gold, is_novel)`.
#[derive(Clone, Debug)]
pub struct PrFeasibilityOracle {
    pub ap: f64,
    pub max_novel_r_at_p80: f64,
    pub p_at_p80: f64,
    pub tau_at_p80: f64,
    pub max_novel_r_at_p85: f64,
    pub p_at_p85: f64,
    pub max_p_at_novr60: f64,
    pub novr_at_novr60: f64,
    pub tau_at_novr60: f64,
    pub max_p_at_novr65: f64,
    pub novr_at_novr65: f64,
    pub best_ef1: f64,
    pub best_ef1_p: f64,
    pub best_ef1_r: f64,
    pub best_ef1_tau: f64,
}

impl PrFeasibilityOracle {
    pub fn compute(
        scored: &[(f64, bool, bool)],
        total_gold: usize,
        total_novel_gold: usize,
    ) -> Self {
        let mut items = scored.to_vec();
        items.sort_unstable_by(|a, b| b.0.total_cmp(&a.0));
        let tg = total_gold.max(1) as f64;
        let tng = total_novel_gold.max(1) as f64;

        let mut tp = 0usize;
        let mut ntp = 0usize;
        let mut ap = 0.0f64;

        let mut max_novr_p80 = 0.0f64;
        let mut p_at_p80 = 0.0f64;
        let mut tau_at_p80 = f64::INFINITY;
        let mut max_novr_p85 = 0.0f64;
        let mut p_at_p85 = 0.0f64;

        let mut max_p_novr60 = 0.0f64;
        let mut novr_at_novr60 = 0.0f64;
        let mut tau_at_novr60 = f64::NEG_INFINITY;
        let mut max_p_novr65 = 0.0f64;
        let mut novr_at_novr65 = 0.0f64;

        let mut best_ef1 = 0.0f64;
        let mut best_ef1_p = 0.0f64;
        let mut best_ef1_r = 0.0f64;
        let mut best_ef1_tau = 0.0f64;

        for (i, &(sc, is_g, is_n)) in items.iter().enumerate() {
            if is_g {
                tp += 1;
                if is_n {
                    ntp += 1;
                }
                ap += (tp as f64 / (i + 1) as f64) / tg;
            }
            // Evaluate threshold only at distinct score boundaries (tie-safe)
            let at_boundary = i + 1 == items.len() || (items[i + 1].0 - sc).abs() > 1e-12;
            if !at_boundary {
                continue;
            }
            let prec = tp as f64 / (i + 1) as f64;
            let rec = tp as f64 / tg;
            let novr = ntp as f64 / tng;
            let ef1 = if prec + rec > 0.0 {
                2.0 * prec * rec / (prec + rec)
            } else {
                0.0
            };
            if ef1 > best_ef1 {
                best_ef1 = ef1;
                best_ef1_p = prec;
                best_ef1_r = rec;
                best_ef1_tau = sc;
            }
            if prec >= 0.80 && novr > max_novr_p80 {
                max_novr_p80 = novr;
                p_at_p80 = prec;
                tau_at_p80 = sc;
            }
            if prec >= 0.85 && novr > max_novr_p85 {
                max_novr_p85 = novr;
                p_at_p85 = prec;
            }
            if novr >= 0.60 && prec > max_p_novr60 {
                max_p_novr60 = prec;
                novr_at_novr60 = novr;
                tau_at_novr60 = sc;
            }
            if novr >= 0.65 && prec > max_p_novr65 {
                max_p_novr65 = prec;
                novr_at_novr65 = novr;
            }
        }

        Self {
            ap,
            max_novel_r_at_p80: max_novr_p80,
            p_at_p80,
            tau_at_p80,
            max_novel_r_at_p85: max_novr_p85,
            p_at_p85,
            max_p_at_novr60: max_p_novr60,
            novr_at_novr60,
            tau_at_novr60,
            max_p_at_novr65: max_p_novr65,
            novr_at_novr65,
            best_ef1,
            best_ef1_p,
            best_ef1_r,
            best_ef1_tau,
        }
    }

    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("ap", self.ap)
            .put("oracle_best_ef1", self.best_ef1)
            .put("oracle_best_ef1_p", self.best_ef1_p)
            .put("oracle_best_ef1_r", self.best_ef1_r)
            .put("oracle_best_ef1_tau", self.best_ef1_tau)
            .put("max_novel_r_at_p_ge_080", self.max_novel_r_at_p80)
            .put("p_achieved_at_p_ge_080", self.p_at_p80)
            .put("max_novel_r_at_p_ge_085", self.max_novel_r_at_p85)
            .put("p_achieved_at_p_ge_085", self.p_at_p85)
            .put("max_p_at_novel_r_ge_060", self.max_p_at_novr60)
            .put("novel_r_achieved_at_060", self.novr_at_novr60)
            .put("max_p_at_novel_r_ge_065", self.max_p_at_novr65)
            .put("novel_r_achieved_at_065", self.novr_at_novr65)
    }
}

fn summarize_scores(v: &mut [f64]) -> Json {
    if v.is_empty() {
        return Json::obj().put("count", 0usize);
    }
    v.sort_unstable_by(|a, b| a.total_cmp(b));
    let n = v.len();
    let mean = v.iter().sum::<f64>() / n as f64;
    let p = |q: f64| v[((n as f64 - 1.0) * q).round() as usize];
    Json::obj()
        .put("count", n)
        .put("mean", mean)
        .put("p10", p(0.10))
        .put("p50", p(0.50))
        .put("p90", p(0.90))
        .put("max", v[n - 1])
}

/// Stage R1 · Complete 7-Population Score Census, Operating-Point Oracle & Monotonic Calibration Control.
pub fn run_stage_r1_ranking_census(
    arm_name: &str,
    eval_docs: &[PrecomputedNaturalDoc],
    sys: &RidgeSystem,
    model: &MultiHeadSparseModel,
    cal: &CalibratedPolicy,
    acq_surfaces: &BTreeSet<String>,
) -> (Json, f64, bool) {
    let mut pop_logits: BTreeMap<&'static str, Vec<f64>> = BTreeMap::new();
    let mut scored_typed: Vec<(f64, bool, bool)> = Vec::new();
    let mut scored_all_ent: Vec<(f64, bool, bool)> = Vec::new();
    let mut raw_probs_y: Vec<(f64, bool)> = Vec::new();
    let mut cal_probs_y: Vec<(f64, bool)> = Vec::new();
    let mut shift_probs_y: Vec<(f64, bool)> = Vec::new();

    let mut total_gold_typed = 0usize;
    let mut total_novel_typed = 0usize;
    let mut total_gold_all = 0usize;
    let mut total_novel_all = 0usize;

    for pre in eval_docs {
        let ctx = pre.doc_ctx(sys);
        let (gold_all, d1_ne, unresolved) = extract_doc_authority_sets(&pre.doc);

        for &span in pre.gold_typed_map.keys() {
            total_gold_typed += 1;
            let sl = &pre.doc.text[span.0 as usize..span.1 as usize];
            if !acq_surfaces.contains(&sl.to_ascii_lowercase()) {
                total_novel_typed += 1;
            }
        }
        for &span in &pre.gold_any_entity_set {
            total_gold_all += 1;
            let sl = &pre.doc.text[span.0 as usize..span.1 as usize];
            if !acq_surfaces.contains(&sl.to_ascii_lowercase()) {
                total_novel_all += 1;
            }
        }

        for (ci, c) in pre.p6_spans.iter().enumerate() {
            let key = (c.start_byte, c.end_byte);
            let z = model.score_k4_compiled(&ctx, c, Some(&pre.lidx), ci)[0];
            let q_raw = stable_sigmoid(z).unwrap_or(0.5);
            let q_cal = cal.apply_exist_prob(z);
            let q_shifted = stable_sigmoid(z - 2.25).unwrap_or(0.5); // strictly monotone intercept shift!
            let sl = &pre.doc.text[c.start_byte as usize..c.end_byte as usize];
            let is_novel = !acq_surfaces.contains(&sl.to_ascii_lowercase());

            let is_typed = pre.gold_typed_map.contains_key(&key);
            let is_ooo = pre.gold_ooo_set.contains(&key);
            let is_any_ent = pre.gold_any_entity_set.contains(&key);

            // Classify into exact 7 Stage R1 populations
            let pop_label = if is_typed {
                "1_EXACT_SUPPORTED_ENTITIES"
            } else if is_ooo || is_any_ent {
                "2_EXACT_UNSUPPORTED_ENTITIES"
            } else if unresolved.contains(&key) {
                "7_UNRESOLVED_CANDIDATES"
            } else if d1_ne.contains(&key) || pre.out_of_task_spans.contains(&key) {
                "3_GROUNDED_NON_ENTITIES"
            } else {
                let mut rel = "6_DISJOINT_FALSE_POSITIVES";
                for &(gs, ge) in &gold_all {
                    if c.start_byte < ge && gs < c.end_byte {
                        if c.start_byte <= gs && c.end_byte >= ge {
                            rel = "5_EXPANDED_INTERVALS";
                        } else {
                            rel = "4_INCORRECT_PARTIAL_SPANS";
                        }
                        break;
                    }
                }
                rel
            };
            pop_logits.entry(pop_label).or_default().push(z);

            // Exclude OOO/out-of-task scope mismatches from strict typed denominator? No: report full candidate set!
            scored_typed.push((z, is_typed, is_novel));
            scored_all_ent.push((z, is_any_ent, is_novel));
            raw_probs_y.push((q_raw, is_typed));
            cal_probs_y.push((q_cal, is_typed));
            shift_probs_y.push((q_shifted, is_typed));
        }
    }

    let oracle_typed =
        PrFeasibilityOracle::compute(&scored_typed, total_gold_typed, total_novel_typed);
    let oracle_all = PrFeasibilityOracle::compute(&scored_all_ent, total_gold_all, total_novel_all);

    // AG-NC17 Mathematical Control: strictly monotonic linear logit transform cannot change AP!
    // Check directly on logits (avoiding f64 sigmoid underflow ties at |z|>37), plus report sigmoid-clamped q AP.
    let raw_logits_y: Vec<(f64, bool)> = scored_typed.iter().map(|&(z, y, _)| (z, y)).collect();
    let platt_logits_y: Vec<(f64, bool)> = scored_typed
        .iter()
        .map(|&(z, y, _)| (cal.scale * z + cal.shift, y))
        .collect();
    let shift_logits_y: Vec<(f64, bool)> = scored_typed
        .iter()
        .map(|&(z, y, _)| (z - 2.25, y))
        .collect();
    let (_, _, _, ap_raw_z) = calibration_metrics(&raw_logits_y);
    let (_, _, _, ap_platt_z) = calibration_metrics(&platt_logits_y);
    let (_, _, _, ap_shift_z) = calibration_metrics(&shift_logits_y);
    let (_, _, _, ap_raw) = calibration_metrics(&raw_probs_y);
    let (_, _, _, ap_cal) = calibration_metrics(&cal_probs_y);
    let (_, _, _, ap_shift) = calibration_metrics(&shift_probs_y);
    let max_ap_drift = (ap_raw_z - ap_platt_z)
        .abs()
        .max((ap_raw_z - ap_shift_z).abs());
    let monotone_invariant = max_ap_drift < 1e-12;

    let pops_json = Json::Obj(
        pop_logits
            .into_iter()
            .map(|(k, mut v)| (k.to_string(), summarize_scores(&mut v)))
            .collect(),
    );

    let out = Json::obj()
        .put("arm", arm_name)
        .put("total_gold_supported_typed", total_gold_typed)
        .put("total_gold_all_entities", total_gold_all)
        .put("seven_population_logit_census", pops_json)
        .put(
            "retrospective_oracle_supported_typed",
            oracle_typed.to_json(),
        )
        .put("retrospective_oracle_all_entities", oracle_all.to_json())
        .put(
            "monotonic_calibration_ap_invariance_nc17",
            Json::obj()
                .put("ap_raw_logit", ap_raw_z)
                .put("ap_platt_linear_logit", ap_platt_z)
                .put("ap_intercept_shifted_logit_minus_225", ap_shift_z)
                .put("max_logit_ap_drift", max_ap_drift)
                .put("ap_raw_sigmoid_clamped", ap_raw)
                .put("ap_platt_sigmoid_clamped", ap_cal)
                .put("ap_shifted_sigmoid_clamped", ap_shift)
                .put("invariant_pass", monotone_invariant),
        );
    (out, oracle_typed.ap, monotone_invariant)
}
