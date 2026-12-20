//! Predicate signatures (contract section 3). Every predicate has a result type of Proposition.
//! Roles are stored sorted by role identifier bytes, so declaration order never matters.

use crate::error::{Class, Error};
use crate::ident::{identifier_problem, IdentProblem, MAX_ARITY};
use crate::types::Type;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Role {
    pub id: String,
    pub ty: Type,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Signature {
    pub predicate: String,
    pub version: String,
    pub roles: Vec<Role>,
}

/// Registry-level identifier failure: malformed is `RegistryRejected(BAD_IDENTIFIER)`,
/// too long is `ResourceLimit(IDENTIFIER)`.
pub fn registry_identifier_error(p: IdentProblem) -> Error {
    match p {
        IdentProblem::Malformed => Error::new(Class::InvalidExpression, "BAD_IDENTIFIER"),
        IdentProblem::TooLong => Error::new(Class::ResourceLimit, "IDENTIFIER"),
    }
}

impl Signature {
    pub fn new(
        predicate: &str,
        version: impl ToString,
        roles: Vec<(String, Type)>,
    ) -> Result<Signature, Error> {
        if let Some(p) = identifier_problem(predicate) {
            return Err(registry_identifier_error(p));
        }
        if roles.len() > MAX_ARITY {
            return Err(Error::new(Class::ResourceLimit, "ARITY"));
        }
        let mut out = Vec::with_capacity(roles.len());
        for (id, ty) in roles {
            if let Some(p) = identifier_problem(&id) {
                return Err(registry_identifier_error(p));
            }
            out.push(Role { id, ty });
        }
        out.sort_by(|a, b| a.id.as_bytes().cmp(b.id.as_bytes()));
        if out.windows(2).any(|w| w[0].id == w[1].id) {
            return Err(Error::new(Class::RegistryRejected, "DUPLICATE_ROLE"));
        }
        Ok(Signature {
            predicate: predicate.to_string(),
            version: version.to_string(),
            roles: out,
        })
    }

    /// Registry key `PRED@V`.
    pub fn key(&self) -> String {
        format!("{}@{}", self.predicate, self.version)
    }

    pub fn role(&self, id: &str) -> Option<&Role> {
        self.roles.iter().find(|r| r.id == id)
    }

    /// Canonical signature text used by the signature digest (contract section 7).
    pub fn canonical(&self) -> String {
        let mut s = format!("(predicate {} {}", self.predicate, self.version);
        for r in &self.roles {
            s.push_str(&format!(" (role {} {})", r.id, r.ty.name()));
        }
        s.push(')');
        s
    }
}
