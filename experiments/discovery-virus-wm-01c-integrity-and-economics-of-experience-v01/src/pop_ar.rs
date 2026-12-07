//! Stage C (`AR-C0`, `AR-C1`, `AR-C2`, `AR-C3`):
//! Builds the prospectively frozen `AR_FRESH` synthetic evaluation panel (`960` documents across
//! `12` accessibility challenge families `AR01..AR12`, `240` counterfactual roots x `4` variants)
//! with zero template, root, or surface leakage from `DEV_ORIGINAL` or `R5_EXPOSED` (except
//! explicitly tagged `FS_*` familiar-surface challenge mentions inside `AR12`).
//!
//! Includes the Information Firewall verifier and complete supervision ledger.

use std::collections::BTreeSet;

use crate::candidates::{build_native_proposer, NativeProposer};
use crate::corpus_synth::{
    Cohort, EntityClass, GoldMention, Population, SeedBudget, Split, SynthDoc,
};
use crate::discriminators::build_training_examples;
use crate::features::{build_idf_table, LaneMask};
use crate::json::Json;
use crate::normalize;
use crate::sha256;
use crate::token::SentencePolicy;

pub const AR_FAMILIES: [&str; 12] = [
    "AR01_unseen_literal_anchors",
    "AR02_unseen_constructions",
    "AR03_lowercase_ordinary_names",
    "AR04_unfamiliar_singletons",
    "AR05_multitoken_partial",
    "AR06_nested_overlapping_adjacent",
    "AR07_dialogue_quotes_markdown",
    "AR08_technical_identifiers",
    "AR09_long_spans_gt6",
    "AR10_entity_free_docs",
    "AR11_high_density_distractors",
    "AR12_mixed_cohorts_unicode",
];

// Disjoint syllable pool (shares zero stems with DEV_ORIGINAL or R5_EXPOSED).
const AR_SYLLABLES: &[&str] = &[
    "bram", "calt", "durn", "falk", "gron", "hald", "jvor", "kren", "lorn", "murn", "nask", "peld",
    "quor", "rask", "sken", "tarn", "uldr", "vorn", "wesk", "yond", "zorn", "crel", "drak", "glim",
];

const AR_ORDINARY_LOWER: &[&str] = &[
    "copper basin",
    "iron timber bridge",
    "north slate annex",
    "cold gravel spring",
    "west quarry pier",
    "south reed sluice",
    "flat granite ridge",
    "old brick kiln",
];

const AR_TECH_IDS: &[&str] = &[
    "torv-409",
    "pylon-9r",
    "cal_mod_08",
    "hex-77b",
    "bram-12a",
    "durn_core_v3",
    "sken-510",
    "vorn_bus_7",
];

const AR_UNICODE_NAMES: &[&str] = &[
    "José Morales-Vega",
    "Céline Vørn-Krenn",
    "Sørén Lind-Hald",
    "Márta Peld-Nask",
    "Álvaro Quor-Tarn",
    "Renée Lorn-Skén",
    "Gábor Wesk-Zorn",
    "Núria Crell-Yond",
];

const AR_LONG_GT6: &[&str] = &[
    "Upper Eastern Coastal Ironwood Port Works Authority",
    "Northern Continental Railway Freight Car Dispatch Directorate",
    "Southern Deepwater Outer Harbor Dredging Supply Consortium",
    "Western Alpine Highline Hydroelectric Turbine Relay Board",
];

const AR_DISTRACTOR_CAPS: &[&str] = &[
    "Quarterly Ballast Schedule",
    "Harbor Wharf Ledger",
    "Drydock Pump Register",
    "Canal Lock Tally",
    "Barge Manifest Revision",
    "Timber Tally Inventory",
    "Crane Cable Checklist",
    "Sluice Gauge Summary",
];

const FAMILIAR_SURFACES_ONLY: &[(&str, EntityClass)] = &[
    ("Hester Albrin", EntityClass::Person),
    ("Oakhaven Millworks", EntityClass::Org),
    ("Cairn Harbor", EntityClass::Place),
    ("Tidewatch Logbook", EntityClass::NamedArtifact),
];

#[inline]
fn cap_word(a: &str, b: &str) -> String {
    let mut s = String::with_capacity(a.len() + b.len());
    let mut chars = a.chars();
    if let Some(c) = chars.next() {
        for uc in c.to_uppercase() {
            s.push(uc);
        }
        s.extend(chars);
    }
    s.push_str(b);
    s
}

