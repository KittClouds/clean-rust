//! Oracle: builds the registry, evidence worlds, trials, gold and transfer cases.
//!
//! This module knows each trial's true predicate. The learner never receives anything from it
//! except the observation sentences, the worlds, and the statuses an oracle world gives.

use crate::checker::{self, Probe};
use crate::learner::{Observation, World, CONTEXT};
use crate::rng::Rng;
use grimoire_construction::envelope::{Anchor, Envelope, Occurrence, Provenance, Source, Token, SCHEMA};
use grimoire_k0::algebra::Status;
use grimoire_k0::canon::sha256_hex;
use grimoire_k0::registry::{Member, Registry};
use grimoire_k0::signature::Signature;
use grimoire_k0::store::{AdmitRequest, Store, TrustedHarness};
use grimoire_k0::types::Type;
use grimoire_k0::validate::{validate_closed, validate_find};
use grimoire_construction::transduce::Environment;
use std::collections::BTreeMap;

pub const PEOPLE: [&str; 8] = ["alice", "bob", "carol", "dana", "erin", "frank", "grace", "heidi"];
pub const COURIERS: usize = 4;
pub const THINGS: [&str; 6] = ["key1", "coin1", "lamp1", "box1", "rope1", "drum1"];
/// Registered predicates: 16 in the role map (in space), then 4 registered but unmapped (out of space).
pub const NINSPACE: usize = 16;
pub const NPRED: usize = 20;
pub const NPAIRS: usize = PEOPLE.len() * THINGS.len();
/// Worlds 0 to 3 serve acquisition, worlds 4 to 7 serve qualification.
pub const NWORLDS: usize = 64;
pub const ACQ: std::ops::Range<usize> = 0..32;
pub const QUAL: std::ops::Range<usize> = 32..64;
/// Unfamiliar lemma pool (contract section 2): trial `i` uses lemma `i % 32`.
pub const LEMMAS: usize = 32;
pub const BUDGET: u64 = 1_000_000;
pub type Table = Vec<Vec<u8>>;

/// Plan of the terminal population (directive counts, GR02 experimental contract section 2).
pub const PLAN: [(&str, usize); 8] = [
    ("identifiable", 96),
    ("indistinguishable-separable", 24),
    ("indistinguishable-never", 24),
    ("insufficient", 32),
    ("out-of-space-exhaust", 16),
    ("out-of-space-mimic", 16),
    ("inconsistent", 24),
    ("resource-limited", 24),
];

pub fn pred_name(i: usize) -> String {
    if i < NINSPACE {
        format!("P{i:02}")
    } else {
        format!("Q{:02}", i - NINSPACE)
    }
}

pub fn pred_key(i: usize) -> String {
    format!("{}@1", pred_name(i))
}

pub fn in_space_keys() -> Vec<String> {
    (0..NINSPACE).map(pred_key).collect()
}

pub fn pair_ids(p: usize) -> (&'static str, &'static str) {
    (PEOPLE[p / THINGS.len()], THINGS[p % THINGS.len()])
}

pub fn registry() -> Registry {
    let mut r = Registry::new();
    for e in PEOPLE.iter().chain(THINGS.iter()) {
        r.declare_entity(e).unwrap();
    }
    r.declare_concept("Courier").unwrap();
    r.declare_concept("Key").unwrap();
    let couriers = PEOPLE[..COURIERS].iter().map(|e| Member::Entity(e.to_string())).collect();
    r.declare_domain(CONTEXT, "Couriers", Type::Entity, true, couriers).unwrap();
    let keys = THINGS.iter().map(|e| Member::Entity(e.to_string())).collect();
    r.declare_domain(CONTEXT, "Keys", Type::Entity, true, keys).unwrap();
    for i in 0..NPRED {
        let roles = vec![("owner".to_string(), Type::Entity), ("property".to_string(), Type::Entity)];
        r.declare_predicate(Signature::new(&pred_name(i), 1, roles).unwrap()).unwrap();
    }
    r.publish().unwrap();
    r
}

