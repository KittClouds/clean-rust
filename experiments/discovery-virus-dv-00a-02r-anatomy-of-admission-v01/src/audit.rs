//! Stage A supervision ledger and strict anti-leakage verification audit.
//!
//! Confirms zero evaluation root/template/identity leakage into acquisition,
//! qualification, calibration, seed sets, base vocabulary, or IDF statistics.

use std::collections::{BTreeMap, BTreeSet};

use crate::corpus_synth::{Cohort, EntityClass, Population, SeedBudget, Split, NUM_CLASSES};
use crate::json::Json;
use crate::normalize::normalize;

#[derive(Clone, Debug)]
pub struct AuditReport {
    pub leakage_free: bool,
    pub overlapping_eval_roots: usize,
    pub overlapping_eval_identities: usize,
    pub overlapping_eval_dup_groups: usize,
    pub unfamiliar_surface_eval_count: usize,
    pub leaked_unfamiliar_surfaces: usize,
    pub train_vocab_eval_only_leaks: usize,
    pub qual_mentions: usize,
    pub cal_mentions: usize,
    pub eval_mentions: usize,
    pub acq_mentions: usize,
}

pub fn run_leakage_audit(pop: &Population, train_vocab_tokens: &BTreeSet<String>) -> AuditReport {
    let mut non_eval_roots = BTreeSet::new();
    let mut non_eval_identities = BTreeSet::new();
    let mut non_eval_dup_groups = BTreeSet::new();
    let mut non_eval_surfaces = BTreeSet::new();
    let mut non_eval_raw_tokens = BTreeSet::new();

    let mut acq_mentions = 0usize;
    let mut qual_mentions = 0usize;
    let mut cal_mentions = 0usize;
    let mut eval_mentions = 0usize;

    for doc in &pop.docs {
        if doc.split != Split::Eval {
            non_eval_roots.insert(doc.root_id.clone());
            non_eval_dup_groups.insert(doc.duplicate_group.clone());
            for tok in crate::normalize::normalize(&doc.text).split_whitespace() {
                non_eval_raw_tokens.insert(tok.to_string());
            }
            for m in &doc.mentions {
                non_eval_identities.insert(m.identity_key.clone());
                non_eval_surfaces.insert(normalize(&m.surface));
            }
            match doc.split {
                Split::Acquisition => acq_mentions += doc.mentions.len(),
                Split::Qualification => qual_mentions += doc.mentions.len(),
                Split::Calibration => cal_mentions += doc.mentions.len(),
                Split::Eval => {}
            }
        }
    }

    let mut overlapping_eval_roots = 0usize;
    let mut overlapping_eval_identities = 0usize;
    let mut overlapping_eval_dup_groups = 0usize;
    let mut unfamiliar_surface_eval_count = 0usize;
    let mut leaked_unfamiliar_surfaces = 0usize;
    let mut eval_only_surface_tokens = BTreeSet::new();

    for doc in &pop.docs {
        if doc.split != Split::Eval {
            continue;
        }
        if non_eval_roots.contains(&doc.root_id) {
            overlapping_eval_roots += 1;
        }
        if non_eval_dup_groups.contains(&doc.duplicate_group) {
            overlapping_eval_dup_groups += 1;
        }
        for m in &doc.mentions {
            eval_mentions += 1;
            if non_eval_identities.contains(&m.identity_key) {
                overlapping_eval_identities += 1;
            }
            if matches!(m.cohort, Cohort::UsFc | Cohort::UsUc) {
                unfamiliar_surface_eval_count += 1;
                let norm = normalize(&m.surface);
                if non_eval_surfaces.contains(&norm) {
                    leaked_unfamiliar_surfaces += 1;
                }
                for tok in norm.split_whitespace() {
                    if !non_eval_raw_tokens.contains(tok) {
                        eval_only_surface_tokens.insert(tok.to_string());
                    }
                }
            }
        }
    }

    let train_vocab_eval_only_leaks = eval_only_surface_tokens
        .iter()
        .filter(|tok| train_vocab_tokens.contains(*tok))
        .count();

    let leakage_free = overlapping_eval_roots == 0
        && overlapping_eval_identities == 0
        && overlapping_eval_dup_groups == 0
        && leaked_unfamiliar_surfaces == 0
        && train_vocab_eval_only_leaks == 0;

    AuditReport {
        leakage_free,
        overlapping_eval_roots,
        overlapping_eval_identities,
        overlapping_eval_dup_groups,
        unfamiliar_surface_eval_count,
        leaked_unfamiliar_surfaces,
        train_vocab_eval_only_leaks,
        qual_mentions,
        cal_mentions,
        eval_mentions,
        acq_mentions,
    }
}

