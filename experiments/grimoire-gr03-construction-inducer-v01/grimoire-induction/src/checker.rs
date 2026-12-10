//! Independent eligibility checker. It decides, before and apart from the learner, whether a
//! trial's target is expressible and what restriction of the grammar's whole space must leave.
//!
//! It calls nothing in `learner`, `surface` or `grammar`: it reads their data types only. Meanings
//! are evaluated from the oracle's evidence tables with the four-valued connectives, not with K0
//! queries, and matching is done by this file's own tiling.

use crate::grammar::{Candidate, Interface, Tmpl};
use crate::learner::{Condition, Observation, Payload};
use crate::oracle::{Meaning, Piece, Trial, World, ROLE_FIRST, ROLE_SECOND};
use crate::surface::Item;
use grimoire_construction::envelope::Envelope;
use grimoire_k0::algebra::Status;
use grimoire_k0::canon;
use grimoire_k0::ir::{Prop, Term};
use grimoire_k0::registry::Registry;
use grimoire_k0::validate::validate_closed;
use serde::Serialize;
use std::collections::{BTreeMap, BTreeSet};

/// `None` is a lexical position.
#[derive(Clone, PartialEq, Eq, PartialOrd, Ord, Debug)]
enum Position {
    Word(String),
    Name(String),
}

type Surface = Vec<Result<String, usize>>;

fn tilings(env: &Envelope) -> Vec<Vec<Position>> {
    let end = env.tokens.len().saturating_sub(1);
    let mut out = Vec::new();
    let mut stack: Vec<(usize, Vec<Position>)> = vec![(0, Vec::new())];
    while let Some((at, path)) = stack.pop() {
        if at == end {
            out.push(path);
            if out.len() >= 256 {
                break;
            }
            continue;
        }
        for o in env.occurrences.iter().filter(|o| o.from == at && o.to <= end) {
            let choices: Vec<Position> = match o.category.as_deref() {
                None => o.anchor.iter().map(|a| Position::Word(a.lemma.clone())).collect(),
                Some("entity") => o.entities.iter().cloned().map(Position::Name).collect(),
                _ => Vec::new(),
            };
            for c in choices {
                let mut next = path.clone();
                next.push(c);
                stack.push((o.to, next));
            }
        }
    }
    out
}

/// Substitutions under which the surface matches one tiling of the sentence.
fn matches(surface: &Surface, env_tilings: &[Vec<Position>]) -> BTreeSet<Vec<String>> {
    let mut out = BTreeSet::new();
    'tiling: for t in env_tilings {
        if t.len() != surface.len() {
            continue;
        }
        let mut subst: BTreeMap<usize, &String> = BTreeMap::new();
        for (item, position) in surface.iter().zip(t) {
            match (item, position) {
                (Ok(w), Position::Word(l)) if w == l => {}
                (Err(v), Position::Name(n)) => {
                    if *subst.entry(*v).or_insert(n) != n {
                        continue 'tiling;
                    }
                }
                _ => continue 'tiling,
            }
        }
        out.insert(subst.values().map(|s| s.to_string()).collect());
    }
    out
}

/// Removes "does not" after the first participant, if it is there.
fn without_negation(env_tilings: &[Vec<Position>]) -> Vec<Vec<Position>> {
    env_tilings
        .iter()
        .filter(|t| {
            t.len() > 3 && t[1] == Position::Word("do".into()) && t[2] == Position::Word("not".into())
        })
        .map(|t| {
            let mut v = t.clone();
            v.drain(1..3);
            v
        })
        .collect()
}

fn in_grammar(surface: &Surface, interface: Interface) -> bool {
    let positions = surface.iter().filter(|i| i.is_err()).count();
    let distinct: BTreeSet<usize> = surface.iter().filter_map(|i| i.as_ref().err().copied()).collect();
    let words = surface.len() - positions;
    let body = match interface {
        Interface::Property => {
            if !matches!(surface.first(), Some(Err(_))) {
                return false;
            }
            surface.len() - 1
        }
        Interface::Proposition => surface.len(),
    };
    distinct.len() <= 2 && positions >= 2 && (1..=4).contains(&words) && (2..=7).contains(&body)
}

