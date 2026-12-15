//! `Induce(O, K, S, L) -> (H, R)`: synthesis, restriction, outcomes and qualification.
//!
//! The learner reads observations, read-only evidence stores, a K0 snapshot and the unmodified
//! GR-01 transducer. It has no access to a trial's truth or held-out cases, never constructs a
//! publication authorization and never writes evidence.

use crate::grammar::{self, Atom, Candidate, Interface, Key, Lowered, Tmpl};
use crate::surface::{self, Aligned, Item};
use grimoire_construction::envelope::Envelope;
use grimoire_construction::registry::ConstructionSet;
use grimoire_construction::transduce::{transduce, Act, Derivation, Environment, Limits, Report};
use grimoire_k0::algebra::Status;
use grimoire_k0::canon::{self, sha256_hex};
use grimoire_k0::eval::{ask, Completion};
use grimoire_k0::ir::{Prop, Term};
use grimoire_k0::registry::{Registry, Snapshot};
use grimoire_k0::store::Store;
use grimoire_k0::types::Type;
use grimoire_k0::validate::validate_closed;
use serde::Serialize;
use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

pub const CONTEXT: &str = "w";
pub const MIN_DEMONSTRATIONS: usize = 2;
pub const MAX_DEMONSTRATIONS: usize = 16;
pub const MAX_CANDIDATES: usize = 4096;
pub const MAX_OBSERVATIONS: usize = 32;
pub const K0_STEPS: u64 = 10_000;
pub const MAX_SYNTHESIS_WORK: u64 = 1_000_000;
pub const MIN_QUALIFICATION: usize = 4;
pub const MIN_NEAR_MISSES: usize = 4;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
pub enum Condition {
    P0,
    P1,
    P2,
}

impl Condition {
    pub fn interfaces(self) -> &'static [Interface] {
        match self {
            Condition::P0 => &[Interface::Property],
            Condition::P1 => &[Interface::Proposition],
            Condition::P2 => &[Interface::Property, Interface::Proposition],
        }
    }
}

#[derive(Debug, Clone)]
pub enum Payload {
    Structural { program: String },
    Denotation { world: usize, status: Status },
    Applicability { applies: bool },
}

#[derive(Debug, Clone)]
pub struct Observation {
    pub id: String,
    pub envelope: Envelope,
    pub payload: Payload,
    /// A composed acquisition observation restricts candidates but is not anti-unified.
    pub composed: bool,
}

/// Everything the learner may read.
pub struct Setting<'a> {
    pub registry: &'a Registry,
    pub base: &'a ConstructionSet,
    pub vocabulary: &'a BTreeSet<String>,
    pub environment: Environment,
    pub worlds: &'a [Store],
    pub condition: Condition,
    /// Whether `not`, `and` and `or` templates are enabled.
    pub operators: bool,
    /// K0 step budget per evaluation.
    pub budget: u64,
}

/// Switches used by the baselines and ablations. All false is the learner under test.
#[derive(Debug, Clone, Copy, Default)]
pub struct Config {
    /// Only two supplied frames instead of anti-unification.
    pub fixed_bank: bool,
    /// Only the binding that follows the order of participants.
    pub positional_binding: bool,
    pub no_restriction: bool,
    /// Report the first survivor as identified even when several remain.
    pub first_survivor: bool,
    /// Enumerate every template even under structural supervision (the reference).
    pub exhaustive: bool,
}

#[derive(Debug, Clone, Copy, Serialize, PartialEq, Eq)]
pub struct Flags {
    pub surface: bool,
    pub binding: bool,
    pub template: bool,
    pub validation: bool,
    pub evaluation: bool,
}

