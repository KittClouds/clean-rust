//! Development evaluation: the construction transducer, two baselines and four ablations.
//!
//! Ablations are changes to the data or to the report. The library has no defect or ablation switch.
//!
//! usage: evaluate DATA_DIR REGISTRY_JSON

use grimoire_construction::envelope::Envelope;
use grimoire_construction::registry::{Construction, ConstructionSet, PropT, Template};
use grimoire_construction::transduce::{transduce, Environment, Limits, Outcome};
use grimoire_k0::registry::{Member, Registry, Snapshot};
use grimoire_k0::signature::Signature;
use grimoire_k0::types::Type;
use grimoire_k0::validate::{validate_closed, validate_find};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Deserialize)]
struct Gold {
    id: String,
    stratum: String,
    shape: String,
    outcome: String,
    programs: Vec<(String, String)>,
}

type Programs = BTreeSet<(String, String)>;
/// What any method answers for one envelope.
type Answer = (String, Programs);

fn world() -> Registry {
    let mut r = Registry::new();
    let people = ["alice", "bob", "carol", "dana", "agent7"];
    let objects = ["key1", "box1", "map1", "coin1"];
    for e in people.iter().chain(&objects) {
        r.declare_entity(e).unwrap();
    }
    for c in ["Courier", "Key"] {
        r.declare_concept(c).unwrap();
    }
    let roles = vec![
        ("owner".into(), Type::Entity),
        ("property".into(), Type::Entity),
    ];
    r.declare_predicate(Signature::new("OWNS", 1, roles).unwrap())
        .unwrap();
    for (d, members) in [("Couriers", &people[..4]), ("Keys", &objects[..2])] {
        let m = members
            .iter()
            .map(|e| Member::Entity(e.to_string()))
            .collect();
        r.declare_domain("w", d, Type::Entity, true, m).unwrap();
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
        roles: BTreeMap::from([("OWNS@1".to_string(), pair("owner", "property"))]),
        who_domain: Some("Couriers".into()),
    }
}

fn canonical(act: &str, program: &str, snap: &Snapshot) -> String {
    let r = if act == "FIND" {
        validate_find(program, snap, "w").map(|q| q.canonical().to_string())
    } else {
        validate_closed(program, snap, "w").map(|p| p.canonical().to_string())
    };
    r.unwrap_or_else(|e| panic!("{program}: {:?} {}", e.class(), e.code()))
}

fn name(o: Outcome) -> String {
    serde_json::to_value(o)
        .unwrap()
        .as_str()
        .unwrap()
        .to_string()
}

fn construction(
    e: &Envelope,
    set: &ConstructionSet,
    snap: &Snapshot,
    limits: Limits,
    first_only: bool,
) -> Answer {
    let r = transduce(e, set, snap, &environment(set), limits).unwrap();
    let all = r.candidates.iter().filter_map(|c| {
        let act = serde_json::to_value(c.act)
            .unwrap()
            .as_str()
            .unwrap()
            .to_string();
        Some((act, c.canonical.clone()?))
    });
    if first_only {
        // No ambiguity preservation: the first valid candidate wins.
        let first: Programs = all.take(1).collect();
        if !first.is_empty() && r.outcome != Outcome::Incomplete {
            return ("RESOLVED".into(), first);
        }
        return (name(r.outcome), first);
    }
    (name(r.outcome), all.collect())
}

/// B0: whole-expression lookup. The key is the lemma or surface word of every token.
fn key(e: &Envelope) -> String {
    let words: Vec<String> = e
        .tokens
        .iter()
        .map(|t| e.source.text[t.start..t.end].to_lowercase())
        .collect();
    words.join(" ")
}

/// B1: one predicate, entities in left-to-right order, `not` negates, `?` asks.
fn positional(e: &Envelope, snap: &Snapshot) -> Answer {
    let mut occurrences: Vec<_> = e.occurrences.iter().collect();
    occurrences.sort_by_key(|o| (o.from, o.id.clone()));
    let predicates: Vec<_> = occurrences
        .iter()
        .filter_map(|o| o.predicates.first())
        .collect();
    let entities: Vec<_> = occurrences
        .iter()
        .filter_map(|o| o.entities.first())
        .collect();
    let none = ("UNKNOWN_CONSTRUCTION".to_string(), Programs::new());
    if predicates.is_empty() || entities.len() < 2 {
        return none;
    }
    let mut p = format!(
        "(rel {} (owner (ref {})) (property (ref {})))",
        predicates[0], entities[0], entities[1]
    );
    if occurrences
        .iter()
        .any(|o| o.anchor.as_ref().is_some_and(|a| a.lemma == "not"))
    {
        p = format!("(not {p})");
    }
    let act = if e.source.text.ends_with('?') {
        "ASK"
    } else {
        "ASSERT_PROPOSAL"
    };
    let c = canonical(act, &p, snap);
    ("RESOLVED".into(), Programs::from([(act.to_string(), c)]))
}

