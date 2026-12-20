//! Typed intermediate representation of a validated proposition (contract sections 4, 9).
//! Variables are de Bruijn indices (0 = innermost binder). Binder names are not stored.
//! Only `validate` produces these trees in a closed form, through `ClosedProposition`.

use crate::types::{Literal, Type};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Term {
    Var { index: usize, ty: Type },
    Ref(String),
    Lit(Literal),
}

impl Term {
    pub fn ty(&self) -> Type {
        match self {
            Term::Var { ty, .. } => *ty,
            Term::Ref(_) => Type::Entity,
            Term::Lit(l) => l.ty(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Prop {
    True,
    False,
    /// Role-labelled atom. Bindings are sorted by role identifier.
    Rel {
        predicate: String,
        version: String,
        bindings: Vec<(String, Term)>,
    },
    Type {
        term: Term,
        concept: String,
    },
    Equal {
        left: Term,
        right: Term,
    },
    Not(Box<Prop>),
    And(Vec<Prop>),
    Or(Vec<Prop>),
    Exists {
        domain: String,
        body: Box<Prop>,
    },
    ForAll {
        domain: String,
        body: Box<Prop>,
    },
}