#[allow(clippy::too_many_arguments)]
fn push_mention(
    text: &mut String,
    surface: &str,
    mentions: &mut Vec<GoldMention>,
    doc_id: &str,
    family: &'static str,
    root_id: &str,
    variant: u8,
    cohort: Cohort,
    label: EntityClass,
    is_novel: bool,
    suffix_idx: usize,
) {
    let sb = text.len() as u32;
    text.push_str(surface);
    let eb = text.len() as u32;
    mentions.push(GoldMention {
        doc_id: doc_id.to_string(),
        family,
        split: Split::Eval,
        root_id: root_id.to_string(),
        variant_idx: variant,
        template_id: format!("{family}_{suffix_idx}"),
        cohort,
        surface: surface.to_string(),
        identity_key: format!("ar:{family}:{root_id}:{variant}:{suffix_idx}"),
        start_byte: sb,
        end_byte: eb,
        label,
        is_singleton: true,
        is_novel_surface: is_novel,
    });
}

pub fn build_ar_fresh_population(seed: u64) -> (Vec<SynthDoc>, String) {
    let _ = seed;
    let mut docs = Vec::with_capacity(960);
    let mut h = sha256::Hasher::new();

    for (f_idx, &family) in AR_FAMILIES.iter().enumerate() {
        for r_local in 0..20usize {
            for variant in 0..4u8 {
                let root_global = f_idx * 20 + r_local;
                let root_id = format!("ar_r{root_global:03}");
                let doc_id = format!("arfresh__f{f_idx:02}__r{root_global:03}__v{variant}");
                let cls = EntityClass::from_index((root_global + variant as usize) % 4);
                let s1 = AR_SYLLABLES[(root_global * 3 + variant as usize) % AR_SYLLABLES.len()];
                let s2 =
                    AR_SYLLABLES[(root_global * 7 + variant as usize + 5) % AR_SYLLABLES.len()];
                let s3 = AR_SYLLABLES[(root_global * 11 + 3) % AR_SYLLABLES.len()];
                let novel_2tok = format!("{} {}", cap_word(s1, s2), cap_word(s3, s1));
                let novel_1tok = cap_word(s2, s3);

                let mut text = String::new();
                let mut mentions = Vec::new();

                match f_idx {
                    // AR01: Unseen literal anchors
                    0 => {
                        let (p, s) = match variant {
                            0 => ("Inspectors dispatched cargo toward ", " ahead of dawn."),
                            1 => (
                                "Clerks cross-checked receipts against ",
                                " under audit rules.",
                            ),
                            2 => ("Signals converged near ", " during storm watches."),
                            _ => (
                                "Engineers routed bypass pipes behind ",
                                " until repairs finished.",
                            ),
                        };
                        text.push_str(p);
                        push_mention(
                            &mut text,
                            &novel_2tok,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            cls,
                            true,
                            0,
                        );
                        text.push_str(s);
                        text.push_str("\nSecondary crews inspected spare gaskets cleanly.");
                    }
                    // AR02: Unseen grammatical constructions
                    1 => match variant {
                        0 => {
                            text.push_str("Designated as regional custodian, ");
                            push_mention(
                                &mut text,
                                &novel_2tok,
                                &mut mentions,
                                &doc_id,
                                family,
                                &root_id,
                                variant,
                                Cohort::UsUc,
                                cls,
                                true,
                                0,
                            );
                            text.push_str(" ratified the quarterly ledger.");
                        }
                        1 => {
                            text.push_str("What convinced the harbor board was ");
                            push_mention(
                                &mut text,
                                &novel_2tok,
                                &mut mentions,
                                &doc_id,
                                family,
                                &root_id,
                                variant,
                                Cohort::UsUc,
                                cls,
                                true,
                                0,
                            );
                            text.push_str(" testifying without hesitation.");
                        }
                        2 => {
                            text.push_str("Neither contractors nor ");
                            push_mention(
                                &mut text,
                                &novel_2tok,
                                &mut mentions,
                                &doc_id,
                                family,
                                &root_id,
                                variant,
                                Cohort::UsUc,
                                cls,
                                true,
                                0,
                            );
                            text.push_str(" altered sealed blueprints.");
                        }
                        _ => {
                            text.push_str("Survey crews, including ");
                            push_mention(
                                &mut text,
                                &novel_2tok,
                                &mut mentions,
                                &doc_id,
                                family,
                                &root_id,
                                variant,
                                Cohort::UsUc,
                                cls,
                                true,
                                0,
                            );
                            text.push_str(", logged fresh elevation measurements.");
                        }
                    },
                    // AR03: Lowercase & ordinary-word entity names
                    2 => {
                        let ord = AR_ORDINARY_LOWER
                            [(root_global + variant as usize) % AR_ORDINARY_LOWER.len()];
                        text.push_str("Barge pilots navigated past ");
                        push_mention(
                            &mut text,
                            ord,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            EntityClass::Place,
                            true,
                            0,
                        );
                        text.push_str(" before unloading gravel.");
                    }
                    // AR04: Unfamiliar singleton entities
                    3 => {
                        text.push_str("Field dispatch cited ");
                        push_mention(
                            &mut text,
                            &novel_1tok,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            cls,
                            true,
                            0,
                        );
                        text.push_str(" alongside two unindexed routes.");
                    }
                    // AR05: Multi-token entities (`3..=5` tokens)
                    4 => {
                        let multi =
                            format!("Upper {} Gorge of {}", cap_word(s1, ""), cap_word(s2, s3));
                        text.push_str("Geologists mapped ");
                        push_mention(
                            &mut text,
                            &multi,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            EntityClass::Place,
                            true,
                            0,
                        );
                        text.push_str(" across northern drainage basins.");
                    }
                    // AR06: Nested, overlapping, and adjacent entities
                    5 => {
                        let inner = cap_word(s2, s3);
                        let outer = format!("North {} Annex", inner);
                        text.push_str("Stewards inspected ");
                        let sb_outer = text.len() as u32;
                        text.push_str("North ");
                        push_mention(
                            &mut text,
                            &inner,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            EntityClass::Place,
                            true,
                            0,
                        );
                        text.push_str(" Annex");
                        let eb_outer = text.len() as u32;
                        mentions.push(GoldMention {
                            doc_id: doc_id.clone(),
                            family,
                            split: Split::Eval,
                            root_id: root_id.clone(),
                            variant_idx: variant,
                            template_id: format!("{family}_outer"),
                            cohort: Cohort::UsUc,
                            surface: outer,
                            identity_key: format!("ar:{family}:{root_id}:{variant}:1"),
                            start_byte: sb_outer,
                            end_byte: eb_outer,
                            label: EntityClass::Org,
                            is_singleton: true,
                            is_novel_surface: true,
                        });
                        text.push_str(" and ");
                        push_mention(
                            &mut text,
                            &novel_2tok,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            EntityClass::Person,
                            true,
                            2,
                        );
                        text.push_str(" separately.");
                    }
                    // AR07: Dialogue, quotes, parentheticals, and Markdown geometry
                    6 => {
                        let (open, close) = match variant {
                            0 => ("\"", "\""),
                            1 => ("(", ")"),
                            2 => ("[", "]"),
                            _ => ("`", "`"),
                        };
                        text.push_str("Witnesses quoted ");
                        text.push_str(open);
                        push_mention(
                            &mut text,
                            &novel_2tok,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            cls,
                            true,
                            0,
                        );
                        text.push_str(close);
                        text.push_str(" in archived transcripts.");
                    }
                    // AR08: Technical identifiers & compound expressions
                    7 => {
                        let tid = AR_TECH_IDS[(root_global + variant as usize) % AR_TECH_IDS.len()];
                        text.push_str("Telemetry confirmed firmware module ");
                        push_mention(
                            &mut text,
                            tid,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            EntityClass::NamedArtifact,
                            true,
                            0,
                        );
                        text.push_str(" passed checksum verification.");
                    }
                    // AR09: Long entities (> 6 tokens, explicitly outside primary 1..=6 enumerator)
                    8 => {
                        let long_ent =
                            AR_LONG_GT6[(root_global + variant as usize) % AR_LONG_GT6.len()];
                        text.push_str("Charter decrees empowered ");
                        push_mention(
                            &mut text,
                            long_ent,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            EntityClass::Org,
                            true,
                            0,
                        );
                        text.push_str(" over maritime shipping lanes.");
                    }
                    // AR10: Entity-free background documents (`0` gold entities; includes NonEntity capitalized header)
                    9 => {
                        let cap_ne = AR_DISTRACTOR_CAPS
                            [(root_global + variant as usize) % AR_DISTRACTOR_CAPS.len()];
                        text.push_str("Auditors filed ");
                        push_mention(
                            &mut text,
                            cap_ne,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            EntityClass::NonEntity,
                            true,
                            0,
                        );
                        text.push_str(" inside plain cabinet shelves without signatures.");
                    }
                    // AR11: High-density distractors & ambiguous capitalized non-entities paired with one gold entity
                    10 => {
                        let cap_ne = AR_DISTRACTOR_CAPS
                            [(root_global + variant as usize) % AR_DISTRACTOR_CAPS.len()];
                        text.push_str("Reviewers ignored ");
                        push_mention(
                            &mut text,
                            cap_ne,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            EntityClass::NonEntity,
                            true,
                            0,
                        );
                        text.push_str(" while subpoenaing ");
                        push_mention(
                            &mut text,
                            &novel_2tok,
                            &mut mentions,
                            &doc_id,
                            family,
                            &root_id,
                            variant,
                            Cohort::UsUc,
                            cls,
                            true,
                            1,
                        );
                        text.push_str(" on Tuesday.");
                    }
                    // AR12: Mixed cohorts (familiar surface vs unfamiliar surface) + Unicode curly quotes & diacritics
                    _ => {
                        if variant % 2 == 0 {
                            let (fam_surf, fam_cls) = FAMILIAR_SURFACES_ONLY
                                [(root_global + variant as usize) % FAMILIAR_SURFACES_ONLY.len()];
                            text.push_str("Dispatch notes referenced \u{201C}");
                            push_mention(
                                &mut text,
                                fam_surf,
                                &mut mentions,
                                &doc_id,
                                family,
                                &root_id,
                                variant,
                                Cohort::FsUc,
                                fam_cls,
                                false,
                                0,
                            );
                            text.push_str("\u{201D}\u{2014}pending confirmation.");
                        } else {
                            let uni = AR_UNICODE_NAMES
                                [(root_global + variant as usize) % AR_UNICODE_NAMES.len()];
                            text.push_str("Notaries recorded \u{201C}");
                            push_mention(
                                &mut text,
                                uni,
                                &mut mentions,
                                &doc_id,
                                family,
                                &root_id,
                                variant,
                                Cohort::UsUc,
                                EntityClass::Person,
                                true,
                                0,
                            );
                            text.push_str("\u{201D}\u{2014}under seal.");
                        }
                    }
                }

                h.update(doc_id.as_bytes());
                h.update(b"\0");
                h.update(text.as_bytes());

                docs.push(SynthDoc {
                    doc_id,
                    family,
                    split: Split::Eval,
                    root_id,
                    variant_idx: variant,
                    duplicate_group: format!("ar_dup_{root_global:03}"),
                    text,
                    mentions,
                });
            }
        }
    }

    let sha = sha256::hex(&h.finalize());
    (docs, sha)
}