pub fn build_supervision_ledger(
    pop: &Population,
    audit: &AuditReport,
    r05_registry_sha256: &str,
) -> Json {
    let mut qual_per_class = [0usize; NUM_CLASSES];
    let mut cal_per_class = [0usize; NUM_CLASSES];
    let mut eval_per_class = [0usize; NUM_CLASSES];
    let mut family_counts: BTreeMap<&str, usize> = BTreeMap::new();

    for doc in &pop.docs {
        *family_counts.entry(doc.family).or_insert(0) += doc.mentions.len();
        for m in &doc.mentions {
            match doc.split {
                Split::Qualification => qual_per_class[m.label.index()] += 1,
                Split::Calibration => cal_per_class[m.label.index()] += 1,
                Split::Eval => eval_per_class[m.label.index()] += 1,
                Split::Acquisition => {}
            }
        }
    }

    let mut budgets_json = Vec::new();
    for budget in SeedBudget::ALL {
        let s = pop.seed_set(budget);
        let mut class_map = Json::obj();
        for cls in EntityClass::ALL {
            class_map = class_map.put(
                cls.as_str(),
                Json::obj()
                    .put("grounded_count", s.per_class_counts[cls.index()])
                    .put("shortfall", s.shortfalls[cls.index()]),
            );
        }
        budgets_json.push(
            Json::obj()
                .put("budget", budget.as_str())
                .put("total_grounded_mentions", s.items.len())
                .put("classes", class_map),
        );
    }

    Json::obj()
        .put("contract", "dv00a2.supervision-ledger/v1")
        .put("pretrained_parameters", 0usize)
        .put("external_inference_dependencies", 0usize)
        .put("model_generated_pseudo_labels_used", false)
        .put("oracle_domain_labels_in_features", false)
        .put("shortrun_used_for_learning", false)
        .put(
            "r05_registry_role",
            "performance_only_no_learning_supervision",
        )
        .put("r05_registry_sha256", r05_registry_sha256)
        .put("seed_budgets", Json::Arr(budgets_json))
        .put(
            "split_supervision_totals",
            Json::obj()
                .put("acquisition_total_mentions", audit.acq_mentions)
                .put("qualification_grounded_mentions", audit.qual_mentions)
                .put("calibration_grounded_mentions", audit.cal_mentions)
                .put("eval_locked_mentions", audit.eval_mentions),
        )
        .put(
            "qualification_per_class",
            class_counts_json(&qual_per_class),
        )
        .put("calibration_per_class", class_counts_json(&cal_per_class))
        .put("eval_per_class", class_counts_json(&eval_per_class))
        .put(
            "anti_leakage_audit",
            Json::obj()
                .put("leakage_free", audit.leakage_free)
                .put("overlapping_eval_roots", audit.overlapping_eval_roots)
                .put(
                    "overlapping_eval_identities",
                    audit.overlapping_eval_identities,
                )
                .put(
                    "overlapping_eval_dup_groups",
                    audit.overlapping_eval_dup_groups,
                )
                .put(
                    "unfamiliar_surface_eval_mentions",
                    audit.unfamiliar_surface_eval_count,
                )
                .put(
                    "leaked_unfamiliar_surfaces",
                    audit.leaked_unfamiliar_surfaces,
                )
                .put(
                    "train_vocab_eval_only_leaks",
                    audit.train_vocab_eval_only_leaks,
                ),
        )
}

fn class_counts_json(counts: &[usize; NUM_CLASSES]) -> Json {
    let mut obj = Json::obj();
    for cls in EntityClass::ALL {
        obj = obj.put(cls.as_str(), counts[cls.index()]);
    }
    obj
}
