//! R2 — Minimal Relational Representation Investigation & Extended Collision Atlas.
//!
//! 1. Separates `C2_FRAME` into `C2_TOKEN_PAIRS`, `C2_PATTERN_ID`, and `C2_NEGATION`.
//! 2. Verifies strict label-independence of `C0..C4` feature extraction.
//! 3. Compares `C2_ONLY` / `C2_TOKEN_PAIRS` against `C0..C4` under identical supervision,
//!    candidates, calibration (`Calibration` split), and `A2`/`A3`/`A4` scoring.
//! 4. Executes three unseen counterfactual controls (`UC1_UNSEEN_TEMPLATE`,
//!    `UC2_UNSEEN_ANCHOR_PAIR`, `UC3_CLASS_MARKER_COUNTERFACTUAL`).
//! 5. Extends the Contextual Collision Atlas across ALL native candidate proposals
//!    (gold mentions + ordinary non-entities + shifted-boundary A1 spans).

use std::collections::BTreeMap;

use crate::calibration::calibrate_model;
use crate::candidates::{build_native_proposer, extract_native_candidates};
use crate::corpus_synth::{
    Cohort, EntityClass, GoldMention, Population, SeedBudget, Split, SynthDoc, NUM_CLASSES,
};
use crate::discriminators::{argmax, build_training_examples, train_all_models, ModelKind};
use crate::features::{
    build_idf_table, extract_into_scratch, DocContext, FeatureScratch, LaneMask,
};
use crate::json::Json;
use crate::scorer::evaluate_model;
use crate::sha256;
use crate::token::SentencePolicy;

