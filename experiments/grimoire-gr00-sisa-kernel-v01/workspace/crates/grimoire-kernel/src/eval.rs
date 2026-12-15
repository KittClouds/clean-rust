//! Evaluation, quantifiers over finite domains, and ASK.
//! Contract: `GR00-MATH-CONTRACT-V01.md` sections 3-7.

use std::collections::BTreeMap;

use crate::algebra::Evidence;
use crate::atom::Term;
use crate::canon::formula_digest;
use crate::formula::Formula;
use crate::model::Model;
use crate::KernelError;

pub type Env = BTreeMap<String, String>;

#[derive(Clone, Copy)]
enum Quantifier {
    Exists,
    ForAll,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Answer {
    pub evidence: Evidence,
    pub canonical: String,
    pub digest: String,
}

fn resolve(term: &Term, env: &Env) -> Result<String, KernelError> {
    match term {
        Term::Entity(name) => Ok(name.clone()),
        Term::Variable(name) => env
            .get(name)
            .cloned()
            .ok_or_else(|| KernelError::UnboundVariable(name.clone())),
    }
}

/// Evaluates a formula in a context. Connectives evaluate left then right.
pub fn evaluate(
    model: &Model,
    context: &str,
    formula: &Formula,
    env: &Env,
) -> Result<Evidence, KernelError> {
    match formula {
        Formula::True => Ok(Evidence::SUPPORTED),
        Formula::False => Ok(Evidence::REFUTED),
        Formula::Apply(atom) => {
            let args = atom
                .bindings
                .iter()
                .map(|term| resolve(term, env))
                .collect::<Result<Vec<String>, KernelError>>()?;
            Ok(model.ledger.evidence(context, &atom.signature.name, &args))
        }
        Formula::Equal(left, right) => {
            let x = resolve(left, env)?;
            let y = resolve(right, env)?;
            Ok(if x == y {
                Evidence::SUPPORTED
            } else {
                Evidence::UNKNOWN
            })
        }
        Formula::Not(inner) => Ok(evaluate(model, context, inner, env)?.not()),
        Formula::And(left, right) => {
            let a = evaluate(model, context, left, env)?;
            let b = evaluate(model, context, right, env)?;
            Ok(a.and(b))
        }
        Formula::Or(left, right) => {
            let a = evaluate(model, context, left, env)?;
            let b = evaluate(model, context, right, env)?;
            Ok(a.or(b))
        }
        Formula::Exists {
            variable,
            domain,
            body,
        } => quantify(
            model,
            context,
            Quantifier::Exists,
            variable,
            domain,
            body,
            env,
        ),
        Formula::ForAll {
            variable,
            domain,
            body,
        } => quantify(
            model,
            context,
            Quantifier::ForAll,
            variable,
            domain,
            body,
            env,
        ),
    }
}

fn quantify(
    model: &Model,
    context: &str,
    kind: Quantifier,
    variable: &str,
    domain_name: &str,
    body: &Formula,
    env: &Env,
) -> Result<Evidence, KernelError> {
    let domain = model.domain(domain_name)?;
    let mut acc = match kind {
        Quantifier::Exists => Evidence::REFUTED,
        Quantifier::ForAll => Evidence::SUPPORTED,
    };
    for member in &domain.members {
        let mut inner = env.clone();
        inner.insert(variable.to_string(), member.clone());
        let value = evaluate(model, context, body, &inner)?;
        acc = match kind {
            Quantifier::Exists => acc.or(value),
            Quantifier::ForAll => acc.and(value),
        };
    }
    if domain.complete {
        return Ok(acc);
    }
    if domain.members.is_empty() {
        return Ok(Evidence::UNKNOWN);
    }
    Ok(match kind {
        Quantifier::Exists => Evidence::new(acc.pos, false),
        Quantifier::ForAll => Evidence::new(false, acc.neg),
    })
}

/// ASK: evaluates a parsed formula and returns evidence with its canonical digest.
pub fn ask(model: &Model, context: &str, formula: &Formula) -> Result<Answer, KernelError> {
    let evidence = evaluate(model, context, formula, &Env::new())?;
    let canonical = formula.canonical();
    let digest = formula_digest(&canonical);
    Ok(Answer {
        evidence,
        canonical,
        digest,
    })
}
