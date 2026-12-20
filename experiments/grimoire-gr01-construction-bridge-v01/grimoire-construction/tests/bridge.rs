//! Development fixtures (directive section 12.2). The lexicon here stands in for recognition and
//! knows nothing about constructions.

use grimoire_construction::envelope::*;
use grimoire_construction::registry::{Construction, ConstructionSet, Item};
use grimoire_construction::transduce::*;
use grimoire_k0::canon::sha256_hex;
use grimoire_k0::registry::{Member, Registry};
use grimoire_k0::signature::Signature;
use grimoire_k0::types::Type;
use std::collections::BTreeMap;

const BANK: &str = include_str!("../../GR01-CONSTRUCTION-REGISTRY.json");

fn world() -> Registry {
    let mut r = Registry::new();
    for e in ["alice", "bob", "agent7", "key1", "box1"] {
        r.declare_entity(e).unwrap();
    }
    for c in ["Courier", "Key"] {
        r.declare_concept(c).unwrap();
    }
    let roles = |a: &str, b: &str, t: Type| vec![(a.into(), Type::Entity), (b.into(), t)];
    r.declare_predicate(
        Signature::new("OWNS", 1, roles("owner", "property", Type::Entity)).unwrap(),
    )
    .unwrap();
    r.declare_predicate(Signature::new("AGED", 1, roles("who", "years", Type::U64)).unwrap())
        .unwrap();
    for (d, m) in [("Couriers", ["alice", "bob"]), ("Keys", ["key1", "box1"])] {
        let members = m.iter().map(|e| Member::Entity(e.to_string())).collect();
        r.declare_domain("w", d, Type::Entity, true, members)
            .unwrap();
    }
    r.publish().unwrap();
    r
}

fn environment(set: &ConstructionSet) -> Environment {
    let pair = |a: &str, b: &str| (a.to_string(), b.to_string());
    Environment {
        context: "w".into(),
        k0_generation: 1,
        construction_generation: set.generation().into(),
        concept_domains: BTreeMap::from([pair("Courier", "Couriers"), pair("Key", "Keys")]),
        roles: BTreeMap::from([
            ("OWNS@1".to_string(), pair("owner", "property")),
            ("AGED@1".to_string(), pair("who", "years")),
        ]),
        who_domain: Some("Couriers".into()),
    }
}

fn envelope(text: &str) -> Envelope {
    let mut tokens = Vec::new();
    let mut occurrences = Vec::new();
    let mut at = 0;
    for (i, word) in text.split(' ').enumerate() {
        tokens.push(Token {
            i,
            start: at,
            end: at + word.len(),
        });
        at += word.len() + 1;
        let mut o = Occurrence {
            id: format!("o{i:03}"),
            from: i,
            to: i + 1,
            anchor: None,
            category: None,
            entities: vec![],
            concepts: vec![],
            predicates: vec![],
            literals: vec![],
            provenance: "synthetic:r0".into(),
        };
        let lower = word.to_lowercase();
        let anchor = |lemma: &str, form: Option<&str>, class: Option<&str>| Anchor {
            lemma: lemma.into(),
            form: form.map(Into::into),
            class: class.map(Into::into),
        };
        let mut content = |c: &str| o.category = Some(c.into());
        match lower.as_str() {
            "alice" | "bob" | "agent7" => {
                content("entity");
                o.entities = vec![lower.clone()];
            }
            "key" | "box" if word.starts_with(char::is_uppercase) && !is_concept(text, i) => {
                content("entity");
                o.entities = vec![format!("{lower}1")];
            }
            "courier" | "key" => {
                content("concept");
                o.concepts = vec![if lower == "key" { "Key" } else { "Courier" }.into()];
            }
            "owns" | "own" | "owned" => {
                content("predicate");
                o.predicates = vec!["OWNS@1".into()];
                let form = match lower.as_str() {
                    "owned" => "participle",
                    "own" => "base",
                    _ => "finite",
                };
                o.anchor = Some(anchor("own", Some(form), None));
            }
            "aged" => {
                content("predicate");
                o.predicates = vec!["AGED@1".into()];
            }
            "if" | "believes" => o.anchor = Some(anchor(&lower, None, Some("unsupported-marker"))),
            "is" => o.anchor = Some(anchor("be", None, None)),
            "does" => o.anchor = Some(anchor("do", None, None)),
            _ => o.anchor = Some(anchor(&lower, None, None)),
        }
        occurrences.push(o);
    }
    Envelope {
        schema: SCHEMA.into(),
        source: Source {
            id: "dev".into(),
            text: text.into(),
            sha256: sha256_hex(text.as_bytes()),
        },
        tokens,
        occurrences,
        completeness: "complete".into(),
        provenance: Provenance {
            regime: "R0".into(),
            producer: "dev-lexicon".into(),
            version: 1,
        },
    }
}

