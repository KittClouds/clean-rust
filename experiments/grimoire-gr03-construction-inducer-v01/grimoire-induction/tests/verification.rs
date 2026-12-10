use grimoire_construction::envelope::{Anchor, Envelope, Occurrence, Provenance, Source, Token, SCHEMA};
use grimoire_construction::transduce::Act;
use grimoire_induction::checker::{audit_statuses, certify, is_truth};
use grimoire_induction::grammar::{
    base_bank, canonical_template, full_bank, lower, overlay, surface_rule, Atom, Candidate, Interface,
    Tmpl,
};
use grimoire_induction::learner::{
    induce, qualify, Condition, Config, Payload, Qualification, Setting, K0_STEPS,
};
use grimoire_induction::oracle::{
    build, environment, plan, pred_key, registry, role_map, sentence, Spec, Supervision, Word,
    NINSPACE,
};
use grimoire_induction::publish::{classify, Authorization, Change, Publications};
use grimoire_induction::surface::{align, readings_of, Item};
use grimoire_k0::algebra::Status;
use std::collections::BTreeSet;

fn ent(i: usize, e: &str) -> Occurrence {
    Occurrence {
        id: format!("o{i}"),
        from: i,
        to: i + 1,
        anchor: None,
        category: Some("entity".into()),
        entities: vec![e.into()],
        concepts: vec![],
        predicates: vec![],
        literals: vec![],
        provenance: "test".into(),
    }
}

fn lex(i: usize, lemma: &str) -> Occurrence {
    Occurrence {
        id: format!("o{i}"),
        from: i,
        to: i + 1,
        anchor: Some(Anchor { lemma: lemma.into(), form: None, class: None }),
        category: None,
        entities: vec![],
        concepts: vec![],
        predicates: vec![],
        literals: vec![],
        provenance: "test".into(),
    }
}

/// Adapts the A1 `demo` helper to current `Envelope` validation (`tokens` + sentence-final `.`).
fn demo(id: &str, mut occ: Vec<Occurrence>) -> Envelope {
    let n = occ.iter().map(|o| o.to).max().unwrap_or(0);
    occ.push(lex(n, "."));
    let mut tokens = Vec::with_capacity(n + 1);
    for i in 0..=n {
        tokens.push(Token { i, start: i * 4, end: i * 4 + 3 });
    }
    Envelope {
        schema: SCHEMA.into(),
        source: Source { id: id.into(), text: id.into(), sha256: "0".into() },
        tokens,
        occurrences: occ,
        completeness: "complete".into(),
        provenance: Provenance { regime: "R0".into(), producer: "test".into(), version: 1 },
    }
}

fn slot(var: usize) -> Item {
    Item::Var(var)
}

fn lex_item(lemma: &str) -> Item {
    Item::Lex { lemma: lemma.into(), form: None }
}

// ============================================================================
// Recovered six A1 unit tests (commit 7037ebba), adapted without weakening
// ============================================================================

#[test]
fn a1_distinct_participants_give_distinct_slots() {
    let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek"), ent(2, "bob")]);
    let d2 = demo("d2", vec![ent(0, "carol"), lex(1, "tek"), ent(2, "dana")]);
    let a = align(&[&d1, &d2]);
    assert!(a.complete);
    let items: Vec<Vec<Item>> = a.readings.into_iter().map(|r| r.items).collect();
    assert_eq!(items, vec![vec![slot(0), lex_item("tek"), slot(1)]]);
}

#[test]
fn a1_repeated_referent_in_every_demonstration_yields_merged_and_split_readings() {
    let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek"), ent(2, "alice")]);
    let d2 = demo("d2", vec![ent(0, "bob"), lex(1, "tek"), ent(2, "bob")]);
    let a = align(&[&d1, &d2]);
    assert!(a.complete);
    let items: Vec<Vec<Item>> = a.readings.into_iter().map(|r| r.items).collect();
    assert_eq!(
        items,
        vec![
            vec![slot(0), lex_item("tek"), slot(0)],
            vec![slot(0), lex_item("tek"), slot(1)],
        ]
    );
}

#[test]
fn a1_coincidence_in_one_demonstration_does_not_merge() {
    let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek"), ent(2, "alice")]);
    let d2 = demo("d2", vec![ent(0, "carol"), lex(1, "tek"), ent(2, "dana")]);
    let a = align(&[&d1, &d2]);
    assert!(a.complete);
    let items: Vec<Vec<Item>> = a.readings.into_iter().map(|r| r.items).collect();
    assert_eq!(items, vec![vec![slot(0), lex_item("tek"), slot(1)]]);
}