fn representable(surface: &Surface) -> bool {
    let positions: Vec<usize> = surface.iter().filter_map(|i| i.as_ref().err().copied()).collect();
    positions.len() == 2 && positions[0] != positions[1]
}

fn relation(p: &str, a: &str, b: &str) -> Prop {
    let (name, version) = p.rsplit_once('@').expect("predicate key");
    Prop::Rel {
        predicate: name.into(),
        version: version.into(),
        bindings: vec![(ROLE_FIRST.into(), Term::Ref(a.into())), (ROLE_SECOND.into(), Term::Ref(b.into()))],
    }
}

fn prop(m: &Meaning, who: &[String]) -> Prop {
    match m {
        Meaning::Atom(p, a, b) => relation(p, &who[*a], &who[*b]),
        Meaning::Not(q) => Prop::Not(Box::new(prop(q, who))),
        Meaning::And(a, b) => Prop::And(vec![prop(a, who), prop(b, who)]),
        Meaning::Or(a, b) => Prop::Or(vec![prop(a, who), prop(b, who)]),
    }
}

fn form(m: &Meaning, who: &[String]) -> String {
    canon::encode(&canon::normalize(&prop(m, who)))
}

fn symbols() -> Vec<String> {
    vec!["?0".into(), "?1".into(), "?2".into()]
}

fn value(m: &Meaning, who: &[String], world: &World) -> Status {
    match m {
        Meaning::Atom(p, a, b) => world
            .table
            .get(&(p.clone(), who[*a].clone(), who[*b].clone()))
            .copied()
            .unwrap_or(Status::UNKNOWN),
        Meaning::Not(q) => value(q, who, world).not(),
        Meaning::And(a, b) => value(a, who, world).and(value(b, who, world)),
        Meaning::Or(a, b) => value(a, who, world).or(value(b, who, world)),
    }
}

/// Checks the oracle's K0 statuses against the tables. Returns the number of disagreements.
pub fn audit_statuses(trial: &Trial) -> usize {
    let mut wrong = 0;
    for o in trial.acquisition.iter().chain(&trial.composed).chain(&trial.qualification) {
        let Payload::Denotation { world, status } = o.payload else { continue };
        let negated = o.composed;
        let mut surface: Surface = Vec::new();
        for piece in &trial.pattern {
            surface.push(match piece {
                Piece::Var(v) => Err(*v),
                Piece::Word(l, _) => Ok(l.clone()),
            });
        }
        let mut t = tilings(&o.envelope);
        if negated {
            t = without_negation(&t);
        }
        let found: BTreeSet<Status4> = matches(&surface, &t)
            .iter()
            .map(|who| {
                let mut v = value(&trial.meaning, who, &trial.worlds[world]);
                if negated {
                    v = v.not();
                }
                (v.pos, v.neg)
            })
            .collect();
        // Sentences with several referent candidates are not auditable one way.
        if found.len() == 1 && !found.contains(&(status.pos, status.neg)) {
            wrong += 1;
        }
    }
    wrong
}

type Status4 = (bool, bool);

#[derive(Debug, Clone, Serialize)]
pub struct Certificate {
    /// The true construction lies in the grammar and in GR-01 for this condition.
    pub expressible: bool,
    pub expected_outcome: String,
    pub expected_classes: usize,
    /// The single surviving class is the true construction.
    pub truth_is_survivor: bool,
    /// Expressible, and restriction of the whole space leaves exactly the truth.
    pub eligible: bool,
}

fn truth_surface(trial: &Trial) -> Surface {
    trial
        .pattern
        .iter()
        .map(|p| match p {
            Piece::Var(v) => Err(*v),
            Piece::Word(l, _) => Ok(l.clone()),
        })
        .collect()
}

fn shallow(m: &Meaning) -> bool {
    let atomic = |m: &Meaning| matches!(m, Meaning::Atom(..));
    match m {
        Meaning::Atom(..) => true,
        Meaning::Not(q) => atomic(q),
        Meaning::And(a, b) | Meaning::Or(a, b) => atomic(a) && atomic(b),
    }
}

