//! Stage A + B + C Hard Negative Controls and Behavioral Checks (`NC1..NC6`).

use crate::candidates::{build_native_proposer, extract_native_candidates};
use crate::corpus_synth::{Cohort, EntityClass, Population, SeedBudget, Split};
use crate::discriminators::{build_training_examples, train_all_models, ModelKind, TrainExample};
use crate::features::{build_idf_table, LaneMask};
use crate::json::Json;
use crate::scorer::evaluate_model;
use crate::token::SentencePolicy;

#[derive(Clone, Debug)]
pub struct NegControlEntry {
    pub id: &'static str,
    pub description: &'static str,
    pub passed: bool,
    pub observed: String,
}

pub fn run_negative_controls(
    pop: &Population,
    audit: &crate::audit::AuditReport,
    policy: SentencePolicy,
) -> Vec<NegControlEntry> {
    let mut results = Vec::new();

    // NC1: Anti-leakage check (zero eval roots/identities/unfamiliar surfaces in train/qual/cal).
    results.push(NegControlEntry {
        id: "NC1_ANTI_LEAKAGE",
        description: "Zero eval roots, identities, duplicate groups, or unseen eval tokens leaked into base vocab/IDF",
        passed: audit.leakage_free,
        observed: format!(
            "overlap_roots={}, overlap_id={}, leaked_us={}, vocab_leaks={}",
            audit.overlapping_eval_roots,
            audit.overlapping_eval_identities,
            audit.leaked_unfamiliar_surfaces,
            audit.train_vocab_eval_only_leaks
        ),
    });

    // NC2: Unseen surface in TrainLexicon check (TrainLexicon alone recovers 0 novel US_* mentions).
    let proposer = build_native_proposer(pop, SeedBudget::S32, policy);
    let mut us_tot = 0usize;
    let mut us_lex_hits = 0usize;
    let mut cross_sent_leaks = 0usize;
    for doc in &pop.docs {
        if doc.split != Split::Eval {
            continue;
        }
        let (toks, _, cands) = extract_native_candidates(&proposer, &doc.text, policy);
        for c in &cands {
            let ts = c.tok_start as usize;
            let te = c.tok_end as usize;
            if toks[ts].sentence_id != toks[te - 1].sentence_id {
                cross_sent_leaks += 1;
            }
        }
        for m in &doc.mentions {
            if matches!(m.cohort, Cohort::UsFc | Cohort::UsUc) {
                us_tot += 1;
                if cands.iter().any(|c| {
                    c.start_byte == m.start_byte
                        && c.end_byte == m.end_byte
                        && c.origin == crate::candidates::CandidateOrigin::TrainLexicon
                }) {
                    us_lex_hits += 1;
                }
            }
        }
    }
    results.push(NegControlEntry {
        id: "NC2_ZERO_LEXICON_EVAL_MATCH",
        description: "TrainLexicon produces zero exact matches on novel US_FC/US_UC surfaces",
        passed: us_tot > 0 && us_lex_hits == 0,
        observed: format!("us_mentions={us_tot}, train_lex_matches={us_lex_hits}"),
    });

    // NC3: Sentence barrier check (zero candidates cross sentence boundaries).
    results.push(NegControlEntry {
        id: "NC3_SENTENCE_BARRIER",
        description: "Native A1 variable-slot proposer respects sentence boundaries with zero cross-sentence candidates",
        passed: cross_sent_leaks == 0,
        observed: format!("cross_sentence_candidates={cross_sent_leaks}"),
    });

    // NC4: Ordinary common-noun non-entity suppression (`A3_LOGISTIC` rejects F08 ordinary fillers
    // substantially better than unconditioned `A1` admitting every candidate).
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let examples =
        build_training_examples(pop, &proposer, &idf, SeedBudget::S32, LaneMask::ALL, policy);
    let suite = train_all_models(&examples, LaneMask::ALL, 101);
    let a1_rep = crate::scorer::evaluate_a1_native_baseline(pop, &proposer, policy);
    let a3_rep = evaluate_model(
        pop,
        &proposer,
        &suite,
        ModelKind::A3Logistic,
        None,
        false,
        policy,
    );
    let a1_fa = a1_rep.nonentity_false_admissions;
    let a3_fa = a3_rep.nonentity_false_admissions;
    results.push(NegControlEntry {
        id: "NC4_NONENTITY_FILLER_SUPPRESSION",
        description: "Contextual discrimination cuts ordinary NONENTITY false admissions relative to unconditioned A1",
        passed: a3_fa < a1_fa,
        observed: format!("a1_false_admissions={a1_fa}, a3_logistic_false_admissions={a3_fa}"),
    });

    // NC5: Scrambled-label corruption test: shuffling training labels must collapse Joint Typed F1
    // cleanly vs grounded training, confirming results are not hardcoded shortcuts.
    let mut scrambled: Vec<TrainExample> = examples.clone();
    let mut rng = 0xDEAD_BEEF_1234_5678u64;
    for ex in &mut scrambled {
        rng = rng.wrapping_mul(6364136223846793005).wrapping_add(1);
        ex.label = EntityClass::from_index((rng as usize) % 5);
    }
    let scr_suite = train_all_models(&scrambled, LaneMask::ALL, 101);
    let scr_rep = evaluate_model(
        pop,
        &proposer,
        &scr_suite,
        ModelKind::A3Logistic,
        None,
        false,
        policy,
    );
    results.push(NegControlEntry {
        id: "NC5_SCRAMBLED_LABEL_COLLAPSE",
        description:
            "Shuffling grounded seed labels degrades Joint Typed F1 substantially vs grounded S32",
        passed: scr_rep.overall.joint_f1() + 0.15 < a3_rep.overall.joint_f1(),
        observed: format!(
            "grounded_joint_f1={:.4}, scrambled_joint_f1={:.4}",
            a3_rep.overall.joint_f1(),
            scr_rep.overall.joint_f1()
        ),
    });

    results
}

pub fn controls_to_json(entries: &[NegControlEntry]) -> Json {
    let all_pass = entries.iter().all(|e| e.passed);
    Json::obj()
        .put("contract", "dv00a2.negative-controls/v1")
        .put("all_passed", all_pass)
        .put(
            "controls",
            Json::Arr(
                entries
                    .iter()
                    .map(|e| {
                        Json::obj()
                            .put("id", e.id)
                            .put("description", e.description)
                            .put("passed", e.passed)
                            .put("observed", e.observed.as_str())
                    })
                    .collect(),
            ),
        )
}