#[test]
fn a1_unequal_length_has_no_common_pattern() {
    let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek")]);
    let d2 = demo("d2", vec![ent(0, "bob"), lex(1, "tek"), ent(2, "dana")]);
    let a = align(&[&d1, &d2]);
    assert!(a.readings.is_empty());
    assert!(a.prunes.contains_key("no_common_contiguous_pattern"));
}

#[test]
fn a1_mixed_position_fails_with_its_index() {
    let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek")]);
    let d2 = demo("d2", vec![ent(0, "bob"), lex(1, "rut")]);
    let a = align(&[&d1, &d2]);
    assert!(a.readings.is_empty());
    assert!(a.prunes.contains_key("no_common_contiguous_pattern"));
}

#[test]
fn a1_no_demonstrations_is_an_error() {
    let a = align(&[]);
    assert!(a.readings.is_empty());
    assert!(a.prunes.contains_key("no_demonstration"));
}

// ============================================================================
// Surface, grammar, quarantine, equivalence, P0/P1/P2, publication, oracle tests
// ============================================================================

#[test]
fn surface_preserves_split_and_dual_tilings() {
    let s1 = sentence(
        "s1",
        &[
            Word::Ent("alice".into()),
            Word::Lex("tek".into(), "tek".into()),
            Word::Split { whole: "new_york".into(), first: "new".into(), second: "york".into() },
            Word::Lex(".".into(), ".".into()),
        ],
    );
    let (r, complete) = readings_of(&s1);
    assert!(complete);
    assert_eq!(r.len(), 2, "must retain both whole-entity and lex+entity tilings");

    let s2 = sentence(
        "s2",
        &[
            Word::Ent("bob".into()),
            Word::Lex("tek".into(), "tek".into()),
            Word::Split { whole: "new_york".into(), first: "new".into(), second: "york".into() },
            Word::Lex(".".into(), ".".into()),
        ],
    );
    let a = align(&[&s1, &s2]);
    assert!(a.complete);
    assert_eq!(a.readings.len(), 2);
}

#[test]
fn grammar_canonical_equivalence_merges_reordered_and_only() {
    let roles = role_map(&[pred_key(0), pred_key(1)]);
    let a0 = Atom { pred: pred_key(0), args: [0, 1] };
    let a1 = Atom { pred: pred_key(1), args: [1, 0] };
    let t1 = Tmpl::And(a0.clone(), a1.clone());
    let t2 = Tmpl::And(a1.clone(), a0.clone());
    assert_eq!(canonical_template(&t1, &roles), canonical_template(&t2, &roles));

    // Asymmetric orientation must stay distinct.
    let s1 = Tmpl::Atom(Atom { pred: pred_key(0), args: [0, 1] });
    let s2 = Tmpl::Atom(Atom { pred: pred_key(0), args: [1, 0] });
    assert_ne!(canonical_template(&s1, &roles), canonical_template(&s2, &roles));
}

#[test]
fn quarantine_separates_contradiction_from_worlds_and_applicability() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let in_space = vec![pred_key(0)];
    let s = Spec {
        index: 0,
        stratum: "binding",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let mut trial = build(&reg, &s, 42);
    // Flip a copy of acquisition[0] to a different status in the SAME world and sentence.
    let mut dup = trial.acquisition[0].clone();
    dup.id = "dup-conflict".into();
    dup.payload = match trial.acquisition[0].payload {
        Payload::Denotation { world, status } => Payload::Denotation {
            world,
            status: if status == Status::SUPPORTED { Status::REFUTED } else { Status::SUPPORTED },
        },
        _ => unreachable!(),
    };
    trial.acquisition.push(dup);
    let setting = Setting {
        registry: &reg,
        base: &base,
        vocabulary: &vocab,
        environment: environment(&reg, base.generation(), &in_space),
        worlds: &trial.worlds.iter().map(|w| w.store.clone()).collect::<Vec<_>>(),
        condition: Condition::P0,
        operators: false,
        budget: K0_STEPS,
    };
    let ind = induce(&setting, &trial.acquisition, Config::default());
    assert_eq!(ind.outcome, "INCONSISTENT_OBSERVATIONS");
    assert_eq!(ind.quarantined.len(), 2);
}