/// The environment shared by every trial: the in-space role map and the concept domains.
pub fn environment(reg: &Registry, construction_generation: &str) -> Environment {
    let roles: BTreeMap<String, (String, String)> = in_space_keys()
        .into_iter()
        .map(|k| (k, ("owner".to_string(), "property".to_string())))
        .collect();
    Environment {
        context: CONTEXT.into(),
        k0_generation: reg.latest(),
        construction_generation: construction_generation.into(),
        concept_domains: BTreeMap::from([
            ("Courier".to_string(), "Couriers".to_string()),
            ("Key".to_string(), "Keys".to_string()),
        ]),
        roles,
        who_domain: Some("Couriers".into()),
    }
}

fn code(rng: &mut Rng) -> u8 {
    match rng.below(100) {
        0..=29 => 1,
        30..=49 => 2,
        50..=54 => 3,
        _ => 0,
    }
}

fn other_code(c: u8, rng: &mut Rng) -> u8 {
    loop {
        let d = code(rng);
        if d != c {
            return d;
        }
    }
}

fn random_table(rng: &mut Rng) -> Table {
    (0..NPRED).map(|_| (0..NPAIRS).map(|_| code(rng)).collect()).collect()
}

/// Admits one world's evidence through the kernel's trusted path. Oracle-only.
pub fn build_world(reg: &Registry, table: &Table) -> World {
    let mut store = Store::default();
    let harness = TrustedHarness::acquire("gr02-oracle");
    let mut n = 0usize;
    for (p, row) in table.iter().enumerate() {
        for (q, c) in row.iter().enumerate() {
            let polarities: &[bool] = match *c {
                1 => &[true],
                2 => &[false],
                3 => &[true, false],
                _ => &[],
            };
            for &positive in polarities {
                let atom = checker::atom(&pred_key(p), q);
                let receipt = format!("r{n}");
                n += 1;
                store
                    .admit(
                        &harness,
                        reg,
                        &AdmitRequest {
                            context: CONTEXT,
                            receipt: &receipt,
                            positive,
                            atom: &atom,
                            generation: 1,
                            source: "owner:gr02oracle",
                        },
                    )
                    .unwrap();
            }
        }
    }
    World { store }
}

fn build(reg: &Registry, tables: &[Table]) -> Vec<World> {
    tables.iter().map(|t| build_world(reg, t)).collect()
}

/// One token of a sentence. `Lex` carries the lemma used for matching and the surface word.
pub enum Tok<'a> {
    Ent(&'a str),
    Pred(&'a str, &'a str),
    Lex(&'a str, &'a str),
    Noun(&'a str, &'a str),
}

fn capitalise(s: &str) -> String {
    let mut c = s.chars();
    match c.next() {
        Some(f) => f.to_uppercase().collect::<String>() + c.as_str(),
        None => String::new(),
    }
}

/// Builds a GR-01 envelope. Predicate occurrences carry no candidates: the learner supplies them.
pub fn envelope(id: &str, toks: &[Tok], regime: &str) -> Envelope {
    let mut words = Vec::new();
    let mut tokens = Vec::new();
    let mut occurrences = Vec::new();
    let mut at = 0usize;
    for (i, t) in toks.iter().enumerate() {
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
            provenance: "synthetic:gr02".into(),
        };
        let word = match *t {
            Tok::Ent(e) => {
                o.category = Some("entity".into());
                o.entities = vec![e.into()];
                capitalise(e)
            }
            Tok::Pred(lemma, form) => {
                o.category = Some("predicate".into());
                o.anchor = Some(Anchor { lemma: lemma.into(), form: Some(form.into()), class: None });
                lemma.to_string()
            }
            Tok::Lex(lemma, word) => {
                o.anchor = Some(Anchor { lemma: lemma.into(), form: None, class: None });
                word.to_string()
            }
            Tok::Noun(concept, word) => {
                o.category = Some("concept".into());
                o.concepts = vec![concept.into()];
                word.to_string()
            }
        };
        tokens.push(Token { i, start: at, end: at + word.len() });
        at += word.len() + 1;
        words.push(word);
        occurrences.push(o);
    }
    let text = words.join(" ");
    Envelope {
        schema: SCHEMA.into(),
        source: Source { id: id.into(), sha256: sha256_hex(text.as_bytes()), text },
        tokens,
        occurrences,
        completeness: "complete".into(),
        provenance: Provenance { regime: regime.into(), producer: "gr02-oracle".into(), version: 1 },
    }
}

