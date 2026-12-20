//! Static validation (contract section 4). The only producer of closed propositions.
//!
//! One left-to-right pass checks every position, including branches that would never be
//! evaluated and quantifiers over empty domains. Checks, in order at each node:
//! identifiers and reserved heads (reader), predicate and domain and concept and entity
//! existence, role errors (duplicate, undeclared, then missing after all bindings), lexical
//! scope (unbound variable = ScopeViolation), and exact typed equality.

// The binder scope stack must grow and shrink in place, so helpers take it as a Vec.
#![allow(clippy::ptr_arg)]

use crate::canon;
use crate::error::{Class, Error};
use crate::ident::{check_identifier, trim_ascii, MAX_BINDER_DEPTH};
use crate::ir::{Prop, Term};
use crate::registry::Snapshot;
use crate::syntax::{self, RawProp, RawTerm};
use crate::types::Type;
use std::collections::BTreeSet;

/// A validated, closed proposition. Constructed only by `validate_closed`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ClosedProposition {
    prop: Prop,
    generation: u64,
    context: String,
    source: String,
    canonical: String,
}

impl ClosedProposition {
    pub fn prop(&self) -> &Prop {
        &self.prop
    }

    pub fn generation(&self) -> u64 {
        self.generation
    }

    pub fn context(&self) -> &str {
        &self.context
    }

    /// The expression text, trimmed of ASCII whitespace. Basis of the source identity.
    pub fn source(&self) -> &str {
        &self.source
    }

    pub fn canonical(&self) -> &str {
        &self.canonical
    }
}

/// A validated closed FIND query `(find $x DOMAIN BODY)` (amendment 02, section 3).
///
/// The variable `$x` is bound by the query, so the body has no free variables. Constructed only by
/// `validate_find`. Its canonical form is `(find D P*)`, with the normalized body and `$x` as index 0.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ClosedQuery {
    variable: String,
    domain: String,
    member_type: Type,
    body: Prop,
    canonical: String,
    source: String,
}

impl ClosedQuery {
    /// The bound variable name. It is not part of the canonical form.
    pub fn variable(&self) -> &str {
        &self.variable
    }

    pub fn domain(&self) -> &str {
        &self.domain
    }

    pub fn member_type(&self) -> Type {
        self.member_type
    }

    pub fn body(&self) -> &Prop {
        &self.body
    }

    pub fn canonical(&self) -> &str {
        &self.canonical
    }

    /// The query text, trimmed of ASCII whitespace. Basis of the query source identity.
    pub fn source(&self) -> &str {
        &self.source
    }
}

/// Validates a closed proposition against one registry snapshot and one context.
pub fn validate_closed(src: &str, snap: &Snapshot, ctx: &str) -> Result<ClosedProposition, Error> {
    check_identifier(ctx)?;
    let raw = syntax::parse_prop(src)?;
    let mut scope = Vec::new();
    let prop = Checker { snap, ctx }.check(&raw, &mut scope)?;
    let canonical = canon::canonical(&prop)?;
    Ok(ClosedProposition {
        prop,
        generation: snap.generation,
        context: ctx.to_string(),
        source: trim_ascii(src).to_string(),
        canonical,
    })
}

/// Validates `(find $x DOMAIN BODY)` against one snapshot and context.
pub fn validate_find(src: &str, snap: &Snapshot, ctx: &str) -> Result<ClosedQuery, Error> {
    check_identifier(ctx)?;
    let (variable, domain, raw) = syntax::parse_find(src)?;
    let member_type = snap
        .domain(ctx, &domain)
        .ok_or_else(|| Error::new(Class::InvalidExpression, "UNKNOWN_DOMAIN"))?
        .member_type;
    let mut scope = vec![(variable.clone(), member_type)];
    let body = Checker { snap, ctx }.check(&raw, &mut scope)?;
    let canonical = canon::query_canonical(&domain, &body)?;
    Ok(ClosedQuery {
        variable,
        domain,
        member_type,
        body,
        canonical,
        source: trim_ascii(src).to_string(),
    })
}

struct Checker<'a> {
    snap: &'a Snapshot,
    ctx: &'a str,
}

