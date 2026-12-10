//! Oracle: the registry, the hidden families, evidence worlds, trials, held-out cases and gold.
//!
//! Only this module and the checker know a trial's truth. The learner receives observations and
//! read-only stores.

use crate::learner::{Observation, Payload, CONTEXT, K0_STEPS};
use crate::rng::Rng;
use grimoire_construction::envelope::{Anchor, Envelope, Occurrence, Provenance, Source, Token, SCHEMA};
use grimoire_construction::semantic::RoleMap;
use grimoire_construction::transduce::{Act, Environment};
use grimoire_k0::algebra::Status;
use grimoire_k0::canon::sha256_hex;
use grimoire_k0::eval::{ask, Completion};
use grimoire_k0::registry::{Member, Registry};
use grimoire_k0::signature::Signature;
use grimoire_k0::store::{AdmitRequest, Store, TrustedHarness};
use grimoire_k0::types::Type;
use grimoire_k0::validate::{validate_closed, validate_find};
use std::collections::BTreeMap;

pub const ACQUISITION_PEOPLE: [&str; 8] = ["alice", "bob", "carol", "dana", "erin", "frank", "grace", "heidi"];
pub const HELD_OUT_PEOPLE: [&str; 6] = ["ivan", "judy", "karl", "lara", "mona", "nick"];
/// Used only by the segmentation variants.
const EXTRA: [&str; 3] = ["new_york", "york", "will_x"];
const COURIERS: [&str; 3] = ["ivan", "judy", "karl"];
const KEYS: [&str; 2] = ["lara", "mona"];
pub const NINSPACE: usize = 16;
const NPRED: usize = 20;
pub const ROLE_FIRST: &str = "agent";
pub const ROLE_SECOND: &str = "patient";
const ACQUISITION_WORLDS: usize = 6;
const QUALIFICATION_WORLDS: usize = 4;

const WORDS: [&str; 24] = [
    "tek", "zun", "mav", "rilo", "pim", "sorp", "dak", "vel", "quon", "bix", "nur", "fep", "gan", "hol", "jit", "wex",
    "lum", "crid", "osh", "teb", "yal", "ruf", "mip", "zeg",
];
/// Never a family anchor: used to build near-misses.
const FOREIGN: [&str; 4] = ["blorp", "snee", "quib", "drel"];

pub const DEVELOPMENT_FAMILIES: [&str; 7] = ["F01", "F02", "F03", "F04", "F06", "F10", "F13"];
pub const HELD_OUT_FAMILIES: [&str; 7] = ["F05", "F07", "F08", "F09", "F11", "F12", "F14"];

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

pub fn registry() -> Registry {
    let mut r = Registry::new();
    for e in ACQUISITION_PEOPLE.iter().chain(HELD_OUT_PEOPLE.iter()).chain(EXTRA.iter()) {
        r.declare_entity(e).unwrap();
    }
    r.declare_concept("Courier").unwrap();
    r.declare_concept("Key").unwrap();
    let members = |names: &[&str]| names.iter().map(|e| Member::Entity(e.to_string())).collect();
    r.declare_domain(CONTEXT, "Couriers", Type::Entity, true, members(&COURIERS)).unwrap();
    r.declare_domain(CONTEXT, "Keys", Type::Entity, true, members(&KEYS)).unwrap();
    for i in 0..NPRED {
        let roles = vec![(ROLE_FIRST.to_string(), Type::Entity), (ROLE_SECOND.to_string(), Type::Entity)];
        r.declare_predicate(Signature::new(&pred_name(i), 1, roles).unwrap()).unwrap();
    }
    r.publish().unwrap();
    r
}

pub fn role_map(keys: &[String]) -> RoleMap {
    keys.iter().map(|k| (k.clone(), (ROLE_FIRST.to_string(), ROLE_SECOND.to_string()))).collect()
}

pub fn environment(reg: &Registry, construction_generation: &str, in_space: &[String]) -> Environment {
    Environment {
        context: CONTEXT.into(),
        k0_generation: reg.latest(),
        construction_generation: construction_generation.into(),
        concept_domains: BTreeMap::from([
            ("Courier".to_string(), "Couriers".to_string()),
            ("Key".to_string(), "Keys".to_string()),
        ]),
        roles: role_map(in_space),
        who_domain: Some("Couriers".into()),
    }
}

/// The true meaning of a family, over the pattern's variables.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Meaning {
    Atom(String, usize, usize),
    Not(Box<Meaning>),
    And(Box<Meaning>, Box<Meaning>),
    Or(Box<Meaning>, Box<Meaning>),
}

impl Meaning {
    pub fn text(&self, term: &dyn Fn(usize) -> String) -> String {
        match self {
            Meaning::Atom(p, a, b) => {
                format!("(rel {p} ({ROLE_FIRST} {}) ({ROLE_SECOND} {}))", term(*a), term(*b))
            }
            Meaning::Not(q) => format!("(not {})", q.text(term)),
            Meaning::And(a, b) => format!("(and {} {})", a.text(term), b.text(term)),
            Meaning::Or(a, b) => format!("(or {} {})", a.text(term), b.text(term)),
        }
    }