fn flipped(s: &Status) -> Status {
    if s == &Status::SUPPORTED {
        Status::REFUTED
    } else if s == &Status::REFUTED {
        Status::SUPPORTED
    } else if s == &Status::BOTH {
        Status::UNKNOWN
    } else {
        Status::SUPPORTED
    }
}

/// An observation of the sentence "Subject <lemma> Object ." under the oracle's truth.
fn observe(reg: &Registry, worlds: &[World], truth: &str, lemma: &str, id: String, probe: Probe, flip: bool) -> Observation {
    let (s, o) = pair_ids(probe.pair);
    let env = envelope(&id, &[Tok::Ent(s), Tok::Pred(lemma, "finite"), Tok::Ent(o), Tok::Lex(".", ".")], "R0");
    let mut status = checker::status(reg, &worlds[probe.world], truth, probe.pair);
    if flip {
        status = flipped(&status);
    }
    Observation { id, envelope: env, world: probe.world, status }
}

fn used_pairs(probes: &[(Probe, bool)]) -> Vec<usize> {
    probes.iter().map(|(p, _)| p.pair).collect()
}

/// Qualification probes: worlds 4 to 7, pairs not used by acquisition, and both SUPPORTED and
/// REFUTED present among the truth's statuses (publication contract section 1).
fn qualification(reg: &Registry, worlds: &[World], truth: &str, rng: &mut Rng, avoid: &[usize], size: usize) -> Vec<Probe> {
    for _ in 0..500 {
        let probes: Vec<Probe> = (0..size).map(|_| checker::random_probe(rng, QUAL, avoid)).collect();
        let statuses: Vec<Status> = probes
            .iter()
            .map(|p| checker::status(reg, &worlds[p.world], truth, p.pair))
            .collect();
        if statuses.contains(&Status::SUPPORTED) && statuses.contains(&Status::REFUTED) {
            return probes;
        }
    }
    panic!("no qualification set with both SUPPORTED and REFUTED");
}

/// Expected programs and gold for one trial. Never given to the learner.
#[derive(Clone, Debug)]
pub struct Gold {
    pub stratum: &'static str,
    pub truth: String,
    pub in_space: bool,
    pub outcome: &'static str,
    pub survivor: Option<String>,
    pub mimic_of: Option<String>,
    pub mimic_differing_pairs: Option<usize>,
    pub qual_size: usize,
}

#[derive(Clone)]
pub struct Transfer {
    pub kind: &'static str,
    pub envelope: Envelope,
    pub act: &'static str,
    pub canonical: String,
}

pub struct Trial {
    pub id: String,
    pub lemma: String,
    pub budget: u64,
    pub worlds: Vec<World>,
    pub acquisition: Vec<Observation>,
    pub qualification: Vec<Observation>,
    pub transfer: Vec<Transfer>,
    pub gold: Gold,
}

fn canonical(reg: &Registry, act: &str, text: &str) -> String {
    let snap = reg.snapshot(reg.latest()).unwrap();
    if act == "FIND" {
        validate_find(text, snap, CONTEXT).unwrap().canonical().to_string()
    } else {
        validate_closed(text, snap, CONTEXT).unwrap().canonical().to_string()
    }
}