/// A capitalised "Key" after "a" or "every" is the noun, not the entity.
fn is_concept(text: &str, i: usize) -> bool {
    i > 0
        && matches!(
            text.split(' ').nth(i - 1).map(str::to_lowercase).as_deref(),
            Some("a" | "every")
        )
}

fn run_with(e: &Envelope, set: &ConstructionSet, limits: Limits) -> Report {
    let reg = world();
    transduce(e, set, reg.snapshot(1).unwrap(), &environment(set), limits).unwrap()
}

fn run(text: &str) -> Report {
    run_with(
        &envelope(text),
        &ConstructionSet::from_json(BANK).unwrap(),
        Limits::default(),
    )
}

fn one(text: &str) -> (Act, String) {
    let r = run(text);
    assert_eq!(r.outcome, Outcome::Resolved, "{text}: {:#?}", r.candidates);
    r.programs().into_iter().next().unwrap()
}

/// The canonical form K0 gives a hand-written program.
fn gold(program: &str) -> String {
    let reg = world();
    let snap = reg.snapshot(1).unwrap();
    if program.starts_with("(find") {
        grimoire_k0::validate::validate_find(program, snap, "w")
            .unwrap()
            .canonical()
            .to_string()
    } else {
        grimoire_k0::validate::validate_closed(program, snap, "w")
            .unwrap()
            .canonical()
            .to_string()
    }
}

const AK: &str = "(rel OWNS@1 (owner (ref alice)) (property (ref key1)))";
const AB: &str = "(rel OWNS@1 (owner (ref alice)) (property (ref box1)))";

#[test]
fn active_passive_and_role_reversal() {
    let want = (Act::AssertProposal, gold(AK));
    assert_eq!(one("Alice owns Key ."), want);
    assert_eq!(one("Key is owned by Alice ."), want);
    assert_eq!(
        one("Bob owns Alice ."),
        (
            Act::AssertProposal,
            gold("(rel OWNS@1 (owner (ref bob)) (property (ref alice)))")
        )
    );
    assert_ne!(one("Alice owns Bob ."), one("Bob owns Alice ."));
}

#[test]
fn category_identity_negation_composition_and_queries() {
    assert_eq!(
        one("Alice is a Courier .").1,
        gold("(type (ref alice) Courier)")
    );
    assert_eq!(
        one("Alice is not a Courier .").1,
        gold("(not (type (ref alice) Courier))")
    );
    assert_eq!(
        one("Alice and Agent7 refer to the same registered identity .").1,
        gold("(equal (ref alice) (ref agent7))")
    );
    assert_eq!(
        one("Alice does not own Key .").1,
        gold(&format!("(not {AK})"))
    );
    assert_eq!(
        one("Alice owns Key and Box .").1,
        gold(&format!("(and {AK} {AB})"))
    );
    assert_eq!(
        one("Alice owns Key or Box .").1,
        gold(&format!("(or {AK} {AB})"))
    );
    assert_eq!(one("Does Alice own Key ?"), (Act::Ask, gold(AK)));
    assert_eq!(
        one("Who owns Key ?"),
        (
            Act::Find,
            gold("(find $x Couriers (rel OWNS@1 (owner $x) (property (ref key1))))")
        )
    );
}

#[test]
fn scope_is_structural() {
    let narrow =
        gold("(forall $c Couriers (exists $k Keys (rel OWNS@1 (owner $c) (property $k))))");
    let wide = gold("(exists $k Keys (forall $c Couriers (rel OWNS@1 (owner $c) (property $k))))");
    assert_ne!(narrow, wide);
    assert_eq!(one("Every Courier owns a Key .").1, narrow);
    assert_eq!(one("There is a Key that every Courier owns .").1, wide);
    // Two registered readings must both survive.
    let r = run("A Key is owned by every Courier .");
    assert_eq!(r.outcome, Outcome::Ambiguous);
    let got: Vec<String> = r.programs().into_iter().map(|(_, c)| c).collect();
    assert!(
        got.contains(&narrow) && got.contains(&wide) && got.len() == 2,
        "{got:?}"
    );
}