fn expressible(trial: &Trial, interface: Interface) -> bool {
    let surface = truth_surface(trial);
    let mut atoms = Vec::new();
    trial.meaning.atoms(&mut atoms);
    let predicates: BTreeSet<&String> = atoms.iter().map(|(p, _, _)| p).collect();
    let words = surface.iter().filter(|i| i.is_ok()).count();
    let needs_operators = !matches!(trial.meaning, Meaning::Atom(..));
    in_grammar(&surface, interface)
        && representable(&surface)
        && shallow(&trial.meaning)
        && (!needs_operators || trial.operators)
        && predicates.iter().all(|p| trial.in_space.contains(p))
        && predicates.len() <= words
}

/// Every template of the grammar over the in-space predicates.
fn space(trial: &Trial, surface: &Surface) -> Vec<Meaning> {
    let distinct: BTreeSet<usize> = surface.iter().filter_map(|i| i.as_ref().err().copied()).collect();
    let bindings: &[(usize, usize)] = if distinct.len() == 1 { &[(0, 0)] } else { &[(0, 1), (1, 0)] };
    let atoms: Vec<Meaning> = trial
        .in_space
        .iter()
        .flat_map(|p| bindings.iter().map(move |(a, b)| Meaning::Atom(p.clone(), *a, *b)))
        .collect();
    let mut out = atoms.clone();
    if trial.operators {
        out.extend(atoms.iter().map(|a| Meaning::Not(Box::new(a.clone()))));
        for (i, a) in atoms.iter().enumerate() {
            for b in atoms.iter().skip(i) {
                out.push(Meaning::And(Box::new(a.clone()), Box::new(b.clone())));
                out.push(Meaning::Or(Box::new(a.clone()), Box::new(b.clone())));
            }
        }
    }
    out
}

/// Candidate surfaces: every reading of the first demonstration with every variable partition.
fn surfaces(first: &[Vec<Position>]) -> BTreeSet<Surface> {
    let mut out = BTreeSet::new();
    for t in first {
        let mut partial: Vec<(Surface, Vec<String>)> = vec![(Vec::new(), Vec::new())];
        for position in t {
            let mut next = Vec::new();
            for (s, names) in partial {
                match position {
                    Position::Word(w) => {
                        let mut s2 = s.clone();
                        s2.push(Ok(w.clone()));
                        next.push((s2, names.clone()));
                    }
                    Position::Name(n) => {
                        for (v, existing) in names.iter().enumerate() {
                            if existing == n {
                                let mut s2 = s.clone();
                                s2.push(Err(v));
                                next.push((s2, names.clone()));
                            }
                        }
                        let mut s2 = s.clone();
                        let mut n2 = names.clone();
                        s2.push(Err(n2.len()));
                        n2.push(n.clone());
                        next.push((s2, n2));
                    }
                }
            }
            partial = next;
        }
        out.extend(partial.into_iter().map(|(s, _)| s));
    }
    out
}

struct Prepared<'a> {
    observation: &'a Observation,
    tilings: Vec<Vec<Position>>,
    expected: Option<String>,
}