impl Checker<'_> {
    fn check(&self, raw: &RawProp, scope: &mut Vec<(String, Type)>) -> Result<Prop, Error> {
        match raw {
            RawProp::True => Ok(Prop::True),
            RawProp::False => Ok(Prop::False),
            RawProp::Not(q) => Ok(Prop::Not(Box::new(self.check(q, scope)?))),
            RawProp::And(ops) => Ok(Prop::And(self.check_all(ops, scope)?)),
            RawProp::Or(ops) => Ok(Prop::Or(self.check_all(ops, scope)?)),
            RawProp::Exists { var, domain, body } => self.quantify(var, domain, body, scope, true),
            RawProp::ForAll { var, domain, body } => self.quantify(var, domain, body, scope, false),
            RawProp::Rel {
                predicate,
                version,
                bindings,
            } => self.check_rel(predicate, version, bindings, scope),
            RawProp::Type { term, concept } => {
                let t = self.term(term, scope)?;
                if t.ty() != Type::Entity {
                    return Err(Error::new(Class::TypeMismatch, "TYPE_TERM"));
                }
                if !self.snap.has_concept(concept) {
                    return Err(Error::new(Class::InvalidExpression, "UNKNOWN_CONCEPT"));
                }
                Ok(Prop::Type {
                    term: t,
                    concept: concept.clone(),
                })
            }
            RawProp::Equal(a, b) => {
                let left = self.term(a, scope)?;
                let right = self.term(b, scope)?;
                if left.ty() != right.ty() {
                    return Err(Error::new(Class::TypeMismatch, "EQUAL_TYPES"));
                }
                Ok(Prop::Equal { left, right })
            }
        }
    }

    fn check_all(
        &self,
        ops: &[RawProp],
        scope: &mut Vec<(String, Type)>,
    ) -> Result<Vec<Prop>, Error> {
        let mut out = Vec::with_capacity(ops.len());
        for o in ops {
            out.push(self.check(o, scope)?);
        }
        Ok(out)
    }

    fn quantify(
        &self,
        var: &str,
        domain: &str,
        body: &RawProp,
        scope: &mut Vec<(String, Type)>,
        exists: bool,
    ) -> Result<Prop, Error> {
        let dom = self
            .snap
            .domain(self.ctx, domain)
            .ok_or_else(|| Error::new(Class::InvalidExpression, "UNKNOWN_DOMAIN"))?;
        if scope.len() + 1 > MAX_BINDER_DEPTH {
            return Err(Error::new(Class::ResourceLimit, "BINDER_DEPTH"));
        }
        scope.push((var.to_string(), dom.member_type));
        let checked = self.check(body, scope);
        scope.pop();
        let body = Box::new(checked?);
        let domain = domain.to_string();
        Ok(if exists {
            Prop::Exists { domain, body }
        } else {
            Prop::ForAll { domain, body }
        })
    }

    fn check_rel(
        &self,
        predicate: &str,
        version: &str,
        bindings: &[(String, RawTerm)],
        scope: &mut Vec<(String, Type)>,
    ) -> Result<Prop, Error> {
        let key = format!("{predicate}@{version}");
        let sig = self
            .snap
            .predicate(&key)
            .ok_or_else(|| Error::new(Class::InvalidExpression, "UNKNOWN_PREDICATE"))?;
        let mut seen: BTreeSet<&str> = BTreeSet::new();
        let mut out = Vec::with_capacity(bindings.len());
        for (role, raw_term) in bindings {
            if !seen.insert(role.as_str()) {
                return Err(Error::new(Class::InvalidExpression, "DUPLICATE_ROLE"));
            }
            let declared = sig
                .role(role)
                .ok_or_else(|| Error::new(Class::InvalidExpression, "UNDECLARED_ROLE"))?;
            let t = self.term(raw_term, scope)?;
            if t.ty() != declared.ty {
                return Err(Error::new(Class::TypeMismatch, "ROLE_TYPE"));
            }
            out.push((role.clone(), t));
        }
        for r in &sig.roles {
            if !seen.contains(r.id.as_str()) {
                return Err(Error::new(Class::InvalidExpression, "MISSING_ROLE"));
            }
        }
        out.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
        Ok(Prop::Rel {
            predicate: predicate.to_string(),
            version: version.to_string(),
            bindings: out,
        })
    }

    fn term(&self, raw: &RawTerm, scope: &[(String, Type)]) -> Result<Term, Error> {
        match raw {
            RawTerm::Var(name) => match scope.iter().rposition(|(n, _)| n == name) {
                Some(i) => Ok(Term::Var {
                    index: scope.len() - 1 - i,
                    ty: scope[i].1,
                }),
                None => Err(Error::new(Class::ScopeViolation, "UNBOUND_VARIABLE")),
            },
            RawTerm::Ref(e) => {
                if self.snap.has_entity(e) {
                    Ok(Term::Ref(e.clone()))
                } else {
                    Err(Error::new(Class::InvalidExpression, "UNKNOWN_ENTITY"))
                }
            }
            RawTerm::Lit(l) => Ok(Term::Lit(l.clone())),
        }
    }
}