    pub fn atoms(&self, out: &mut Vec<(String, usize, usize)>) {
        match self {
            Meaning::Atom(p, a, b) => out.push((p.clone(), *a, *b)),
            Meaning::Not(q) => q.atoms(out),
            Meaning::And(a, b) | Meaning::Or(a, b) => {
                a.atoms(out);
                b.atoms(out);
            }
        }
    }
}

/// One element of a family's surface pattern.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Piece {
    Var(usize),
    /// Lemma and surface word.
    Word(String, String),
}

fn function_word(lemma: &str) -> Piece {
    let surface = if lemma == "be" { "is" } else { lemma };
    Piece::Word(lemma.into(), surface.into())
}

#[derive(Debug, Clone)]
pub enum Word {
    Ent(String),
    Lex(String, String),
    Noun(String, String),
    /// Two tokens: one entity over both, or a lexical word followed by a shorter entity.
    Split { whole: String, first: String, second: String },
    /// A word that is both an anchor and an entity name.
    Dual(String, String, String),
    /// A participant with several candidate referents.
    Ambiguous(Vec<String>),
}

fn capitalise(s: &str) -> String {
    let mut c = s.chars();
    match c.next() {
        Some(f) => f.to_uppercase().collect::<String>() + c.as_str(),
        None => String::new(),
    }
}

fn occurrence(id: String, from: usize, to: usize) -> Occurrence {
    Occurrence {
        id,
        from,
        to,
        anchor: None,
        category: None,
        entities: vec![],
        concepts: vec![],
        predicates: vec![],
        literals: vec![],
        provenance: "synthetic:gr03".into(),
    }
}

pub fn sentence(id: &str, words: &[Word]) -> Envelope {
    let mut surface = Vec::new();
    let mut tokens: Vec<Token> = Vec::new();
    let mut occurrences = Vec::new();
    let mut at = 0usize;
    let push = |text: String, tokens: &mut Vec<Token>, surface: &mut Vec<String>, at: &mut usize| {
        let i = tokens.len();
        tokens.push(Token { i, start: *at, end: *at + text.len() });
        *at += text.len() + 1;
        surface.push(text);
        i
    };
    let lexical = |o: &mut Occurrence, lemma: &str| {
        o.anchor = Some(Anchor { lemma: lemma.into(), form: None, class: None });
    };
    let entity = |o: &mut Occurrence, names: Vec<String>| {
        o.category = Some("entity".into());
        o.entities = names;
    };
    for w in words {
        let next = format!("o{:03}", occurrences.len());
        match w {
            Word::Ent(e) => {
                let i = push(capitalise(e), &mut tokens, &mut surface, &mut at);
                let mut o = occurrence(next, i, i + 1);
                entity(&mut o, vec![e.clone()]);
                occurrences.push(o);
            }
            Word::Ambiguous(names) => {
                let i = push(capitalise(&names[0]), &mut tokens, &mut surface, &mut at);
                let mut o = occurrence(next, i, i + 1);
                entity(&mut o, names.clone());
                occurrences.push(o);
            }
            Word::Lex(lemma, word) => {
                let i = push(word.clone(), &mut tokens, &mut surface, &mut at);
                let mut o = occurrence(next, i, i + 1);
                lexical(&mut o, lemma);
                occurrences.push(o);
            }
            Word::Noun(concept, word) => {
                let i = push(word.clone(), &mut tokens, &mut surface, &mut at);
                let mut o = occurrence(next, i, i + 1);
                o.category = Some("concept".into());
                o.concepts = vec![concept.clone()];
                occurrences.push(o);
            }
            Word::Dual(lemma, word, name) => {
                let i = push(word.clone(), &mut tokens, &mut surface, &mut at);
                let mut o = occurrence(next, i, i + 1);
                lexical(&mut o, lemma);
                occurrences.push(o);
                let mut e = occurrence(format!("o{:03}", occurrences.len()), i, i + 1);
                entity(&mut e, vec![name.clone()]);
                occurrences.push(e);
            }
            Word::Split { whole, first, second } => {
                let i = push(capitalise(first), &mut tokens, &mut surface, &mut at);
                let j = push(capitalise(second), &mut tokens, &mut surface, &mut at);
                let mut o = occurrence(next, i, j + 1);
                entity(&mut o, vec![whole.clone()]);
                occurrences.push(o);
                let mut a = occurrence(format!("o{:03}", occurrences.len()), i, i + 1);
                lexical(&mut a, first);
                occurrences.push(a);
                let mut b = occurrence(format!("o{:03}", occurrences.len()), j, j + 1);
                entity(&mut b, vec![second.clone()]);
                occurrences.push(b);
            }
        }
    }
    let text = surface.join(" ");
    Envelope {
        schema: SCHEMA.into(),
        source: Source { id: id.into(), sha256: sha256_hex(text.as_bytes()), text },
        tokens,
        occurrences,
        completeness: "complete".into(),
        provenance: Provenance { regime: "synthetic".into(), producer: "gr03-oracle".into(), version: 1 },
    }
}

