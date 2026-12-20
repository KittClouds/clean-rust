//! Typed semantic objects, capture-avoiding instantiation and the one K0 renderer (package A1).
//!
//! Binders carry unique numbers, renewed whenever a body is copied, and are named `$v0..` only by
//! the renderer, in traversal order.

use crate::registry::{PropT, Quantifier, TermT};
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Term {
    Entity(String),
    /// A literal kind and token already accepted by K0's literal parser.
    Literal(String, String),
    Bound(u32),
    /// The open subject of a property, or a template variable not yet filled.
    Hole(u32),
    /// Recognised but without a reference. It blocks rendering.
    Missing,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Prop {
    Rel {
        predicate: Option<String>,
        first: Term,
        second: Term,
    },
    Type(Term, Option<String>),
    Equal(Term, Term),
    Not(Box<Prop>),
    And(Box<Prop>, Box<Prop>),
    Or(Box<Prop>, Box<Prop>),
    Quant {
        q: Quantifier,
        domain: Option<String>,
        binder: u32,
        body: Box<Prop>,
    },
    /// Application of a subject's property parameter to a term.
    Apply(u32, Term),
}

#[derive(Debug, Clone)]
pub enum Value {
    Term(Term),
    /// A predicate key, a concept identifier, or nothing when unresolved.
    Name(Option<String>),
    Prop(Prop),
    Property {
        hole: u32,
        body: Prop,
    },
    Subject {
        parameter: u32,
        body: Prop,
    },
}

/// Fresh numbers and the concept-to-domain map used while instantiating.
pub struct Builder<'a> {
    next: u32,
    pub concept_domains: &'a BTreeMap<String, String>,
    /// References that could not be resolved while building.
    pub missing: Vec<String>,
}

impl<'a> Builder<'a> {
    /// `start` is the last number already used in this search.
    pub fn new(concept_domains: &'a BTreeMap<String, String>, start: u32) -> Self {
        Self {
            next: start,
            concept_domains,
            missing: Vec::new(),
        }
    }

    pub fn fresh(&mut self) -> u32 {
        self.next += 1;
        self.next
    }

    pub fn instantiate(
        &mut self,
        t: &PropT,
        captures: &BTreeMap<String, Value>,
        vars: &mut Vec<(String, Term)>,
        parameter: Option<(&str, u32)>,
    ) -> Prop {
        match t {
            PropT::Rel {
                pred,
                first,
                second,
            } => Prop::Rel {
                predicate: name(captures, pred),
                first: term(first, captures, vars),
                second: term(second, captures, vars),
            },
            PropT::Type { term: t, concept } => {
                Prop::Type(term(t, captures, vars), name(captures, concept))
            }
            PropT::Equal(a, b) => Prop::Equal(term(a, captures, vars), term(b, captures, vars)),
            PropT::Not(q) => Prop::Not(Box::new(self.instantiate(q, captures, vars, parameter))),
            PropT::And(a, b) => Prop::And(
                Box::new(self.instantiate(a, captures, vars, parameter)),
                Box::new(self.instantiate(b, captures, vars, parameter)),
            ),
            PropT::Or(a, b) => Prop::Or(
                Box::new(self.instantiate(a, captures, vars, parameter)),
                Box::new(self.instantiate(b, captures, vars, parameter)),
            ),
            PropT::Quant { q, noun, var, body } => {
                let domain = name(captures, noun).and_then(|concept| {
                    let d = self.concept_domains.get(&concept).cloned();
                    if d.is_none() {
                        self.missing.push(format!("domain of concept {concept}"));
                    }
                    d
                });
                let binder = self.fresh();
                vars.push((var.clone(), Term::Bound(binder)));
                let body = self.instantiate(body, captures, vars, parameter);
                vars.pop();
                Prop::Quant {
                    q: *q,
                    domain,
                    binder,
                    body: Box::new(body),
                }
            }
            PropT::Apply { property, arg } => {
                let arg = term(arg, captures, vars);
                match parameter {
                    Some((p, id)) if p == property => Prop::Apply(id, arg),
                    _ => match &captures[property] {
                        Value::Property { hole, body } => {
                            self.copy(body, &mut BTreeMap::new(), *hole, &arg)
                        }
                        _ => unreachable!("checked at publication"),
                    },
                }
            }
            PropT::Give { subject, var, body } => {
                let Value::Subject {
                    parameter: inner,
                    body: shape,
                } = captures[subject].clone()
                else {
                    unreachable!("checked at publication")
                };
                let hole = self.fresh();
                vars.push((var.clone(), Term::Hole(hole)));
                let property = self.instantiate(body, captures, vars, parameter);
                vars.pop();
                self.fill(&shape, inner, hole, &property)
            }
            PropT::Use(n) => match &captures[n] {
                Value::Prop(p) => self.copy(p, &mut BTreeMap::new(), 0, &Term::Missing),
                _ => unreachable!("checked at publication"),
            },
        }
    }