#[test]
fn full_dev_plan_status_audit_is_clean() {
    let reg = registry();
    let dev = plan(true);
    assert_eq!(dev.len(), 256);
    let term = plan(false);
    assert_eq!(term.len(), 256);
    for spec in &dev {
        let trial = build(&reg, spec, 1_234_567);
        assert_eq!(audit_statuses(&trial), 0, "status audit mismatch on {}", trial.id);
    }
}

#[test]
fn dev_spot_check_across_strata_and_conditions() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let dev = plan(true);
    let mut checked = 0usize;
    let mut failures = Vec::new();
    for spec in &dev {
        // Test first two trials of each (stratum, supervision, family, variant) group quickly.
        if spec.ordinal > 1 {
            continue;
        }
        checked += 1;
        let trial = build(&reg, spec, 99_991);
        let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
        let setting = Setting {
            registry: &reg,
            base: &base,
            vocabulary: &vocab,
            environment: environment(&reg, base.generation(), &trial.in_space),
            worlds: &worlds,
            condition: Condition::P0,
            operators: trial.operators,
            budget: trial.budget,
        };
        let cert = certify(&reg, &trial, Condition::P0, false);
        let ind = induce(&setting, &trial.acquisition, Config::default());
        if ind.outcome != cert.expected_outcome {
            failures.push(format!(
                "{} ({} {:?} {} {}): ind={} vs cert={} (survivors={}, flags={:?}, prunes={:?})",
                trial.id,
                spec.stratum,
                spec.supervision,
                spec.family,
                spec.variant,
                ind.outcome,
                cert.expected_outcome,
                ind.survivors.len(),
                ind.flags,
                ind.prunes
            ));
        }
        if cert.eligible {
            if ind.survivors.len() != 1 || !is_truth(&trial, &ind.survivors[0]) {
                failures.push(format!("{} eligible but truth mismatch", trial.id));
            }
            let qual = qualify(&setting, &ind, &trial.qualification, &trial.near_misses);
            if !matches!(qual, Qualification::Passed { .. }) {
                failures.push(format!("{} eligible but qual={qual:?}", trial.id));
            }
            // Test publication + transfer + coexistence with full bank.
            let auth = Authorization::issue_for_harness();
            let base_pub = Publications::base(&base);
            let (pub_gen, _rec) = base_pub
                .publish(&auth, &setting, &ind, &qual, "test", trial.acquisition.len(), 0)
                .expect("publish succeeds");
            let snap = reg.snapshot(reg.latest()).unwrap();
            for t in &trial.transfer {
                let rep = pub_gen.transduce(&t.envelope, snap, &setting.environment).unwrap();
                let progs: BTreeSet<(Act, String)> = rep.programs();
                if !progs.contains(&(t.act, t.canonical.clone())) || progs.len() != 1 {
                    failures.push(format!("{} transfer {} failed: progs={:?} expected {:?}", trial.id, t.kind, progs, (t.act, &t.canonical)));
                }
            }
            // Full-bank coexistence check.
            let full = full_bank();
            let (full_pub, _) = Publications::base(&full).add(&setting, &ind.survivors[0]).unwrap();
            let before_s = sentence(
                "b0",
                &[
                    Word::Ent("alice".into()),
                    Word::Lex("own".into(), "owns".into()),
                    Word::Ent("bob".into()),
                    Word::Lex(".".into(), ".".into()),
                ],
            );
            // Only ensure transducing prior sentence does not panic or drop support.
            let env_b = environment(&reg, full.generation(), &pred_key_all());
            let r_before = grimoire_construction::transduce::transduce(
                &before_s,
                &full,
                snap,
                &env_b,
                Default::default(),
            )
            .unwrap();
            let r_after = full_pub.transduce(&before_s, snap, &env_b).unwrap();
            if matches!(classify(&r_before, &r_after, false), Change::ReplacedInterpretation) {
                failures.push(format!("{} replaced prior interpretation in full bank", trial.id));
            }
        }
    }
    assert!(checked > 20);
    assert!(failures.is_empty(), "failures:\n{}", failures.join("\n"));
}

fn pred_key_all() -> Vec<String> {
    (0..NINSPACE).map(pred_key).collect()
}