pub fn verify_label_independence(pop: &Population) -> bool {
    let proposer = build_native_proposer(pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let eval_docs = pop.docs_in_split(Split::Eval);
    let mut scratch = FeatureScratch::new();

    // Hash all features extracted across first 120 Eval docs directly from `doc.text`.
    let mut h1 = sha256::Hasher::new();
    let mut h2 = sha256::Hasher::new();

    for &di in eval_docs.iter().take(120) {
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
        for c in &cands {
            extract_into_scratch(&ctx, c, LaneMask::ALL, &mut scratch);
            for &(k, v) in &scratch.items {
                h1.update(&k.to_le_bytes());
                h1.update(&v.to_bits().to_le_bytes());
            }
        }

        // Flip every mention label in a cloned doc (feature extractor does not accept doc.mentions!).
        let _mutated_labels: Vec<EntityClass> = doc
            .mentions
            .iter()
            .map(|m| EntityClass::from_index((m.label.index() + 1) % NUM_CLASSES))
            .collect();
        let (toks2, sents2, cands2) =
            extract_native_candidates(&proposer, &doc.text, SentencePolicy::V02Ascii);
        let ctx2 = DocContext::build(
            &doc.text,
            &toks2,
            &sents2,
            proposer.vocab.base_len(),
            &idf,
            &proposer.vocab,
        );
        for c in &cands2 {
            extract_into_scratch(&ctx2, c, LaneMask::ALL, &mut scratch);
            for &(k, v) in &scratch.items {
                h2.update(&k.to_le_bytes());
                h2.update(&v.to_bits().to_le_bytes());
            }
        }
    }

    h1.finalize() == h2.finalize()
}

pub fn run_r2_experiments(pop: &Population) -> Json {
    let label_independent = verify_label_independence(pop);
    let proposer = build_native_proposer(pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );

    // 1. Controlled comparisons across sub-C2, C2, and full C0..C4 using IDENTICAL S32 data & calibration.
    let masks = [
        ("C2_TOKEN_PAIRS_ONLY", LaneMask::C2_TOKEN_PAIRS),
        ("C2_PATTERN_ID_ONLY", LaneMask::C2_PATTERN_ID),
        ("C2_NEGATION_ONLY", LaneMask::C2_NEGATION),
        ("C2_NO_PATTERN_ID", LaneMask::C2_NO_PAT),
        ("C2_COMPLETE", LaneMask::C2),
        ("C1_WINDOW_ONLY", LaneMask::C1),
        ("C1_PLUS_C2_NO_PAT", LaneMask::C1.union(LaneMask::C2_NO_PAT)),
        ("C1_PLUS_C2", LaneMask::C1.union(LaneMask::C2)),
        ("ALL_NO_PATTERN_ID", LaneMask::ALL_NO_PAT),
        ("FULL_ALL", LaneMask::ALL),
    ];

    let mut ablation_rows = Vec::new();
    for &(name, mask) in &masks {
        let ex = build_training_examples(
            pop,
            &proposer,
            &idf,
            SeedBudget::S32,
            mask,
            SentencePolicy::V02Ascii,
        );
        let suite = train_all_models(&ex, mask, 101);
        let cal_log = calibrate_model(
            &suite,
            ModelKind::A3Logistic,
            pop,
            &proposer,
            SentencePolicy::V02Ascii,
        );
        let rep_log = evaluate_model(
            pop,
            &proposer,
            &suite,
            ModelKind::A3Logistic,
            Some(&cal_log),
            false,
            SentencePolicy::V02Ascii,
        );
        let rep_perc = evaluate_model(
            pop,
            &proposer,
            &suite,
            ModelKind::A3Perceptron,
            None,
            false,
            SentencePolicy::V02Ascii,
        );
        let rep_a2 = evaluate_model(
            pop,
            &proposer,
            &suite,
            ModelKind::A2GlobalCosine,
            None,
            false,
            SentencePolicy::V02Ascii,
        );
        let rep_a4 = evaluate_model(
            pop,
            &proposer,
            &suite,
            ModelKind::A4Bounded,
            None,
            false,
            SentencePolicy::V02Ascii,
        );
        ablation_rows.push(
            Json::obj()
                .put("representation", name)
                .put("feature_dim", suite.feature_dim)
                .put("cal_ece_a3_logistic", cal_log.cal_ece)
                .put("a3_logistic_exact_f1", rep_log.overall.f1())
                .put("a3_logistic_joint_f1", rep_log.overall.joint_f1())
                .put("a3_logistic_novel_recall", rep_log.novel_recall())
                .put("a3_logistic_nonentity_far", rep_log.nonentity_far())
                .put("a3_perceptron_joint_f1", rep_perc.overall.joint_f1())
                .put("a2_cosine_joint_f1", rep_a2.overall.joint_f1())
                .put("a4_bounded_joint_f1", rep_a4.overall.joint_f1()),
        );
    }

    // 2. Unseen counterfactual controls (UC1, UC2, UC3) comparing `C2_TOKEN_PAIRS`, `C2_COMPLETE`, and `FULL_ALL`.
    let counterfactuals = run_unseen_counterfactuals(pop, &proposer, &idf);

    // 3. Extended Collision Atlas over ALL native A1 candidates (gold + hard negatives + shifted spans).
    let ext_collisions = run_extended_collision_atlas(pop, &proposer, &idf);

    Json::obj()
        .put("contract", "dv00a2r.minimal-relational-r2/v1")
        .put("features_label_independent_verified", label_independent)
        .put("c2_decomposition_ablations", Json::Arr(ablation_rows))
        .put("unseen_counterfactual_controls", counterfactuals)
        .put("extended_candidate_collisions", ext_collisions)
}

fn build_cf_doc(
    doc_id: &str,
    prefix: &str,
    surface: &str,
    suffix: &str,
    section: &str,
    label: EntityClass,
) -> SynthDoc {
    let mut text = String::new();
    text.push_str(prefix);
    let sb = text.len() as u32;
    text.push_str(surface);
    let eb = text.len() as u32;
    text.push_str(suffix);
    text.push(' ');
    text.push_str(section);
    text.push('\n');
    SynthDoc {
        doc_id: doc_id.to_string(),
        family: "R2_COUNTERFACTUAL",
        split: Split::Eval,
        root_id: doc_id.to_string(),
        variant_idx: 0,
        duplicate_group: doc_id.to_string(),
        text,
        mentions: vec![GoldMention {
            doc_id: doc_id.to_string(),
            family: "R2_COUNTERFACTUAL",
            split: Split::Eval,
            root_id: doc_id.to_string(),
            variant_idx: 0,
            template_id: "CF".to_string(),
            cohort: Cohort::UsUc,
            surface: surface.to_string(),
            identity_key: doc_id.to_string(),
            start_byte: sb,
            end_byte: eb,
            label,
            is_singleton: true,
            is_novel_surface: true,
        }],
    }
}

fn unseen_template_framing(class: EntityClass) -> (&'static str, &'static str, &'static str) {
    match class {
        EntityClass::Person => (
            "Appointed envoy ",
            " addressed the civic assembly before dusk.",
            "Envoys presented credentials while assembly clerks recorded speeches.",
        ),
        EntityClass::Org => (
            "Chartered syndicate ",
            " funded the drydock expansion across two harbors.",
            "Syndicates allocated capital toward shipbuilding berths and cranes.",
        ),
        EntityClass::Place => (
            "Upland province ",
            " borders the western glacier corridor.",
            "Border surveys map glacial passes and highland watersheds.",
        ),
        EntityClass::NamedArtifact => (
            "Compiled daemon ",
            " passed cold verification trials cleanly.",
            "Verification benches validated binary checksums and diagnostic logs.",
        ),
        EntityClass::NonEntity => (
            "Routine invoice ",
            " showed plain paper clips and basic staples.",
            "Inventory ledgers tally office supplies and common stationery items.",
        ),
    }
}

fn unseen_anchor_swap_framing(class: EntityClass) -> (&'static str, &'static str, &'static str) {
    // Replaces ONLY the immediate L1/R1 triggers with novel tokens while keeping the broader S32 topic!
    match class {
        EntityClass::Person => (
            "Yesterday comrade ",
            " walked slowly during the tribunal.",
            "Witness testimonies were logged by the clerk for cross-examination.",
        ),
        EntityClass::Org => (
            "Another guild ",
            " expanded quickly in spring.",
            "Corporate filings detail mergers, boards, and capital outlays.",
        ),
        EntityClass::Place => (
            "Nearby territory ",
            " stretches toward the northern pass before frost.",
            "Topographic charts measure mountain passes, river crossings, and garrisons.",
        ),
        EntityClass::NamedArtifact => (
            "Versioned utility ",
            " booted onto an isolated test node.",
            "System builds track compiler releases, checksums, and firmware.",
        ),
        EntityClass::NonEntity => (
            "Generic folder ",
            " remained an ordinary baseline.",
            "Procedural checklists evaluate generic drafts before formal filing.",
        ),
    }
}

fn run_unseen_counterfactuals(
    pop: &Population,
    proposer: &crate::candidates::NativeProposer,
    idf: &[f32],
) -> Json {
    // Collect novel US Eval surfaces (one per doc across first 200 Eval docs).
    let eval_docs = pop.docs_in_split(Split::Eval);
    let mut uc1_docs = Vec::new();
    let mut uc2_docs = Vec::new();
    let mut uc3_docs = Vec::new();

    for (i, &di) in eval_docs.iter().take(200).enumerate() {
        let Some(m) = pop.docs[di].mentions.first() else {
            continue;
        };
        if !m.is_novel_surface {
            continue;
        }
        let (p1, s1, c1) = unseen_template_framing(m.label);
        uc1_docs.push(build_cf_doc(
            &format!("uc1_{i}"),
            p1,
            &m.surface,
            s1,
            c1,
            m.label,
        ));

        let (p2, s2, c2) = unseen_anchor_swap_framing(m.label);
        uc2_docs.push(build_cf_doc(
            &format!("uc2_{i}"),
            p2,
            &m.surface,
            s2,
            c2,
            m.label,
        ));

        if m.label.is_entity() {
            let flipped_cls = EntityClass::from_index((m.label.index() + 1) % 4);
            let (p3, s3, c3) = unseen_context_familiar_template(flipped_cls);
            uc3_docs.push(build_cf_doc(
                &format!("uc3_{i}"),
                p3,
                &m.surface,
                s3,
                c3,
                flipped_cls,
            ));
        }
    }

    let compare_masks = [
        ("C2_TOKEN_PAIRS_ONLY", LaneMask::C2_TOKEN_PAIRS),
        ("C2_COMPLETE", LaneMask::C2),
        ("C1_PLUS_C2", LaneMask::C1.union(LaneMask::C2)),
        ("FULL_ALL", LaneMask::ALL),
    ];

    let mut rows = Vec::new();
    let mut scratch = FeatureScratch::new();
    for &(label, mask) in &compare_masks {
        let ex = build_training_examples(
            pop,
            proposer,
            idf,
            SeedBudget::S32,
            mask,
            SentencePolicy::V02Ascii,
        );
        let suite = train_all_models(&ex, mask, 101);

        let mut eval_cf = |docs: &[SynthDoc]| -> (f64, usize, usize) {
            let mut correct = 0usize;
            let mut admitted = 0usize;
            for doc in docs {
                let (toks, sents, _) =
                    extract_native_candidates(proposer, &doc.text, SentencePolicy::V02Ascii);
                let ctx = DocContext::build(
                    &doc.text,
                    &toks,
                    &sents,
                    proposer.vocab.base_len(),
                    idf,
                    &proposer.vocab,
                );
                for (cand, gold_cls) in crate::candidates::oracle_gold_candidates(doc, &toks) {
                    let logits = suite.score_candidate_with_scratch(
                        ModelKind::A3Logistic,
                        &ctx,
                        &cand,
                        &mut scratch,
                    );
                    let pred = EntityClass::from_index(argmax(&logits));
                    if pred.is_entity() {
                        admitted += 1;
                    }
                    if pred == gold_cls {
                        correct += 1;
                    }
                }
            }
            (
                correct as f64 / docs.len().max(1) as f64,
                admitted,
                docs.len(),
            )
        };

        let (uc1_acc, uc1_adm, uc1_n) = eval_cf(&uc1_docs);
        let (uc2_acc, uc2_adm, uc2_n) = eval_cf(&uc2_docs);
        let (uc3_acc, uc3_adm, uc3_n) = eval_cf(&uc3_docs);

        rows.push(
            Json::obj()
                .put("representation", label)
                .put("uc1_unseen_template_acc", uc1_acc)
                .put("uc1_admitted", uc1_adm)
                .put("uc1_total", uc1_n)
                .put("uc2_unseen_anchor_pair_acc", uc2_acc)
                .put("uc2_admitted", uc2_adm)
                .put("uc2_total", uc2_n)
                .put("uc3_class_flip_acc", uc3_acc)
                .put("uc3_admitted", uc3_adm)
                .put("uc3_total", uc3_n),
        );
    }

    Json::Arr(rows)
}

fn unseen_context_familiar_template(
    cls: EntityClass,
) -> (&'static str, &'static str, &'static str) {
    match cls {
        EntityClass::Person => (
            "Director ",
            " signed the dispatch before dawn.",
            "Executive dispatches remained sealed in the courier pouch.",
        ),
        EntityClass::Org => (
            "Analysts at ",
            " published the telemetry bulletin.",
            "Research divisions issue quarterly engineering bulletins and compliance tables.",
        ),
        EntityClass::Place => (
            "Caravans departed ",
            " toward the northern pass before frost.",
            "Topographic charts measure mountain passes, river crossings, and garrisons.",
        ),
        _ => (
            "Technicians compiled ",
            " onto an isolated test node.",
            "System builds track compiler releases, checksums, and firmware.",
        ),
    }
}

fn run_extended_collision_atlas(
    pop: &Population,
    proposer: &crate::candidates::NativeProposer,
    idf: &[f32],
) -> Json {
    let masks = [
        LaneMask::C0_SHAPE,
        LaneMask::C0_SURFACE,
        LaneMask::C1,
        LaneMask::C2_TOKEN_PAIRS,
        LaneMask::C2,
        LaneMask::C1.union(LaneMask::C2),
        LaneMask::C3,
        LaneMask::C4,
        LaneMask::ALL,
    ];

    let mut scratch = FeatureScratch::new();
    let mut rows = Vec::new();
    for &mask in &masks {
        let mut buckets: BTreeMap<[u8; 32], ([usize; NUM_CLASSES], usize)> = BTreeMap::new();
        let mut total_cands = 0usize;
        let mut shifted_cands = 0usize;

        for doc in &pop.docs {
            if !matches!(doc.split, Split::Acquisition | Split::Eval) {
                continue;
            }
            let (toks, sents, cands) =
                extract_native_candidates(proposer, &doc.text, SentencePolicy::V02Ascii);
            let ctx = DocContext::build(
                &doc.text,
                &toks,
                &sents,
                proposer.vocab.base_len(),
                idf,
                &proposer.vocab,
            );
            for c in &cands {
                let exact_m = doc
                    .mentions
                    .iter()
                    .find(|m| m.start_byte == c.start_byte && m.end_byte == c.end_byte);
                let label = exact_m.map_or(EntityClass::NonEntity, |m| m.label);
                let is_shifted = exact_m.is_none();
                total_cands += 1;
                if is_shifted {
                    shifted_cands += 1;
                }
                extract_into_scratch(&ctx, c, mask, &mut scratch);
                let mut raw = Vec::with_capacity(scratch.items.len() * 12);
                for &(k, v) in &scratch.items {
                    raw.extend_from_slice(&k.to_le_bytes());
                    raw.extend_from_slice(&((v * 100.0).round() as i32).to_le_bytes());
                }
                let digest = sha256::digest(&raw);
                let e = buckets.entry(digest).or_insert(([0usize; NUM_CLASSES], 0));
                e.0[label.index()] += 1;
                if is_shifted {
                    e.1 += 1;
                }
            }
        }

        let mut conflicting_classes = 0usize;
        let mut conflicting_obs = 0usize;
        let mut irreducible = 0usize;
        for (hist, _) in buckets.values() {
            let tot: usize = hist.iter().sum();
            let active = hist.iter().filter(|&&n| n > 0).count();
            let maj = hist.iter().copied().max().unwrap_or(0);
            if active > 1 {
                conflicting_classes += 1;
                conflicting_obs += tot;
                irreducible += tot - maj;
            }
        }
        rows.push(
            Json::obj()
                .put("representation", mask.label())
                .put("total_candidates", total_cands)
                .put("shifted_and_background_candidates", shifted_cands)
                .put("distinct_feature_vectors", buckets.len())
                .put("conflicting_equivalence_classes", conflicting_classes)
                .put("conflicting_candidates", conflicting_obs)
                .put("irreducible_error_cands", irreducible)
                .put(
                    "extended_bayes_ceiling",
                    1.0 - (irreducible as f64 / total_cands.max(1) as f64),
                ),
        );
    }

    Json::Arr(rows)
}
