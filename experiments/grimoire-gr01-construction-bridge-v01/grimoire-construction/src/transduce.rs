//! Bounded deterministic chart transduction (packages A2 and A3).
//!
//! Spans are visited in increasing width, patterns in `(id, version)` order, occurrences and
//! reference candidates in id and list order.

use crate::envelope::{Envelope, Occurrence};
use crate::registry::{Category, ConstructionSet, FormRule, Item, Template};
use crate::semantic::{size, Builder, Prop, Renderer, RoleMap, Term, Value};
use grimoire_k0::registry::Snapshot;
use grimoire_k0::types::Type;
use grimoire_k0::validate::{validate_closed, validate_find};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::rc::Rc;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Environment {
    pub context: String,
    pub k0_generation: u64,
    pub construction_generation: String,
    pub concept_domains: BTreeMap<String, String>,
    pub roles: RoleMap,
    pub who_domain: Option<String>,
}

#[derive(Debug, Clone, Copy)]
pub struct Limits {
    pub chart: usize,
    pub depth: usize,
    pub finals: usize,
    pub work: usize,
    pub program_nodes: usize,
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            chart: 4096,
            depth: 16,
            finals: 64,
            work: 100_000,
            program_nodes: 512,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum Outcome {
    Resolved,
    Ambiguous,
    UnresolvedReference,
    UnknownConstruction,
    UnsupportedSemanticTarget,
    InvalidCandidate,
    Incomplete,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum Act {
    Ask,
    AssertProposal,
    Find,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Capture {
    pub name: String,
    pub occurrence: String,
    /// Byte offsets into the source text.
    pub start: usize,
    pub end: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Derivation {
    pub construction: String,
    pub version: u32,
    pub from: usize,
    pub to: usize,
    pub captures: Vec<Capture>,
    pub children: Vec<Rc<Derivation>>,
}

#[derive(Debug, Clone, Serialize)]
pub struct Candidate {
    pub act: Act,
    /// K0 surface text, absent when a reference is missing.
    pub program: Option<String>,
    /// K0 canonical form, present only when K0 accepted the program.
    pub canonical: Option<String>,
    pub assignments: Vec<(String, String, String)>,
    pub unresolved: Vec<String>,
    /// Failed guards and K0 rejections.
    pub rejections: Vec<String>,
    pub derivation: Rc<Derivation>,
}

#[derive(Debug, Clone, Serialize)]
pub struct Report {
    pub outcome: Outcome,
    pub candidates: Vec<Candidate>,
    pub limit: Option<&'static str>,
    pub recognition_incomplete: bool,
    pub construction_generation: String,
    pub work: usize,
    pub chart_entries: usize,
}

impl Report {
    /// The distinct valid `(act, canonical)` programs.
    pub fn programs(&self) -> BTreeSet<(Act, String)> {
        self.candidates
            .iter()
            .filter_map(|c| Some((c.act, c.canonical.clone()?)))
            .collect()
    }
}

#[derive(Clone)]
enum Sem {
    Value(Value),
    Act(Act, Prop),
    Find(u32, Prop),
}

#[derive(Clone)]
struct Entry {
    category: Category,
    from: usize,
    to: usize,
    sem: Sem,
    form: Option<String>,
    unresolved: Vec<String>,
    rejections: Vec<String>,
    depth: usize,
    derivation: Rc<Derivation>,
}

#[derive(Clone, Default)]
struct Partial {
    captures: BTreeMap<String, Value>,
    /// Verb form of each capture that has one.
    forms: BTreeMap<String, String>,
    spans: Vec<Capture>,
    children: Vec<Rc<Derivation>>,
    unresolved: Vec<String>,
    rejections: Vec<String>,
    depth: usize,
}

struct Search<'a> {
    envelope: &'a Envelope,
    occurrences: Vec<&'a Occurrence>,
    snapshot: &'a Snapshot,
    environment: &'a Environment,
    limits: Limits,
    chart: Vec<Entry>,
    /// Chart indices by start token.
    starts: Vec<Vec<usize>>,
    work: usize,
    next: u32,
    limit: Option<&'static str>,
}

impl<'a> Search<'a> {
    fn tick(&mut self) -> bool {
        if self.work >= self.limits.work {
            self.limit.get_or_insert("work");
        } else {
            self.work += 1;
        }
        self.limit.is_none()
    }

    /// Matches `items` over tokens `[at, end)`, collecting every way to do it.
    fn sequence(
        &mut self,
        items: &[Item],
        at: usize,
        end: usize,
        p: Partial,
        out: &mut Vec<Partial>,
    ) {
        let Some((item, rest)) = items.split_first() else {
            if at == end {
                out.push(p);
            }
            return;
        };
        // Every remaining item needs at least one token.
        if end - at < items.len() {
            return;
        }
        match item {
            Item::Lex { lemma, form } => {
                for i in 0..self.occurrences.len() {
                    let o = self.occurrences[i];
                    if o.from != at || o.to > end || o.category.is_some() {
                        continue;
                    }
                    let Some(a) = &o.anchor else { continue };
                    if &a.lemma != lemma || (form.is_some() && &a.form != form) {
                        continue;
                    }
                    if !self.tick() {
                        return;
                    }
                    self.sequence(rest, o.to, end, p.clone(), out);
                }
            }
            Item::Slot {
                name,
                category,
                form,
            } => {
                for i in 0..self.occurrences.len() {
                    let o = self.occurrences[i];
                    let wanted = match category {
                        Category::Entity => "entity",
                        Category::Concept => "concept",
                        Category::Predicate => "predicate",
                        _ => "literal",
                    };
                    if o.from != at || o.to > end || o.category.as_deref() != Some(wanted) {
                        continue;
                    }
                    // Amendment 01: an unknown form fits any requirement.
                    let actual = o.anchor.as_ref().and_then(|a| a.form.as_ref());
                    if form.is_some() && actual.is_some() && actual != form.as_ref() {
                        continue;
                    }
                    let mut values: Vec<Value> = match category {
                        Category::Entity => o
                            .entities
                            .iter()
                            .map(|e| Value::Term(Term::Entity(e.clone())))
                            .collect(),
                        Category::Concept => o
                            .concepts
                            .iter()
                            .map(|c| Value::Name(Some(c.clone())))
                            .collect(),
                        Category::Predicate => o
                            .predicates
                            .iter()
                            .map(|k| Value::Name(Some(k.clone())))
                            .collect(),
                        _ => o
                            .literals
                            .iter()
                            .map(|l| Value::Term(Term::Literal(l.kind.clone(), l.text.clone())))
                            .collect(),
                    };
                    let missing = values.is_empty();
                    if missing {
                        values.push(match category {
                            Category::Entity | Category::Literal => Value::Term(Term::Missing),
                            _ => Value::Name(None),
                        });
                    }
                    let span = Capture {
                        name: name.clone(),
                        occurrence: o.id.clone(),
                        start: self.envelope.tokens[o.from].start,
                        end: self.envelope.tokens[o.to - 1].end,
                    };
                    for v in values {
                        if !self.tick() {
                            return;
                        }
                        let mut next = p.clone();
                        next.captures.insert(name.clone(), v);
                        if let Some(f) = o.anchor.as_ref().and_then(|a| a.form.clone()) {
                            next.forms.insert(name.clone(), f);
                        }
                        next.spans.push(span.clone());
                        if missing {
                            next.unresolved.push(format!("{wanted} at {}", o.id));
                        }
                        self.sequence(rest, o.to, end, next, out);
                    }
                }
            }
            Item::Sub {
                name,
                category,
                form,
            } => {
                let found: Vec<usize> = self.starts[at]
                    .iter()
                    .copied()
                    .filter(|&i| self.chart[i].category == *category && self.chart[i].to <= end)
                    .collect();
                for i in found {
                    if !self.tick() {
                        return;
                    }
                    let e = &self.chart[i];
                    let Sem::Value(v) = &e.sem else { continue };
                    if form.is_some() && e.form.is_some() && &e.form != form {
                        continue;
                    }
                    let mut next = p.clone();
                    next.captures.insert(name.clone(), v.clone());
                    if let Some(f) = &e.form {
                        next.forms.insert(name.clone(), f.clone());
                    }
                    next.children.push(e.derivation.clone());
                    next.unresolved.extend(e.unresolved.iter().cloned());
                    next.rejections.extend(e.rejections.iter().cloned());
                    next.depth = next.depth.max(e.depth);
                    let to = e.to;
                    self.sequence(rest, to, end, next, out);
                }
            }
            Item::Alt(_) | Item::Opt(_) => unreachable!("patterns are expanded at publication"),
        }
    }

    fn build(
        &mut self,
        template: &Template,
        guards: &[String],
        p: &Partial,
    ) -> (Sem, Vec<String>, Vec<String>) {
        let environment = self.environment;
        let mut b = Builder::new(&environment.concept_domains, self.next);
        let mut vars = Vec::new();
        let sem = match template {
            Template::Prop(t) => {
                Sem::Value(Value::Prop(b.instantiate(t, &p.captures, &mut vars, None)))
            }
            Template::Ask(t) => Sem::Act(Act::Ask, b.instantiate(t, &p.captures, &mut vars, None)),
            Template::Assert(t) => Sem::Act(
                Act::AssertProposal,
                b.instantiate(t, &p.captures, &mut vars, None),
            ),
            Template::Property { var, body } => {
                let hole = b.fresh();
                vars.push((var.clone(), Term::Hole(hole)));
                let body = b.instantiate(body, &p.captures, &mut vars, None);
                Sem::Value(Value::Property { hole, body })
            }
            Template::Subject { var, body } => {
                let parameter = b.fresh();
                let body = b.instantiate(body, &p.captures, &mut vars, Some((var, parameter)));
                Sem::Value(Value::Subject { parameter, body })
            }
            Template::Find(name) => match &p.captures[name] {
                Value::Property { hole, body } => Sem::Find(*hole, body.clone()),
                _ => unreachable!("checked at publication"),
            },
        };
        self.next = b.fresh();
        let mut rejections = Vec::new();
        if guards.iter().any(|g| g == "concept_exists") {
            for v in p.captures.values() {
                if let Value::Name(Some(c)) = v {
                    if !c.contains('@') && !self.snapshot.has_concept(c) {
                        rejections.push(format!("concept_exists {c}"));
                    }
                }
            }
        }
        (sem, b.missing, rejections)
    }

    fn run(&mut self, set: &ConstructionSet) {
        let n = self.envelope.tokens.len();
        for width in 1..=n {
            for from in 0..=n - width {
                let end = from + width;
                // Lexical lifts first, so that same-width parents can use them.
                for lift_pass in [true, false] {
                    for (key, pattern) in set.flat() {
                        let lift = pattern.len() == 1 && matches!(pattern[0], Item::Slot { .. });
                        if lift != lift_pass || self.limit.is_some() {
                            continue;
                        }
                        let mut matches = Vec::new();
                        self.sequence(pattern, from, end, Partial::default(), &mut matches);
                        let c = set.get(key).expect("flat patterns come from the set");
                        for p in matches {
                            let form = match &c.form {
                                Some(FormRule::Fixed(f)) => Some(f.clone()),
                                Some(FormRule::Of(names)) => {
                                    let mut found = names.iter().filter_map(|n| p.forms.get(n));
                                    let first = found.next();
                                    if found.any(|f| Some(f) != first) {
                                        continue;
                                    }
                                    first.cloned()
                                }
                                None => None,
                            };
                            if p.depth + 1 > self.limits.depth {
                                self.limit.get_or_insert("depth");
                                return;
                            }
                            if self.chart.len() >= self.limits.chart {
                                self.limit.get_or_insert("chart");
                                return;
                            }
                            let (sem, missing, rejected) = self.build(&c.template, &c.guards, &p);
                            let body = match &sem {
                                Sem::Value(
                                    Value::Prop(b)
                                    | Value::Property { body: b, .. }
                                    | Value::Subject { body: b, .. },
                                ) => b,
                                Sem::Act(_, b) | Sem::Find(_, b) => b,
                                Sem::Value(_) => unreachable!("templates build semantic objects"),
                            };
                            if size(body) > self.limits.program_nodes {
                                self.limit.get_or_insert("program_nodes");
                                return;
                            }
                            let mut unresolved = p.unresolved.clone();
                            unresolved.extend(missing);
                            let mut rejections = p.rejections.clone();
                            rejections.extend(rejected);
                            let derivation = Rc::new(Derivation {
                                construction: key.0.clone(),
                                version: key.1,
                                from,
                                to: end,
                                captures: p.spans.clone(),
                                children: p.children.clone(),
                            });
                            self.starts[from].push(self.chart.len());
                            self.chart.push(Entry {
                                category: c.template.result(),
                                from,
                                to: end,
                                sem,
                                form,
                                unresolved,
                                rejections,
                                depth: p.depth + 1,
                                derivation,
                            });
                        }
                    }
                }
            }
        }
    }

    /// The `role_type` guard: each term's type must equal the declared role type.
    fn role_types(&self, p: &Prop, bound: &mut BTreeMap<u32, Type>, out: &mut Vec<String>) {
        match p {
            Prop::Rel {
                predicate: Some(key),
                first,
                second,
            } => {
                let (Some(sig), Some((a, b))) = (
                    self.snapshot.predicate(key),
                    self.environment.roles.get(key),
                ) else {
                    return;
                };
                for (role, term) in [(a, first), (b, second)] {
                    let actual = match term {
                        Term::Entity(_) => Some(Type::Entity),
                        Term::Literal(kind, _) => Type::parse(kind),
                        Term::Bound(n) | Term::Hole(n) => bound.get(n).copied(),
                        Term::Missing => None,
                    };
                    if let (Some(r), Some(actual)) = (sig.role(role), actual) {
                        if r.ty != actual {
                            out.push(format!("role_type {key} {role}"));
                        }
                    }
                }
            }
            Prop::Not(q) => self.role_types(q, bound, out),
            Prop::And(a, b) | Prop::Or(a, b) => {
                self.role_types(a, bound, out);
                self.role_types(b, bound, out);
            }
            Prop::Quant {
                domain: Some(d),
                binder,
                body,
                ..
            } => {
                if let Some(d) = self.snapshot.domain(&self.environment.context, d) {
                    bound.insert(*binder, d.member_type);
                }
                self.role_types(body, bound, out);
            }
            _ => {}
        }
    }

    fn candidate(&self, e: &Entry, set: &ConstructionSet) -> Candidate {
        let env = self.environment;
        let mut r = Renderer::new(&env.roles);
        let mut unresolved = e.unresolved.clone();
        let mut rejections = e.rejections.clone();
        if guarded(&e.derivation, set, "role_type") {
            if let Sem::Act(_, p) | Sem::Find(_, p) = &e.sem {
                let mut bound = BTreeMap::new();
                if let (Sem::Find(hole, _), Some(d)) = (&e.sem, &env.who_domain) {
                    if let Some(d) = self.snapshot.domain(&env.context, d) {
                        bound.insert(*hole, d.member_type);
                    }
                }
                self.role_types(p, &mut bound, &mut rejections);
            }
        }
        let (act, rendered) = match &e.sem {
            Sem::Act(act, p) => (*act, r.render(p)),
            Sem::Find(hole, body) => {
                let var = r.bind(*hole);
                match &env.who_domain {
                    Some(d) => (
                        Act::Find,
                        r.render(body).map(|b| format!("(find {var} {d} {b})")),
                    ),
                    None => {
                        unresolved.push("query domain".into());
                        (Act::Find, Err("no query domain".into()))
                    }
                }
            }
            Sem::Value(_) => unreachable!("only acts become candidates"),
        };
        let mut program = None;
        let mut canonical = None;
        if unresolved.is_empty() {
            match rendered {
                Ok(text) => {
                    if rejections.is_empty() {
                        let checked = if act == Act::Find {
                            validate_find(&text, self.snapshot, &env.context)
                                .map(|q| q.canonical().to_string())
                        } else {
                            validate_closed(&text, self.snapshot, &env.context)
                                .map(|p| p.canonical().to_string())
                        };
                        match checked {
                            Ok(c) => canonical = Some(c),
                            Err(err) => {
                                rejections.push(format!("k0 {:?}:{}", err.class(), err.code()))
                            }
                        }
                    }
                    program = Some(text);
                }
                Err(why) => rejections.push(why),
            }
        }
        Candidate {
            act,
            program,
            canonical,
            assignments: r.assignments,
            unresolved,
            rejections,
            derivation: e.derivation.clone(),
        }
    }
}

fn guarded(d: &Derivation, set: &ConstructionSet, guard: &str) -> bool {
    set.get(&(d.construction.clone(), d.version))
        .is_some_and(|c| c.guards.iter().any(|g| g == guard))
        || d.children.iter().any(|c| guarded(c, set, guard))
}

/// Transduces one envelope. Errors are input faults, not interpretation outcomes.
pub fn transduce(
    envelope: &Envelope,
    set: &ConstructionSet,
    snapshot: &Snapshot,
    environment: &Environment,
    limits: Limits,
) -> Result<Report, String> {
    envelope.check()?;
    if environment.construction_generation != set.generation() {
        return Err("construction generation mismatch".into());
    }
    if environment.k0_generation != snapshot.generation {
        return Err("K0 generation mismatch".into());
    }
    let mut occurrences: Vec<&Occurrence> = envelope.occurrences.iter().collect();
    occurrences.sort_by(|a, b| a.id.cmp(&b.id));
    let n = envelope.tokens.len();
    let mut s = Search {
        envelope,
        occurrences,
        snapshot,
        environment,
        limits,
        chart: Vec::new(),
        starts: vec![Vec::new(); n + 1],
        work: 0,
        next: 0,
        limit: None,
    };
    s.run(set);

    let complete: Vec<&Entry> = s
        .chart
        .iter()
        .filter(|e| e.category == Category::Act && e.from == 0 && e.to == n)
        .collect();
    if complete.len() > s.limits.finals {
        s.limit = s.limit.or(Some("finals"));
    }
    let candidates: Vec<Candidate> = complete
        .iter()
        .take(s.limits.finals)
        .map(|e| s.candidate(e, set))
        .collect();

    let programs: BTreeSet<(Act, &String)> = candidates
        .iter()
        .filter_map(|c| Some((c.act, c.canonical.as_ref()?)))
        .collect();
    let dangling = candidates.iter().any(|c| !c.unresolved.is_empty());
    let marker = envelope
        .occurrences
        .iter()
        .any(|o| o.anchor.as_ref().and_then(|a| a.class.as_deref()) == Some("unsupported-marker"));
    let outcome = if s.limit.is_some() {
        Outcome::Incomplete
    } else if programs.len() >= 2 || (programs.len() == 1 && dangling) {
        Outcome::Ambiguous
    } else if programs.len() == 1 {
        Outcome::Resolved
    } else if dangling {
        Outcome::UnresolvedReference
    } else if marker {
        Outcome::UnsupportedSemanticTarget
    } else if !candidates.is_empty() {
        Outcome::InvalidCandidate
    } else {
        Outcome::UnknownConstruction
    };
    Ok(Report {
        outcome,
        candidates,
        limit: s.limit,
        recognition_incomplete: envelope.completeness == "partial",
        construction_generation: set.generation().to_string(),
        work: s.work,
        chart_entries: s.chart.len(),
    })
}