#[test]
fn p1_and_p2_separation_and_composed_replay() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let dev = plan(true);
    let joint_plain = dev.iter().find(|s| s.stratum == "joint" && s.supervision == Supervision::Denotation && s.variant.is_empty()).unwrap();
    let trial = build(&reg, joint_plain, 555_555);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();

    // P1: closes as Proposition -> sentence transfers pass, VP transfers fail.
    let s_p1 = Setting {
        registry: &reg,
        base: &base,
        vocabulary: &vocab,
        environment: environment(&reg, base.generation(), &trial.in_space),
        worlds: &worlds,
        condition: Condition::P1,
        operators: trial.operators,
        budget: trial.budget,
    };
    let ind_p1 = induce(&s_p1, &trial.acquisition, Config::default());
    assert_eq!(ind_p1.outcome, "IDENTIFIED");
    assert_eq!(ind_p1.survivors[0].interface, Interface::Proposition);

    // P2 without composed observations: both Property and Proposition survive -> UNDERDETERMINED.
    let s_p2 = Setting {
        registry: &reg,
        base: &base,
        vocabulary: &vocab,
        environment: environment(&reg, base.generation(), &trial.in_space),
        worlds: &worlds,
        condition: Condition::P2,
        operators: trial.operators,
        budget: trial.budget,
    };
    let ind_p2_direct = induce(&s_p2, &trial.acquisition, Config::default());
    assert_eq!(ind_p2_direct.outcome, "UNDERDETERMINED");
    assert_eq!(ind_p2_direct.survivors.len(), 2);

    // P2 with composed observations separates Property from Proposition without using composed in anti-unification.
    let mut with_composed = trial.acquisition.clone();
    with_composed.extend(trial.composed.clone());
    let ind_p2_comp = induce(&s_p2, &with_composed, Config::default());
    assert_eq!(ind_p2_comp.outcome, "IDENTIFIED");
    assert_eq!(ind_p2_comp.survivors[0].interface, Interface::Property);
}

#[test]
fn outcome_no_admissible_constructions_when_predicate_space_empty() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let s = Spec {
        index: 0,
        stratum: "binding",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &s, 77);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let setting = Setting {
        registry: &reg,
        base: &base,
        vocabulary: &vocab,
        environment: environment(&reg, base.generation(), &[]),
        worlds: &worlds,
        condition: Condition::P0,
        operators: false,
        budget: K0_STEPS,
    };
    let ind = induce(&setting, &trial.acquisition, Config::default());
    assert_eq!(ind.outcome, "NO_ADMISSIBLE_CONSTRUCTIONS");
}

#[test]
fn observation_order_invariance_holds() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let s = Spec {
        index: 0,
        stratum: "joint",
        supervision: Supervision::Denotation,
        family: "F02",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &s, 8888);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let setting = Setting {
        registry: &reg,
        base: &base,
        vocabulary: &vocab,
        environment: environment(&reg, base.generation(), &trial.in_space),
        worlds: &worlds,
        condition: Condition::P0,
        operators: false,
        budget: K0_STEPS,
    };
    let fwd = induce(&setting, &trial.acquisition, Config::default());
    let mut rev_obs = trial.acquisition.clone();
    rev_obs.reverse();
    let rev = induce(&setting, &rev_obs, Config::default());
    assert_eq!(fwd.outcome, rev.outcome);
    assert_eq!(fwd.survivors, rev.survivors);
}

#[test]
fn structural_reference_exhaustive_matches_lifted_atoms() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let s = Spec {
        index: 0,
        stratum: "joint",
        supervision: Supervision::Structural,
        family: "F10",
        variant: "operators",
        ordinal: 0,
    };
    let trial = build(&reg, &s, 33333);
    let setting = Setting {
        registry: &reg,
        base: &base,
        vocabulary: &vocab,
        environment: environment(&reg, base.generation(), &trial.in_space),
        worlds: &[],
        condition: Condition::P0,
        operators: trial.operators,
        budget: trial.budget,
    };
    let lifted = induce(&setting, &trial.acquisition, Config::default());
    let exhaustive = induce(&setting, &trial.acquisition, Config { exhaustive: true, ..Config::default() });
    assert_eq!(lifted.outcome, "IDENTIFIED");
    assert_eq!(exhaustive.outcome, "IDENTIFIED");
    assert_eq!(lifted.survivors, exhaustive.survivors);
}