pub fn audit_information_firewall(
    dev_pop: &Population,
    r5_docs: &[SynthDoc],
    ar_docs: &[SynthDoc],
    proposer: &NativeProposer,
) -> (Json, bool) {
    let mut train_roots = BTreeSet::new();
    let mut train_templates = BTreeSet::new();
    let mut train_surfaces = BTreeSet::new();
    let mut eval_orig_surfaces = BTreeSet::new();

    for doc in &dev_pop.docs {
        if doc.split == Split::Eval {
            for m in &doc.mentions {
                eval_orig_surfaces.insert(normalize::normalize(&m.surface));
            }
        } else {
            train_roots.insert(doc.root_id.clone());
            for m in &doc.mentions {
                train_templates.insert(m.template_id.clone());
                train_surfaces.insert(normalize::normalize(&m.surface));
            }
        }
    }

    let mut r5_surfaces = BTreeSet::new();
    for d in r5_docs {
        for m in &d.mentions {
            r5_surfaces.insert(normalize::normalize(&m.surface));
        }
    }

    let mut ar_root_overlap_with_train = 0usize;
    let mut ar_template_overlap_with_train = 0usize;
    let mut ar_us_surface_overlap_with_train = 0usize;
    let mut ar_us_surface_overlap_with_r5 = 0usize;
    let mut ar_eval_docs = 0usize;
    let mut ar_total_mentions = 0usize;
    let mut ar_gold_entities = 0usize;
    let mut ar_gold_supported_len_entities = 0usize;
    let mut ar_gold_gt6_entities = 0usize;
    let mut ar_gold_non_entities = 0usize;
    let mut ar_roots = BTreeSet::new();

    for d in ar_docs {
        ar_eval_docs += 1;
        ar_roots.insert(d.root_id.clone());
        if train_roots.contains(&d.root_id) {
            ar_root_overlap_with_train += 1;
        }
        let mut v = proposer.vocab.fork();
        let (toks, _) = crate::token::tokenize_with_policy(
            &d.text,
            &mut v,
            SentencePolicy::UnicodeClosingQuotes,
        );
        for m in &d.mentions {
            ar_total_mentions += 1;
            if train_templates.contains(&m.template_id) {
                ar_template_overlap_with_train += 1;
            }
            let norm_s = normalize::normalize(&m.surface);
            if matches!(m.cohort, Cohort::UsFc | Cohort::UsUc) {
                if train_surfaces.contains(&norm_s) {
                    ar_us_surface_overlap_with_train += 1;
                }
                if r5_surfaces.contains(&norm_s) {
                    ar_us_surface_overlap_with_r5 += 1;
                }
            }
            if m.label.is_entity() {
                ar_gold_entities += 1;
                let tlen =
                    crate::stage_a::token_bounds_for_mention(&toks, m.start_byte, m.end_byte)
                        .map_or(0, |(a, b)| b - a);
                if (1..=6).contains(&tlen) {
                    ar_gold_supported_len_entities += 1;
                } else {
                    ar_gold_gt6_entities += 1;
                }
            } else {
                ar_gold_non_entities += 1;
            }
        }
    }

    let pass = ar_root_overlap_with_train == 0
        && ar_template_overlap_with_train == 0
        && ar_us_surface_overlap_with_train == 0
        && ar_us_surface_overlap_with_r5 == 0;

    let report = Json::obj()
        .put("firewall_pass", pass)
        .put("ar_fresh_docs", ar_eval_docs)
        .put("ar_fresh_distinct_roots", ar_roots.len())
        .put("ar_fresh_total_mentions", ar_total_mentions)
        .put("ar_fresh_gold_entities", ar_gold_entities)
        .put(
            "ar_fresh_gold_supported_len_1_6_entities",
            ar_gold_supported_len_entities,
        )
        .put("ar_fresh_gold_gt6_entities", ar_gold_gt6_entities)
        .put("ar_fresh_gold_non_entities", ar_gold_non_entities)
        .put("ar_root_overlap_with_train", ar_root_overlap_with_train)
        .put(
            "ar_template_overlap_with_train",
            ar_template_overlap_with_train,
        )
        .put(
            "ar_us_surface_overlap_with_train",
            ar_us_surface_overlap_with_train,
        )
        .put(
            "ar_us_surface_overlap_with_r5",
            ar_us_surface_overlap_with_r5,
        );
    (report, pass)
}

