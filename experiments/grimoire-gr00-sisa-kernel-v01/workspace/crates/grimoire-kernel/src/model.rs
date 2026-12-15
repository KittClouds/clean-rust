//! Model: registry, ledger and finite domains. Contract: `GR00-MATH-CONTRACT-V01.md` section 6.

use std::collections::BTreeMap;

use crate::atom::{is_identifier, Registry};
use crate::ledger::{Ledger, Polarity};
use crate::KernelError;

/// A finite domain. `complete` means the members are the whole universe for this model.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Domain {
    pub complete: bool,
    pub members: Vec<String>,
}

#[derive(Debug, Default)]
pub struct Model {
    pub registry: Registry,
    pub ledger: Ledger,
    domains: BTreeMap<String, Domain>,
}

impl Model {
    pub fn new() -> Self {
        Self::default()
    }

    /// Members are checked left to right: identifier first, then duplicate.
    pub fn declare_domain(
        &mut self,
        name: &str,
        complete: bool,
        members: &[String],
    ) -> Result<(), KernelError> {
        if !is_identifier(name) {
            return Err(KernelError::BadIdentifier(name.to_string()));
        }
        if self.domains.contains_key(name) {
            return Err(KernelError::DuplicateDomain(name.to_string()));
        }
        let mut sorted: Vec<String> = Vec::with_capacity(members.len());
        for member in members {
            if !is_identifier(member) {
                return Err(KernelError::BadIdentifier(member.clone()));
            }
            if sorted.contains(member) {
                return Err(KernelError::DuplicateMember {
                    domain: name.to_string(),
                    member: member.clone(),
                });
            }
            sorted.push(member.clone());
        }
        sorted.sort();
        self.domains.insert(
            name.to_string(),
            Domain {
                complete,
                members: sorted,
            },
        );
        Ok(())
    }

    pub fn domain(&self, name: &str) -> Result<&Domain, KernelError> {
        self.domains
            .get(name)
            .ok_or_else(|| KernelError::UnknownDomain(name.to_string()))
    }

    /// Order of checks: context identifier, predicate registered, arity, argument identifiers.
    pub fn assert_fact(
        &mut self,
        context: &str,
        polarity: Polarity,
        predicate: &str,
        arguments: &[String],
    ) -> Result<u64, KernelError> {
        if !is_identifier(context) {
            return Err(KernelError::BadIdentifier(context.to_string()));
        }
        let arity = self
            .registry
            .arity_of(predicate)
            .ok_or_else(|| KernelError::UnknownPredicate(predicate.to_string()))?;
        if arity != arguments.len() {
            return Err(KernelError::ArityMismatch {
                name: predicate.to_string(),
                expected: arity,
                got: arguments.len(),
            });
        }
        for argument in arguments {
            if !is_identifier(argument) {
                return Err(KernelError::BadIdentifier(argument.clone()));
            }
        }
        Ok(self.ledger.record(context, polarity, predicate, arguments))
    }
}
