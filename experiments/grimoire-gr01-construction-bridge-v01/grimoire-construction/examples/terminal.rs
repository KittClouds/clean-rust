//! Terminal runner. `run` reads envelopes and never reads terminal gold. `gold` canonicalises gold.
//!
//! usage: terminal run CASES DEV_DATA_DIR REGISTRY OUT
//!        terminal gold GOLD OUT

use grimoire_construction::envelope::Envelope;
use grimoire_construction::registry::{Construction, ConstructionSet, PropT, Template};
use grimoire_construction::transduce::{transduce, Derivation, Environment, Limits, Outcome};
use grimoire_k0::registry::{Member, Registry};
use grimoire_k0::signature::Signature;
use grimoire_k0::store::{AdmitRequest, Store, TrustedHarness};
use grimoire_k0::types::Type;
use grimoire_k0::validate::{validate_closed, validate_find};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::io::Write;

const DOMAINS: &[(&str, &str, [&str; 4])] = &[
    ("Courier", "Couriers", ["alice", "bob", "carol", "dana"]),
    ("Guard", "Guards", ["erin", "frank", "grace", ""]),
    ("Clerk", "Clerks", ["heidi", "ivan", "judy", ""]),
    ("Key", "Keys", ["key1", "coin1", "lamp1", ""]),
    ("Box", "Boxes", ["box1", "rope1", "drum1", ""]),
    ("Map", "Maps", ["map1", "bell1", "flag1", ""]),
];

