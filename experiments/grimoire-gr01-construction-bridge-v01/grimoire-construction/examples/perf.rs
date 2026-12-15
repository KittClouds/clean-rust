//! A6 resource characterization of the frozen transducer. Measurement only.
//!
//! usage: perf CASES REGISTRY

use grimoire_construction::envelope::Envelope;
use grimoire_construction::registry::ConstructionSet;
use grimoire_construction::transduce::{transduce, Act, Environment, Limits, Outcome};
use grimoire_k0::registry::{Member, Registry};
use grimoire_k0::signature::Signature;
use grimoire_k0::types::Type;
use grimoire_k0::validate::{validate_closed, validate_find};
use std::collections::BTreeMap;
use std::hint::black_box;
use std::time::Instant;

const DOMAINS: &[(&str, &str, &str)] = &[
    ("Courier", "Couriers", "alice bob carol dana"),
    ("Guard", "Guards", "erin frank grace"),
    ("Clerk", "Clerks", "heidi ivan judy"),
    ("Key", "Keys", "key1 coin1 lamp1"),
    ("Box", "Boxes", "box1 rope1 drum1"),
    ("Map", "Maps", "map1 bell1 flag1"),
];

fn world() -> Registry {
    let mut r = Registry::new();
    r.declare_entity("agent7").unwrap();
    r.declare_entity("ring1").unwrap();
    for (concept, domain, names) in DOMAINS {
        for e in names.split(' ') {
            r.declare_entity(e).unwrap();
        }
        r.declare_concept(concept).unwrap();
        let m = names.split(' ').map(|e| Member::Entity(e.into())).collect();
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
    r
}

fn row(name: &str, mut samples: Vec<f64>) {
    samples.sort_by(f64::total_cmp);
    let q = |p: f64| samples[((samples.len() - 1) as f64 * p) as usize];
    let p99 = if samples.len() >= 1000 {
        format!("{:.0}", q(0.99))
    } else {
        "-".into()
    };
    println!(
        "{name}\t{}\t{:.0}\t{:.0}\t{p99}\t{:.0}",
        samples.len(),
        q(0.5),
        q(0.95),
        samples[samples.len() - 1]
    );
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let cases = std::fs::read_to_string(&args[1]).unwrap();
    let bank = std::fs::read_to_string(&args[2]).unwrap();
    let reg = world();
    let snap = reg.snapshot(1).unwrap();
    println!("stage_ns_unless_named\tsamples\tp50\tp95\tp99\tmax");
    let time = |f: &mut dyn FnMut()| {
        let t = Instant::now();
        f();
        t.elapsed().as_nanos() as f64
    };
    row(
        "registry_load_and_publish",
        (0..1000)
            .map(|_| time(&mut || drop(black_box(ConstructionSet::from_json(&bank).unwrap()))))
            .collect(),
    );
    let set = ConstructionSet::from_json(&bank).unwrap();
    let pair = |a: &str, b: &str| (a.to_string(), b.to_string());
    let env = Environment {
        context: "w".into(),
        k0_generation: 1,
        construction_generation: set.generation().into(),
        concept_domains: DOMAINS.iter().map(|(c, d, _)| pair(c, d)).collect(),
        roles: BTreeMap::from([("OWNS@1".to_string(), pair("owner", "property"))]),
        who_domain: Some("Couriers".into()),
    };

    let (mut decode, mut complete, mut limited, mut validate) = (vec![], vec![], vec![], vec![]);
    let (mut work, mut chart, mut candidates) = (vec![], vec![], vec![]);
    for round in 0..4 {
        for line in cases.lines() {
            let t = Instant::now();
            let e = Envelope::load(line).unwrap();
            let decoded = t.elapsed().as_nanos() as f64;
            let t = Instant::now();
            let r = transduce(&e, &set, snap, &env, Limits::default()).unwrap();
            let spent = t.elapsed().as_nanos() as f64;
            // Round 0 warms up and is discarded.
            if round == 0 {
                continue;
            }
            decode.push(decoded);
            if r.outcome == Outcome::Incomplete {
                limited.push(spent);
            } else {
                complete.push(spent);
            }
            work.push(r.work as f64);
            chart.push(r.chart_entries as f64);
            candidates.push(r.candidates.len() as f64);
            for c in &r.candidates {
                let Some(p) = &c.program else { continue };
                validate.push(time(&mut || {
                    if c.act == Act::Find {
                        black_box(validate_find(p, snap, "w").is_ok());
                    } else {
                        black_box(validate_closed(p, snap, "w").is_ok());
                    }
                }));
            }
        }
    }
    row("envelope_decode_and_check", decode);
    row("transduce_search_completed", complete);
    row("transduce_search_limit_hit", limited);
    row("k0_validation_per_program", validate);
    row("search_work_count", work);
    row("chart_entries_count", chart);
    row("candidates_count", candidates);
    println!(
        "#constructions\t{}\tregistry_bytes\t{}",
        set.len(),
        bank.len()
    );
}