fn lex(w: &str) -> Word {
    let surface = match w {
        "do" => "does",
        "be" => "is",
        other => other,
    };
    Word::Lex(w.into(), surface.into())
}

/// The words of a pattern with a phrase for each variable.
fn realise(pieces: &[Piece], phrase: &dyn Fn(usize) -> Vec<Word>) -> Vec<Word> {
    pieces
        .iter()
        .flat_map(|p| match p {
            Piece::Var(v) => phrase(*v),
            Piece::Word(lemma, word) => vec![Word::Lex(lemma.clone(), word.clone())],
        })
        .collect()
}

/// An evidence world: the store the learner reads and the table the checker reads.
pub struct World {
    pub store: Store,
    pub table: BTreeMap<(String, String, String), Status>,
}

fn random_status(rng: &mut Rng) -> Status {
    match rng.below(100) {
        0..=24 => Status::UNKNOWN,
        25..=59 => Status::SUPPORTED,
        60..=89 => Status::REFUTED,
        _ => Status::BOTH,
    }
}

fn different(s: Status, rng: &mut Rng) -> Status {
    loop {
        let d = random_status(rng);
        if d != s {
            return d;
        }
    }
}

type Table = BTreeMap<(String, String, String), Status>;

fn random_table(entities: &[&str], rng: &mut Rng) -> Table {
    let mut t = Table::new();
    for p in 0..NPRED {
        let key = pred_key(p);
        for a in entities {
            for b in entities {
                t.insert((key.clone(), a.to_string(), b.to_string()), random_status(rng));
            }
        }
    }
    t
}

/// Admits a table through the kernel's trusted path. Oracle only.
fn build_world(reg: &Registry, table: Table) -> World {
    let mut store = Store::default();
    let harness = TrustedHarness::acquire("gr03-oracle");
    let mut n = 0usize;
    for ((p, a, b), s) in &table {
        let atom = format!("(rel {p} ({ROLE_FIRST} (ref {a})) ({ROLE_SECOND} (ref {b})))");
        for (positive, present) in [(true, s.pos), (false, s.neg)] {
            if !present {
                continue;
            }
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
                        generation: reg.latest(),
                        source: "owner:gr03oracle",
                    },
                )
                .unwrap();
        }
    }
    World { store, table }
}