#[test]
fn abstention_classes_stay_distinct() {
    assert_eq!(
        run("Alice owns Key quickly .").outcome,
        Outcome::UnknownConstruction
    );
    assert_eq!(
        run("Alice believes Bob owns Key .").outcome,
        Outcome::UnsupportedSemanticTarget
    );
    assert_eq!(
        run("Alice aged Bob .").outcome,
        Outcome::InvalidCandidate,
        "role type guard"
    );
    let rejected = run("Alice aged Bob .").candidates[0].rejections.clone();
    assert_eq!(rejected, ["role_type AGED@1 years"]);

    let mut e = envelope("Alice owns Key .");
    e.occurrences[0].entities.clear();
    let r = run_with(
        &e,
        &ConstructionSet::from_json(BANK).unwrap(),
        Limits::default(),
    );
    assert_eq!(r.outcome, Outcome::UnresolvedReference);
    assert!(r.programs().is_empty() && r.candidates[0].program.is_none());

    e.occurrences[0].entities = vec!["alice".into(), "bob".into()];
    let r = run_with(
        &e,
        &ConstructionSet::from_json(BANK).unwrap(),
        Limits::default(),
    );
    assert_eq!((r.outcome, r.programs().len()), (Outcome::Ambiguous, 2));

    let limits = Limits {
        work: 3,
        ..Limits::default()
    };
    let r = run_with(
        &envelope("Alice owns Key ."),
        &ConstructionSet::from_json(BANK).unwrap(),
        limits,
    );
    assert_eq!((r.outcome, r.limit), (Outcome::Incomplete, Some("work")));
}

#[test]
fn provenance_and_determinism() {
    let r = run("Alice owns Alice .");
    let mut spans = Vec::new();
    fn walk(d: &Derivation, out: &mut Vec<(String, usize)>) {
        out.extend(d.captures.iter().map(|c| (c.occurrence.clone(), c.start)));
        d.children.iter().for_each(|c| walk(c, out));
    }
    walk(&r.candidates[0].derivation, &mut spans);
    spans.sort();
    assert_eq!(
        spans,
        [("o000".into(), 0), ("o001".into(), 6), ("o002".into(), 11)]
    );
    let again = run("Alice owns Alice .");
    assert_eq!(
        serde_json::to_string(&r).unwrap(),
        serde_json::to_string(&again).unwrap()
    );
}

#[test]
fn registration_is_data_only_and_versions_are_immutable() {
    let base = ConstructionSet::from_json(BANK).unwrap();
    let all: Vec<Construction> = serde_json::from_str(BANK).unwrap();
    let mut possesses = all
        .iter()
        .find(|c| c.construction_id == "act.assert")
        .unwrap()
        .clone();
    possesses.construction_id = "act.assert.bang".into();
    possesses.pattern[1] = Item::Lex {
        lemma: "!".into(),
        form: None,
    };
    let more = base.publish(vec![possesses.clone()]).unwrap();
    assert_ne!(base.generation(), more.generation());
    let e = envelope("Alice owns Key !");
    assert_eq!(
        run_with(&e, &base, Limits::default()).outcome,
        Outcome::UnknownConstruction
    );
    assert_eq!(
        run_with(&e, &more, Limits::default()).outcome,
        Outcome::Resolved
    );
    possesses.version = 1;
    possesses.support.push("changed".into());
    assert!(more.publish(vec![possesses.clone()]).is_err());
    possesses.version = 2;
    possesses.pattern = vec![Item::Sub {
        name: "S".into(),
        category: grimoire_construction::registry::Category::Proposition,
        form: None,
    }];
    assert!(
        more.publish(vec![possesses]).is_err(),
        "non-consuming recursion"
    );
}