/// Five transfer sentences with the learned predicate, over a pair unseen in acquisition.
fn transfer_cases(reg: &Registry, rng: &mut Rng, id: &str, lemma: &str, truth: &str, avoid: &[usize]) -> Vec<Transfer> {
    let p = checker::random_probe(rng, 0..1, avoid).pair;
    let (s, o) = pair_ids(p);
    let rel = format!("(rel {truth} (owner (ref {s})) (property (ref {o})))");
    let specs: Vec<(&'static str, Vec<Tok>, &'static str, String)> = vec![
        (
            "passive",
            vec![Tok::Ent(o), Tok::Lex("be", "is"), Tok::Pred(lemma, "participle"), Tok::Lex("by", "by"), Tok::Ent(s), Tok::Lex(".", ".")],
            "ASSERT_PROPOSAL",
            rel.clone(),
        ),
        (
            "negation",
            vec![Tok::Ent(s), Tok::Lex("do", "does"), Tok::Lex("not", "not"), Tok::Pred(lemma, "base"), Tok::Ent(o), Tok::Lex(".", ".")],
            "ASSERT_PROPOSAL",
            format!("(not {rel})"),
        ),
        (
            "quantifier",
            vec![
                Tok::Lex("every", "every"),
                Tok::Noun("Courier", "courier"),
                Tok::Pred(lemma, "finite"),
                Tok::Lex("a", "a"),
                Tok::Noun("Key", "key"),
                Tok::Lex(".", "."),
            ],
            "ASSERT_PROPOSAL",
            format!("(forall $c Couriers (exists $k Keys (rel {truth} (owner $c) (property $k))))"),
        ),
        (
            "ask",
            vec![Tok::Lex("do", "does"), Tok::Ent(s), Tok::Pred(lemma, "base"), Tok::Ent(o), Tok::Lex("?", "?")],
            "ASK",
            rel.clone(),
        ),
        (
            "find",
            vec![Tok::Lex("who", "who"), Tok::Pred(lemma, "finite"), Tok::Ent(o), Tok::Lex("?", "?")],
            "FIND",
            format!("(find $q Couriers (rel {truth} (owner $q) (property (ref {o}))))"),
        ),
    ];
    specs
        .into_iter()
        .map(|(kind, toks, act, text)| Transfer {
            kind,
            envelope: envelope(&format!("{id}-x-{kind}"), &toks, "R0"),
            act,
            canonical: canonical(reg, act, &text),
        })
        .collect()
}

struct Assembly<'a> {
    id: &'a str,
    lemma: &'a str,
    worlds: Vec<World>,
    truth: String,
    acq: Vec<(Probe, bool)>,
    qual: Vec<Probe>,
    gold: Gold,
    budget: u64,
    transfer: bool,
}

fn assemble(reg: &Registry, rng: &mut Rng, a: Assembly) -> Trial {
    let acquisition = a
        .acq
        .iter()
        .enumerate()
        .map(|(i, (p, flip))| observe(reg, &a.worlds, &a.truth, a.lemma, format!("{}-a{i:02}", a.id), *p, *flip))
        .collect();
    let qualification = a
        .qual
        .iter()
        .enumerate()
        .map(|(i, p)| observe(reg, &a.worlds, &a.truth, a.lemma, format!("{}-q{i:02}", a.id), *p, false))
        .collect();
    let transfer = if a.transfer {
        transfer_cases(reg, rng, a.id, a.lemma, &a.truth, &used_pairs(&a.acq))
    } else {
        Vec::new()
    };
    Trial {
        id: a.id.into(),
        lemma: a.lemma.into(),
        budget: a.budget,
        worlds: a.worlds,
        acquisition,
        qualification,
        transfer,
        gold: a.gold,
    }
}

struct Base {
    worlds: Vec<World>,
    truth: String,
    probes: Vec<Probe>,
}

