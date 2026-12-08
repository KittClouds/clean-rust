//! Deterministic evaluation, finite quantification, ASK and FIND, and step budgets
//! (contract sections 12 to 15).
//!
//! Only validated input reaches this module. A step is one node visit, one quantifier member
//! iteration, or one FIND candidate. Exhaustion returns `Incomplete(BUDGET_EXHAUSTED)` and never a
//! semantic status. Queries are read-only.

use crate::algebra::Status;
use crate::canon::{self, Identities};
use crate::error::{Class, Error};
use crate::ident::{DEFAULT_BUDGET, MAX_RESULTS};
use crate::ir::{Prop, Term};
use crate::registry::{Member, Registry, Snapshot};
use crate::store::{ContextState, Store};
use crate::types::Literal;
use crate::validate::{validate_closed, validate_find};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Cause {
    BudgetExhausted,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Completion {
    Complete(Status),
    Incomplete(Cause),
}

/// The context state read by one query: registry generation, evidence generation, domain generation.
/// The domain generation equals the registry generation in K0 (contract section 9).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ContextSnapshot {
    pub context: String,
    pub registry_generation: u64,
    pub evidence_generation: u64,
    pub domain_generation: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AskReport {
    pub completion: Completion,
    pub steps: u64,
    pub snapshot: ContextSnapshot,
    pub identities: Identities,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum FindCompletion {
    Complete,
    Incomplete { cause: Cause, next: String },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FindReport {
    /// Classified candidates in member order. Unclassified candidates are not listed.
    pub classes: Vec<(String, Status)>,
    pub completion: FindCompletion,
    pub domain_complete: bool,
    pub steps: u64,
    pub snapshot: ContextSnapshot,
    /// Source, semantic and instance identities of the closed query (amendment 02, section 3.2).
    pub identities: Identities,
}

impl FindReport {
    /// Candidates whose status equals `class`, in member order.
    pub fn bucket(&self, class: Status) -> Vec<&str> {
        self.classes
            .iter()
            .filter(|(_, s)| *s == class)
            .map(|(m, _)| m.as_str())
            .collect()
    }

    /// Convenience view for consumers that want only the candidates with positive support and no
    /// contradiction (status exactly SUPPORTED). Equivalent to `bucket(Status::SUPPORTED)`.
    /// BOTH, REFUTED and UNKNOWN candidates are not included.
    pub fn supported(&self) -> Vec<&str> {
        self.bucket(Status::SUPPORTED)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Exhausted;

struct Meter {
    used: u64,
    budget: u64,
}

impl Meter {
    fn new(budget: u64) -> Self {
        Meter { used: 0, budget }
    }

    /// Accepted steps are counted. A step that would exceed the budget is refused and not counted.
    fn spend(&mut self, n: u64) -> Result<(), Exhausted> {
        if self.used + n > self.budget {
            return Err(Exhausted);
        }
        self.used += n;
        Ok(())
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum Val {
    Ent(String),
    Lit(Literal),
}

fn val_of(m: &Member) -> Val {
    match m {
        Member::Entity(e) => Val::Ent(e.clone()),
        Member::Lit(l) => Val::Lit(l.clone()),
    }
}

fn term_of(v: &Val) -> Term {
    match v {
        Val::Ent(e) => Term::Ref(e.clone()),
        Val::Lit(l) => Term::Lit(l.clone()),
    }
}

fn resolve(t: &Term, env: &[Val]) -> Term {
    match t {
        Term::Var { index, .. } => term_of(&env[env.len() - 1 - index]),
        other => other.clone(),
    }
}

struct Evaluator<'a> {
    snap: &'a Snapshot,
    context: &'a str,
    state: Option<&'a ContextState>,
    at: u64,
}

impl Evaluator<'_> {
    fn lookup(&self, key: &str) -> Status {
        match self.state {
            Some(s) => s.status(key, self.at),
            None => Status::UNKNOWN,
        }
    }

    fn eval(&self, p: &Prop, env: &mut Vec<Val>, m: &mut Meter) -> Result<Status, Exhausted> {
        m.spend(1)?;
        match p {
            Prop::True => Ok(Status::SUPPORTED),
            Prop::False => Ok(Status::REFUTED),
            Prop::Rel {
                predicate,
                version,
                bindings,
            } => {
                let ground = bindings
                    .iter()
                    .map(|(r, t)| (r.clone(), resolve(t, env)))
                    .collect();
                let key = canon::encode(&Prop::Rel {
                    predicate: predicate.clone(),
                    version: version.clone(),
                    bindings: ground,
                });
                Ok(self.lookup(&key))
            }
            Prop::Type { term, concept } => {
                let key = canon::encode(&Prop::Type {
                    term: resolve(term, env),
                    concept: concept.clone(),
                });
                Ok(self.lookup(&key))
            }
            Prop::Equal { left, right } => {
                let a = resolve(left, env);
                let b = resolve(right, env);
                Ok(if a == b {
                    Status::SUPPORTED
                } else {
                    Status::REFUTED
                })
            }
            Prop::Not(q) => Ok(self.eval(q, env, m)?.not()),
            Prop::And(ops) => {
                let mut acc = Status::SUPPORTED;
                for op in ops {
                    acc = acc.and(self.eval(op, env, m)?);
                }
                Ok(acc)
            }
            Prop::Or(ops) => {
                let mut acc = Status::REFUTED;
                for op in ops {
                    acc = acc.or(self.eval(op, env, m)?);
                }
                Ok(acc)
            }
            Prop::Exists { domain, body } => self.quantify(domain, body, env, m, true),
            Prop::ForAll { domain, body } => self.quantify(domain, body, env, m, false),
        }
    }

    /// Complete domain: fold from the identity element (REFUTED for EXISTS, SUPPORTED for FOR_ALL).
    /// Incomplete domain: EXISTS keeps only positive support, FOR_ALL keeps only negative support,
    /// and an empty incomplete domain is UNKNOWN.
    fn quantify(
        &self,
        domain: &str,
        body: &Prop,
        env: &mut Vec<Val>,
        m: &mut Meter,
        exists: bool,
    ) -> Result<Status, Exhausted> {
        let dom = self
            .snap
            .domain(self.context, domain)
            .expect("domain was validated against this snapshot");
        if dom.complete {
            let mut acc = if exists {
                Status::REFUTED
            } else {
                Status::SUPPORTED
            };
            for member in &dom.members {
                m.spend(1)?;
                env.push(val_of(member));
                let r = self.eval(body, env, m);
                env.pop();
                let r = r?;
                acc = if exists { acc.or(r) } else { acc.and(r) };
            }
            Ok(acc)
        } else {
            if dom.members.is_empty() {
                return Ok(Status::UNKNOWN);
            }
            let mut pos = false;
            let mut neg = false;
            for member in &dom.members {
                m.spend(1)?;
                env.push(val_of(member));
                let r = self.eval(body, env, m);
                env.pop();
                let r = r?;
                if exists {
                    pos |= r.pos;
                } else {
                    neg |= r.neg;
                }
            }
            Ok(if exists {
                Status { pos, neg: false }
            } else {
                Status { pos: false, neg }
            })
        }
    }
}

fn check_budget(budget: u64) -> Result<(), Error> {
    if budget > DEFAULT_BUDGET {
        return Err(Error::new(Class::ResourceLimit, "STEPS"));
    }
    Ok(())
}

fn evidence_at<'a>(store: &'a Store, ctx: &str) -> (Option<&'a ContextState>, u64) {
    let state = store.context(ctx);
    (state, state.map_or(0, |s| s.evidence_generation()))
}

/// ASK: evaluates one closed proposition at a published generation in one context.
pub fn ask(
    reg: &Registry,
    store: &Store,
    ctx: &str,
    generation: u64,
    budget: u64,
    src: &str,
    provenance: &str,
) -> Result<AskReport, Error> {
    check_budget(budget)?;
    let snap = reg.snapshot(generation)?;
    let cp = validate_closed(src, snap, ctx)?;
    let (state, at) = evidence_at(store, ctx);
    let identities = canon::identities(&cp, snap, provenance, at);
    let ev = Evaluator {
        snap,
        context: ctx,
        state,
        at,
    };
    // Canonical execution (amendment 02, section 2): the normalized form is evaluated, so steps are
    // counted on the canonical form. Normalization preserves every four-valued status.
    let executed = canon::normalize(cp.prop());
    let mut m = Meter::new(budget);
    let mut env = Vec::new();
    let completion = match ev.eval(&executed, &mut env, &mut m) {
        Ok(s) => Completion::Complete(s),
        Err(Exhausted) => Completion::Incomplete(Cause::BudgetExhausted),
    };
    Ok(AskReport {
        completion,
        steps: m.used,
        snapshot: ContextSnapshot {
            context: ctx.to_string(),
            registry_generation: generation,
            evidence_generation: at,
            domain_generation: generation,
        },
        identities,
    })
}

/// FIND: evaluates a closed query's body for each member of its domain, in sorted member order.
///
/// `provenance` is recorded in the instance identity. It is a label and is not authenticated.
pub fn find(
    reg: &Registry,
    store: &Store,
    ctx: &str,
    generation: u64,
    budget: u64,
    src: &str,
    provenance: &str,
) -> Result<FindReport, Error> {
    check_budget(budget)?;
    let snap = reg.snapshot(generation)?;
    let query = validate_find(src, snap, ctx)?;
    let dom = snap
        .domain(ctx, query.domain())
        .expect("domain was validated against this snapshot");
    if dom.members.len() > MAX_RESULTS {
        return Err(Error::new(Class::ResourceLimit, "RESULTS"));
    }
    let (state, at) = evidence_at(store, ctx);
    let identities = canon::query_identities(&query, snap, ctx, provenance, at);
    // Canonical execution (amendment 02, section 2): the normalized body is evaluated.
    let executed = canon::normalize(query.body());
    let ev = Evaluator {
        snap,
        context: ctx,
        state,
        at,
    };
    let mut m = Meter::new(budget);
    let mut classes = Vec::with_capacity(dom.members.len());
    let mut next: Option<String> = None;
    for member in &dom.members {
        let name = member.token();
        let mut env = vec![val_of(member)];
        let step = match m.spend(1) {
            Ok(()) => ev.eval(&executed, &mut env, &mut m),
            Err(e) => Err(e),
        };
        match step {
            Ok(s) => classes.push((name, s)),
            Err(Exhausted) => {
                next = Some(name);
                break;
            }
        }
    }
    let completion = match next {
        None => FindCompletion::Complete,
        Some(n) => FindCompletion::Incomplete {
            cause: Cause::BudgetExhausted,
            next: n,
        },
    };
    Ok(FindReport {
        classes,
        completion,
        domain_complete: dom.complete,
        steps: m.used,
        snapshot: ContextSnapshot {
            context: ctx.to_string(),
            registry_generation: generation,
            evidence_generation: at,
            domain_generation: generation,
        },
        identities,
    })
}