    /// Copy with fresh binders, replacing `Hole(hole)` by `arg`.
    fn copy(&mut self, p: &Prop, renamed: &mut BTreeMap<u32, u32>, hole: u32, arg: &Term) -> Prop {
        let sub = |t: &Term, renamed: &BTreeMap<u32, u32>| match t {
            Term::Hole(h) if *h == hole => arg.clone(),
            Term::Bound(b) => Term::Bound(*renamed.get(b).unwrap_or(b)),
            other => other.clone(),
        };
        match p {
            Prop::Rel {
                predicate,
                first,
                second,
            } => Prop::Rel {
                predicate: predicate.clone(),
                first: sub(first, renamed),
                second: sub(second, renamed),
            },
            Prop::Type(t, c) => Prop::Type(sub(t, renamed), c.clone()),
            Prop::Equal(a, b) => Prop::Equal(sub(a, renamed), sub(b, renamed)),
            Prop::Apply(id, t) => Prop::Apply(*id, sub(t, renamed)),
            Prop::Not(q) => Prop::Not(Box::new(self.copy(q, renamed, hole, arg))),
            Prop::And(a, b) => Prop::And(
                Box::new(self.copy(a, renamed, hole, arg)),
                Box::new(self.copy(b, renamed, hole, arg)),
            ),
            Prop::Or(a, b) => Prop::Or(
                Box::new(self.copy(a, renamed, hole, arg)),
                Box::new(self.copy(b, renamed, hole, arg)),
            ),
            Prop::Quant {
                q,
                domain,
                binder,
                body,
            } => {
                let new = self.fresh();
                renamed.insert(*binder, new);
                Prop::Quant {
                    q: *q,
                    domain: domain.clone(),
                    binder: new,
                    body: Box::new(self.copy(body, renamed, hole, arg)),
                }
            }
        }
    }

    /// Replace each `Apply(parameter, t)` in a subject body by `property[hole := t]`.
    fn fill(&mut self, shape: &Prop, parameter: u32, hole: u32, property: &Prop) -> Prop {
        let mut go = |p: &Prop| Box::new(self.fill(p, parameter, hole, property));
        match shape {
            Prop::Apply(id, t) if *id == parameter => {
                self.copy(property, &mut BTreeMap::new(), hole, t)
            }
            Prop::Not(q) => Prop::Not(go(q)),
            Prop::And(a, b) => {
                let a = go(a);
                Prop::And(a, go(b))
            }
            Prop::Or(a, b) => {
                let a = go(a);
                Prop::Or(a, go(b))
            }
            Prop::Quant {
                q,
                domain,
                binder,
                body,
            } => Prop::Quant {
                q: *q,
                domain: domain.clone(),
                binder: *binder,
                body: go(body),
            },
            other => other.clone(),
        }
    }
}

fn name(captures: &BTreeMap<String, Value>, n: &str) -> Option<String> {
    match &captures[n] {
        Value::Name(v) => v.clone(),
        _ => unreachable!("checked at publication"),
    }
}