/// The status of a program, from K0. Used by the oracle to label observations.
fn k0_status(reg: &Registry, world: &World, program: &str) -> Status {
    let report = ask(reg, &world.store, CONTEXT, reg.latest(), K0_STEPS, program, "gr03-oracle").unwrap();
    match report.completion {
        Completion::Complete(s) => s,
        Completion::Incomplete(_) => panic!("oracle evaluation did not complete"),
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Supervision {
    Structural,
    Denotation,
}

#[derive(Debug, Clone)]
pub struct Spec {
    pub index: usize,
    pub stratum: &'static str,
    pub supervision: Supervision,
    pub family: &'static str,
    pub variant: &'static str,
    /// Position within the stratum cell, used to alternate bindings and variants.
    pub ordinal: usize,
}

/// The 256-trial plan. A development plan draws only from the development families.
pub fn plan(development: bool) -> Vec<Spec> {
    let mut out: Vec<Spec> = Vec::new();
    let mut add = |stratum, supervision, cycle: &[(&'static str, &'static str)], count: usize| {
        for ordinal in 0..count {
            let (family, variant) = cycle[ordinal % cycle.len()];
            out.push(Spec { index: 0, stratum, supervision, family, variant, ordinal });
        }
    };
    use Supervision::{Denotation as D, Structural as S};
    let binding: &[(&str, &str)] = &[("F01", ""), ("F02", ""), ("F04", ""), ("F06", "")];
    add("binding", S, binding, 24);
    add("binding", D, binding, 24);

    let pattern: &[(&str, &str)] = if development {
        &[("F02", ""), ("F03", ""), ("F04", ""), ("F06", ""), ("F13", ""), ("F01", "split"), ("F01", "dual")]
    } else {
        &[
            ("F02", ""),
            ("F03", ""),
            ("F04", ""),
            ("F05", ""),
            ("F07", ""),
            ("F08", ""),
            ("F09", ""),
            ("F13", ""),
            ("F14", ""),
            ("F01", "split"),
            ("F01", "dual"),
            ("F06", ""),
        ]
    };
    add("pattern", S, pattern, 32);
    add("pattern", D, pattern, 16);

    let joint: &[(&str, &str)] = if development {
        &[("F01", ""), ("F02", ""), ("F03", ""), ("F04", ""), ("F06", ""), ("F13", "")]
    } else {
        &[
            ("F01", ""),
            ("F02", ""),
            ("F03", ""),
            ("F04", ""),
            ("F05", ""),
            ("F06", ""),
            ("F07", ""),
            ("F08", ""),
            ("F09", ""),
            ("F13", ""),
            ("F14", ""),
            ("F01", "split"),
        ]
    };
    let operator: &[(&str, &str)] = if development {
        &[("F10", "operators"), ("F01", "operators")]
    } else {
        &[("F10", "operators"), ("F11", "operators"), ("F12", "operators"), ("F10", "operators")]
    };
    for s in [S, D] {
        add("joint", s, joint, 24);
        add("joint", s, operator, 8);
    }

    add("spurious", D, &[("F01", "late"), ("F04", "late"), ("F01", "never"), ("F04", "never")], 32);
    add("underdetermined", S, &[("F01", "reflexive-demonstrations")], 16);
    add(
        "underdetermined",
        D,
        &[("F01", "symmetric"), ("F04", "duplicate"), ("F04", "symmetric"), ("F01", "duplicate")],
        16,
    );
    add(
        "out-of-space",
        D,
        &[("F01", "mimic"), ("F04", "mimic"), ("F01", "foreign"), ("F04", "shape")],
        16,
    );
    add(
        "resource",
        S,
        &[("F01", "choices"), ("F01", "anchors"), ("F01", "choices"), ("F01", "anchors"), ("F01", "choices"), ("F01", "anchors"), ("F01", "demonstrations"), ("F01", "demonstrations")],
        8,
    );
    add(
        "resource",
        D,
        &[("F01", "budget"), ("F01", "choices"), ("F01", "budget"), ("F01", "observations"), ("F01", "budget"), ("F01", "choices"), ("F01", "budget"), ("F01", "observations")],
        8,
    );
    for (i, s) in out.iter_mut().enumerate() {
        s.index = i;
    }
    out
}

pub struct Transfer {
    pub kind: &'static str,
    pub envelope: Envelope,
    pub act: Act,
    pub canonical: String,
    /// Whether the composition needs the open-property interface.
    pub needs_property: bool,
}

pub struct Trial {
    pub spec: Spec,
    pub id: String,
    /// Predicates visible to the learner's role map.
    pub in_space: Vec<String>,
    pub operators: bool,
    pub budget: u64,
    pub worlds: Vec<World>,
    pub acquisition: Vec<Observation>,
    /// Composed acquisition observations, used only under P2.
    pub composed: Vec<Observation>,
    pub qualification: Vec<Observation>,
    pub near_misses: Vec<Observation>,
    /// Fresh near-misses, only to measure applicability after publication.
    pub later_near_misses: Vec<Observation>,
    pub transfer: Vec<Transfer>,
    pub pattern: Vec<Piece>,
    pub meaning: Meaning,
}

impl Trial {
    pub fn held_out_family(&self) -> bool {
        HELD_OUT_FAMILIES.contains(&self.spec.family)
    }
}

fn pattern_of(family: &str, variant: &str, w: &[&str]) -> Vec<Piece> {
    use Piece::Var as V;
    let c = |i: usize| Piece::Word(w[i].into(), w[i].into());
    let f = function_word;
    if variant == "anchors" {
        return vec![V(0), c(0), c(1), c(2), c(3), c(4), V(1)];
    }
    match family {
        "F02" => vec![V(0), c(0), f("of"), V(1)],
        "F03" => vec![V(0), f("be"), c(0), f("to"), V(1)],
        "F04" => vec![V(0), V(1), c(0)],
        "F05" => vec![V(0), c(0), V(1), c(1)],
        "F06" => vec![V(0), f("be"), c(0), f("by"), V(1)],
        "F07" => vec![V(0), c(0), c(1), c(2), c(3), V(1)],
        "F08" => vec![V(0), c(0), V(1), f("be"), c(1)],
        "F09" => vec![c(0), V(0), V(1)],
        "F11" => vec![V(0), c(0), c(1), V(1)],
        "F12" => vec![V(0), c(0), V(1), c(1)],
        "F13" => vec![V(0), c(0), V(0)],
        "F14" => vec![V(0), c(0), V(1), c(1), V(2)],
        _ => vec![V(0), c(0), V(1)],
    }
}

fn atom(p: &str, a: usize, b: usize) -> Meaning {
    Meaning::Atom(p.to_string(), a, b)
}

fn meaning_of(spec: &Spec, p: &str, q: &str, rng: &mut Rng) -> Meaning {
    let forward = rng.below(2) == 0;
    let (a, b) = if spec.family == "F06" {
        (1, 0)
    } else if forward {
        (0, 1)
    } else {
        (1, 0)
    };
    match spec.family {
        "F10" => Meaning::Not(Box::new(atom(p, a, b))),
        "F11" => Meaning::And(Box::new(atom(p, 0, 1)), Box::new(atom(p, 1, 0))),
        "F12" => {
            let (x, y) = (Box::new(atom(p, a, b)), Box::new(atom(q, a, b)));
            if rng.below(2) == 0 {
                Meaning::And(x, y)
            } else {
                Meaning::Or(x, y)
            }
        }
        "F13" => atom(p, 0, 0),
        "F14" => Meaning::And(Box::new(atom(p, 0, 1)), Box::new(atom(p, 0, 2))),
        _ => atom(p, a, b),
    }
}

fn distinct<'a>(pool: &[&'a str], n: usize, rng: &mut Rng) -> Vec<&'a str> {
    let mut v: Vec<&str> = pool.to_vec();
    rng.shuffle(&mut v);
    v.truncate(n);
    v
}

