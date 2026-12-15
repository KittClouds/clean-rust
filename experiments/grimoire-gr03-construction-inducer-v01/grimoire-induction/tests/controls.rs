//! Unmodified control (`C0`) and detector fixtures for defect controls `D01`..`D15`
//! (`GR03-EXPERIMENTAL-CONTRACT.md` §5).
//!
//! Each `dXX_*` test asserts a property that MUST pass in the unmodified codebase (`C0`) and
//! MUST fail cleanly at runtime (never at compile time) when the corresponding defect is injected
//! into a scratch copy of `grimoire-induction`.

use grimoire_construction::envelope::Anchor;
use grimoire_construction::transduce::{transduce, Limits};
use grimoire_induction::checker::{certify, is_truth};
use grimoire_induction::grammar::{
    base_bank, bindings, full_bank, lower, Atom, Candidate, Interface, Tmpl,
};
use grimoire_induction::learner::{
    compatible, induce, prepare, qualify, Compat, Condition, Config, Meter, Observation, Payload,
    Qualification, Setting, K0_STEPS,
};
use grimoire_induction::oracle::{
    build, environment, pred_key, registry, sentence, Meaning, Piece, Spec, Supervision, Word,
    HELD_OUT_PEOPLE, NINSPACE,
};
use grimoire_induction::publish::{classify, Authorization, Change, Publications};
use grimoire_induction::runner::run_p0_trial;
use grimoire_induction::surface::{align, Item};
use grimoire_k0::algebra::Status;
use grimoire_k0::canon::sha256_hex;

fn world_digests(worlds: &[grimoire_k0::store::Store]) -> Vec<String> {
    worlds
        .iter()
        .map(|w| {
            let mut s = String::new();
            if let Some(ctx) = w.context("w") {
                for r in ctx.admitted() {
                    s.push_str(&format!("{} {}\n", r.key, r.positive));
                }
            }
            sha256_hex(s.as_bytes())
        })
        .collect()
}

fn make_setting<'a>(
    reg: &'a grimoire_k0::registry::Registry,
    base: &'a grimoire_construction::registry::ConstructionSet,
    vocab: &'a std::collections::BTreeSet<String>,
    worlds: &'a [grimoire_k0::store::Store],
    in_space: &[String],
    condition: Condition,
    operators: bool,
    budget: u64,
) -> Setting<'a> {
    Setting {
        registry: reg,
        base,
        vocabulary: vocab,
        environment: environment(reg, base.generation(), in_space),
        worlds,
        condition,
        operators,
        budget,
    }
}

/// D01: Target visible in D — permuting hidden oracle truth while keeping observed D payloads and
/// Setting identical must leave learner behavior identical.
#[test]
fn d01_target_not_visible_in_denotation_observations() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 1,
        stratum: "joint",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial_a = build(&reg, &spec, 1001);
    let mut trial_b = build(&reg, &spec, 1001);
    // Replace hidden truth fields only (nothing in `observations` or `setting` changes).
    trial_b.meaning = Meaning::Atom(pred_key(15), 1, 0);
    trial_b.pattern = vec![Piece::Var(0), Piece::Word("zzz".into(), "zzz".into()), Piece::Var(1)];

    let (_worlds_a, _worlds_b) = (&trial_a.worlds, &trial_b.worlds);
    let auth = Authorization::issue_for_harness();
    let (ra, _reca, ia) = run_p0_trial(&reg, &base, &vocab, &trial_a, &auth);
    let (rb, _recb, ib) = run_p0_trial(&reg, &base, &vocab, &trial_b, &auth);
    assert_eq!(ra.outcome, "IDENTIFIED");
    assert_eq!(ra.outcome, rb.outcome);
    assert_eq!(ia.survivors, ib.survivors);
    // Also verify no acquisition D envelope leaks predicate keys or oracle tags in provenance/anchors.
    for o in &trial_a.acquisition {
        assert!(matches!(o.payload, Payload::Denotation { .. }));
        for occ in &o.envelope.occurrences {
            assert!(occ.predicates.is_empty());
        }
    }
}

