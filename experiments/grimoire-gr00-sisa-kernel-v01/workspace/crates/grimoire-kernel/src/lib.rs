#![forbid(unsafe_code)]
//! GRIMOIRE GR-00 SISA-K0 kernel, development scope.
//!
//! Contracts: `experiments/grimoire-gr00-sisa-kernel-v01/contracts/`.
//! This crate depends only on `sha2`. It must not depend on any other project crate.

pub mod algebra;
pub mod atom;
pub mod canon;
pub mod eval;
pub mod fixture;
pub mod formula;
pub mod ledger;
pub mod model;

use std::fmt;

/// Stable error codes. The same strings appear in fixture output and in the Python
/// reference, so they are part of the conformance contract.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum KernelError {
    Syntax(String),
    BadIdentifier(String),
    UnknownPredicate(String),
    ArityConflict {
        name: String,
        registered: usize,
        requested: usize,
    },
    ArityMismatch {
        name: String,
        expected: usize,
        got: usize,
    },
    UnknownDomain(String),
    DuplicateDomain(String),
    DuplicateMember {
        domain: String,
        member: String,
    },
    UnboundVariable(String),
}

impl KernelError {
    pub fn code(&self) -> &'static str {
        match self {
            KernelError::Syntax(_) => "SYNTAX",
            KernelError::BadIdentifier(_) => "BAD_IDENTIFIER",
            KernelError::UnknownPredicate(_) => "UNKNOWN_PREDICATE",
            KernelError::ArityConflict { .. } => "ARITY_CONFLICT",
            KernelError::ArityMismatch { .. } => "ARITY_MISMATCH",
            KernelError::UnknownDomain(_) => "UNKNOWN_DOMAIN",
            KernelError::DuplicateDomain(_) => "DUPLICATE_DOMAIN",
            KernelError::DuplicateMember { .. } => "DUPLICATE_MEMBER",
            KernelError::UnboundVariable(_) => "UNBOUND_VARIABLE",
        }
    }
}

impl fmt::Display for KernelError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for KernelError {}