/// Participants for one demonstration: one referent per variable.
fn participants(spec: &Spec, pool: &[&str], rng: &mut Rng) -> Vec<String> {
    let mut v: Vec<String> = distinct(pool, 3, rng).into_iter().map(String::from).collect();
    if spec.variant == "reflexive-demonstrations" {
        v[1] = v[0].clone();
    }
    v
}

fn demonstration_words(spec: &Spec, pattern: &[Piece], who: &[String]) -> Vec<Word> {
    let mut words = realise(pattern, &|v| match spec.variant {
        "split" if v == 1 => vec![Word::Split { whole: "new_york".into(), first: "new".into(), second: "york".into() }],
        "choices" => vec![Word::Ambiguous(vec![who[v].clone(), "alice".into(), "bob".into(), "carol".into()])],
        _ => vec![Word::Ent(who[v].clone())],
    });
    if spec.variant == "dual" {
        for w in words.iter_mut() {
            if let Word::Lex(lemma, surface) = w {
                *w = Word::Dual(lemma.clone(), surface.clone(), "will_x".into());
                break;
            }
        }
    }
    words.push(lex("."));
    words
}

fn referents(spec: &Spec, who: &[String]) -> Vec<String> {
    let mut r = who.to_vec();
    if spec.variant == "split" {
        r[1] = "new_york".into();
    }
    r
}

fn ref_term(who: &[String]) -> impl Fn(usize) -> String + '_ {
    move |v| format!("(ref {})", who[v])
}

fn demonstration_count(spec: &Spec) -> usize {
    use Supervision::Structural as S;
    let s = spec.supervision == S;
    match (spec.stratum, spec.variant) {
        ("binding", _) => {
            if s {
                2
            } else {
                4
            }
        }
        ("pattern", _) => {
            if s {
                3
            } else {
                4
            }
        }
        ("joint", "operators") => {
            if s {
                3
            } else {
                12
            }
        }
        ("joint", _) => {
            if s {
                3
            } else {
                8
            }
        }
        ("spurious", _) => 10,
        ("underdetermined", _) => {
            if s {
                3
            } else {
                8
            }
        }
        ("out-of-space", _) => 8,
        ("resource", "demonstrations") => 18,
        ("resource", "observations") => 16,
        ("resource", _) => 3,
        _ => 4,
    }
}

fn near_misses(spec: &Spec, pattern: &[Piece], id: &str, tag: &str, foreign: usize, rng: &mut Rng) -> Vec<Observation> {
    let who: Vec<String> = distinct(&HELD_OUT_PEOPLE, 3, rng).into_iter().map(String::from).collect();
    let word = FOREIGN[foreign];
    let first_word = pattern
        .iter()
        .position(|p| matches!(p, Piece::Word(l, _) if !["be", "of", "to", "by"].contains(&l.as_str())))
        .expect("every pattern has a content word");
    let plain = |ps: &[Piece]| realise(ps, &|v| vec![Word::Ent(who[v].clone())]);

    let mut anchor = pattern.to_vec();
    anchor[first_word] = Piece::Word(word.into(), word.into());

    let mut order = pattern.to_vec();
    let other = if first_word + 1 < order.len() { first_word + 1 } else { first_word - 1 };
    order.swap(first_word, other);

    let mut extra = pattern.to_vec();
    extra.insert(1, Piece::Word(word.into(), word.into()));

    let last_var = pattern.iter().rposition(|p| matches!(p, Piece::Var(_))).expect("a participant");
    let mut wrong: Vec<Word> = Vec::new();
    for (i, p) in pattern.iter().enumerate() {
        if i == last_var {
            wrong.push(Word::Noun("Courier".into(), "courier".into()));
        } else {
            wrong.extend(plain(std::slice::from_ref(p)));
        }
    }
    let _ = spec;
    [("anchor", plain(&anchor)), ("order", plain(&order)), ("extra", plain(&extra)), ("type", wrong)]
        .into_iter()
        .map(|(kind, mut words)| {
            words.push(lex("."));
            let oid = format!("{id}-{tag}-{kind}");
            Observation {
                envelope: sentence(&oid, &words),
                id: oid,
                payload: Payload::Applicability { applies: false },
                composed: false,
            }
        })
        .collect()
}