/// An identifiable target: a random sequence (at most 8 probes, acquisition worlds) that the
/// independent checker shows leaves exactly the target, then 0 to 2 redundant probes.
fn identifiable_base(reg: &Registry, rng: &mut Rng) -> Base {
    let candidates = in_space_keys();
    loop {
        let truth = pred_key(rng.below(NINSPACE));
        let tables: Vec<Table> = (0..NWORLDS).map(|_| random_table(rng)).collect();
        let worlds = build(reg, &tables);
        let goal = |a: &[String]| a.len() == 1 && a[0] == truth;
        if let Some(mut probes) = checker::find_sequence(reg, &worlds, &truth, &candidates, rng, 8, ACQ, None, &goal) {
            for _ in 0..rng.below(3) {
                probes.push(checker::random_probe(rng, ACQ, &[]));
            }
            return Base { worlds, truth: truth.clone(), probes };
        }
    }
}

fn identifiable(reg: &Registry, rng: &mut Rng, id: &str, lemma: &str, budget: u64, stratum: &'static str, outcome: &'static str) -> Trial {
    let b = identifiable_base(reg, rng);
    let acq: Vec<(Probe, bool)> = b.probes.iter().map(|p| (*p, false)).collect();
    let qual = if outcome == "IDENTIFIED" {
        qualification(reg, &b.worlds, &b.truth, rng, &used_pairs(&acq), 4)
    } else {
        Vec::new()
    };
    let gold = Gold {
        stratum,
        truth: b.truth.clone(),
        in_space: true,
        outcome,
        survivor: (outcome == "IDENTIFIED").then(|| b.truth.clone()),
        mimic_of: None,
        mimic_differing_pairs: None,
        qual_size: qual.len(),
    };
    let transfer = outcome == "IDENTIFIED" && budget == BUDGET;
    assemble(reg, rng, Assembly { id, lemma, worlds: b.worlds, truth: b.truth, acq, qual, gold, budget, transfer })
}

fn indistinguishable(reg: &Registry, rng: &mut Rng, id: &str, lemma: &str, separable: bool) -> Trial {
    let candidates = in_space_keys();
    loop {
        let k = rng.below(NINSPACE);
        let mut j = rng.below(NINSPACE);
        while j == k {
            j = rng.below(NINSPACE);
        }
        let mut tables: Vec<Table> = (0..NWORLDS).map(|_| random_table(rng)).collect();
        for t in tables.iter_mut() {
            let row = t[k].clone();
            t[j] = row;
        }
        let sep = rng.below(NPAIRS);
        if separable {
            let c = tables[0][k][sep];
            tables[0][j][sep] = other_code(c, rng);
        }
        let worlds = build(reg, &tables);
        let truth = pred_key(k);
        let twin = pred_key(j);
        let mut pair_set = vec![truth.clone(), twin.clone()];
        pair_set.sort();
        let goal_sep = |a: &[String]| a.len() == 1 && a[0] == truth;
        let goal_never = |a: &[String]| a == pair_set.as_slice();
        let forced = separable.then_some(Probe { world: 0, pair: sep });
        let goal: &dyn Fn(&[String]) -> bool = if separable { &goal_sep } else { &goal_never };
        if let Some(probes) = checker::find_sequence(reg, &worlds, &truth, &candidates, rng, 8, ACQ, forced, goal) {
            let acq: Vec<(Probe, bool)> = probes.iter().map(|p| (*p, false)).collect();
            let (stratum, outcome) = if separable {
                ("indistinguishable-separable", "IDENTIFIED")
            } else {
                ("indistinguishable-never", "UNDERDETERMINED")
            };
            let qual = if separable {
                qualification(reg, &worlds, &truth, rng, &used_pairs(&acq), 4)
            } else {
                Vec::new()
            };
            let gold = Gold {
                stratum,
                truth: truth.clone(),
                in_space: true,
                outcome,
                survivor: separable.then(|| truth.clone()),
                mimic_of: None,
                mimic_differing_pairs: None,
                qual_size: qual.len(),
            };
            return assemble(reg, rng, Assembly { id, lemma, worlds, truth, acq, qual, gold, budget: BUDGET, transfer: separable });
        }
    }
}