impl Flags {
    pub fn all(self) -> bool {
        self.surface && self.binding && self.template && self.validation && self.evaluation
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct Induction {
    pub outcome: String,
    pub survivors: Vec<Candidate>,
    pub generated: u64,
    pub distinct: usize,
    pub flags: Flags,
    pub prunes: BTreeMap<String, usize>,
    pub quarantined: Vec<String>,
    /// Candidates alive after each restricting observation, in order.
    pub alive_after: Vec<usize>,
    pub first_singleton: Option<usize>,
    pub interference: usize,
    pub unresolved: BTreeMap<String, usize>,
    pub segmentation_choices: usize,
    pub observations_read: Vec<String>,
    pub synthesis_ns: u64,
    pub restriction_ns: u64,
    pub k0_ns: u64,
    pub k0_calls: u64,
    pub transductions: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Compat {
    Compatible,
    Incompatible,
    Unresolved(&'static str),
}

#[derive(Debug, Default)]
pub struct Meter {
    pub k0_ns: u64,
    pub k0_calls: u64,
    pub transductions: u64,
}

/// A candidate prepared for repeated evaluation.
pub enum Prepared {
    Registered { set: Box<ConstructionSet>, lowered: Box<Lowered> },
    /// A repeated-variable reading, matched directly because GR-01 cannot hold it.
    Unregistrable,
    Invalid(&'static str),
}

pub fn prepare(setting: &Setting, c: &Candidate) -> Prepared {
    if !grammar::representable(&c.items) {
        return Prepared::Unregistrable;
    }
    let lowered = match grammar::lower(c, setting.vocabulary, &["induced".to_string()]) {
        Ok(l) => l,
        Err(rule) => return Prepared::Invalid(rule),
    };
    match setting.base.publish(vec![lowered.construction.clone()]) {
        Ok(set) => Prepared::Registered { set: Box::new(set), lowered: Box::new(lowered) },
        Err(_) => Prepared::Invalid("schema_rejected"),
    }
}

fn run_transducer(setting: &Setting, set: &ConstructionSet, lowered: &Lowered, env: &Envelope) -> Result<Report, String> {
    let snap = setting
        .registry
        .snapshot(setting.environment.k0_generation)
        .map_err(|e| format!("{e:?}"))?;
    let mut environment = setting.environment.clone();
    environment.construction_generation = set.generation().to_string();
    transduce(&grammar::overlay(env, &lowered.carriers), set, snap, &environment, Limits::default())
}

fn uses(d: &Derivation, id: &str) -> bool {
    d.construction == id || d.children.iter().any(|c| uses(c, id))
}

/// What a candidate makes of one sentence: whether it matched, and the distinct programs.
pub struct Reading {
    pub matched: bool,
    pub limited: bool,
    /// `(canonical, program text)` of each distinct assertion program.
    pub programs: BTreeMap<String, String>,
}

pub fn read(setting: &Setting, prepared: &Prepared, c: &Candidate, env: &Envelope, meter: &mut Meter) -> Reading {
    let mut out = Reading { matched: false, limited: false, programs: BTreeMap::new() };
    match prepared {
        Prepared::Registered { set, lowered } => {
            meter.transductions += 1;
            let Ok(report) = run_transducer(setting, set, lowered, env) else {
                out.limited = true;
                return out;
            };
            out.limited = report.limit.is_some();
            for cand in &report.candidates {
                out.matched |= uses(&cand.derivation, &lowered.construction.construction_id);
                if cand.act == Act::AssertProposal {
                    if let (Some(canonical), Some(program)) = (&cand.canonical, &cand.program) {
                        out.programs.insert(canonical.clone(), program.clone());
                    }
                }
            }
        }
        Prepared::Unregistrable => {
            let Ok(snap) = setting.registry.snapshot(setting.environment.k0_generation) else {
                out.limited = true;
                return out;
            };
            let (readings, complete) = surface::readings_of(env);
            out.limited = !complete;
            for (cells, refs) in readings {
                let Some(subst) = match_items(&c.items, &cells, &refs) else { continue };
                out.matched = true;
                let term = |v: usize| format!("(ref {})", subst[&v]);
                let Some(text) = grammar::program(&c.template, &setting.environment.roles, &term) else { continue };
                if let Ok(cp) = validate_closed(&text, snap, CONTEXT) {
                    out.programs.insert(cp.canonical().to_string(), text);
                }
            }
        }
        Prepared::Invalid(_) => out.limited = true,
    }
    out
}

fn match_items(items: &[Item], cells: &[surface::Cell], refs: &[Option<String>]) -> Option<BTreeMap<usize, String>> {
    if items.len() != cells.len() {
        return None;
    }
    let mut subst: BTreeMap<usize, String> = BTreeMap::new();
    for ((item, cell), referent) in items.iter().zip(cells).zip(refs) {
        match (item, cell) {
            (Item::Lex { lemma, form }, surface::Cell::Lex { lemma: l, form: f })
                if lemma == l && (form.is_none() || form == f) => {}
            (Item::Var(v), surface::Cell::Part { .. }) => {
                let r = referent.clone()?;
                if subst.entry(*v).or_insert_with(|| r.clone()) != &r {
                    return None;
                }
            }
            _ => return None,
        }
    }
    Some(subst)
}

fn canonical_of(setting: &Setting, program: &str) -> Option<String> {
    let snap = setting.registry.snapshot(setting.environment.k0_generation).ok()?;
    validate_closed(program, snap, CONTEXT).ok().map(|p| p.canonical().to_string())
}

/// The status a program has in a world, or `None` when the budget ran out or K0 rejected it.
pub fn status(setting: &Setting, world: usize, program: &str, meter: &mut Meter) -> Result<Status, &'static str> {
    let start = Instant::now();
    let result = ask(
        setting.registry,
        &setting.worlds[world],
        CONTEXT,
        setting.environment.k0_generation,
        setting.budget,
        program,
        "gr03-learner",
    );
    meter.k0_ns += start.elapsed().as_nanos() as u64;
    meter.k0_calls += 1;
    match result {
        Ok(r) => match r.completion {
            Completion::Complete(s) => Ok(s),
            Completion::Incomplete(_) => Err("k0_budget"),
        },
        Err(_) => Err("k0_rejected"),
    }
}

/// `Compatible(C, o)` (induction calculus, section 3).
pub fn compatible(setting: &Setting, prepared: &Prepared, c: &Candidate, o: &Observation, meter: &mut Meter) -> Compat {
    let r = read(setting, prepared, c, &o.envelope, meter);
    if r.limited {
        return Compat::Unresolved("transducer_limit");
    }
    if let Payload::Applicability { applies } = o.payload {
        let holds = if applies { !r.programs.is_empty() } else { !r.matched };
        return if holds { Compat::Compatible } else { Compat::Incompatible };
    }
    if r.programs.is_empty() {
        return Compat::Incompatible;
    }
    if r.programs.len() > 1 {
        return Compat::Unresolved("interference");
    }
    let (canonical, program) = r.programs.iter().next().expect("one program");
    let holds = match &o.payload {
        Payload::Structural { program: expected } => canonical_of(setting, expected).as_ref() == Some(canonical),
        Payload::Denotation { world, status: expected } => match status(setting, *world, program, meter) {
            Ok(s) => s == *expected,
            Err(why) => return Compat::Unresolved(why),
        },
        Payload::Applicability { .. } => unreachable!("handled above"),
    };
    if holds {
        Compat::Compatible
    } else {
        Compat::Incompatible
    }
}

/// Binary predicates with two entity roles that have a role-map entry, in key order.
pub fn predicates(setting: &Setting) -> Vec<String> {
    let Ok(snap) = setting.registry.snapshot(setting.environment.k0_generation) else {
        return Vec::new();
    };
    let mut out: Vec<String> = snap
        .predicate_keys()
        .filter(|k| {
            snap.predicate(k.as_str())
                .is_some_and(|s| s.roles.len() == 2 && s.roles.iter().all(|r| r.ty == Type::Entity))
                && setting.environment.roles.contains_key(k.as_str())
        })
        .cloned()
        .collect();
    out.sort();
    out
}

/// The program side of structural supervision: the atoms and operators seen in the demonstrations,
/// before they are mapped onto variables.
struct Programs {
    /// Per demonstration: `(predicate, first referent, second referent)`.
    atoms: Vec<Vec<(String, String, String)>>,
    plain: bool,
    not: bool,
    and: bool,
    or: bool,
    unsupported: bool,
}

fn program_shapes(setting: &Setting, snap: &Snapshot, demos: &[&Observation]) -> Programs {
    let mut out = Programs { atoms: Vec::new(), plain: false, not: false, and: false, or: false, unsupported: false };
    let atom = |p: &Prop| -> Option<(String, String, String)> {
        let Prop::Rel { predicate, version, bindings } = p else { return None };
        let key = format!("{predicate}@{version}");
        let (r1, r2) = setting.environment.roles.get(&key)?;
        let value = |role: &str| {
            bindings.iter().find(|(r, _)| r == role).and_then(|(_, t)| match t {
                Term::Ref(e) => Some(e.clone()),
                _ => None,
            })
        };
        Some((key.clone(), value(r1)?, value(r2)?))
    };
    for d in demos {
        let Payload::Structural { program } = &d.payload else { continue };
        let mut found = Vec::new();
        match validate_closed(program, snap, CONTEXT).map(|p| canon::normalize(p.prop())) {
            Ok(p) => {
                let leaves: Vec<&Prop> = match &p {
                    Prop::Rel { .. } => {
                        out.plain = true;
                        vec![&p]
                    }
                    Prop::Not(q) => {
                        out.not = true;
                        vec![q.as_ref()]
                    }
                    Prop::And(ops) if ops.len() == 2 => {
                        out.and = true;
                        ops.iter().collect()
                    }
                    Prop::Or(ops) if ops.len() == 2 => {
                        out.or = true;
                        ops.iter().collect()
                    }
                    _ => Vec::new(),
                };
                for leaf in &leaves {
                    match atom(leaf) {
                        Some(a) => found.push(a),
                        None => out.unsupported = true,
                    }
                }
                out.unsupported |= leaves.is_empty();
            }
            Err(_) => out.unsupported = true,
        }
        out.atoms.push(found);
    }
    out
}

/// The atoms over variables that generalise some atom of some demonstration's program.
fn lifted_atoms(shapes: &Programs, reading: &Aligned, allowed: &[[usize; 2]]) -> Vec<Atom> {
    let mut out = BTreeSet::new();
    for (d, atoms) in shapes.atoms.iter().enumerate() {
        let Some(subst) = reading.subst.get(d) else { continue };
        for (pred, first, second) in atoms {
            for args in allowed {
                if subst[args[0]] == *first && subst[args[1]] == *second {
                    out.insert(Atom { pred: pred.clone(), args: *args });
                }
            }
        }
    }
    out.into_iter().collect()
}

fn fixed_frame(items: &[Item]) -> bool {
    let lex = |i: &Item, l: &str| matches!(i, Item::Lex { lemma, .. } if lemma == l);
    match items {
        [Item::Var(_), Item::Lex { .. }, Item::Var(_)] => true,
        [Item::Var(_), a, Item::Lex { .. }, b, Item::Var(_)] => lex(a, "be") && lex(b, "by"),
        _ => false,
    }
}

fn observation_key(setting: &Setting, o: &Observation) -> String {
    let world = match &o.payload {
        Payload::Denotation { world, .. } => {
            let mut body = String::new();
            if let Some(ctx) = setting.worlds[*world].context(CONTEXT) {
                for r in ctx.admitted() {
                    body.push_str(&format!("{} {}\n", r.key, r.positive));
                }
            }
            format!("denotation:{}", sha256_hex(body.as_bytes()))
        }
        Payload::Structural { .. } => "structural".into(),
        Payload::Applicability { .. } => "applicability".into(),
    };
    let sentence = serde_json::to_string(&(&o.envelope.source.text, &o.envelope.tokens, &o.envelope.occurrences))
        .expect("envelope serialises");
    sha256_hex(format!("{sentence}\n{world}").as_bytes())
}

fn payload_label(setting: &Setting, p: &Payload) -> String {
    match p {
        Payload::Structural { program } => canonical_of(setting, program).unwrap_or_else(|| program.clone()),
        Payload::Denotation { status, .. } => status.label().to_string(),
        Payload::Applicability { applies } => applies.to_string(),
    }
}

/// Synthesis followed by restriction.
pub fn induce(setting: &Setting, observations: &[Observation], config: Config) -> Induction {
    let started = Instant::now();
    let mut flags = Flags { surface: true, binding: true, template: true, validation: true, evaluation: true };
    let mut prunes: BTreeMap<String, usize> = BTreeMap::new();

    // Inconsistent supervision is quarantined before anything is generalised.
    let mut labels: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
    let keys: Vec<String> = observations.iter().map(|o| observation_key(setting, o)).collect();
    for (o, k) in observations.iter().zip(&keys) {
        labels.entry(k.clone()).or_default().insert(payload_label(setting, &o.payload));
    }
    let quarantined: Vec<String> = observations
        .iter()
        .zip(&keys)
        .filter(|(_, k)| labels[k.as_str()].len() > 1)
        .map(|(o, _)| o.id.clone())
        .collect();
    let mut usable: Vec<&Observation> = observations
        .iter()
        .zip(&keys)
        .filter(|(_, k)| labels[k.as_str()].len() == 1)
        .map(|(o, _)| o)
        .collect();
    if usable.len() > MAX_OBSERVATIONS {
        usable.truncate(MAX_OBSERVATIONS);
        flags.evaluation = false;
        *prunes.entry("limit_observations".into()).or_insert(0) += 1;
    }

    let mut demos: Vec<&Observation> = usable
        .iter()
        .copied()
        .filter(|o| !o.composed && !matches!(o.payload, Payload::Applicability { .. }))
        .collect();
    if demos.len() > MAX_DEMONSTRATIONS {
        demos.truncate(MAX_DEMONSTRATIONS);
        flags.surface = false;
        *prunes.entry("limit_demonstrations".into()).or_insert(0) += 1;
    }
    if demos.len() < MIN_DEMONSTRATIONS {
        flags.surface = false;
        *prunes.entry("limit_too_few_demonstrations".into()).or_insert(0) += 1;
    }
    let envelopes: Vec<&Envelope> = demos.iter().map(|o| &o.envelope).collect();
    let alignment = surface::align(&envelopes);
    flags.surface &= alignment.complete;
    for (rule, n) in &alignment.prunes {
        *prunes.entry(rule.clone()).or_insert(0) += n;
    }

    // Enumeration, deduplication and the proven-equivalence rule.
    let structural = demos.iter().any(|o| matches!(o.payload, Payload::Structural { .. }));
    let snap = setting.registry.snapshot(setting.environment.k0_generation).ok();
    let shapes = match (structural, snap) {
        (true, Some(s)) => Some(program_shapes(setting, s, &demos)),
        _ => None,
    };
    let space = predicates(setting);
    let mut found: BTreeMap<Key, Candidate> = BTreeMap::new();
    let mut generated = 0u64;
    let mut admitted_surfaces = 0usize;
    'synthesis: for reading in &alignment.readings {
        if config.fixed_bank && !fixed_frame(&reading.items) {
            *prunes.entry("outside_fixed_bank".into()).or_insert(0) += 1;
            continue;
        }
        for &interface in setting.condition.interfaces() {
            if let Err(rule) = grammar::surface_rule(&reading.items, interface) {
                *prunes.entry(rule.into()).or_insert(0) += 1;
                if rule.starts_with("limit_") {
                    flags.surface = false;
                }
                continue;
            }
            admitted_surfaces += 1;
            let allowed = grammar::bindings(&reading.items, config.positional_binding);
            let ops = setting.operators;
            let templates: Vec<Tmpl> = match (&shapes, config.exhaustive) {
                (Some(s), false) => {
                    let atoms = lifted_atoms(s, reading, &allowed);
                    if atoms.is_empty() {
                        *prunes.entry("program_not_covered_by_captures".into()).or_insert(0) += 1;
                    }
                    grammar::templates(&atoms, ops && s.not, ops && s.and, ops && s.or, s.plain || ops)
                }
                _ => {
                    let atoms: Vec<Atom> = space
                        .iter()
                        .flat_map(|p| allowed.iter().map(move |a| Atom { pred: p.clone(), args: *a }))
                        .collect();
                    grammar::templates(&atoms, ops, ops, ops, true)
                }
            };
            for template in templates {
                generated += 1;
                if generated > MAX_SYNTHESIS_WORK {
                    flags.template = false;
                    *prunes.entry("limit_synthesis_work".into()).or_insert(0) += 1;
                    break 'synthesis;
                }
                let Some(canonical) = grammar::canonical_template(&template, &setting.environment.roles) else {
                    continue;
                };
                let key = (interface, reading.items.clone(), canonical);
                let candidate = Candidate { interface, items: reading.items.clone(), template };
                match found.get_mut(&key) {
                    // The representative is the least template, so it does not depend on order.
                    Some(old) => {
                        if candidate < *old {
                            *old = candidate;
                        }
                    }
                    None => {
                        let shortfall = grammar::representable(&candidate.items)
                            && candidate.template.predicates().len()
                                > candidate.items.iter().filter(|i| matches!(i, Item::Lex { .. })).count();
                        if shortfall {
                            *prunes.entry("carrier_shortfall".into()).or_insert(0) += 1;
                            continue;
                        }
                        if found.len() >= MAX_CANDIDATES {
                            flags.template = false;
                            *prunes.entry("limit_candidates".into()).or_insert(0) += 1;
                            break 'synthesis;
                        }
                        found.insert(key, candidate);
                    }
                }
            }
        }
    }
    let distinct = found.len();

    // Validation: every candidate must be a schema-valid GR-01 object.
    let mut alive: Vec<(Candidate, Prepared, Vec<&'static str>)> = Vec::new();
    for c in found.into_values() {
        let prepared = prepare(setting, &c);
        if let Prepared::Invalid(rule) = prepared {
            *prunes.entry(rule.into()).or_insert(0) += 1;
            flags.validation = false;
            continue;
        }
        alive.push((c, prepared, Vec::new()));
    }
    let synthesis_ns = started.elapsed().as_nanos() as u64;

    // Restriction: only INCOMPATIBLE eliminates.
    let restriction = Instant::now();
    let mut meter = Meter::default();
    let mut alive_after = Vec::new();
    let mut first_singleton = None;
    let mut interference = 0usize;
    let mut observations_read = Vec::new();
    if !config.no_restriction {
        for (i, o) in usable.iter().enumerate() {
            observations_read.push(o.id.clone());
            alive.retain_mut(|(c, prepared, open)| match compatible(setting, prepared, c, o, &mut meter) {
                Compat::Compatible => true,
                Compat::Incompatible => false,
                Compat::Unresolved(why) => {
                    if why == "interference" {
                        interference += 1;
                    }
                    open.push(why);
                    true
                }
            });
            alive_after.push(alive.len());
            if alive.len() == 1 && first_singleton.is_none() {
                first_singleton = Some(i);
            }
        }
    }
    let mut unresolved: BTreeMap<String, usize> = BTreeMap::new();
    for (_, _, open) in &alive {
        for why in open {
            *unresolved.entry(why.to_string()).or_insert(0) += 1;
        }
    }
    if !unresolved.is_empty() {
        flags.evaluation = false;
    }
    let restriction_ns = restriction.elapsed().as_nanos() as u64;

    let synthesised = flags.surface && flags.binding && flags.template;
    let unsupported_program = shapes.as_ref().is_some_and(|s| s.unsupported)
        || (shapes.is_some()
            && !config.exhaustive
            && distinct == 0
            && prunes.contains_key("program_not_covered_by_captures"));
    let unrepresentable = !alive.is_empty() && alive.iter().all(|(c, _, _)| !grammar::representable(&c.items));
    let mut survivors: Vec<Candidate> = alive.into_iter().map(|(c, _, _)| c).collect();
    let outcome = if !quarantined.is_empty() {
        "INCONSISTENT_OBSERVATIONS"
    } else if synthesised && (admitted_surfaces == 0 || unsupported_program || unrepresentable) {
        "UNSUPPORTED_TARGET"
    } else if synthesised && distinct == 0 {
        "NO_ADMISSIBLE_CONSTRUCTIONS"
    } else if !synthesised {
        "SYNTHESIS_INCOMPLETE"
    } else if !flags.evaluation || !flags.validation {
        "EVALUATION_INCOMPLETE"
    } else if survivors.is_empty() {
        "HYPOTHESIS_SPACE_EXHAUSTED"
    } else if survivors.len() > 1 && !config.first_survivor {
        "UNDERDETERMINED"
    } else {
        survivors.truncate(1);
        "IDENTIFIED"
    };

    Induction {
        outcome: outcome.into(),
        survivors,
        generated,
        distinct,
        flags,
        prunes,
        quarantined,
        alive_after,
        first_singleton,
        interference,
        unresolved,
        segmentation_choices: alignment.choices,
        observations_read,
        synthesis_ns,
        restriction_ns,
        k0_ns: meter.k0_ns,
        k0_calls: meter.k0_calls,
        transductions: meter.transductions,
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub enum Qualification {
    NotEligible(String),
    Insufficient(String),
    Failed(String),
    Passed { semantic: usize, near_misses: usize, digest: String },
}

/// Qualification against a held-out set fixed before learning. It can only falsify.
pub fn qualify(
    setting: &Setting,
    induction: &Induction,
    semantic: &[Observation],
    near_misses: &[Observation],
) -> Qualification {
    if induction.outcome != "IDENTIFIED" {
        return Qualification::NotEligible(induction.outcome.clone());
    }
    if !induction.flags.all() || !induction.quarantined.is_empty() || induction.survivors.len() != 1 {
        return Qualification::NotEligible("INCOMPLETE_OR_QUARANTINED".into());
    }
    let candidate = &induction.survivors[0];
    let prepared = prepare(setting, candidate);
    if !matches!(prepared, Prepared::Registered { .. }) {
        return Qualification::NotEligible("NOT_PUBLISHABLE".into());
    }
    if semantic.len() < MIN_QUALIFICATION || near_misses.len() < MIN_NEAR_MISSES {
        return Qualification::Insufficient("TOO_FEW_CASES".into());
    }
    let mut meter = Meter::default();
    let (mut supported, mut refuted, mut denotational) = (false, false, false);
    for o in semantic {
        if compatible(setting, &prepared, candidate, o, &mut meter) != Compat::Compatible {
            return Qualification::Failed(o.id.clone());
        }
        // The case matched, so the observed status is the predicted one.
        if let Payload::Denotation { status, .. } = o.payload {
            denotational = true;
            supported |= status == Status::SUPPORTED;
            refuted |= status == Status::REFUTED;
        }
    }
    for o in near_misses {
        let r = read(setting, &prepared, candidate, &o.envelope, &mut meter);
        if r.matched || r.limited {
            return Qualification::Failed(o.id.clone());
        }
    }
    if denotational && !(supported && refuted) {
        return Qualification::Insufficient("NO_SUPPORTED_AND_REFUTED".into());
    }
    let ids: Vec<&str> = semantic.iter().chain(near_misses).map(|o| o.id.as_str()).collect();
    Qualification::Passed {
        semantic: semantic.len(),
        near_misses: near_misses.len(),
        digest: sha256_hex(ids.join("\n").as_bytes()),
    }
}
