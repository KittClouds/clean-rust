//! Typed semantic atoms: `Atom = APPLY(Signature, Bindings)`.
//! Decision recorded in `GR00-ARCHITECTURE-V01.md` section 4.

use std::collections::BTreeMap;

use crate::KernelError;

/// A term is an entity name or a variable. K0 has no literal value sort.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Term {
    Entity(String),
    Variable(String),
}

/// A registered predicate name with a fixed arity.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Signature {
    pub name: String,
    pub arity: usize,
}

/// `APPLY(Signature, Bindings)`. Built only through [`Registry::apply`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Atom {
    pub signature: Signature,
    pub bindings: Vec<Term>,
}

/// Predicate registry. `generation` increases whenever a new predicate is added.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Registry {
    generation: u64,
    predicates: BTreeMap<String, usize>,
}

/// ASCII identifier: first character `[A-Za-z0-9_]`, rest `[A-Za-z0-9_.:-]`.
pub fn is_identifier(s: &str) -> bool {
    let mut chars = s.chars();
    match chars.next() {
        Some(c) if c.is_ascii_alphanumeric() || c == '_' => {}
        _ => return false,
    }
    chars.all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.' | ':'))
}

impl Registry {
    pub fn generation(&self) -> u64 {
        self.generation
    }

    pub fn arity_of(&self, name: &str) -> Option<usize> {
        self.predicates.get(name).copied()
    }

    /// Registers a predicate. Re-registering with the same arity is accepted.
    pub fn register(&mut self, name: &str, arity: usize) -> Result<(), KernelError> {
        if !is_identifier(name) {
            return Err(KernelError::BadIdentifier(name.to_string()));
        }
        match self.predicates.get(name) {
            Some(&registered) if registered == arity => Ok(()),
            Some(&registered) => Err(KernelError::ArityConflict {
                name: name.to_string(),
                registered,
                requested: arity,
            }),
            None => {
                self.predicates.insert(name.to_string(), arity);
                self.generation += 1;
                Ok(())
            }
        }
    }

    /// Canonical listing: one `name/arity` line per predicate, in name order.
    pub fn listing(&self) -> String {
        self.predicates
            .iter()
            .map(|(name, arity)| format!("{name}/{arity}\n"))
            .collect()
    }

    /// Builds a typed atom. Unknown names are checked before arity.
    pub fn apply(&self, name: &str, bindings: Vec<Term>) -> Result<Atom, KernelError> {
        let arity = self
            .arity_of(name)
            .ok_or_else(|| KernelError::UnknownPredicate(name.to_string()))?;
        if arity != bindings.len() {
            return Err(KernelError::ArityMismatch {
                name: name.to_string(),
                expected: arity,
                got: bindings.len(),
            });
        }
        Ok(Atom {
            signature: Signature {
                name: name.to_string(),
                arity,
            },
            bindings,
        })
    }
}