fn members(row: &[&'static str; 4]) -> Vec<&'static str> {
    row.iter().copied().filter(|m| !m.is_empty()).collect()
}

fn world() -> (Registry, Store) {
    let mut r = Registry::new();
    r.declare_entity("agent7").unwrap();
    r.declare_entity("ring1").unwrap();
    for (concept, domain, row) in DOMAINS {
        for e in members(row) {
            r.declare_entity(e).unwrap();
        }
        r.declare_concept(concept).unwrap();
        let m = members(row)
            .iter()
            .map(|e| Member::Entity(e.to_string()))
            .collect();
        r.declare_domain("w", domain, Type::Entity, true, m)
            .unwrap();
    }
    let roles = vec![
        ("owner".into(), Type::Entity),
        ("property".into(), Type::Entity),
    ];
    r.declare_predicate(Signature::new("OWNS", 1, roles).unwrap())
        .unwrap();
    r.publish().unwrap();
    // Evidence world: member i of each people domain owns member i of each thing domain, so
    // "every c owns a k" is supported and "one k is owned by every c" is not.
    let mut store = Store::default();
    let harness = TrustedHarness::acquire("gr01-terminal-world");
    let mut n = 0;
    for (_, _, people) in &DOMAINS[..3] {
        for (_, _, things) in &DOMAINS[3..] {
            for (i, who) in members(people).iter().enumerate() {
                let things = members(things);
                let what = things[i % things.len()];
                let atom = format!("(rel OWNS@1 (owner (ref {who})) (property (ref {what})))");
                let receipt = format!("r{n}");
                n += 1;
                let request = AdmitRequest {
                    context: "w",
                    receipt: &receipt,
                    positive: true,
                    atom: &atom,
                    generation: 1,
                    source: "owner:terminal",
                };
                store.admit(&harness, &r, &request).unwrap();
            }
        }
    }
    (r, store)
}

fn environment(set: &ConstructionSet) -> Environment {
    let pair = |a: &str, b: &str| (a.to_string(), b.to_string());
    Environment {
        context: "w".into(),
        k0_generation: 1,
        construction_generation: set.generation().into(),
        concept_domains: DOMAINS.iter().map(|(c, d, _)| pair(c, d)).collect(),
        roles: BTreeMap::from([("OWNS@1".to_string(), pair("owner", "property"))]),
        who_domain: Some("Couriers".into()),
    }
}

/// `(canonical form, execution result)` as K0 sees one program.
fn k0(act: &str, program: &str, world: &(Registry, Store)) -> (String, String) {
    let snap = world.0.snapshot(1).unwrap();
    if act == "FIND" {
        let c = validate_find(program, snap, "w")
            .unwrap()
            .canonical()
            .to_string();
        let r = grimoire_k0::eval::find(&world.0, &world.1, "w", 1, 1_000_000, program, "gr01");
        (c, format!("{:?}", r.unwrap().classes))
    } else {
        let c = validate_closed(program, snap, "w")
            .unwrap()
            .canonical()
            .to_string();
        let r = grimoire_k0::eval::ask(&world.0, &world.1, "w", 1, 1_000_000, program, "gr01");
        (c, format!("{:?}", r.unwrap().completion))
    }
}

fn text<T: serde::Serialize>(v: T) -> String {
    serde_json::to_value(v)
        .unwrap()
        .as_str()
        .unwrap()
        .to_string()
}

fn tree(d: &Derivation) -> String {
    let children: Vec<String> = d.children.iter().map(|c| tree(c)).collect();
    format!("{}({})", d.construction, children.join(","))
}

struct Variant {
    name: &'static str,
    set: ConstructionSet,
    limits: Limits,
    first_only: bool,
}

fn construction(e: &Envelope, v: &Variant, world: &(Registry, Store)) -> Value {
    let snap = world.0.snapshot(1).unwrap();
    let r = transduce(e, &v.set, snap, &environment(&v.set), v.limits).unwrap();
    let mut programs = BTreeMap::new();
    let mut k0_rejected = 0;
    let mut trees = BTreeSet::new();
    for c in &r.candidates {
        k0_rejected += c.rejections.iter().filter(|x| x.starts_with("k0 ")).count();
        if let (Some(program), Some(canonical)) = (&c.program, &c.canonical) {
            if v.first_only && !programs.is_empty() {
                break;
            }
            let act = text(c.act);
            let executed = k0(&act, program, world).1;
            programs.insert((act, canonical.clone()), executed);
            trees.insert(tree(&c.derivation));
        }
    }
    let mut outcome = text(r.outcome);
    if v.first_only && !programs.is_empty() && r.outcome != Outcome::Incomplete {
        outcome = "RESOLVED".into();
    }
    json!({
        "outcome": outcome,
        "programs": programs.into_iter().map(|((a, c), x)| json!([a, c, x])).collect::<Vec<_>>(),
        "partial": r.recognition_incomplete,
        "limit": r.limit,
        "candidates": r.candidates.len(),
        "work": r.work,
        "chart": r.chart_entries,
        "k0_rejected": k0_rejected,
        "trees": trees,
    })
}

fn key(e: &Envelope) -> String {
    let words: Vec<String> = e
        .tokens
        .iter()
        .map(|t| e.source.text[t.start..t.end].to_lowercase())
        .collect();
    words.join(" ")
}

fn answer(outcome: &str, programs: Vec<Value>, partial: bool) -> Value {
    json!({"outcome": outcome, "programs": programs, "partial": partial})
}

fn positional(e: &Envelope, world: &(Registry, Store)) -> Value {
    let mut occurrences: Vec<_> = e.occurrences.iter().collect();
    occurrences.sort_by_key(|o| (o.from, o.id.clone()));
    let predicate = occurrences.iter().find_map(|o| o.predicates.first());
    let entities: Vec<_> = occurrences
        .iter()
        .filter_map(|o| o.entities.first())
        .collect();
    let (Some(predicate), true) = (predicate, entities.len() >= 2) else {
        return answer("UNKNOWN_CONSTRUCTION", vec![], false);
    };
    let mut p = format!(
        "(rel {predicate} (owner (ref {})) (property (ref {})))",
        entities[0], entities[1]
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
    let (c, x) = k0(act, &p, world);
    answer("RESOLVED", vec![json!([act, c, x])], false)
}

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
    for c in out.iter_mut().filter(|c| c.family == "passive") {
        match &mut c.template {
            Template::Prop(p) | Template::Property { body: p, .. } => swap(p),
            _ => {}
        }
    }
    out
}

fn lines(path: &str) -> Vec<String> {
    std::fs::read_to_string(path)
        .unwrap()
        .lines()
        .map(str::to_string)
        .collect()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let world = world();
    if args[1] == "gold" {
        let mut out = std::fs::File::create(&args[3]).unwrap();
        for line in lines(&args[2]) {
            let mut g: Value = serde_json::from_str(&line).unwrap();
            let programs: Vec<Value> = g["programs"]
                .as_array()
                .unwrap()
                .iter()
                .map(|p| {
                    let act = p[0].as_str().unwrap();
                    let (c, x) = k0(act, p[1].as_str().unwrap(), &world);
                    json!([act, c, x])
                })
                .collect();
            g["programs"] = Value::Array(programs);
            writeln!(out, "{g}").unwrap();
        }
        return;
    }
    let (cases, dev, bank_path, out_path) = (&args[2], &args[3], &args[4], &args[5]);
    let bank: Vec<Construction> =
        serde_json::from_str(&std::fs::read_to_string(bank_path).unwrap()).unwrap();
    let publish = |b: Vec<Construction>| ConstructionSet::empty().publish(b).unwrap();
    let limits = Limits::default();
    let variant = |name, set, limits, first_only| Variant {
        name,
        set,
        limits,
        first_only,
    };
    let unguarded = bank
        .iter()
        .cloned()
        .map(|mut c| {
            c.guards.clear();
            c
        })
        .collect();
    let uncomposed = bank
        .iter()
        .filter(|c| c.family != "composition")
        .cloned()
        .collect();
    let variants = [
        variant("construction", publish(bank.clone()), limits, false),
        variant(
            "ablation-no-role-maps",
            publish(surface_order(&bank)),
            limits,
            false,
        ),
        variant(
            "ablation-depth-1",
            publish(bank.clone()),
            Limits { depth: 1, ..limits },
            false,
        ),
        variant(
            "ablation-no-composition-family",
            publish(uncomposed),
            limits,
            false,
        ),
        variant(
            "ablation-first-reading-only",
            publish(bank.clone()),
            limits,
            true,
        ),
        variant("ablation-no-guards", publish(unguarded), limits, false),
    ];

    // B0 holds every development case and nothing else.
    let mut dictionary: BTreeMap<String, Value> = BTreeMap::new();
    for split in ["dev-a", "dev-b"] {
        let envelopes = lines(&format!("{dev}/{split}.cases.jsonl"));
        let gold = lines(&format!("{dev}/{split}.gold.jsonl"));
        for (e, g) in envelopes.iter().zip(&gold) {
            let e = Envelope::load(e).unwrap();
            let g: Value = serde_json::from_str(g).unwrap();
            let programs = g["programs"]
                .as_array()
                .unwrap()
                .iter()
                .map(|p| {
                    let act = p[0].as_str().unwrap();
                    let (c, x) = k0(act, p[1].as_str().unwrap(), &world);
                    json!([act, c, x])
                })
                .collect();
            dictionary.insert(
                key(&e),
                answer(g["outcome"].as_str().unwrap(), programs, false),
            );
        }
    }

    let mut out = std::fs::File::create(out_path).unwrap();
    for line in lines(cases) {
        let e = Envelope::load(&line).unwrap();
        let mut methods = serde_json::Map::new();
        for v in &variants {
            methods.insert(v.name.into(), construction(&e, v, &world));
        }
        let miss = answer("UNKNOWN_CONSTRUCTION", vec![], false);
        methods.insert(
            "b0-lookup".into(),
            dictionary.get(&key(&e)).cloned().unwrap_or(miss),
        );
        methods.insert("b1-positional".into(), positional(&e, &world));
        writeln!(out, "{}", json!({"id": e.source.id, "methods": methods})).unwrap();
    }
    eprintln!(
        "constructions={} b0_entries={}",
        bank.len(),
        dictionary.len()
    );
}