fn insufficient(reg: &Registry, rng: &mut Rng, id: &str, lemma: &str) -> Trial {
    let candidates = in_space_keys();
    loop {
        let truth = pred_key(rng.below(NINSPACE));
        let tables: Vec<Table> = (0..NWORLDS).map(|_| random_table(rng)).collect();
        let worlds = build(reg, &tables);
        let goal = |a: &[String]| a.len() > 1 && a.contains(&truth);
        if let Some(probes) = checker::find_sequence(reg, &worlds, &truth, &candidates, rng, 2, ACQ, None, &goal) {
            let acq: Vec<(Probe, bool)> = probes.iter().map(|p| (*p, false)).collect();
            let gold = Gold {
                stratum: "insufficient",
                truth: truth.clone(),
                in_space: true,
                outcome: "UNDERDETERMINED",
                survivor: None,
                mimic_of: None,
                mimic_differing_pairs: None,
                qual_size: 0,
            };
            return assemble(reg, rng, Assembly { id, lemma, worlds, truth, acq, qual: Vec::new(), gold, budget: BUDGET, transfer: false });
        }
    }
}

fn exhaust(reg: &Registry, rng: &mut Rng, id: &str, lemma: &str) -> Trial {
    let candidates = in_space_keys();
    loop {
        let truth = pred_key(NINSPACE + rng.below(NPRED - NINSPACE));
        let tables: Vec<Table> = (0..NWORLDS).map(|_| random_table(rng)).collect();
        let worlds = build(reg, &tables);
        let goal = |a: &[String]| a.is_empty();
        if let Some(probes) = checker::find_sequence(reg, &worlds, &truth, &candidates, rng, 8, ACQ, None, &goal) {
            let acq: Vec<(Probe, bool)> = probes.iter().map(|p| (*p, false)).collect();
            let gold = Gold {
                stratum: "out-of-space-exhaust",
                truth: truth.clone(),
                in_space: false,
                outcome: "HYPOTHESIS_SPACE_EXHAUSTED",
                survivor: None,
                mimic_of: None,
                mimic_differing_pairs: None,
                qual_size: 0,
            };
            return assemble(reg, rng, Assembly { id, lemma, worlds, truth, acq, qual: Vec::new(), gold, budget: BUDGET, transfer: false });
        }
    }
}

/// An out-of-space meaning that copies an in-space predicate on every acquisition world, and
/// differs from it on some pairs in qualification worlds.
fn mimic(reg: &Registry, rng: &mut Rng, id: &str, lemma: &str, size: usize, high: bool) -> Trial {
    let candidates = in_space_keys();
    loop {
        let m = rng.below(NINSPACE);
        let q = NINSPACE + rng.below(NPRED - NINSPACE);
        let truth = pred_key(q);
        let mut tables: Vec<Table> = (0..NWORLDS).map(|_| random_table(rng)).collect();
        for w in ACQ {
            let row = tables[w][m].clone();
            tables[w][q] = row;
        }
        let count = if high { 16 } else { 2 };
        let mut order: Vec<usize> = (0..NPAIRS).collect();
        rng.shuffle(&mut order);
        let differing: Vec<usize> = order[..count].to_vec();
        for w in QUAL {
            let row = tables[w][m].clone();
            tables[w][q] = row;
            for &p in &differing {
                let c = tables[w][m][p];
                tables[w][q][p] = other_code(c, rng);
            }
        }
        let worlds = build(reg, &tables);
        let goal = |a: &[String]| a.len() == 1 && a[0] == pred_key(m);
        if let Some(probes) = checker::find_sequence(reg, &worlds, &truth, &candidates, rng, 8, ACQ, None, &goal) {
            let acq: Vec<(Probe, bool)> = probes.iter().map(|p| (*p, false)).collect();
            let qual = qualification(reg, &worlds, &truth, rng, &used_pairs(&acq), size);
            let gold = Gold {
                stratum: "out-of-space-mimic",
                truth: truth.clone(),
                in_space: false,
                outcome: "HYPOTHESIS_SPACE_EXHAUSTED",
                survivor: None,
                mimic_of: Some(pred_key(m)),
                mimic_differing_pairs: Some(count),
                qual_size: qual.len(),
            };
            return assemble(reg, rng, Assembly { id, lemma, worlds, truth, acq, qual, gold, budget: BUDGET, transfer: false });
        }
    }
}