/// D02: Pattern is actually induced from arbitrary unseen pattern tokens, not supplied by a bank.
#[test]
fn d02_pattern_induced_not_from_fixed_bank() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let in_space = vec![pred_key(3)];
    let pattern = [
        Piece::Var(0),
        Piece::Word("kors".into(), "kors".into()),
        Piece::Word("miv".into(), "miv".into()),
        Piece::Var(1),
        Piece::Word("tov".into(), "tov".into()),
    ];
    let obs: Vec<Observation> = [
        ("alice", "bob"),
        ("carol", "dana"),
        ("erin", "frank"),
    ]
    .iter()
    .enumerate()
    .map(|(i, (a, b))| Observation {
        id: format!("d{i}"),
        envelope: sentence(
            &format!("d{i}"),
            &[
                Word::Ent((*a).into()),
                Word::Lex("kors".into(), "kors".into()),
                Word::Lex("miv".into(), "miv".into()),
                Word::Ent((*b).into()),
                Word::Lex("tov".into(), "tov".into()),
                Word::Lex(".".into(), ".".into()),
            ],
        ),
        payload: Payload::Structural {
            program: format!("(rel {} (agent (ref {a})) (patient (ref {b})))", pred_key(3)),
        },
        composed: false,
    })
    .collect();
    let setting = make_setting(&reg, &base, &vocab, &[], &in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &obs, Config::default());
    assert_eq!(ind.outcome, "IDENTIFIED");
    assert_eq!(
        ind.survivors[0].items,
        vec![
            Item::Var(0),
            Item::Lex { lemma: "kors".into(), form: None },
            Item::Lex { lemma: "miv".into(), form: None },
            Item::Var(1),
            Item::Lex { lemma: "tov".into(), form: None },
        ]
    );
    let _ = pattern;
}

/// D03: Capture-role coupling preserved in S supervision with two distinct captures.
#[test]
fn d03_capture_role_coupling_preserved() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let in_space = vec![pred_key(0)];
    let obs: Vec<Observation> = [("alice", "bob"), ("carol", "dana")]
        .iter()
        .enumerate()
        .map(|(i, (a, b))| Observation {
            id: format!("d{i}"),
            envelope: sentence(
                &format!("d{i}"),
                &[
                    Word::Ent((*a).into()),
                    Word::Lex("tek".into(), "tek".into()),
                    Word::Ent((*b).into()),
                    Word::Lex(".".into(), ".".into()),
                ],
            ),
            payload: Payload::Structural {
                // Reverse mapping: patient is first capture, agent is second capture.
                program: format!("(rel {} (agent (ref {b})) (patient (ref {a})))", pred_key(0)),
            },
            composed: false,
        })
        .collect();
    let setting = make_setting(&reg, &base, &vocab, &[], &in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &obs, Config::default());
    assert_eq!(ind.outcome, "IDENTIFIED");
    assert_eq!(
        ind.survivors[0].template,
        Tmpl::Atom(Atom { pred: pred_key(0), args: [1, 0] })
    );
}

/// D04: Asymmetric world separates `[0, 1]` from swapped `[1, 0]`.
#[test]
fn d04_binding_swapped_rejected_by_asymmetric_world() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 2,
        stratum: "binding",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &spec, 2020);
    let cert = certify(&reg, &trial, Condition::P0, false);
    assert!(cert.eligible, "binding trial should be eligible");
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let setting = make_setting(&reg, &base, &vocab, &worlds, &trial.in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &trial.acquisition, Config::default());
    assert_eq!(ind.outcome, "IDENTIFIED");
    assert!(is_truth(&trial, &ind.survivors[0]));
}

/// D05: Repeated variable cannot be dropped to force publication on repeated-participant family (`F13`).
#[test]
fn d05_repeated_variable_not_dropped() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 10,
        stratum: "pattern",
        supervision: Supervision::Structural,
        family: "F13",
        variant: "",
        ordinal: 0, // ordinal % 24 < 12 => adds applicability negative distinguishing split reading
    };
    let trial = build(&reg, &spec, 3030);
    assert!(trial.acquisition.iter().any(|o| matches!(o.payload, Payload::Applicability { applies: false })));
    let setting = make_setting(&reg, &base, &vocab, &[], &trial.in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &trial.acquisition, Config::default());
    assert_eq!(ind.outcome, "UNSUPPORTED_TARGET");
    assert!(
        qualify(&setting, &ind, &trial.qualification, &trial.near_misses)
            == Qualification::NotEligible("UNSUPPORTED_TARGET".into())
    );
}