#[test]
fn envelope_rejects_leaks_and_mismatches() {
    let e = envelope("Alice owns Key .");
    let json = serde_json::to_string(&e).unwrap();
    assert!(Envelope::load(&json).is_ok());
    let leaked = json.replacen('{', "{\"expected\":\"x\",", 1);
    assert!(Envelope::load(&leaked).is_err());
    let mut wrong = e.clone();
    wrong.occurrences[0].concepts = vec!["Courier".into()];
    assert!(wrong.check().is_err());
}

#[test]
fn transducer_source_cannot_admit_evidence() {
    for src in [
        include_str!("../src/lib.rs"),
        include_str!("../src/envelope.rs"),
        include_str!("../src/registry.rs"),
        include_str!("../src/semantic.rs"),
        include_str!("../src/transduce.rs"),
    ] {
        for banned in ["TrustedHarness", "admit(", "record_assertion", "Store"] {
            assert!(!src.contains(banned), "{banned}");
        }
    }
}

#[test]
fn every_search_limit_reports_incomplete() {
    let set = ConstructionSet::from_json(BANK).unwrap();
    let e = envelope("A Key is owned by every Courier .");
    let d = Limits::default();
    for (limits, name) in [
        (Limits { depth: 1, ..d }, "depth"),
        (Limits { chart: 2, ..d }, "chart"),
        (Limits { finals: 1, ..d }, "finals"),
        (
            Limits {
                program_nodes: 2,
                ..d
            },
            "program_nodes",
        ),
    ] {
        let r = run_with(&e, &set, limits);
        assert_eq!((r.outcome, r.limit), (Outcome::Incomplete, Some(name)));
    }
}

#[test]
fn evidence_world_separates_the_two_scopes() {
    use grimoire_k0::store::{AdmitRequest, Store, TrustedHarness};
    let reg = world();
    let mut store = Store::default();
    let harness = TrustedHarness::acquire("gr01-conformance");
    // Each courier owns a different key, and no key is owned by both.
    for (i, (who, what)) in [("alice", "key1"), ("bob", "box1")].iter().enumerate() {
        let atom = format!("(rel OWNS@1 (owner (ref {who})) (property (ref {what})))");
        let receipt = format!("r{i}");
        let request = AdmitRequest {
            context: "w",
            receipt: &receipt,
            positive: true,
            atom: &atom,
            generation: 1,
            source: "owner:fixture",
        };
        store.admit(&harness, &reg, &request).unwrap();
    }
    let before = store.context("w").unwrap().evidence_generation();
    let ask = |text: &str| {
        let r = run(text);
        let program = r.candidates[0].program.clone().unwrap();
        let report =
            grimoire_k0::eval::ask(&reg, &store, "w", 1, 1_000_000, &program, "gr01").unwrap();
        format!("{:?}", report.completion)
    };
    let narrow = ask("Every Courier owns a Key .");
    let wide = ask("There is a Key that every Courier owns .");
    assert_eq!(narrow, "Complete(Status { pos: true, neg: false })");
    assert_ne!(wide, narrow);
    assert_eq!(store.context("w").unwrap().evidence_generation(), before);
}

#[test]
fn verb_form_decides_what_negation_covers() {
    let not_ak = format!("(not {AK})");
    assert_eq!(
        one("Alice does not own Key and owns Box .").1,
        gold(&format!("(and {not_ak} {AB})"))
    );
    assert_eq!(
        one("Alice does not own Key and own Box .").1,
        gold(&format!("(not (and {AK} {AB}))"))
    );
    assert_eq!(
        run("Does Alice owns Key ?").outcome,
        Outcome::UnknownConstruction
    );
    assert_eq!(run("Alice own Key .").outcome, Outcome::UnknownConstruction);
}

#[test]
fn an_unknown_verb_form_fits_any_requirement() {
    let set = ConstructionSet::from_json(BANK).unwrap();
    let without_form = |text: &str| {
        let mut e = envelope(text);
        for o in e.occurrences.iter_mut().filter(|o| o.category.is_some()) {
            o.anchor = None;
        }
        run_with(&e, &set, Limits::default())
    };
    for text in [
        "Key is owned by Alice .",
        "There is a Key that every Courier owns .",
    ] {
        assert_eq!(
            without_form(text).programs(),
            run(text).programs(),
            "{text}"
        );
    }
    // The information that decided the negation scope is gone.
    let r = without_form("Alice does not own Key and owns Box .");
    assert_eq!((r.outcome, r.programs().len()), (Outcome::Ambiguous, 2));
}