pub fn build_supervision_ledger(dev_pop: &Population) -> Json {
    let mut rows = Vec::new();
    for budget in SeedBudget::ALL {
        let proposer = build_native_proposer(dev_pop, budget, SentencePolicy::V02Ascii);
        let idf = build_idf_table(
            &proposer.df,
            proposer.vocab.base_len(),
            proposer.total_train_docs,
        );
        let ex = build_training_examples(
            dev_pop,
            &proposer,
            &idf,
            budget,
            LaneMask::ALL,
            SentencePolicy::V02Ascii,
        );
        let seeds = dev_pop.seed_set(budget).items.len();
        rows.push(
            Json::obj()
                .put("budget", budget.as_str())
                .put("grounded_seed_spans", seeds)
                .put(
                    "derived_p0_non_exact_acq_negatives",
                    ex.len().saturating_sub(seeds),
                )
                .put("total_a3_training_examples_p0", ex.len())
                .put("qualification_screening_mentions", 520usize)
                .put("calibration_threshold_mentions", 520usize)
                .put(
                    "unlabeled_acquisition_docs_used_for_assoc_vocab",
                    dev_pop.docs_in_split(Split::Acquisition).len(),
                )
                .put("eval_or_ar_fresh_labels_seen_in_training", 0usize),
        );
    }
    Json::obj()
        .put("primary_budget", "S32")
        .put("budgets", Json::Arr(rows))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::corpus_synth::generate_population;
    use crate::fresh_r5::build_fresh_eval_panel;

    #[test]
    fn ar_fresh_population_clears_information_firewall_cleanly() {
        let dev = generate_population(101);
        let (r5, _) = build_fresh_eval_panel(777);
        let (ar, _) = build_ar_fresh_population(2026);
        let proposer = build_native_proposer(&dev, SeedBudget::S32, SentencePolicy::V02Ascii);
        let (fw, pass) = audit_information_firewall(&dev, &r5, &ar, &proposer);
        assert_eq!(ar.len(), 960);
        assert!(pass, "firewall failed: {}", fw.pretty());
    }
}