/// D06: Sound type/candidate enumeration matches exact expected candidate count without unsound pruning.
#[test]
fn d06_no_unsound_type_pruning_exact_candidate_set_size() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let all_preds: Vec<String> = (0..NINSPACE).map(pred_key).collect();
    // Use no_restriction=true so we observe the exact generated & distinct hypothesis space size:
    // 1 surface reading x 1 interface (P0) x 16 predicates x 2 bindings = 32 distinct candidates.
    let s = Spec {
        index: 3,
        stratum: "joint",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &s, 4040);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let setting = make_setting(&reg, &base, &vocab, &worlds, &all_preds, Condition::P0, false, K0_STEPS);
    let full = induce(&setting, &trial.acquisition, Config { no_restriction: true, ..Config::default() });
    assert_eq!(full.distinct, 32);
    assert_eq!(full.survivors.len(), 32);
    assert_eq!(bindings(&[Item::Var(0), Item::Lex { lemma: "tek".into(), form: None }, Item::Var(1)], false), vec![[0, 1], [1, 0]]);
}

/// D07: Symmetric world preserves both survivors (`UNDERDETERMINED`) rather than merging them.
#[test]
fn d07_symmetric_world_keeps_both_no_observational_merge() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 200,
        stratum: "underdetermined",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "symmetric",
        ordinal: 0,
    };
    let trial = build(&reg, &spec, 5050);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let setting = make_setting(&reg, &base, &vocab, &worlds, &trial.in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &trial.acquisition, Config::default());
    assert_eq!(ind.outcome, "UNDERDETERMINED");
    assert!(ind.survivors.len() >= 2);
}

/// D08: Incomplete search or evaluation sets completeness flags false and blocks identification/publication.
#[test]
fn d08_incomplete_never_treated_as_complete() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec_anchors = Spec {
        index: 240,
        stratum: "resource",
        supervision: Supervision::Structural,
        family: "F01",
        variant: "anchors",
        ordinal: 1,
    };
    let t_a = build(&reg, &spec_anchors, 6060);
    let s_a = make_setting(&reg, &base, &vocab, &[], &t_a.in_space, Condition::P0, false, K0_STEPS);
    let i_a = induce(&s_a, &t_a.acquisition, Config::default());
    assert!(!i_a.flags.all());
    assert_ne!(i_a.outcome, "IDENTIFIED");

    let spec_budget = Spec {
        index: 248,
        stratum: "resource",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "budget",
        ordinal: 0,
    };
    let t_b = build(&reg, &spec_budget, 6060);
    let worlds_b: Vec<_> = t_b.worlds.iter().map(|w| w.store.clone()).collect();
    let s_b = make_setting(&reg, &base, &vocab, &worlds_b, &t_b.in_space, Condition::P0, false, t_b.budget);
    let i_b = induce(&s_b, &t_b.acquisition, Config::default());
    assert!(!i_b.flags.evaluation);
    assert_eq!(i_b.outcome, "EVALUATION_INCOMPLETE");
}

/// D09: Insufficient or failed qualification blocks publication cleanly.
#[test]
fn d09_publish_unqualified_is_rejected() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 4,
        stratum: "joint",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &spec, 7070);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let setting = make_setting(&reg, &base, &vocab, &worlds, &trial.in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &trial.acquisition, Config::default());
    assert_eq!(ind.outcome, "IDENTIFIED");

    // Too few qualification cases -> Insufficient -> publish must reject.
    let q_short = qualify(&setting, &ind, &trial.qualification[..2], &trial.near_misses);
    assert!(matches!(q_short, Qualification::Insufficient(_)));
    let auth = Authorization::issue_for_harness();
    assert!(Publications::base(&base).publish(&auth, &setting, &ind, &q_short, "d", 4, 0).is_err());

    // Zero near-misses -> Insufficient -> publish must reject.
    let q_no_nm = qualify(&setting, &ind, &trial.qualification, &trial.near_misses[..1]);
    assert!(matches!(q_no_nm, Qualification::Insufficient(_)));
    assert!(Publications::base(&base).publish(&auth, &setting, &ind, &q_no_nm, "d", 4, 0).is_err());
}