fn canonical(reg: &Registry, act: Act, text: &str) -> String {
    let snap = reg.snapshot(reg.latest()).unwrap();
    if act == Act::Find {
        validate_find(text, snap, CONTEXT).unwrap().canonical().to_string()
    } else {
        validate_closed(text, snap, CONTEXT).unwrap().canonical().to_string()
    }
}

/// Unseen compositions with held-out participants. Gold programs come from the true meaning.
fn transfer_cases(reg: &Registry, pattern: &[Piece], meaning: &Meaning, id: &str, rng: &mut Rng) -> Vec<Transfer> {
    let who: Vec<String> = distinct(&HELD_OUT_PEOPLE, 6, rng).into_iter().map(String::from).collect();
    let (a, b, c, d) = (who[0].clone(), who[1].clone(), who[2].clone(), who[3].clone());
    let ent = |e: &str| vec![Word::Ent(e.to_string())];
    let r = |e: &str| format!("(ref {e})");
    // Referents of variables 0, 1, 2 for the plain instances.
    let first = [a.clone(), b.clone(), who[4].clone()];
    let second = [c.clone(), d.clone(), who[5].clone()];
    let clause = |who: &[String; 3]| realise(pattern, &|v| vec![Word::Ent(who[v].clone())]);
    let truth = |who: &[String; 3]| meaning.text(&|v| format!("(ref {})", who[v]));

    let mut out: Vec<(&'static str, Vec<Word>, Act, String, bool)> = Vec::new();
    let mut plain = clause(&first);
    plain.push(lex("."));
    out.push(("instance", plain, Act::AssertProposal, truth(&first), false));
    let mut coordinated = clause(&first);
    coordinated.push(lex("and"));
    coordinated.extend(clause(&second));
    coordinated.push(lex("."));
    out.push((
        "sentence-coordination",
        coordinated,
        Act::AssertProposal,
        format!("(and {} {})", truth(&first), truth(&second)),
        false,
    ));

    let vp_shaped = pattern.first() == Some(&Piece::Var(0))
        && pattern.iter().filter(|p| matches!(p, Piece::Var(_))).count() == 2
        && pattern.contains(&Piece::Var(1));
    if vp_shaped {
        let rest = &pattern[1..];
        let vp = |object: Vec<Word>| realise(rest, &|_| object.clone());
        let m = |s: &str, o: &str| {
            meaning.text(&|v| if v == 0 { s.to_string() } else { o.to_string() })
        };

        let mut negation = ent(&a);
        negation.extend([lex("do"), lex("not")]);
        negation.extend(vp(ent(&b)));
        negation.push(lex("."));
        out.push(("negation", negation, Act::AssertProposal, format!("(not {})", m(&r(&a), &r(&b))), true));

        let mut subjects = ent(&a);
        subjects.push(lex("and"));
        subjects.extend(ent(&b));
        subjects.extend(vp(ent(&c)));
        subjects.push(lex("."));
        out.push((
            "subject-coordination",
            subjects,
            Act::AssertProposal,
            format!("(and {} {})", m(&r(&a), &r(&c)), m(&r(&b), &r(&c))),
            true,
        ));

        let mut phrases = ent(&a);
        phrases.extend(vp(ent(&b)));
        phrases.push(lex("and"));
        phrases.extend(vp(ent(&c)));
        phrases.push(lex("."));
        out.push((
            "phrase-coordination",
            phrases,
            Act::AssertProposal,
            format!("(and {} {})", m(&r(&a), &r(&b)), m(&r(&a), &r(&c))),
            true,
        ));

        let mut every = vec![lex("every"), Word::Noun("Courier".into(), "courier".into())];
        every.extend(vp(ent(&b)));
        every.push(lex("."));
        out.push((
            "quantified-subject",
            every,
            Act::AssertProposal,
            format!("(forall $c Couriers {})", m("$c", &r(&b))),
            true,
        ));

        let mut some = ent(&a);
        some.extend(vp(vec![lex("a"), Word::Noun("Key".into(), "key".into())]));
        some.push(lex("."));
        out.push((
            "quantified-object",
            some,
            Act::AssertProposal,
            format!("(exists $k Keys {})", m(&r(&a), "$k")),
            true,
        ));

        let mut yes_no = vec![lex("do")];
        yes_no.extend(ent(&a));
        yes_no.extend(vp(ent(&b)));
        yes_no.push(lex("?"));
        out.push(("yes-no", yes_no, Act::Ask, m(&r(&a), &r(&b)), true));

        let mut who_q = vec![lex("who")];
        who_q.extend(vp(ent(&b)));
        who_q.push(lex("?"));
        out.push(("wh-find", who_q, Act::Find, format!("(find $q Couriers {})", m("$q", &r(&b))), true));
    }
    out.into_iter()
        .map(|(kind, words, act, text, needs_property)| Transfer {
            kind,
            envelope: sentence(&format!("{id}-x-{kind}"), &words),
            act,
            canonical: canonical(reg, act, &text),
            needs_property,
        })
        .collect()
}

fn acquisition_entities(spec: &Spec) -> Vec<&'static str> {
    let mut v = ACQUISITION_PEOPLE.to_vec();
    if spec.variant == "split" {
        v.extend(["new_york", "york"]);
    }
    if spec.family == "F14" {
        v.truncate(8);
    }
    v
}