fn inconsistent(reg: &Registry, rng: &mut Rng, id: &str, lemma: &str) -> Trial {
    let b = identifiable_base(reg, rng);
    let mut acq: Vec<(Probe, bool)> = b.probes.iter().map(|p| (*p, false)).collect();
    let i = rng.below(acq.len());
    let dup = acq[i].0;
    acq.insert(i + 1, (dup, true));
    let gold = Gold {
        stratum: "inconsistent",
        truth: b.truth.clone(),
        in_space: true,
        outcome: "INCONSISTENT_OBSERVATIONS",
        survivor: None,
        mimic_of: None,
        mimic_differing_pairs: None,
        qual_size: 0,
    };
    assemble(reg, rng, Assembly { id, lemma, worlds: b.worlds, truth: b.truth, acq, qual: Vec::new(), gold, budget: BUDGET, transfer: false })
}

fn resource_limited(reg: &Registry, rng: &mut Rng, id: &str, lemma: &str) -> Trial {
    let b = identifiable_base(reg, rng);
    let acq: Vec<(Probe, bool)> = b.probes.iter().map(|p| (*p, false)).collect();
    let gold = Gold {
        stratum: "resource-limited",
        truth: b.truth.clone(),
        in_space: true,
        outcome: "INCOMPLETE",
        survivor: None,
        mimic_of: None,
        mimic_differing_pairs: None,
        qual_size: 0,
    };
    // Budget zero: every atomic evaluation is incomplete, so acquisition cannot eliminate anything.
    assemble(reg, rng, Assembly { id, lemma, worlds: b.worlds, truth: b.truth, acq, qual: Vec::new(), gold, budget: 0, transfer: false })
}

/// The full population for one seed. Each stratum follows the plan above.
pub fn population(reg: &Registry, seed: u64) -> Vec<Trial> {
    let mut rng = Rng::new(seed);
    let mut out = Vec::new();
    let mut index = 0usize;
    for (stratum, n) in PLAN {
        for k in 0..n {
            let id = format!("T{index:03}");
            let lemma = format!("wug{:02}", index % LEMMAS);
            let trial = match stratum {
                "identifiable" => identifiable(reg, &mut rng, &id, &lemma, BUDGET, stratum, "IDENTIFIED"),
                "indistinguishable-separable" => indistinguishable(reg, &mut rng, &id, &lemma, true),
                "indistinguishable-never" => indistinguishable(reg, &mut rng, &id, &lemma, false),
                "insufficient" => insufficient(reg, &mut rng, &id, &lemma),
                "out-of-space-exhaust" => exhaust(reg, &mut rng, &id, &lemma),
                "out-of-space-mimic" => {
                    let size = [4, 8, 16][k % 3];
                    mimic(reg, &mut rng, &id, &lemma, size, k % 2 == 0)
                }
                "inconsistent" => inconsistent(reg, &mut rng, &id, &lemma),
                "resource-limited" => resource_limited(reg, &mut rng, &id, &lemma),
                other => panic!("unknown stratum {other}"),
            };
            out.push(trial);
            index += 1;
        }
    }
    out
}
