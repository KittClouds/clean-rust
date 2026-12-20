//! Outcome classes and stable error codes (contract section 14).
//!
//! The class names and codes are part of the conformance surface: fixture output and the
//! independent Python reference use the same strings.

use std::fmt;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Class {
    InvalidExpression,
    TypeMismatch,
    ScopeViolation,
    GenerationMismatch,
    UnsupportedInstruction,
    ResourceLimit,
    RegistryRejected,
    AdmissionRejected,
}

impl Class {
    pub const fn name(self) -> &'static str {
        match self {
            Class::InvalidExpression => "InvalidExpression",
            Class::TypeMismatch => "TypeMismatch",
            Class::ScopeViolation => "ScopeViolation",
            Class::GenerationMismatch => "GenerationMismatch",
            Class::UnsupportedInstruction => "UnsupportedInstruction",
            Class::ResourceLimit => "ResourceLimit",
            Class::RegistryRejected => "RegistryRejected",
            Class::AdmissionRejected => "AdmissionRejected",
        }
    }
}

/// A recorded operation outcome that is not `Complete` or `Incomplete`.
/// `GenerationMismatch` carries an empty code and displays as its bare name.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Error {
    class: Class,
    code: String,
}

impl Error {
    pub fn new(class: Class, code: &str) -> Self {
        Error {
            class,
            code: code.to_string(),
        }
    }

    pub fn class(&self) -> Class {
        self.class
    }

    pub fn code(&self) -> &str {
        &self.code
    }
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if self.code.is_empty() {
            write!(f, "{}", self.class.name())
        } else {
            write!(f, "{}({})", self.class.name(), self.code)
        }
    }
}

impl std::error::Error for Error {}