pub fn certify(reg: &Registry, trial: &Trial, condition: Condition, composed: bool) -> Certificate {
    let interfaces = condition.interfaces();
    let truth_expressible = interfaces.iter().any(|&i| expressible(trial, i));
    let resource = |outcome: &str| Certificate {
        expressible: truth_expressible,
        expected_outcome: outcome.into(),
        expected_classes: 0,
        truth_is_survivor: false,
        eligible: false,
    };
    match trial.spec.variant {
        "choices" | "anchors" | "demonstrations" => return resource("SYNTHESIS_INCOMPLETE"),
        "budget" | "observations" => return resource("EVALUATION_INCOMPLETE"),
        _ => {}
    }
    let snap = reg.snapshot(reg.latest()).expect("published");
    let mut observations: Vec<&Observation> = trial.acquisition.iter().collect();
    if composed {
        observations.extend(trial.composed.iter());
    }
    let prepared: Vec<Prepared> = observations
        .iter()
        .map(|o| Prepared {
            observation: o,
            tilings: tilings(&o.envelope),
            expected: match &o.payload {
                Payload::Structural { program } => {
                    Some(validate_closed(program, snap, "w").expect("oracle program").canonical().to_string())
                }
                _ => None,
            },
        })
        .collect();
    let demos: Vec<&Prepared> = prepared
        .iter()
        .filter(|p| !p.observation.composed && !matches!(p.observation.payload, Payload::Applicability { .. }))
        .collect();
    let Some(first) = demos.first() else { return resource("SYNTHESIS_INCOMPLETE") };

    let mut admitted = false;
    let mut survivors: BTreeSet<(Interface, Surface, String)> = BTreeSet::new();
    for surface in surfaces(&first.tilings) {
        if demos.iter().any(|d| matches(&surface, &d.tilings).is_empty()) {
            continue;
        }
        for &interface in interfaces {
            if !in_grammar(&surface, interface) {
                continue;
            }
            admitted = true;
            let words = surface.iter().filter(|i| i.is_ok()).count();
            'candidate: for meaning in space(trial, &surface) {
                let mut atoms = Vec::new();
                meaning.atoms(&mut atoms);
                let predicates: BTreeSet<&String> = atoms.iter().map(|(p, _, _)| p).collect();
                if representable(&surface) && predicates.len() > words {
                    continue;
                }
                for p in &prepared {
                    let o = p.observation;
                    let negated = o.composed;
                    // A closed clause does not compose with verb-phrase negation.
                    if negated && interface == Interface::Proposition {
                        continue 'candidate;
                    }
                    let stripped;
                    let tilings = if negated {
                        stripped = without_negation(&p.tilings);
                        &stripped
                    } else {
                        &p.tilings
                    };
                    let found = matches(&surface, tilings);
                    let holds = match &o.payload {
                        Payload::Applicability { applies } => found.is_empty() != *applies,
                        Payload::Structural { .. } => {
                            found.len() == 1
                                && found.iter().all(|who| {
                                    let m = if negated { Meaning::Not(Box::new(meaning.clone())) } else { meaning.clone() };
                                    Some(form(&m, who)) == p.expected
                                })
                        }
                        Payload::Denotation { world, status } => {
                            found.len() == 1
                                && found.iter().all(|who| {
                                    let v = value(&meaning, who, &trial.worlds[*world]);
                                    let v = if negated { v.not() } else { v };
                                    v == *status
                                })
                        }
                    };
                    if !holds {
                        continue 'candidate;
                    }
                }
                survivors.insert((interface, surface.clone(), form(&meaning, &symbols())));
            }
        }
    }
    let truth = (truth_surface(trial), form(&trial.meaning, &symbols()));
    let truth_is_survivor =
        survivors.len() == 1 && survivors.iter().all(|(_, s, f)| *s == truth.0 && *f == truth.1);
    let outcome = if !admitted {
        "UNSUPPORTED_TARGET"
    } else if survivors.is_empty() {
        "HYPOTHESIS_SPACE_EXHAUSTED"
    } else if survivors.iter().all(|(_, s, _)| !representable(s)) {
        "UNSUPPORTED_TARGET"
    } else if survivors.len() > 1 {
        "UNDERDETERMINED"
    } else {
        "IDENTIFIED"
    };
    Certificate {
        expressible: truth_expressible,
        expected_outcome: outcome.into(),
        expected_classes: survivors.len(),
        truth_is_survivor,
        eligible: truth_expressible && outcome == "IDENTIFIED" && truth_is_survivor,
    }
}

/// Whether a learner candidate is the true construction.
pub fn is_truth(trial: &Trial, candidate: &Candidate) -> bool {
    let surface: Surface = candidate
        .items
        .iter()
        .map(|i| match i {
            Item::Lex { lemma, .. } => Ok(lemma.clone()),
            Item::Var(v) => Err(*v),
        })
        .collect();
    let atom = |a: &crate::grammar::Atom| Meaning::Atom(a.pred.clone(), a.args[0], a.args[1]);
    let meaning = match &candidate.template {
        Tmpl::Atom(a) => atom(a),
        Tmpl::Not(a) => Meaning::Not(Box::new(atom(a))),
        Tmpl::And(a, b) => Meaning::And(Box::new(atom(a)), Box::new(atom(b))),
        Tmpl::Or(a, b) => Meaning::Or(Box::new(atom(a)), Box::new(atom(b))),
    };
    surface == truth_surface(trial) && form(&meaning, &symbols()) == form(&trial.meaning, &symbols())
}