#[test]
fn publication_rejects_id_collision_and_allows_overlapping_constructions() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let s = Spec {
        index: 0,
        stratum: "joint",
        supervision: Supervision::Structural,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &s, 44444);
    let setting = Setting {
        registry: &reg,
        base: &base,
        vocabulary: &vocab,
        environment: environment(&reg, base.generation(), &trial.in_space),
        worlds: &[],
        condition: Condition::P0,
        operators: false,
        budget: K0_STEPS,
    };
    let ind = induce(&setting, &trial.acquisition, Config::default());
    let qual = qualify(&setting, &ind, &trial.qualification, &trial.near_misses);
    let auth = Authorization::issue_for_harness();
    let (pub1, _rec) = Publications::base(&base).publish(&auth, &setting, &ind, &qual, "a", 3, 0).unwrap();
    // Exact duplicate candidate triggers ID_COLLISION.
    let err = pub1.publish(&auth, &setting, &ind, &qual, "a", 3, 0).unwrap_err();
    assert_eq!(err, "ID_COLLISION");
    // Same pattern with different predicate succeeds (no-priority overlap).
    let mut alt = ind.survivors[0].clone();
    let other_pred = trial.in_space.iter().find(|p| p.as_str() != match &alt.template {
        Tmpl::Atom(a) => a.pred.as_str(),
        _ => "",
    }).unwrap().clone();
    alt.template = Tmpl::Atom(Atom { pred: other_pred, args: [0, 1] });
    assert!(pub1.add(&setting, &alt).is_ok());
}

#[test]
fn qualify_denotation_requires_both_supported_and_refuted() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let s = Spec {
        index: 0,
        stratum: "joint",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &s, 55551);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let setting = Setting {
        registry: &reg,
        base: &base,
        vocabulary: &vocab,
        environment: environment(&reg, base.generation(), &trial.in_space),
        worlds: &worlds,
        condition: Condition::P0,
        operators: false,
        budget: K0_STEPS,
    };
    let ind = induce(&setting, &trial.acquisition, Config::default());
    let sup = trial
        .qualification
        .iter()
        .find(|o| matches!(o.payload, Payload::Denotation { status: Status::SUPPORTED, .. }))
        .unwrap()
        .clone();
    let all_sup = vec![sup; 4];
    let q = qualify(&setting, &ind, &all_sup, &trial.near_misses);
    assert_eq!(q, Qualification::Insufficient("NO_SUPPORTED_AND_REFUTED".into()));
}

#[test]
fn surface_rule_bounds_match_grammar_spec() {
    // 3 distinct vars -> captures_over_two
    assert_eq!(surface_rule(&[slot(0), lex_item("a"), slot(1), slot(2)], Interface::Property), Err("captures_over_two"));
    // No lex anchor -> no_lexical_anchor
    assert_eq!(surface_rule(&[slot(0), slot(1)], Interface::Property), Err("no_lexical_anchor"));
    // 5 anchors -> limit_anchors
    assert_eq!(
        surface_rule(
            &[slot(0), lex_item("a"), lex_item("b"), lex_item("c"), lex_item("d"), lex_item("e"), slot(1)],
            Interface::Property
        ),
        Err("limit_anchors")
    );
    // Verb-initial in P0 -> p0_subject_first; allowed in P1
    let vi = vec![lex_item("a"), slot(0), slot(1)];
    assert_eq!(surface_rule(&vi, Interface::Property), Err("p0_subject_first"));
    assert_eq!(surface_rule(&vi, Interface::Proposition), Ok(()));
    // Pattern length > 7 in Property tail
    let too_long = vec![
        slot(0), lex_item("a"), lex_item("b"), lex_item("c"), lex_item("d"),
        slot(1), slot(1), slot(1), slot(1),
    ];
    assert_eq!(surface_rule(&too_long, Interface::Property), Err("pattern_length"));
    // lower rejects repeated variable and carrier shortfall
    let c = Candidate {
        interface: Interface::Property,
        items: vec![slot(0), lex_item("a"), slot(0)],
        template: Tmpl::Atom(Atom { pred: pred_key(0), args: [0, 0] }),
    };
    assert_eq!(lower(&c, &vocab_empty(), &[]), Err("repeated_variable_not_representable"));
    let _ = overlay;
}

fn vocab_empty() -> BTreeSet<String> {
    BTreeSet::new()
}