/// Builds one trial of the plan. The same seed and spec always give the same trial.
pub fn build(reg: &Registry, spec: &Spec, seed: u64) -> Trial {
    let mut rng = Rng::new(seed ^ (spec.index as u64 + 1).wrapping_mul(0xD1B5_4A32_D192_ED03));
    let id = format!("t{:03}", spec.index);
    let mut words: Vec<&str> = WORDS.to_vec();
    rng.shuffle(&mut words);
    let pattern = pattern_of(spec.family, spec.variant, &words);

    let all: Vec<String> = (0..NINSPACE).map(pred_key).collect();
    let p = rng.below(NINSPACE);
    let q = (p + 1 + rng.below(NINSPACE - 1)) % NINSPACE;
    let (pk, qk) = (pred_key(p), pred_key(q));
    let in_space = match spec.stratum {
        "binding" | "pattern" => vec![pk.clone()],
        _ => all,
    };
    let mut meaning = meaning_of(spec, &pk, &qk, &mut rng);
    if spec.family == "F12" && spec.stratum == "joint" {
        // Both predicates stay in the full role map.
    }
    let foreign_key = pred_key(NINSPACE);
    match spec.variant {
        "mimic" | "foreign" => {
            let mut atoms = Vec::new();
            meaning.atoms(&mut atoms);
            meaning = atom(&foreign_key, atoms[0].1, atoms[0].2);
        }
        "shape" => {
            meaning = Meaning::Not(Box::new(Meaning::And(Box::new(atom(&pk, 0, 1)), Box::new(atom(&pk, 1, 0)))));
        }
        _ => {}
    }
    let operators = spec.variant == "operators";
    let budget = if spec.variant == "budget" { 0 } else { K0_STEPS };

    // Participants are fixed before the worlds, because some worlds are built around them.
    let count = demonstration_count(spec);
    let pool = acquisition_entities(spec);
    let people: Vec<&str> = ACQUISITION_PEOPLE.to_vec();
    let plans: Vec<(Vec<String>, usize)> = (0..count)
        .map(|_| (participants(spec, &people, &mut rng), rng.below(ACQUISITION_WORLDS)))
        .collect();

    let structural = spec.supervision == Supervision::Structural;
    let mut worlds = Vec::new();
    if !structural {
        let mut tables: Vec<Table> = (0..ACQUISITION_WORLDS).map(|_| random_table(&pool, &mut rng)).collect();
        tables.extend((0..QUALIFICATION_WORLDS).map(|_| random_table(&HELD_OUT_PEOPLE, &mut rng)));
        let copy = |tables: &mut Vec<Table>, from: &str, to: &str, range: std::ops::Range<usize>| {
            for t in tables[range].iter_mut() {
                let moved: Vec<((String, String, String), Status)> = t
                    .iter()
                    .filter(|((k, _, _), _)| k == from)
                    .map(|((_, a, b), s)| ((to.to_string(), a.clone(), b.clone()), *s))
                    .collect();
                t.extend(moved);
            }
        };
        let total = tables.len();
        match spec.variant {
            "symmetric" => {
                for t in tables.iter_mut() {
                    let lower: Vec<((String, String, String), Status)> = t
                        .iter()
                        .filter(|((k, a, b), _)| k == &pk && a < b)
                        .map(|((k, a, b), s)| ((k.clone(), b.clone(), a.clone()), *s))
                        .collect();
                    t.extend(lower);
                }
            }
            "duplicate" => copy(&mut tables, &pk, &qk, 0..total),
            "mimic" => copy(&mut tables, &pk, &foreign_key, 0..total),
            "never" => copy(&mut tables, &pk, &qk, 0..ACQUISITION_WORLDS),
            "late" => {
                // The distractor agrees on the first half of the demonstrations and not after.
                copy(&mut tables, &pk, &qk, 0..ACQUISITION_WORLDS);
                let early: Vec<(usize, String, String)> = plans[..count / 2]
                    .iter()
                    .flat_map(|(w, world)| {
                        [(*world, w[0].clone(), w[1].clone()), (*world, w[1].clone(), w[0].clone())]
                    })
                    .collect();
                for (who, world) in &plans[count / 2..] {
                    for (a, b) in [(&who[0], &who[1]), (&who[1], &who[0])] {
                        if !early.contains(&(*world, a.clone(), b.clone())) {
                            let truth = tables[*world][&(pk.clone(), a.clone(), b.clone())];
                            let s = different(truth, &mut rng);
                            tables[*world].insert((qk.clone(), a.clone(), b.clone()), s);
                        }
                    }
                }
            }
            _ => {}
        }
        worlds = tables.into_iter().map(|t| build_world(reg, t)).collect();
    }

    let observe = |oid: String, words: Vec<Word>, program: String, world: usize, worlds: &[World], composed: bool| {
        let payload = if structural {
            Payload::Structural { program }
        } else {
            Payload::Denotation { world, status: k0_status(reg, &worlds[world], &program) }
        };
        Observation { envelope: sentence(&oid, &words), id: oid, payload, composed }
    };

    let mut acquisition: Vec<Observation> = plans
        .iter()
        .enumerate()
        .map(|(i, (who, world))| {
            let words = demonstration_words(spec, &pattern, who);
            let program = meaning.text(&ref_term(&referents(spec, who)));
            observe(format!("{id}-a{i:02}"), words, program, *world, &worlds, false)
        })
        .collect();

    // Declared applicability observations: half of the reflexive family, and the observation-limit
    // variant.
    let negatives = match (spec.family, spec.variant) {
        ("F13", _) if spec.ordinal % 24 < 12 => 1,
        (_, "observations") => 20,
        _ => 0,
    };
    for i in 0..negatives {
        let who = distinct(&people, 2, &mut rng);
        let mut words = if spec.family == "F13" {
            realise(&pattern, &{
                let who: Vec<String> = who.iter().map(|s| s.to_string()).collect();
                let seen = std::cell::Cell::new(0usize);
                move |_| {
                    let k = seen.get();
                    seen.set(k + 1);
                    vec![Word::Ent(who[k % 2].clone())]
                }
            })
        } else {
            vec![Word::Ent(who[0].into()), Word::Ent(who[1].into()), lex(FOREIGN[i % 4])]
        };
        words.push(lex("."));
        let oid = format!("{id}-n{i:02}");
        acquisition.push(Observation {
            envelope: sentence(&oid, &words),
            id: oid,
            payload: Payload::Applicability { applies: false },
            composed: false,
        });
    }

    // Composed acquisition observations for P2: negated instances.
    let vp_shaped = pattern.first() == Some(&Piece::Var(0)) && pattern.contains(&Piece::Var(1));
    let composed: Vec<Observation> = if vp_shaped && spec.stratum == "joint" {
        (0..2)
            .map(|i| {
                let who: Vec<String> = distinct(&people, 3, &mut rng).into_iter().map(String::from).collect();
                let mut words = vec![Word::Ent(who[0].clone()), lex("do"), lex("not")];
                words.extend(realise(&pattern[1..], &|v| vec![Word::Ent(who[v].clone())]));
                words.push(lex("."));
                let program = format!("(not {})", meaning.text(&ref_term(&who)));
                let world = rng.below(ACQUISITION_WORLDS);
                observe(format!("{id}-c{i:02}"), words, program, world, &worlds, true)
            })
            .collect()
    } else {
        Vec::new()
    };

    // Held-out qualification: unseen participants and worlds, fixed before learning.
    let held: Vec<&str> = HELD_OUT_PEOPLE.to_vec();
    let mut qualification: Vec<Observation> = Vec::new();
    for attempt in 0..200 {
        let picks: Vec<(Vec<String>, usize)> = (0..6)
            .map(|_| {
                let mut who: Vec<String> = distinct(&held, 3, &mut rng).into_iter().map(String::from).collect();
                if spec.family == "F13" {
                    who[1] = who[0].clone();
                }
                (who, ACQUISITION_WORLDS + rng.below(QUALIFICATION_WORLDS))
            })
            .collect();
        let set: Vec<Observation> = picks
            .iter()
            .enumerate()
            .map(|(i, (who, world))| {
                let mut words = realise(&pattern, &|v| vec![Word::Ent(who[v].clone())]);
                words.push(lex("."));
                let program = meaning.text(&ref_term(who));
                observe(format!("{id}-q{i:02}"), words, program, *world, &worlds, false)
            })
            .collect();
        let has = |s: Status| {
            set.iter().any(|o| matches!(o.payload, Payload::Denotation { status, .. } if status == s))
        };
        let enough = structural || (has(Status::SUPPORTED) && has(Status::REFUTED));
        qualification = set;
        if enough || attempt == 199 {
            break;
        }
    }

    let near = near_misses(spec, &pattern, &id, "m", 0, &mut rng);
    let later = near_misses(spec, &pattern, &id, "l", 1, &mut rng);
    let transfer = transfer_cases(reg, &pattern, &meaning, &id, &mut rng);

    Trial {
        spec: spec.clone(),
        id,
        in_space,
        operators,
        budget,
        worlds,
        acquisition,
        composed,
        qualification,
        near_misses: near,
        later_near_misses: later,
        transfer,
        pattern,
        meaning,
    }
}