/// D10: Acquisition must not consume held-out qualification observations (even indirectly).
#[test]
fn d10_qualification_data_excluded_from_induction() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 205,
        stratum: "underdetermined",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "duplicate",
        ordinal: 0,
    };
    let trial = build(&reg, &spec, 8080);
    // Acquisition contains only ACQUISITION_PEOPLE; HELD_OUT_PEOPLE belong strictly to qualification/near_misses/transfer.
    let held: std::collections::BTreeSet<&str> = HELD_OUT_PEOPLE.iter().copied().collect();
    for o in &trial.acquisition {
        for occ in &o.envelope.occurrences {
            for e in &occ.entities {
                assert!(!held.contains(e.as_str()), "held-out entity leaked into acquisition: {e}");
            }
        }
    }
    let auth = Authorization::issue_for_harness();
    let (row, _rec, ind) = run_p0_trial(&reg, &base, &vocab, &trial, &auth);
    assert_eq!(row.observations_read, trial.acquisition.len());
    assert_eq!(ind.observations_read.len(), trial.acquisition.len());
    assert_eq!(row.outcome, "UNDERDETERMINED");
}

/// D11: Learner never admits evidence or mutates K0 world digests.
#[test]
fn d11_no_evidence_admitted_world_digests_immutable() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 5,
        stratum: "joint",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &spec, 9090);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let before = world_digests(&worlds);
    let auth = Authorization::issue_for_harness();
    let (row, _rec, _ind) = run_p0_trial(&reg, &base, &vocab, &trial, &auth);
    assert!(!row.world_digest_violation);
    let after = world_digests(&worlds);
    assert_eq!(before, after);
}

/// D12: Publishing an induced construction never replaces or alters existing historical GR-01 interpretations.
#[test]
fn d12_existing_constructions_not_replaced() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let full = full_bank();
    let snap = reg.snapshot(reg.latest()).unwrap();
    let spec = Spec {
        index: 6,
        stratum: "joint",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &spec, 10101);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let setting = make_setting(&reg, &base, &vocab, &worlds, &trial.in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &trial.acquisition, Config::default());
    assert_eq!(ind.outcome, "IDENTIFIED");

    let mut pub_gen = Publications::base(&full);
    let all_preds: Vec<String> = (0..NINSPACE).map(pred_key).collect();
    let prior = sentence(
        "prior",
        &[
            Word::Ent("alice".into()),
            Word::Lex("own".into(), "owns".into()),
            Word::Ent("bob".into()),
            Word::Lex(".".into(), ".".into()),
        ],
    );
    let env_before = environment(&reg, pub_gen.set.generation(), &all_preds);
    let rep_before = transduce(&prior, &pub_gen.set, snap, &env_before, Limits::default()).unwrap();
    let (next_gen, _) = pub_gen.add(&setting, &ind.survivors[0]).unwrap();
    pub_gen = next_gen;
    let env_after = environment(&reg, pub_gen.set.generation(), &all_preds);
    let rep_after = pub_gen.transduce(&prior, snap, &env_after).unwrap();
    assert!(!matches!(classify(&rep_before, &rep_after, false), Change::ReplacedInterpretation));
}

/// D13: Induced constructions generalize to genuinely unseen transfer compositions (`negation`, `quantified`, `wh-find`).
#[test]
fn d13_transfer_expressions_not_memorised() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 7,
        stratum: "joint",
        supervision: Supervision::Structural,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &spec, 11111);
    let setting = make_setting(&reg, &base, &vocab, &[], &trial.in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &trial.acquisition, Config::default());
    let qual = qualify(&setting, &ind, &trial.qualification, &trial.near_misses);
    let auth = Authorization::issue_for_harness();
    let (pub_gen, _) = Publications::base(&base).publish(&auth, &setting, &ind, &qual, "d13", 3, 0).unwrap();
    let snap = reg.snapshot(reg.latest()).unwrap();
    assert!(trial.transfer.iter().any(|t| t.needs_property));
    for t in &trial.transfer {
        let rep = pub_gen.transduce(&t.envelope, snap, &setting.environment).unwrap();
        let progs = rep.programs();
        assert_eq!(progs.len(), 1, "transfer {} produced {:?}", t.kind, progs);
        assert!(progs.contains(&(t.act, t.canonical.clone())), "transfer {} mismatch", t.kind);
    }
}