fn term(t: &TermT, captures: &BTreeMap<String, Value>, vars: &[(String, Term)]) -> Term {
    match t {
        TermT::Capture(c) => match &captures[c] {
            Value::Term(t) => t.clone(),
            _ => unreachable!("checked at publication"),
        },
        TermT::Var(v) => vars
            .iter()
            .rev()
            .find(|(n, _)| n == v)
            .expect("checked at publication")
            .1
            .clone(),
    }
}

/// Node count, used for the emitted-program limit.
pub fn size(p: &Prop) -> usize {
    match p {
        Prop::Rel { .. } => 3,
        Prop::Type(..) | Prop::Equal(..) => 3,
        Prop::Apply(..) => 1,
        Prop::Not(q) => 1 + size(q),
        Prop::And(a, b) | Prop::Or(a, b) => 1 + size(a) + size(b),
        Prop::Quant { body, .. } => 1 + size(body),
    }
}

/// `(subject role, object role)` per predicate key.
pub type RoleMap = BTreeMap<String, (String, String)>;

/// Writes K0 surface text. Only validated identifiers and literal tokens reach the output.
pub struct Renderer<'a> {
    pub roles: &'a RoleMap,
    names: BTreeMap<u32, usize>,
    next: usize,
    /// `(predicate, role, term)` for every relation written.
    pub assignments: Vec<(String, String, String)>,
}

impl<'a> Renderer<'a> {
    pub fn new(roles: &'a RoleMap) -> Self {
        Self {
            roles,
            names: BTreeMap::new(),
            next: 0,
            assignments: Vec::new(),
        }
    }

    pub fn bind(&mut self, binder: u32) -> String {
        let n = self.next;
        self.next += 1;
        self.names.insert(binder, n);
        format!("$v{n}")
    }

    fn term(&self, t: &Term) -> Result<String, String> {
        match t {
            Term::Entity(e) => Ok(format!("(ref {e})")),
            Term::Literal(kind, token) => Ok(format!("(value {kind} {token})")),
            Term::Bound(b) | Term::Hole(b) => self
                .names
                .get(b)
                .map(|n| format!("$v{n}"))
                .ok_or_else(|| "unbound variable".into()),
            Term::Missing => Err("missing reference".into()),
        }
    }

    pub fn render(&mut self, p: &Prop) -> Result<String, String> {
        Ok(match p {
            Prop::Rel {
                predicate,
                first,
                second,
            } => {
                let key = predicate.as_ref().ok_or("missing predicate")?;
                let (r1, r2) = self
                    .roles
                    .get(key)
                    .ok_or_else(|| format!("no role map for {key}"))?
                    .clone();
                let a = self.term(first)?;
                let b = self.term(second)?;
                self.assignments.push((key.clone(), r1.clone(), a.clone()));
                self.assignments.push((key.clone(), r2.clone(), b.clone()));
                format!("(rel {key} ({r1} {a}) ({r2} {b}))")
            }
            Prop::Type(t, c) => format!(
                "(type {} {})",
                self.term(t)?,
                c.as_ref().ok_or("missing concept")?
            ),
            Prop::Equal(a, b) => format!("(equal {} {})", self.term(a)?, self.term(b)?),
            Prop::Not(q) => format!("(not {})", self.render(q)?),
            Prop::And(a, b) => {
                let a = self.render(a)?;
                format!("(and {a} {})", self.render(b)?)
            }
            Prop::Or(a, b) => {
                let a = self.render(a)?;
                format!("(or {a} {})", self.render(b)?)
            }
            Prop::Quant {
                q,
                domain,
                binder,
                body,
            } => {
                let head = match q {
                    Quantifier::Exists => "exists",
                    Quantifier::Forall => "forall",
                };
                let var = self.bind(*binder);
                let d = domain.as_ref().ok_or("missing domain")?;
                format!("({head} {var} {d} {})", self.render(body)?)
            }
            Prop::Apply(..) => return Err("unfilled property parameter".into()),
        })
    }
}