/// No role-binding maps: relations take their arguments in surface order.
fn surface_order(bank: &[Construction]) -> Vec<Construction> {
    fn swap(p: &mut PropT) {
        match p {
            PropT::Rel { first, second, .. } => std::mem::swap(first, second),
            PropT::Not(q) => swap(q),
            PropT::And(a, b) | PropT::Or(a, b) => {
                swap(a);
                swap(b);
            }
            PropT::Quant { body, .. } | PropT::Give { body, .. } => swap(body),
            _ => {}
        }
    }
    let mut out = bank.to_vec();
    for c in &mut out {
        // Only the passive forms differ from surface order.
        if c.family == "passive" {
            match &mut c.template {
                Template::Prop(p) | Template::Property { body: p, .. } => swap(p),
                _ => {}
            }
        }
    }
    out
}

fn read<T: for<'de> Deserialize<'de>>(path: &str) -> Vec<T> {
    std::fs::read_to_string(path)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let (dir, bank_path) = (&args[1], &args[2]);
    let bank: Vec<Construction> =
        serde_json::from_str(&std::fs::read_to_string(bank_path).unwrap()).unwrap();
    let set = ConstructionSet::empty().publish(bank.clone()).unwrap();
    let publish = |b: Vec<Construction>| ConstructionSet::empty().publish(b).unwrap();
    let role_free = publish(surface_order(&bank));
    let unguarded = publish(
        bank.iter()
            .cloned()
            .map(|mut c| {
                c.guards.clear();
                c
            })
            .collect(),
    );
    let uncomposed = publish(
        bank.iter()
            .filter(|c| c.family != "composition")
            .cloned()
            .collect(),
    );
    let reg = world();
    let snap = reg.snapshot(1).unwrap();
    let load = |split: &str| -> (Vec<Envelope>, Vec<Gold>) {
        (
            read(&format!("{dir}/{split}.cases.jsonl")),
            read(&format!("{dir}/{split}.gold.jsonl")),
        )
    };
    let gold_programs = |g: &Gold| -> Programs {
        g.programs
            .iter()
            .map(|(a, p)| (a.clone(), canonical(a, p, snap)))
            .collect()
    };

    let (train, train_gold) = load("dev-a");
    let mut dictionary: BTreeMap<String, Answer> = BTreeMap::new();
    for (e, g) in train.iter().zip(&train_gold) {
        dictionary.insert(key(e), (g.outcome.clone(), gold_programs(g)));
    }

    let (cases, gold) = load("dev-b");
    let limits = Limits::default();
    let mut methods: BTreeMap<&str, Vec<Answer>> = BTreeMap::new();
    for e in &cases {
        e.check().unwrap();
        let mut run = |m: &'static str, a: Answer| methods.entry(m).or_default().push(a);
        run("construction", construction(e, &set, snap, limits, false));
        run(
            "b0-lookup",
            dictionary
                .get(&key(e))
                .cloned()
                .unwrap_or(("UNKNOWN_CONSTRUCTION".into(), Programs::new())),
        );
        run("b1-positional", positional(e, snap));
        run(
            "ablation-no-role-maps",
            construction(e, &role_free, snap, limits, false),
        );
        run(
            "ablation-depth-1",
            construction(e, &set, snap, Limits { depth: 1, ..limits }, false),
        );
        run(
            "ablation-no-composition-family",
            construction(e, &uncomposed, snap, limits, false),
        );
        run(
            "ablation-first-reading-only",
            construction(e, &set, snap, limits, true),
        );
        run(
            "ablation-no-guards",
            construction(e, &unguarded, snap, limits, false),
        );
    }

    let expected: Vec<Programs> = gold.iter().map(gold_programs).collect();
    let mut summary = serde_json::Map::new();
    for (method, answers) in &methods {
        let mut strata: BTreeMap<&str, (usize, usize)> = BTreeMap::new();
        let mut confusion: BTreeMap<String, usize> = BTreeMap::new();
        let mut invented = 0;
        let mut failures = Vec::new();
        for ((g, want), (outcome, programs)) in gold.iter().zip(&expected).zip(answers) {
            let exact = *outcome == g.outcome && programs == want;
            let s = strata.entry(&g.stratum).or_default();
            s.1 += 1;
            s.0 += usize::from(exact);
            *confusion
                .entry(format!("{} -> {outcome}", g.outcome))
                .or_default() += 1;
            if g.stratum == "unknown" && !programs.is_empty() {
                invented += 1;
            }
            if !exact && *method == "construction" {
                failures.push(json!({"id": g.id, "shape": g.shape, "want": g.outcome,
                    "got": outcome, "want_programs": want.len(), "got_programs": programs.len()}));
            }
        }
        let strata: BTreeMap<_, Value> = strata
            .into_iter()
            .map(|(k, (ok, n))| (k, json!({"exact": ok, "cases": n})))
            .collect();
        let mut entry = json!({"strata": strata, "outcomes": confusion,
            "invented_programs_on_unknown": invented});
        if *method == "construction" {
            entry["failures"] = Value::Array(failures);
        }
        summary.insert(method.to_string(), entry);
    }
    let out = json!({
        "development_only": true,
        "cases": cases.len(),
        "knowledge": {"constructions": set.len(), "b0_entries": dictionary.len(), "b1_rules": 4},
        "methods": summary,
    });
    println!("{}", serde_json::to_string_pretty(&out).unwrap());
}