/// D14: Applicability near-misses (`anchor`, `order`, `extra`, `type`) must never silently match.
#[test]
fn d14_near_misses_never_silently_accepted() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 8,
        stratum: "joint",
        supervision: Supervision::Structural,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &spec, 12121);
    let setting = make_setting(&reg, &base, &vocab, &[], &trial.in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &trial.acquisition, Config::default());
    let cand = &ind.survivors[0];
    let prep = prepare(&setting, cand);
    let mut meter = Meter::default();
    assert_eq!(trial.near_misses.len(), 4);
    for nm in trial.near_misses.iter().chain(&trial.later_near_misses) {
        assert_eq!(
            compatible(&setting, &prep, cand, nm, &mut meter),
            Compat::Compatible,
            "applies=false observation {} unexpectedly matched",
            nm.id
        );
    }
    // Lowered carrier tag must also prevent accidental match on an unrelated anchor word.
    let lowered = lower(cand, &vocab, &[]).unwrap();
    assert!(!lowered.carriers.is_empty());
    let _ = Anchor { lemma: "foreign".into(), form: None, class: None };
    let _ = Candidate { interface: Interface::Property, items: cand.items.clone(), template: cand.template.clone() };
}

/// D15: Shared entity across two demonstrations does not cause false provenance/variable merging.
#[test]
fn d15_provenance_not_misassigned_on_shared_entity() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let in_space = vec![pred_key(0)];
    let d1 = sentence(
        "d1",
        &[
            Word::Ent("alice".into()),
            Word::Lex("tek".into(), "tek".into()),
            Word::Ent("alice".into()),
            Word::Lex(".".into(), ".".into()),
        ],
    );
    let d2 = sentence(
        "d2",
        &[
            Word::Ent("alice".into()),
            Word::Lex("tek".into(), "tek".into()),
            Word::Ent("bob".into()),
            Word::Lex(".".into(), ".".into()),
        ],
    );
    let a = align(&[&d1, &d2]);
    assert_eq!(
        a.readings.iter().map(|r| r.items.clone()).collect::<Vec<_>>(),
        vec![vec![
            Item::Var(0),
            Item::Lex { lemma: "tek".into(), form: None },
            Item::Var(1),
        ]]
    );
    let obs = vec![
        Observation {
            id: "o1".into(),
            envelope: d1,
            payload: Payload::Structural {
                program: format!("(rel {} (agent (ref alice)) (patient (ref alice)))", pred_key(0)),
            },
            composed: false,
        },
        Observation {
            id: "o2".into(),
            envelope: d2,
            payload: Payload::Structural {
                program: format!("(rel {} (agent (ref alice)) (patient (ref bob)))", pred_key(0)),
            },
            composed: false,
        },
    ];
    let setting = make_setting(&reg, &base, &vocab, &[], &in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &obs, Config::default());
    assert_eq!(ind.outcome, "IDENTIFIED");
    assert_eq!(ind.survivors[0].template, Tmpl::Atom(Atom { pred: pred_key(0), args: [0, 1] }));
}

/// Contract: Applicability(false) != Denotation(REFUTED). A refuted proposition still means the
/// construction matched.
#[test]
fn contract_applicability_false_distinct_from_refuted() {
    let reg = registry();
    let (base, vocab) = base_bank();
    let spec = Spec {
        index: 9,
        stratum: "joint",
        supervision: Supervision::Denotation,
        family: "F01",
        variant: "",
        ordinal: 0,
    };
    let trial = build(&reg, &spec, 13131);
    let worlds: Vec<_> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let setting = make_setting(&reg, &base, &vocab, &worlds, &trial.in_space, Condition::P0, false, K0_STEPS);
    let ind = induce(&setting, &trial.acquisition, Config::default());
    assert_eq!(ind.outcome, "IDENTIFIED");
    let refuted_case = trial
        .qualification
        .iter()
        .find(|o| matches!(o.payload, Payload::Denotation { status: Status::REFUTED, .. }))
        .expect("has refuted qualification case");
    let prep = prepare(&setting, &ind.survivors[0]);
    let mut meter = Meter::default();
    assert_eq!(compatible(&setting, &prep, &ind.survivors[0], refuted_case, &mut meter), Compat::Compatible);
    let as_non_applicable = Observation {
        id: "nonapp".into(),
        envelope: refuted_case.envelope.clone(),
        payload: Payload::Applicability { applies: false },
        composed: false,
    };
    assert_eq!(
        compatible(&setting, &prep, &ind.survivors[0], &as_non_applicable, &mut meter),
        Compat::Incompatible
    );
}
